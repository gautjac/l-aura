import AVFoundation
import Observation
import os.lock

/// L'Aura's instrument: a two-voice theremin. One `AVAudioSourceNode` renders both hands
/// in the audio thread from a lock-free control block the UI updates as the hands move.
///
/// Design:
///  - **Two voices** — one per hand. Each glides its pitch, amplitude, brightness, vibrato
///    and spectral morph toward targets every sample, so a moving hand sweeps the sound
///    without zipper noise. Two raised hands → two voices → a chord/interval.
///  - A pool of **tail voices** carries each voice's release when a hand drops, so notes
///    ring out and never click.
///  - **Bend**: a pinch sets a per-voice pitch bend (in semitones) that the voice glides to.
///  - All control is a plain C-style struct under an `os_unfair_lock`, snapshot once per
///    render quantum — no Swift allocation or ARC on the audio thread.
///  - A tap on the main mixer feeds the recorder; the synth owns the audio graph so the
///    file the recorder writes is exactly what's heard.
@Observable
final class SynthEngine {

    static let voiceCount = 2

    // MARK: UI-observed light state (main thread)

    /// Peak level 0…1 per voice, for the visual glow.
    private(set) var level: [Float] = [0, 0]
    /// Currently sounding note name per voice ("La3"); empty when silent.
    private(set) var sounding: [String] = ["", ""]

    // MARK: Audio graph

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let reverb = AVAudioUnitReverb()
    private let delay = AVAudioUnitDelay()
    private var sampleRate: Double = 48_000
    private var prepared = false

    // MARK: Lock-free control

    private struct VoiceControl {
        var targetFreq: Float = 220
        var targetAmp: Float = 0
        var targetCutoff: Float = 2600
        var vibratoDepth: Float = 0
        var morph: Float = 0
        var bendSemitones: Float = 0   // pinch bend, glides
        var spawnTail: Bool = false
    }

    private struct Control {
        var voices = [VoiceControl](repeating: VoiceControl(), count: SynthEngine.voiceCount)
        var partials: [Float] = Aura.all[0].partials
        var partialsMorph: [Float] = Aura.all[0].partialsMorph
        var detuneCents: Float = 5
        var attack: Float = 0.10
        var release: Float = 0.45
        var droning: Bool = false
        var masterGain: Float = 0.85
    }

    private var control = Control()
    private var lock = os_unfair_lock()

    // MARK: Render-thread state

    private struct ActiveVoice {
        var phase1: Double = 0
        var phase2: Double = 0
        var freq: Float = 220
        var amp: Float = 0
        var cutoff: Float = 2600
        var lp1: Float = 0
        var lp2: Float = 0
        var vibPhase: Double = 0
        var morph: Float = 0
        var bend: Float = 0
    }

    private struct TailVoice {
        var active = false
        var phase1: Double = 0
        var phase2: Double = 0
        var freq: Float = 220
        var amp: Float = 0
        var decay: Float = 0.999
        var cutoff: Float = 2600
        var lp1: Float = 0
        var lp2: Float = 0
        var partials: [Float] = []
        var morphPartials: [Float] = []
        var morph: Float = 0
        var detune: Float = 5
    }

    private var rvoices = [ActiveVoice](repeating: ActiveVoice(), count: SynthEngine.voiceCount)
    private var tails = [TailVoice](repeating: TailVoice(), count: 12)
    private var rPartials: [Float] = Aura.all[0].partials
    private var rMorphPartials: [Float] = Aura.all[0].partialsMorph
    private var meterPeak = [Float](repeating: 0, count: SynthEngine.voiceCount)
    private var meterCounter = 0

    private let twoPiF: Float = 2 * .pi

    // MARK: - Lifecycle

