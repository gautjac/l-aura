import SwiftUI

/// The bench. A bottom sheet where you set the key, scale, octave range, timbre (aura), and
/// the playing behaviours — glissando (true theremin glide vs. in-scale steps), drone (hold),
/// and overall sensitivity.
struct ControlPanel: View {
    @Bindable var performance: Performance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header

                section(L("Aura — le timbre", "Aura — the timbre")) {
                    FlowChips {
                        ForEach(Array(Aura.all.enumerated()), id: \.element.id) { i, a in
                            AuraChip(label: a.displayName,
                                     selected: performance.auraIndex == i,
                                     tint: Theme.auraColor(a.colorIndex)) {
                                performance.auraIndex = i
                                performance.applyAura()
                            }
                        }
                    }
                }

                section(L("Tonalité", "Key")) {
                    FlowChips {
                        ForEach(Key.all) { k in
                            AuraChip(label: k.displayName,
                                     selected: performance.keyIndex == k.id) {
                                performance.keyIndex = k.id
                            }
                        }
                    }
                }

                section(L("Gamme", "Scale")) {
                    FlowChips {
                        ForEach(Array(Scale.all.enumerated()), id: \.element.id) { i, s in
                            AuraChip(label: s.displayName,
                                     selected: performance.scaleIndex == i,
                                     tint: Theme.violet) {
                                performance.scaleIndex = i
                            }
                        }
                    }
                }

                section(L("Étendue", "Range")) {
                    VStack(alignment: .leading, spacing: 14) {
                        labelledStepper(
                            L("Octave de base", "Base octave"),
                            value: $performance.baseOctave, range: 1...5)
                        labelledStepper(
                            L("Nombre d'octaves", "Octaves"),
                            value: $performance.octaves, range: 1...5)
                    }
                }

                section(L("Jeu", "Play")) {
                    VStack(alignment: .leading, spacing: 16) {
                        Toggle(isOn: $performance.glissando) {
                            toggleLabel(L("Glissando", "Glissando"),
                                        L("Glisse continue, vrai thérémine.",
                                          "Continuous glide — a true theremin."))
                        }
                        .tint(Theme.aurora)

                        Toggle(isOn: $performance.drone) {
                            toggleLabel(L("Bourdon", "Drone"),
                                        L("Tient la note quand la main s'éloigne.",
                                          "Holds the note when the hand leaves."))
                        }
                        .tint(Theme.aurora)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L("Sensibilité", "Sensitivity"))
                                    .font(Theme.display(16, .medium))
                                    .foregroundStyle(Theme.glow)
                                Spacer()
                                Text(String(format: "%.0f%%", performance.sensitivity * 100))
                                    .font(Theme.mono(13))
                                    .foregroundStyle(Theme.haze)
                            }
                            Slider(value: $performance.sensitivity, in: 0.4...1.6)
                                .tint(Theme.aurora)
                        }
                    }
                }

                Spacer(minLength: 8)
            }
            .padding(22)
        }
        .background(Theme.ground)
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Réglages", "Settings"))
                .font(Theme.display(26, .bold))
                .foregroundStyle(Theme.glow)
            Text(L("Accorde l'instrument et la lumière.",
                   "Tune the instrument and the light."))
                .font(Theme.display(14))
                .foregroundStyle(Theme.haze)
        }
    }

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelLabel(text: title)
            content()
        }
    }

    private func labelledStepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
                .font(Theme.display(16, .medium))
                .foregroundStyle(Theme.glow)
            Spacer()
            Stepper(value: value, in: range) {
                Text("\(value.wrappedValue)")
                    .font(Theme.mono(16, .semibold))
                    .foregroundStyle(Theme.aurora)
                    .frame(minWidth: 26)
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private func toggleLabel(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.display(16, .medium))
                .foregroundStyle(Theme.glow)
            Text(sub)
                .font(Theme.display(12))
                .foregroundStyle(Theme.haze)
        }
    }
}

/// A simple wrapping HStack for chips.
struct FlowChips<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) { content }
    }
}

/// Minimal flow layout (wraps children to the available width).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxWidth, x > 0 {
                x = 0; y += lineH + lineSpacing; lineH = 0
            }
            x += s.width + spacing
            lineH = max(lineH, s.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x: CGFloat = bounds.minX, y: CGFloat = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.minX + maxWidth, x > bounds.minX {
                x = bounds.minX; y += lineH + lineSpacing; lineH = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineH = max(lineH, s.height)
        }
    }
}
