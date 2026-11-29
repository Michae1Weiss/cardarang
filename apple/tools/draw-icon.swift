// Draws the app icon, 1024 × 1024 without transparency, as App Store icons must be:
// `swift apple/tools/draw-icon.swift apple/Cardarang/Assets.xcassets/AppIcon.appiconset/icon.png`
// A card on blue, a line of text on its front, the back under a sticky note, as in a session.

import AppKit

let size = 1024.0
let out = CommandLine.arguments.dropFirst().first ?? "icon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

// Background: a vertical blue gradient.
let gradient = CGGradient(colorsSpace: space,
                          colors: [color(0.16, 0.47, 1.0), color(0.05, 0.31, 0.86)] as CFArray,
                          locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])

// The card, tilted a little, with a soft shadow.
ctx.saveGState()
ctx.translateBy(x: size / 2, y: size / 2 - 10)
ctx.rotate(by: -5 * .pi / 180)
let card = CGRect(x: -300, y: -360, width: 600, height: 720)
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0, 0, 0.2, 0.35))
ctx.addPath(CGPath(roundedRect: card, cornerWidth: 70, cornerHeight: 70, transform: nil))
ctx.setFillColor(color(1, 1, 1))
ctx.fillPath()
ctx.setShadow(offset: .zero, blur: 0, color: nil)

// The front: one bold line of text, then the divider.
ctx.setFillColor(color(0.13, 0.14, 0.17))
ctx.addPath(CGPath(roundedRect: CGRect(x: -220, y: 225, width: 300, height: 54),
                   cornerWidth: 27, cornerHeight: 27, transform: nil))
ctx.fillPath()
ctx.setFillColor(color(0.85, 0.86, 0.89))
ctx.fill(CGRect(x: -230, y: 160, width: 460, height: 8))

// The back under a sticky note, turned slightly against the card, with its tape.
ctx.saveGState()
ctx.rotate(by: 3 * .pi / 180)
ctx.setShadow(offset: CGSize(width: 4, height: -8), blur: 14, color: color(0, 0, 0, 0.22))
ctx.setFillColor(color(0.98, 0.86, 0.38))
ctx.fill(CGRect(x: -235, y: -300, width: 470, height: 400))
ctx.setShadow(offset: .zero, blur: 0, color: nil)
ctx.setFillColor(color(0.93, 0.93, 0.90, 0.9))
ctx.fill(CGRect(x: -80, y: 70, width: 160, height: 56))
ctx.restoreGState()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
