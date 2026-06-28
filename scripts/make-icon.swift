#!/usr/bin/env swift

// Generates L'Aura's app icon: a deep indigo-night squircle from which a curving ribbon of
// aurora light rises — cyan at its foot, violet at its crest — trailing soft glowing motes,
// as if a hand had just drawn it in the dark. "Play a theremin and paint light with your
// bare hands." One electric accent on a night ground.
//
// Run from the project root: `swift scripts/make-icon.swift`
// Writes icon-1024.png into LAura/Resources/Assets.xcassets/AppIcon.appiconset.

import AppKit
import CoreGraphics
import Foundation

let nightTop = CGColor(srgbRed: 0.055, green: 0.063, blue: 0.137, alpha: 1) // indigo, lit
let nightBot = CGColor(srgbRed: 0.012, green: 0.014, blue: 0.035, alpha: 1) // night floor
let cyan     = CGColor(srgbRed: 0.235, green: 0.835, blue: 0.937, alpha: 1)
let cyanHi   = CGColor(srgbRed: 0.62,  green: 0.96,  blue: 1.0,   alpha: 1)
let violet   = CGColor(srgbRed: 0.62,  green: 0.42,  blue: 0.96,  alpha: 1)
let rose     = CGColor(srgbRed: 0.98,  green: 0.45,  blue: 0.74,  alpha: 1)

func renderIcon(pixelSize: Int) -> Data {
    let size = CGFloat(pixelSize)
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil, width: pixelSize, height: pixelSize,
        bitsPerComponent: 8, bytesPerRow: 0, space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fatalError("CGContext init failed") }
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Night squircle, lit faintly from upper-left.
    let corner = size * 0.2237
    let bg = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    ctx.saveGState()
    ctx.addPath(bg); ctx.clip()
    ctx.setFillColor(nightBot); ctx.fill(rect)
    if let g = CGGradient(colorsSpace: cs, colors: [nightTop, nightBot] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: size * 0.34, y: size * 0.74),
                               startRadius: 0,
                               endCenter: CGPoint(x: size * 0.5, y: size * 0.5),
                               endRadius: size * 0.98, options: [.drawsAfterEndLocation])
    }

    // A faint violet aurora wash behind the ribbon.
    ctx.setBlendMode(.plusLighter)
    if let g = CGGradient(colorsSpace: cs,
                          colors: [violet.copy(alpha: 0.22)!, CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0)] as CFArray,
                          locations: [0, 1]) {
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: size * 0.62, y: size * 0.66),
                               startRadius: 0,
                               endCenter: CGPoint(x: size * 0.62, y: size * 0.66),
                               endRadius: size * 0.5, options: [])
    }

    // The aurora ribbon: a smooth S-curve from lower-left to upper-right, drawn as a series
    // of overlapping glowing discs whose color sweeps cyan → violet and whose width swells
    // in the middle — a brush stroke of light.
    let p0 = CGPoint(x: size * 0.26, y: size * 0.24)
    let c1 = CGPoint(x: size * 0.20, y: size * 0.58)
    let c2 = CGPoint(x: size * 0.82, y: size * 0.44)
    let p3 = CGPoint(x: size * 0.74, y: size * 0.80)

    func bez(_ t: CGFloat) -> CGPoint {
        let u = 1 - t
        let x = u*u*u*p0.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*p3.x
        let y = u*u*u*p0.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*p3.y
        return CGPoint(x: x, y: y)
    }
    func mix(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let ca = a.components!, cb = b.components!
        return CGColor(srgbRed: ca[0] + (cb[0]-ca[0])*t,
                       green: ca[1] + (cb[1]-ca[1])*t,
                       blue:  ca[2] + (cb[2]-ca[2])*t, alpha: 1)
    }

    let steps = 220
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let pt = bez(t)
        // Width swells toward the middle of the stroke.
        let swell = sin(t * .pi)
        let r = size * (0.018 + 0.052 * swell)
        let col = mix(cyan, violet, t)
        let core = mix(cyanHi, col, 0.4)
        // Outer halo.
        if let g = CGGradient(colorsSpace: cs,
                              colors: [col.copy(alpha: 0.5)!, col.copy(alpha: 0)!] as CFArray,
                              locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: pt, startRadius: 0,
                                   endCenter: pt, endRadius: r * 2.4, options: [])
        }
        // Bright core.
        if let g = CGGradient(colorsSpace: cs,
                              colors: [core.copy(alpha: 0.95)!, col.copy(alpha: 0)!] as CFArray,
                              locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: pt, startRadius: 0,
                                   endCenter: pt, endRadius: r, options: [])
        }
    }

    // The fingertip ember at the head of the stroke — the hand that just drew it.
    let head = bez(1.0)
    if let g = CGGradient(colorsSpace: cs,
                          colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
                                   rose.copy(alpha: 0.7)!,
                                   rose.copy(alpha: 0)!] as CFArray,
                          locations: [0, 0.4, 1]) {
        ctx.drawRadialGradient(g, startCenter: head, startRadius: 0,
                               endCenter: head, endRadius: size * 0.085, options: [])
    }

    // A few scattered motes lifting off the trail.
    let motes: [(CGFloat, CGFloat, CGFloat)] = [
        (0.40, 0.40, 0.012), (0.55, 0.36, 0.009), (0.50, 0.55, 0.010),
        (0.66, 0.58, 0.008), (0.34, 0.50, 0.008)
    ]
    for (mx, my, mr) in motes {
        let p = CGPoint(x: size * mx, y: size * my)
        if let g = CGGradient(colorsSpace: cs,
                              colors: [cyanHi.copy(alpha: 0.85)!, cyan.copy(alpha: 0)!] as CFArray,
                              locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: p, startRadius: 0,
                                   endCenter: p, endRadius: size * mr * 3, options: [])
        }
    }

    ctx.setBlendMode(.normal)
    ctx.restoreGState() // un-clip bg

    guard let cg = ctx.makeImage() else { fatalError("makeImage failed") }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("PNG encode failed") }
    return png
}

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let projectRoot = scriptURL.deletingLastPathComponent()
let outDir = projectRoot
    .appendingPathComponent("LAura/Resources/Assets.xcassets/AppIcon.appiconset")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let outURL = outDir.appendingPathComponent("icon-1024.png")
let data = renderIcon(pixelSize: 1024)
try data.write(to: outURL)
print("Wrote \(outURL.path) (\(data.count) bytes)")
