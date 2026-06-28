import SwiftUI
import UIKit

/// The touch fallback. A transparent multi-touch surface: drag a finger to play (height →
/// pitch), use a second finger for a second voice, and a quick double-tap-and-hold pinch is
/// not needed — instead the harder/faster the drag, the brighter. Reports up to two active
/// touches as normalized points into the Performance, which already maps them to voices.
///
/// This keeps the instrument and the visuals fully playable with no camera (Simulator, or a
/// device where the user declined the camera).
struct TouchInstrument: UIViewRepresentable {
    let performance: Performance

    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.performance = performance
        v.isMultipleTouchEnabled = true
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ uiView: TouchView, context: Context) {
        uiView.performance = performance
    }

    final class TouchView: UIView {
        weak var performance: Performance?
        private var ids: [UITouch: Int] = [:]
        private var nextId = 0

        private func normalized(_ t: UITouch) -> CGPoint {
            let p = t.location(in: self)
            let s = bounds.size
            guard s.width > 1, s.height > 1 else { return .zero }
            return CGPoint(x: min(max(p.x / s.width, 0), 1),
                           y: min(max(p.y / s.height, 0), 1))
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches {
                let id = nextId; nextId += 1
                ids[t] = id
            }
            update()
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { update() }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches { ids[t] = nil }
            update()
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches { ids[t] = nil }
            update()
        }

        private func update() {
            guard let perf = performance else { return }
            var map: [Int: CGPoint] = [:]
            // Stable, low ids first (so voice assignment is consistent).
            let sorted = ids.sorted { $0.value < $1.value }
            for (i, entry) in sorted.prefix(2).enumerated() {
                map[i] = normalized(entry.key)
            }
            perf.touchPoints = map
        }
    }
}
