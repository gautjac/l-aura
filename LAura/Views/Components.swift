import SwiftUI

/// A soft luminous pill used for chip-style pickers (scale, key, aura).
struct AuraChip: View {
    let label: String
    let selected: Bool
    var tint: Color = Theme.aurora
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(Theme.display(15, .semibold))
                .foregroundStyle(selected ? Theme.ground : Theme.glow)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? tint : Theme.panel)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(selected ? tint.opacity(0.0) : Theme.line, lineWidth: 1)
                        )
                        .shadow(color: selected ? tint.opacity(0.5) : .clear, radius: 10)
                )
        }
        .buttonStyle(.plain)
    }
}

/// A round icon button with a glowing ring — the stage's floating controls.
struct GlowIconButton: View {
    let system: String
    var active: Bool = false
    var tint: Color = Theme.aurora
    var size: CGFloat = 56
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(active ? tint.opacity(0.92) : Theme.panel.opacity(0.85))
                    .overlay(Circle().strokeBorder(active ? .clear : Theme.line, lineWidth: 1))
                    .shadow(color: active ? tint.opacity(0.6) : .black.opacity(0.4),
                            radius: active ? 14 : 8)
                Image(systemName: system)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(active ? Theme.ground : Theme.glow)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }
}

/// A faint section label.
struct PanelLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Theme.mono(11, .semibold))
            .tracking(1.6)
            .foregroundStyle(Theme.haze)
    }
}
