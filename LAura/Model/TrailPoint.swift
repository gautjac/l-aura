import CoreGraphics
import Foundation

/// One luminous dab left by a hand (or finger) at a moment in time. The canvas draws each
/// as a soft glowing disc whose size and brightness fade with age and pulse with the live
/// audio level — so the trail breathes with the sound.
struct TrailPoint {
    var position: CGPoint        // in view points
    var birth: TimeInterval      // CACurrentMediaTime at creation
    var radius: CGFloat          // base radius in points (from spread)
    var hue: Int                 // aura color index
    var energy: CGFloat          // 0…1 audio level captured at birth
    var voice: Int               // which hand/voice (for color blending)
}
