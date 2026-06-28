import Foundation

/// The pitch grid the theremin plays against. A hand's height picks a scale degree,
/// quantized so any height lands in tune — a theremin you can't play out of key.
enum Music {
    /// Concert-A reference. A4 = 440 Hz, MIDI 69.
    static func frequency(forMIDI midi: Double) -> Double {
        440.0 * pow(2.0, (midi - 69.0) / 12.0)
    }

    static let noteNames = ["Do", "Do♯", "Ré", "Ré♯", "Mi", "Fa",
                            "Fa♯", "Sol", "Sol♯", "La", "La♯", "Si"]
    static let noteNamesEN = ["C", "C♯", "D", "D♯", "E", "F",
                              "F♯", "G", "G♯", "A", "A♯", "B"]

    static func name(forMIDI midi: Int) -> String {
        let pc = ((midi % 12) + 12) % 12
        let octave = midi / 12 - 1
        let base = Lang.isFrench ? noteNames[pc] : noteNamesEN[pc]
        return "\(base)\(octave)"
    }
}

/// A musical scale: semitone offsets repeating each octave.
struct Scale: Identifiable, Hashable {
    let id: String
    let nameFR: String
    let nameEN: String
    let intervals: [Int]

    var displayName: String { L(nameFR, nameEN) }

    static let all: [Scale] = [
        Scale(id: "pentatonic", nameFR: "Pentatonique", nameEN: "Pentatonic",
              intervals: [0, 2, 4, 7, 9]),
        Scale(id: "major",     nameFR: "Majeure",      nameEN: "Major",
              intervals: [0, 2, 4, 5, 7, 9, 11]),
        Scale(id: "minor",     nameFR: "Mineure",      nameEN: "Minor",
              intervals: [0, 2, 3, 5, 7, 8, 10]),
        Scale(id: "dorian",    nameFR: "Dorien",       nameEN: "Dorian",
              intervals: [0, 2, 3, 5, 7, 9, 10]),
        Scale(id: "blues",     nameFR: "Blues",        nameEN: "Blues",
              intervals: [0, 3, 5, 6, 7, 10]),
        Scale(id: "lydian",    nameFR: "Lydien",       nameEN: "Lydian",
              intervals: [0, 2, 4, 6, 7, 9, 11]),
        Scale(id: "chromatic", nameFR: "Chromatique",  nameEN: "Chromatic",
              intervals: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]),
    ]

    /// Map a 0…1 fraction (hand height) to a MIDI note in this scale, spanning `octaves`
    /// from `rootMIDI`. Quantizes so the result is always a scale tone.
    func midi(forFraction frac: Double, rootMIDI: Int, octaves: Int) -> Int {
        let degrees = intervals.count
        let total = max(1, degrees * octaves)
        let idx = Int((min(max(frac, 0), 0.99999)) * Double(total))
        let octave = idx / degrees
        let degree = idx % degrees
        return rootMIDI + octave * 12 + intervals[degree]
    }

    /// The continuous frequency for a fraction WITHOUT quantizing — a true theremin glide
    /// across the scale's pitch span (used when "glissando" is on).
    func glideFrequency(forFraction frac: Double, rootMIDI: Int, octaves: Int) -> Double {
        let span = Double(octaves * 12)
        let midi = Double(rootMIDI) + min(max(frac, 0), 1) * span
        return Music.frequency(forMIDI: midi)
    }
}

/// The twelve keys, by root pitch class.
struct Key: Identifiable, Hashable {
    let id: Int
    var displayName: String {
        Lang.isFrench ? Music.noteNames[id] : Music.noteNamesEN[id]
    }
    static let all: [Key] = (0..<12).map { Key(id: $0) }
}
