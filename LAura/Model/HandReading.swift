import CoreGraphics
import Foundation

/// One frame's reading of a single hand, in normalized view space (0…1, origin top-left,
/// already mirrored for the front camera so it tracks like a mirror). Everything the
/// instrument and the canvas need is distilled here so neither touches Vision types.
struct HandReading: Identifiable {
    /// Stable per-hand id (0 = first/left-most, 1 = second) so each maps to one synth voice.
    let id: Int

    /// Tip of the index finger — the "pen" that paints and the pitch anchor.
    let indexTip: CGPoint
    /// Palm/wrist center, a steadier pitch anchor used when blended.
    let palm: CGPoint

    /// 0…1 openness: 0 = pinched/closed fist, 1 = fully spread hand. Drives volume/filter.
    let spread: CGFloat
    /// 0…1 pinch strength (thumb-tip to index-tip closeness): 1 = fully pinched.
    let pinch: CGFloat

    /// Detection confidence 0…1.
    let confidence: CGFloat

    /// The point the trail and pitch read from — index tip (the painting finger).
    var anchor: CGPoint { indexTip }
}

/// The full per-frame result: up to two hands, in stable id order.
struct HandFrame {
    var hands: [HandReading] = []
    func hand(_ id: Int) -> HandReading? { hands.first { $0.id == id } }
}