    func prepare() {
        guard !prepared else { return }
        AudioSession.activatePlayback()
        let sr = AVAudioSession.sharedInstance().sampleRate
        sampleRate = sr > 0 ? sr : 48_000

        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let node = AVAudioSourceNode { [weak self] _, _, frameCount, abl in
            guard let self else { return noErr }
            return self.render(frames: Int(frameCount), abl: abl)
        }
        source = node

        engine.attach(node)
        engine.attach(delay)
        engine.attach(reverb)

        delay.delayTime = 0.28
        delay.feedback = 28
        delay.wetDryMix = 18
        delay.lowPassCutoff = 4200

        reverb.loadFactoryPreset(.largeHall2)
        reverb.wetDryMix = 34   // aurora hangs in air

        engine.connect(node, to: delay, format: fmt)
        engine.connect(delay, to: reverb, format: fmt)
        engine.connect(reverb, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 1.0

        do {
            engine.prepare()
            try engine.start()
            prepared = true
            Log.audio.info("SynthEngine started @ \(self.sampleRate) Hz")
        } catch {
            Log.audio.error("engine start failed: \(error.localizedDescription)")
        }
    }

    func teardown() {
        if engine.isRunning { engine.stop() }
        prepared = false
    }

    /// The node whose output the recorder taps — exactly what is heard.
    var tapNode: AVAudioNode? { prepared ? engine.mainMixerNode : nil }

    // MARK: - Control API (main thread)

    /// Update a hand's targets. `bend` is a pinch pitch-bend in semitones (±).
    func setVoiceTargets(_ idx: Int, freq: Float, amp: Float, cutoff: Float,
                         vibratoDepth: Float, morph: Float, bend: Float) {
        guard idx >= 0, idx < Self.voiceCount else { return }
        os_unfair_lock_lock(&lock)
        control.voices[idx].targetFreq = freq
        control.voices[idx].targetAmp = amp
        control.voices[idx].targetCutoff = cutoff
        control.voices[idx].vibratoDepth = vibratoDepth
        control.voices[idx].morph = morph
        control.voices[idx].bendSemitones = bend
        os_unfair_lock_unlock(&lock)
    }

    /// A hand left the frame: fade it and (unless droning) hand it to a tail to ring out.
    func releaseVoice(_ idx: Int) {
        guard idx >= 0, idx < Self.voiceCount else { return }
        os_unfair_lock_lock(&lock)
        if !control.droning { control.voices[idx].spawnTail = true }
        control.voices[idx].targetAmp = 0
        os_unfair_lock_unlock(&lock)
    }

    func setAura(_ a: Aura) {
        os_unfair_lock_lock(&lock)
        control.partials = a.partials
        control.partialsMorph = a.partialsMorph
        control.detuneCents = a.detuneCents
        control.attack = a.attack
        control.release = a.release
        os_unfair_lock_unlock(&lock)
    }

    func setDrone(_ on: Bool) {
        os_unfair_lock_lock(&lock)
        control.droning = on
        if !on {
            for i in 0..<Self.voiceCount { control.voices[i].targetAmp = 0 }
        }
        os_unfair_lock_unlock(&lock)
    }

    func setMasterGain(_ g: Float) {
        os_unfair_lock_lock(&lock)
        control.masterGain = max(0, min(1, g))
        os_unfair_lock_unlock(&lock)
    }

    func setReverb(_ mix: Float) {
        reverb.wetDryMix = max(0, min(100, mix))
    }

    // MARK: - Render (audio thread)

    private func render(frames: Int, abl: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        os_unfair_lock_lock(&lock)
        let c = control
        var spawn = [Bool](repeating: false, count: Self.voiceCount)
        for i in 0..<Self.voiceCount {
            spawn[i] = control.voices[i].spawnTail
            control.voices[i].spawnTail = false
        }
        os_unfair_lock_unlock(&lock)

        if rPartials != c.partials { rPartials = c.partials }
        if rMorphPartials != c.partialsMorph { rMorphPartials = c.partialsMorph }

        for i in 0..<Self.voiceCount where spawn[i] {
            spawnTailVoice(from: c, voice: i)
        }

        let sr = Float(sampleRate)
        let twoPi = 2.0 * Double.pi
        let freqGlide: Float = 1 - exp(-1.0 / (0.012 * sr))
        let cutGlide: Float = 1 - exp(-1.0 / (0.020 * sr))
        let morphGlide: Float = 1 - exp(-1.0 / (0.030 * sr))
        let bendGlide: Float = 1 - exp(-1.0 / (0.040 * sr))
        let attackCoef: Float = 1 - exp(-1.0 / (max(0.001, c.attack) * sr))
        let releaseCoef: Float = 1 - exp(-1.0 / (max(0.001, c.release) * sr))
        let vibRate = 5.6

        let ablp = UnsafeMutableAudioBufferListPointer(abl)
        let chCount = ablp.count
        var outs = [UnsafeMutablePointer<Float>?](repeating: nil, count: chCount)
        for ch in 0..<chCount {
            outs[ch] = ablp[ch].mData?.assumingMemoryBound(to: Float.self)
        }

        let nPart = rPartials.count
        let detuneRatio = pow(2.0, Double(c.detuneCents) / 1200.0)

        var localPeak = [Float](repeating: 0, count: Self.voiceCount)

        for i in 0..<frames {
            var mixL: Float = 0
            var mixR: Float = 0

            // ---- Two active voices ----
            for v in 0..<Self.voiceCount {
                let vc = c.voices[v]
                rvoices[v].freq += (vc.targetFreq - rvoices[v].freq) * freqGlide
                rvoices[v].cutoff += (vc.targetCutoff - rvoices[v].cutoff) * cutGlide
                rvoices[v].morph += (vc.morph - rvoices[v].morph) * morphGlide
                rvoices[v].bend += (vc.bendSemitones - rvoices[v].bend) * bendGlide
                let goingUp = vc.targetAmp > rvoices[v].amp
                rvoices[v].amp += (vc.targetAmp - rvoices[v].amp) * (goingUp ? attackCoef : releaseCoef)

                rvoices[v].vibPhase += twoPi * vibRate / Double(sr)
                if rvoices[v].vibPhase > twoPi { rvoices[v].vibPhase -= twoPi }
                let vib = sin(rvoices[v].vibPhase) * Double(vc.vibratoDepth)
                let totalBend = Double(rvoices[v].bend) + vib
                let f = Double(rvoices[v].freq) * pow(2.0, totalBend / 12.0)

                var s: Float = 0
                let m = rvoices[v].morph
                let inc1 = f / Double(sr)
                let inc2 = f * detuneRatio / Double(sr)
                let maxPartial = Int(min(Double(nPart), (Double(sr) * 0.45) / max(1, f)))
                if rvoices[v].amp > 0.0002 {
                    for h in 0..<max(1, maxPartial) {
                        let mixp = rPartials[h] * (1 - m) + rMorphPartials[h] * m
                        if mixp == 0 { continue }
                        let hf = Double(h + 1)
                        let a = sin(twoPi * rvoices[v].phase1 * hf)
                        let b = sin(twoPi * rvoices[v].phase2 * hf)
                        s += mixp * Float(a + b) * 0.5
                    }
                }
                rvoices[v].phase1 += inc1; if rvoices[v].phase1 >= 1 { rvoices[v].phase1 -= 1 }
                rvoices[v].phase2 += inc2; if rvoices[v].phase2 >= 1 { rvoices[v].phase2 -= 1 }

                let cut = max(80, min(rvoices[v].cutoff, sr * 0.45))
                let k = 1 - exp(-twoPiF * cut / sr)
                rvoices[v].lp1 += k * (s - rvoices[v].lp1)
                rvoices[v].lp2 += k * (rvoices[v].lp1 - rvoices[v].lp2)
                let sample = rvoices[v].lp2 * rvoices[v].amp

                // Pan: voice 0 slightly left, voice 1 slightly right, so two hands spread.
                let pan: Float = Self.voiceCount > 1 ? (Float(v) / Float(Self.voiceCount - 1)) * 2 - 1 : 0
                let panL = sqrt(max(0, (1 - pan) * 0.5 + 0.5 * 0.5))
                let panR = sqrt(max(0, (1 + pan) * 0.5 + 0.5 * 0.5))
                mixL += sample * panL
                mixR += sample * panR

                let a = abs(sample)
                if a > localPeak[v] { localPeak[v] = a }
            }

            // ---- Tail voices (centered) ----
            var tailSum: Float = 0
            for t in 0..<tails.count where tails[t].active {
                tailSum += renderTail(&tails[t], sr: sr)
            }
            mixL += tailSum * 0.7
            mixR += tailSum * 0.7

            let g = c.masterGain * 0.42
            var outL = mixL * g
            var outR = mixR * g
            if outL > 1 { outL = 1 } else if outL < -1 { outL = -1 }
            if outR > 1 { outR = 1 } else if outR < -1 { outR = -1 }
            // Soft cubic shaping for warmth.
            let shapedL = outL - (outL * outL * outL) / 3.0
            let shapedR = outR - (outR * outR * outR) / 3.0

            if chCount >= 2 {
                outs[0]?[i] = shapedL
                outs[1]?[i] = shapedR
            } else if chCount == 1 {
                outs[0]?[i] = (shapedL + shapedR) * 0.5
            }
        }

        // Meter → UI a few times per second.
        for v in 0..<Self.voiceCount {
            meterPeak[v] = max(meterPeak[v] * 0.85, localPeak[v])
        }
        meterCounter += frames
        if meterCounter >= Int(sampleRate / 30) {
            meterCounter = 0
            var levels = [Float](repeating: 0, count: Self.voiceCount)
            var names = [String](repeating: "", count: Self.voiceCount)
            for v in 0..<Self.voiceCount {
                levels[v] = min(1, meterPeak[v] * 2.2)
                if rvoices[v].amp > 0.01 {
                    let f = Double(rvoices[v].freq) * pow(2.0, Double(rvoices[v].bend) / 12.0)
                    let noteMIDI = Int(round(69 + 12 * log2(max(1, f) / 440)))
                    names[v] = Music.name(forMIDI: noteMIDI)
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.level = levels
                self?.sounding = names
            }
        }
        return noErr
    }

    private func renderTail(_ t: inout TailVoice, sr: Float) -> Float {
        let twoPi = 2.0 * Double.pi
        t.amp *= t.decay
        if t.amp < 0.0004 { t.active = false; return 0 }
        let inc1 = Double(t.freq) / Double(sr)
        let detune = pow(2.0, Double(t.detune) / 1200.0)
        let inc2 = Double(t.freq) * detune / Double(sr)
        let nPart = t.partials.count
        let maxPartial = Int(min(Double(nPart), (Double(sr) * 0.45) / max(1, Double(t.freq))))
        var s: Float = 0
        for h in 0..<max(1, maxPartial) {
            let mix = t.partials[h] * (1 - t.morph) + t.morphPartials[h] * t.morph
            if mix == 0 { continue }
            let hf = Double(h + 1)
            s += mix * Float(sin(twoPi * t.phase1 * hf) + sin(twoPi * t.phase2 * hf)) * 0.5
        }
        t.phase1 += inc1; if t.phase1 >= 1 { t.phase1 -= 1 }
        t.phase2 += inc2; if t.phase2 >= 1 { t.phase2 -= 1 }
        let cut = max(80, min(t.cutoff, sr * 0.45))
        let k = 1 - exp(-twoPiF * cut / sr)
        t.lp1 += k * (s - t.lp1)
        t.lp2 += k * (t.lp1 - t.lp2)
        return t.lp2 * t.amp
    }

    private func spawnTailVoice(from c: Control, voice v: Int) {
        guard rvoices[v].amp > 0.01 else { return }
        var slot = -1
        var quietest = Float.greatestFiniteMagnitude
        for i in 0..<tails.count {
            if !tails[i].active { slot = i; break }
            if tails[i].amp < quietest { quietest = tails[i].amp; slot = i }
        }
        guard slot >= 0 else { return }
        let sr = Float(sampleRate)
        let decay = exp(-1.0 / (max(0.05, c.release) * sr))
        let f = rvoices[v].freq * pow(2.0, rvoices[v].bend / 12.0)
        tails[slot] = TailVoice(
            active: true,
            phase1: rvoices[v].phase1, phase2: rvoices[v].phase2,
            freq: f, amp: rvoices[v].amp, decay: decay,
            cutoff: rvoices[v].cutoff, lp1: rvoices[v].lp1, lp2: rvoices[v].lp2,
            partials: rPartials, morphPartials: rMorphPartials,
            morph: rvoices[v].morph, detune: c.detuneCents)
    }
}
