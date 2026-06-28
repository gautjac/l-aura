import AVFoundation
import SwiftUI

/// The stage: a full-bleed dark night where the aurora is painted. Layers, back to front:
///  1. The dimmed, mirrored camera (your room) — or a pure gradient night with no camera.
///  2. The aura canvas (glowing trails + comet heads).
///  3. The touch surface (only when there's no camera) so dragging plays.
///  4. The calibration prompt ("montre tes mains") until hands appear.
///  5. The floating HUD — sounding notes + level — and the control bar.
struct StageView: View {
    @Bindable var performance: Performance
    @State private var showPanel = false
    @State private var showShare = false
    @State private var pulse = false

    private var rec: Recorder { performance.recorder }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background

                AuraCanvasView(performance: performance)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()

                if performance.usingTouch {
                    TouchInstrument(performance: performance)
                        .ignoresSafeArea()
                }

                pitchGuides(geo.size)
                    .allowsHitTesting(false)

                calibrationOverlay
                    .allowsHitTesting(false)

                VStack {
                    topBar
                    Spacer()
                    readout
                    controlBar
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 14)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPanel) {
            ControlPanel(performance: performance)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.ground)
        }
        .sheet(isPresented: $showShare) {
            if let url = rec.lastURL { ShareSheet(items: [url]) }
        }
        .onAppear { pulse = true }
    }

    // MARK: Background

    @ViewBuilder
    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.groundDeep, Theme.ground,
                         Theme.violet.opacity(0.10), Theme.groundDeep],
                startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            if performance.tracker.status == .ready {
                CameraPreview(session: performance.tracker.session)
                    .ignoresSafeArea()
                    .opacity(0.34)
                    .overlay(Theme.ground.opacity(0.30).ignoresSafeArea())
                    .blur(radius: 1.5)
            } else {
                // A slow aurora wash when there's no camera, so the night still breathes.
                RadialGradient(
                    colors: [Theme.aurora.opacity(0.10), .clear],
                    center: .init(x: 0.3, y: 0.25), startRadius: 10, endRadius: 520)
                    .ignoresSafeArea()
                RadialGradient(
                    colors: [Theme.violet.opacity(0.12), .clear],
                    center: .init(x: 0.78, y: 0.7), startRadius: 10, endRadius: 560)
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: Pitch guides — faint horizontal lines showing where notes lie.

    private func pitchGuides(_ size: CGSize) -> some View {
        let scale = performance.scale
        let count = min(scale.intervals.count * performance.octaves, 36)
        return ZStack {
            ForEach(0..<max(1, count), id: \.self) { i in
                let frac = Double(i) / Double(max(1, count))
                let y = (1 - frac) * size.height
                Rectangle()
                    .fill(Theme.glow.opacity(i % scale.intervals.count == 0 ? 0.10 : 0.04))
                    .frame(height: i % scale.intervals.count == 0 ? 1.2 : 0.6)
                    .position(x: size.width / 2, y: y)
            }
        }
    }

    // MARK: Calibration

    @ViewBuilder
    private var calibrationOverlay: some View {
        let t = performance.tracker
        if !performance.usingTouch && !t.seesHands {
            VStack(spacing: 14) {
                Image(systemName: "hands.and.sparkles")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(Theme.aurora)
                    .shadow(color: Theme.aurora.opacity(0.7), radius: 16)
                    .scaleEffect(pulse ? 1.06 : 0.96)
                    .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: pulse)
                Text(L("Montre tes mains", "Show your hands"))
                    .font(Theme.display(22, .semibold))
                    .foregroundStyle(Theme.glow)
                Text(L("Lève une main devant la caméra. Monte pour aigu, ouvre la main pour le volume, pince pour plier la note.",
                       "Raise a hand to the camera. Up for higher pitch, open your hand for volume, pinch to bend the note."))
                    .font(Theme.display(14))
                    .foregroundStyle(Theme.haze)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            .padding(28)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.line.opacity(0.6)))
            .transition(.opacity)
        } else if performance.usingTouch && performance.touchPoints.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "hand.draw")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.aurora)
                Text(L("Glisse pour jouer", "Drag to play"))
                    .font(Theme.display(20, .semibold))
                    .foregroundStyle(Theme.glow)
                Text(touchHint)
                    .font(Theme.display(13))
                    .foregroundStyle(Theme.haze)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }
            .padding(22)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.line.opacity(0.6)))
        }
    }

    private var touchHint: String {
        switch performance.tracker.status {
        case .denied:
            return L("Caméra refusée — joue au doigt. Deux doigts = deux voix.",
                     "Camera denied — play with touch. Two fingers = two voices.")
        case .unavailable:
            return L("Pas de caméra ici — joue au doigt. Deux doigts = deux voix.",
                     "No camera here — play with touch. Two fingers = two voices.")
        default:
            return L("Deux doigts = deux voix. Monte pour aigu.",
                     "Two fingers = two voices. Up for higher pitch.")
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("L'Aura")
                    .font(Theme.display(24, .bold))
                    .foregroundStyle(Theme.glow)
                    .shadow(color: Theme.aurora.opacity(0.5), radius: 10)
                Text("\(performance.aura.displayName) · \(currentKeyLabel)")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.haze)
            }
            Spacer()
            if performance.drone {
                Label(L("Bourdon", "Drone"), systemImage: "infinity")
                    .font(Theme.mono(11, .semibold))
                    .foregroundStyle(Theme.aurora)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.panel.opacity(0.8)))
            }
        }
    }

    private var currentKeyLabel: String {
        let key = Key.all[performance.keyIndex].displayName
        return "\(key) \(performance.scale.displayName)"
    }

    // MARK: Note read-out + level

    private var readout: some View {
        HStack(spacing: 14) {
            ForEach(0..<SynthEngine.voiceCount, id: \.self) { v in
                let name = v < performance.synth.sounding.count ? performance.synth.sounding[v] : ""
                let level = v < performance.synth.level.count ? performance.synth.level[v] : 0
                if !name.isEmpty {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Theme.auraColor(performance.aura.colorIndex))
                            .frame(width: 8, height: 8)
                            .shadow(color: Theme.auraColor(performance.aura.colorIndex), radius: CGFloat(level) * 8)
                        Text(name)
                            .font(Theme.mono(17, .semibold))
                            .foregroundStyle(Theme.glow)
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Theme.panel.opacity(0.7)))
                }
            }
            Spacer()
            if rec.isRecording {
                HStack(spacing: 7) {
                    Circle().fill(Theme.rose).frame(width: 9, height: 9)
                        .opacity(pulse ? 1 : 0.3)
                        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)
                    Text(timeString(rec.elapsed))
                        .font(Theme.mono(14, .semibold))
                        .foregroundStyle(Theme.glow)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(Theme.panel.opacity(0.8)))
            }
        }
        .padding(.bottom, 12)
        .animation(.easeInOut(duration: 0.2), value: rec.isRecording)
    }

    // MARK: Control bar

    private var controlBar: some View {
        HStack(spacing: 18) {
            GlowIconButton(system: "slider.horizontal.3") { showPanel = true }

            GlowIconButton(system: "infinity", active: performance.drone, tint: Theme.violet) {
                performance.drone.toggle()
            }

            Spacer()

            // Record / stop — the hero control.
            Button {
                toggleRecording()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(Theme.glow.opacity(0.8), lineWidth: 3)
                        .frame(width: 76, height: 76)
                    if rec.isRecording {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Theme.rose)
                            .frame(width: 30, height: 30)
                            .shadow(color: Theme.rose.opacity(0.7), radius: 10)
                    } else {
                        Circle()
                            .fill(Theme.rose)
                            .frame(width: 58, height: 58)
                            .shadow(color: Theme.rose.opacity(0.6), radius: 12)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            GlowIconButton(system: "sparkles") { performance.clearTrail() }

            if rec.lastURL != nil && !rec.isRecording {
                GlowIconButton(system: "square.and.arrow.up", tint: Theme.aurora) {
                    showShare = true
                }
            } else {
                // Keep layout stable.
                Color.clear.frame(width: 56, height: 56)
            }
        }
    }

    private func toggleRecording() {
        if rec.isRecording {
            rec.finish()
        } else {
            let size = performance.canvasSize == .zero
                ? CGSize(width: 720, height: 1280) : performance.canvasSize
            rec.start(size: size, tap: performance.synth.tapNode)
        }
    }

    private func timeString(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%01d:%02d", s / 60, s % 60)
    }
}
