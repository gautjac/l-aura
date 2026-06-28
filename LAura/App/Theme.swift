import SwiftUI
import UIKit

/// L'Aura — light painted in the dark. The ground is a deep indigo night, almost black,
/// so every luminous trail and the camera's shadowed room sink into it. The signature is
/// a single electric accent — aurora cyan — with a violet partner that the two hands and
/// the timbres modulate toward. Nothing here is a flat color; everything wants to glow.
enum Theme {
    // Ground — the night the aurora hangs in.
    static let ground = Color(red: 0.024, green: 0.027, blue: 0.063)      // indigo black
    static let groundDeep = Color(red: 0.012, green: 0.014, blue: 0.035)
    static let panel = Color(red: 0.067, green: 0.071, blue: 0.137)       // raised slate-indigo
    static let panelHi = Color(red: 0.106, green: 0.114, blue: 0.196)
    static let line = Color(red: 0.22, green: 0.25, blue: 0.42)

    // Light tones — the pale edges of the glow, the text.
    static let glow = Color(red: 0.86, green: 0.92, blue: 1.0)            // cool starlight ink
    static let haze = Color(red: 0.52, green: 0.57, blue: 0.74)          // dim label
    static let dim = Color(red: 0.36, green: 0.40, blue: 0.56)

    // The resonant accents — aurora cyan and its violet partner.
    static let aurora = Color(red: 0.235, green: 0.835, blue: 0.937)     // electric cyan
    static let auroraHi = Color(red: 0.56, green: 0.95, blue: 1.0)
    static let violet = Color(red: 0.62, green: 0.42, blue: 0.96)        // partner glow
    static let rose = Color(red: 0.98, green: 0.45, blue: 0.74)          // hot edge

    /// Aura (timbre) hues — each a different color of light the trail takes on. Family-
    /// related cools and one warm so two-hand chords read as one aurora, not a clash.
    static let auraColors: [Color] = [
        Color(red: 0.235, green: 0.835, blue: 0.937), // Souffle  — cyan
        Color(red: 0.62, green: 0.42, blue: 0.96),    // Verre    — violet
        Color(red: 0.40, green: 0.92, blue: 0.66),    // Mousse   — mint
        Color(red: 0.98, green: 0.55, blue: 0.42),    // Braise   — ember
    ]

    static func auraColor(_ i: Int) -> Color { auraColors[((i % auraColors.count) + auraColors.count) % auraColors.count] }

    // Type — SF Pro Rounded for the soft, luminous feel; the wordmark leans light.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    // MARK: - UIKit mirrors (for the Core Graphics aura canvas)

    static func uiAura(_ i: Int) -> UIColor {
        let c = auraColors[((i % auraColors.count) + auraColors.count) % auraColors.count]
        return UIColor(c)
    }

    static let uiGlow = UIColor(red: 0.86, green: 0.92, blue: 1.0, alpha: 1)
}
