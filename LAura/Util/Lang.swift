import Foundation

/// Tiny FR-first localization helper. L'Aura ships Québécois French first, English where
/// natural. `L` picks based on the device language at launch.
enum Lang {
    static let isFrench: Bool = {
        let code = Locale.preferredLanguages.first?.lowercased() ?? "fr"
        return !code.hasPrefix("en")
    }()

    static func t(_ fr: String, _ en: String) -> String {
        isFrench ? fr : en
    }
}

/// Shorthand: `L("Aura", "Aura")`.
func L(_ fr: String, _ en: String) -> String { Lang.t(fr, en) }
