import Foundation

/// An *aura* — a timbre preset for the theremin. Each is a small additive recipe (a bank of
/// sine partials) plus a "morph" partner the spread/pinch sweeps toward, an envelope, a
/// filter character, and the light color its trail takes on (`colorIndex`).
struct Aura: Identifiable, Hashable {
    let id: String
    let nameFR: String
    let nameEN: String
    let colorIndex: Int

    /// Harmonic levels 1…N at rest — the timbre's spectrum.
    let partials: [Float]
    /// Spectrum at full spread/pinch — opening the hand sweeps toward these.
    let partialsMorph: [Float]

    /// Base low-pass cutoff (Hz) at neutral, and how far the hand-spread opens it.
    let baseCutoff: Float
    let cutoffRange: Float

    /// Envelope (seconds). Breath-like swells vs. struck shimmer.
    let attack: Float
    let release: Float

    /// Gentle detune (cents) between the two oscillators for body/chorus.
    let detuneCents: Float

    /// Vibrato depth ceiling (semitones) — a theremin's hand-tremble, reachable as the
    /// hand hovers steady.
    let vibratoDepth: Float

    var displayName: String { L(nameFR, nameEN) }

    static let all: [Aura] = [
        // Souffle — a breath/sine theremin. Nearly pure with a soft second partial, the
        // classic singing theremin tone.
        Aura(id: "souffle", nameFR: "Souffle", nameEN: "Breath", colorIndex: 0,
             partials:      [1.0, 0.12, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0],
             partialsMorph: [1.0, 0.35, 0.20, 0.10, 0.06, 0.0, 0.0, 0.0],
             baseCutoff: 3400, cutoffRange: 4200,
             attack: 0.10, release: 0.45, detuneCents: 5, vibratoDepth: 0.35),

        // Verre — a glass harmonica. Shimmering odd-ish high partials, slow swell, cold.
        Aura(id: "verre", nameFR: "Verre", nameEN: "Glass", colorIndex: 1,
             partials:      [1.0, 0.04, 0.30, 0.02, 0.16, 0.0, 0.09, 0.0],
             partialsMorph: [0.7, 0.0, 0.55, 0.0, 0.42, 0.0, 0.30, 0.0],
             baseCutoff: 4600, cutoffRange: 4000,
             attack: 0.16, release: 0.95, detuneCents: 4, vibratoDepth: 0.25),

        // Mousse — a soft saw-ish pad. Full, foamy, mint-green light; the chord voice.
        Aura(id: "mousse", nameFR: "Mousse", nameEN: "Foam", colorIndex: 2,
             partials:      [1.0, 0.55, 0.40, 0.30, 0.22, 0.16, 0.12, 0.08],
             partialsMorph: [1.0, 0.30, 0.50, 0.20, 0.38, 0.14, 0.26, 0.10],
             baseCutoff: 2400, cutoffRange: 3600,
             attack: 0.07, release: 0.40, detuneCents: 9, vibratoDepth: 0.40),

        // Braise — a warm reed/ember. Buzzy odd harmonics, fast speech, glowing orange.
        Aura(id: "braise", nameFR: "Braise", nameEN: "Ember", colorIndex: 3,
             partials:      [1.0, 0.0, 0.7, 0.0, 0.5, 0.0, 0.38, 0.0],
             partialsMorph: [0.85, 0.45, 0.6, 0.30, 0.45, 0.22, 0.34, 0.16],
             baseCutoff: 2200, cutoffRange: 3000,
             attack: 0.03, release: 0.22, detuneCents: 11, vibratoDepth: 0.55),
    ]

    static func at(_ i: Int) -> Aura { all[((i % all.count) + all.count) % all.count] }
}
