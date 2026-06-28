import Observation
import QuartzCore
import SwiftUI
import UIKit

/// The conductor. Each display frame it takes the current hand readings (or, with no camera,
/// the active touches) and turns them into synth voice targets and luminous trail points.
/// It owns the instrument, the eyes, and the painting — the views just read its state.
@MainActor
@Observable
final class Performance {

    // MARK: Sub-systems
    let synth = SynthEngine()
    let tracker = HandTracker()
    let recorder = Recorder()

    // MARK: Settings (UI-bound)
    var keyIndex: Int = 0                     // pitch class root (Do…Si)
    var scaleIndex: Int = 0                   // index into Scale.all
    var auraIndex: Int = 0                    // timbre
    var octaves: Int = 3
    var baseOctave: Int = 3                   // root octave (MIDI = rootMIDI)
    var glissando: Bool = false               // true theremin glide vs. quantized
    var drone: Bool = false {
        didSet { synth.setDrone(drone) }
    }
    var sensitivity: CGFloat = 1.0            // overall volume gesture gain

    var scale: Scale { Scale.all[min(scaleIndex, Scale.all.count - 1)] }
    var aura: Aura { Aura.at(auraIndex) }
    var rootMIDI: Int { (baseOctave + 1) * 12 + keyIndex }   // MIDI octave offset

    // MARK: Painting state
    /// All live trail points (pruned by age). The canvas reads this.
    private(set) var trail: [TrailPoint] = []
    /// Live hand/finger glow positions for the cursor halos (id-keyed).
    private(set) var cursors: [Int: CGPoint] = [:]

    /// Set by the canvas each layout so view-space math is correct.
    var canvasSize: CGSize = .zero

    // MARK: Touch fallback
    /// Active touches when there's no camera: id → normalized point (0…1, top-left).
    var touchPoints: [Int: CGPoint] = [:]

    // MARK: Internals
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastEmit: [Int: TimeInterval] = [:]
    @ObservationIgnored private var running = false
    private let maxTrail = 480

    /// True when the instrument is driven by touch (no usable camera).
    var usingTouch: Bool {
        switch tracker.status {
        case .ready: return false
        default: return true
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard !running else { return }
        running = true
        synth.prepare()
        synth.setAura(aura)
        synth.setDrone(drone)
        Task { await tracker.prepare(); if tracker.status == .ready { tracker.start() } }
        let l = CADisplayLink(target: DisplayProxy(self), selector: #selector(DisplayProxy.tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        running = false
        link?.invalidate(); link = nil
        tracker.stop()
        if recorder.isRecording { recorder.cancel() }
        synth.teardown()
    }

    func applyAura() { synth.setAura(aura) }

    // MARK: - Per-frame update

    fileprivate func frameTick() {
        let now = CACurrentMediaTime()
        let size = canvasSize
        guard size.width > 1, size.height > 1 else { return }

        // Gather drivers: hands (camera) or touches (fallback), as (voice, point, spread, pinch).
        var drivers: [(voice: Int, p: CGPoint, spread: CGFloat, pinch: CGFloat)] = []
        if !usingTouch {
            for h in tracker.frame.hands where h.id < SynthEngine.voiceCount {
                drivers.append((h.id, h.anchor, h.spread, h.pinch))
            }
        } else {
            // Touch: first two active touches → two voices. Drag = play; spread from vertical
            // velocity isn't available, so we use a generous fixed openness and let pinch=0.
            let sorted = touchPoints.sorted { $0.key < $1.key }.prefix(SynthEngine.voiceCount)
            for (i, entry) in sorted.enumerated() {
                drivers.append((i, entry.value, 0.7, 0))
            }
        }

        var liveVoices = Set<Int>()
        var newCursors: [Int: CGPoint] = [:]

        for d in drivers {
            liveVoices.insert(d.voice)
            // Height (1 - y) → pitch fraction; top of frame = high.
            let frac = Double(1 - min(max(d.p.y, 0), 1))
            let freq: Double
            if glissando {
                freq = scale.glideFrequency(forFraction: frac, rootMIDI: rootMIDI, octaves: octaves)
            } else {
                let midi = scale.midi(forFraction: frac, rootMIDI: rootMIDI, octaves: octaves)
                freq = Music.frequency(forMIDI: Double(midi))
            }

            // Spread → volume + filter open. Pinch → bend down (grab & bend) and a touch of
            // extra volume so a pinch "grabs" the note.
            let openness = Float(min(max(d.spread, 0), 1))
            let pinchF = Float(min(max(d.pinch, 0), 1))
            let baseAmp = (0.25 + openness * 0.75) * Float(sensitivity)
            let amp = min(1, baseAmp + pinchF * 0.1)
            let a = aura
            let cutoff = a.baseCutoff + openness * a.cutoffRange
            let morph = openness
            // Vibrato grows as the hand holds steady & open; pinch adds a downward bend
            // (grab & bend), up to a whole tone.
            let vib = a.vibratoDepth * (0.3 + openness * 0.7)
            let bend = -pinchF * 2.0

            synth.setVoiceTargets(d.voice, freq: Float(freq), amp: amp, cutoff: cutoff,
                                  vibratoDepth: vib, morph: morph, bend: bend)

            // Cursor + trail in view points.
            let vp = CGPoint(x: d.p.x * size.width, y: d.p.y * size.height)
            newCursors[d.voice] = vp

            // Emit trail dabs at a steady rate while a voice is loud enough.
            let last = lastEmit[d.voice] ?? 0
            let levelIdx = d.voice < synth.level.count ? synth.level[d.voice] : 0
            if now - last > 0.016, amp > 0.05 {
                lastEmit[d.voice] = now
                let opennessCG = CGFloat(openness)
                let levelCG = CGFloat(levelIdx)
                let radius: CGFloat = 14.0 + opennessCG * 40.0 + levelCG * 26.0
                trail.append(TrailPoint(
                    position: vp, birth: now, radius: radius,
                    hue: a.colorIndex, energy: levelCG,
                    voice: d.voice))
            }
        }

        // Release any voice not driven this frame.
        for v in 0..<SynthEngine.voiceCount where !liveVoices.contains(v) {
            synth.releaseVoice(v)
        }

        cursors = newCursors

        // Prune old trail points (life ~2.4 s) and cap the count.
        let life: TimeInterval = 2.4
        trail.removeAll { now - $0.birth > life }
        if trail.count > maxTrail { trail.removeFirst(trail.count - maxTrail) }
    }

    func clearTrail() { trail.removeAll() }
}

/// Keeps CADisplayLink from retaining the Observable Performance directly.
private final class DisplayProxy {
    weak var perf: Performance?
    init(_ p: Performance) { perf = p }
    @MainActor @objc func tick() { perf?.frameTick() }
}
