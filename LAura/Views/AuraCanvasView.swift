import QuartzCore
import SwiftUI
import UIKit

/// The light-painting surface. A `CADisplayLink`-driven `UIView` that draws the Performance's
/// trail as soft, additive glowing discs — bright cores, wide haloes — that fade with age and
/// pulse with the live audio level, plus a bright comet head at each live cursor. When the
/// recorder is rolling, each rendered frame is also handed to it as video.
struct AuraCanvasView: UIViewRepresentable {
    let performance: Performance

    func makeUIView(context: Context) -> GlowView {
        let v = GlowView()
        v.performance = performance
        v.backgroundColor = .clear
        v.isOpaque = false
        v.start()
        return v
    }

    func updateUIView(_ uiView: GlowView, context: Context) {
        uiView.performance = performance
    }

    static func dismantleUIView(_ uiView: GlowView, coordinator: ()) {
        uiView.stop()
    }

    final class GlowView: UIView {
        weak var performance: Performance?
        private var link: CADisplayLink?

        func start() {
            guard link == nil else { return }
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        }

        func stop() {
            link?.invalidate(); link = nil
        }

        @objc private func tick() {
            performance?.canvasSize = bounds.size
            setNeedsDisplay()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            performance?.canvasSize = bounds.size
        }

        override func draw(_ rect: CGRect) {
            guard let ctx = UIGraphicsGetCurrentContext(),
                  let perf = performance else { return }
            ctx.setBlendMode(.plusLighter)   // additive — overlapping light blooms
            let now = CACurrentMediaTime()
            let life: TimeInterval = 2.4

            for p in perf.trail {
                let age = now - p.birth
                guard age >= 0, age < life else { continue }
                let t = CGFloat(age / life)                  // 0 fresh … 1 gone
                let fade = pow(1 - t, 1.6)                    // ease-out
                let pulse = 0.7 + p.energy * 0.6
                let r = p.radius * (0.7 + (1 - t) * 0.6) * pulse
                let color = Theme.uiAura(p.hue)
                drawGlow(ctx, center: p.position, radius: r, color: color, alpha: 0.42 * fade)
            }

            // Comet heads — a brighter, tighter bloom at each live hand/finger.
            for (voice, pos) in perf.cursors {
                let level = voice < perf.synth.level.count ? CGFloat(perf.synth.level[voice]) : 0
                let color = Theme.uiAura(perf.aura.colorIndex)
                let r = 26 + level * 40
                drawGlow(ctx, center: pos, radius: r * 1.4, color: color, alpha: 0.5)
                drawGlow(ctx, center: pos, radius: r * 0.5, color: Theme.uiGlow, alpha: 0.85)
            }

            // Hand it to the recorder as a video frame.
            if perf.recorder.isRecording, let img = ctx.makeImage() {
                perf.recorder.appendCanvas(img)
            }
        }

        /// A radial-gradient disc: bright core → transparent edge.
        private func drawGlow(_ ctx: CGContext, center: CGPoint, radius: CGFloat,
                              color: UIColor, alpha: CGFloat) {
            guard radius > 0.5, alpha > 0.002 else { return }
            var rC: CGFloat = 0, gC: CGFloat = 0, bC: CGFloat = 0, aC: CGFloat = 0
            color.getRed(&rC, green: &gC, blue: &bC, alpha: &aC)
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [
                UIColor(red: rC, green: gC, blue: bC, alpha: alpha).cgColor,
                UIColor(red: rC, green: gC, blue: bC, alpha: alpha * 0.4).cgColor,
                UIColor(red: rC, green: gC, blue: bC, alpha: 0).cgColor
            ] as CFArray
            guard let grad = CGGradient(colorsSpace: cs, colors: colors,
                                        locations: [0, 0.5, 1]) else { return }
            ctx.saveGState()
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius,
                                   options: [])
            ctx.restoreGState()
        }
    }
}
