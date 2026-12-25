// Draws the application icon and writes the asset catalog.
// Usage: swift Scripts/make_icon.swift
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255, a])!
}
func gradient(_ c: [CGColor]) -> CGGradient { CGGradient(colorsSpace: space, colors: c as CFArray, locations: nil)! }

/// Draws in a 1024-unit space, y up.
func draw(_ c: CGContext) {
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.35))
    c.addPath(tile); c.setFillColor(rgb(0x1B3A6B)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(gradient([rgb(0x10224C), rgb(0x3568B0), rgb(0x8FC0EC)]), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Falling snow, from a fixed sequence so the icon is reproducible.
    var seed: UInt64 = 11
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40) / CGFloat(1 << 24) }
    for _ in 0..<46 {
        let r = 4 + 11 * rnd() * rnd()
        c.setFillColor(rgb(0xFFFFFF, 0.35 + 0.5 * rnd()))
        c.fillEllipse(in: CGRect(x: 110 + 800 * rnd(), y: 250 + 660 * rnd(), width: 2 * r, height: 2 * r))
    }

    // A desktop window.
    let w = CGRect(x: 232, y: 262, width: 560, height: 370)
    let window = CGPath(roundedRect: w, cornerWidth: 44, cornerHeight: 44, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -16), blur: 40, color: rgb(0x071631, 0.55))
    c.addPath(window); c.setFillColor(rgb(0xF4F8FD)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(window); c.clip()
    c.drawLinearGradient(gradient([rgb(0x2B4F8C), rgb(0x16305F)]), start: CGPoint(x: 512, y: w.maxY), end: CGPoint(x: 512, y: w.minY), options: [])
    c.setFillColor(rgb(0xDCE7F5)); c.fill(CGRect(x: w.minX, y: w.maxY - 96, width: w.width, height: 96))
    for (i, col) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
        c.setFillColor(rgb(UInt32(col))); c.fillEllipse(in: CGRect(x: w.minX + 36 + CGFloat(i) * 52, y: w.maxY - 80, width: 34, height: 34))
    }
    c.restoreGState()

    // A snow crystal inside the window.
    c.saveGState()
    c.translateBy(x: 512, y: 414)
    c.setStrokeColor(rgb(0xFFFFFF)); c.setLineWidth(17); c.setLineCap(.round); c.setLineJoin(.round)
    c.setShadow(offset: .zero, blur: 26, color: rgb(0x9FD4FF, 0.9))
    let flake = CGMutablePath()
    for i in 0..<6 {
        let t = CGAffineTransform(rotationAngle: CGFloat(i) * .pi / 3 + .pi / 6)
        flake.move(to: .zero, transform: t); flake.addLine(to: CGPoint(x: 112, y: 0), transform: t)
        flake.move(to: CGPoint(x: 96, y: 34), transform: t)
        flake.addLine(to: CGPoint(x: 62, y: 0), transform: t); flake.addLine(to: CGPoint(x: 96, y: -34), transform: t)
    }
    c.addPath(flake); c.strokePath()
    c.restoreGState()

    // Snow resting on the window and along the bottom.
    func snow(_ p: CGPath, _ top: CGFloat, _ bottom: CGFloat) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: rgb(0x0B1F45, 0.4))
        c.addPath(p); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(p); c.clip()
        c.drawLinearGradient(gradient([rgb(0xFFFFFF), rgb(0xFBFDFF), rgb(0xC3DBF4)]), start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    let cap = CGMutablePath()
    cap.move(to: CGPoint(x: 214, y: 606))
    cap.addCurve(to: CGPoint(x: 372, y: 712), control1: CGPoint(x: 212, y: 676), control2: CGPoint(x: 290, y: 716))
    cap.addCurve(to: CGPoint(x: 570, y: 728), control1: CGPoint(x: 440, y: 708), control2: CGPoint(x: 492, y: 748))
    cap.addCurve(to: CGPoint(x: 810, y: 604), control1: CGPoint(x: 680, y: 702), control2: CGPoint(x: 814, y: 700))
    cap.addCurve(to: CGPoint(x: 748, y: 610), control1: CGPoint(x: 808, y: 556), control2: CGPoint(x: 760, y: 560))
    cap.addCurve(to: CGPoint(x: 276, y: 612), control1: CGPoint(x: 620, y: 640), control2: CGPoint(x: 400, y: 640))
    cap.addCurve(to: CGPoint(x: 214, y: 606), control1: CGPoint(x: 264, y: 572), control2: CGPoint(x: 216, y: 566))
    snow(cap, 730, 590)
    let ground = CGMutablePath()
    ground.move(to: CGPoint(x: 90, y: 90)); ground.addLine(to: CGPoint(x: 90, y: 250))
    ground.addCurve(to: CGPoint(x: 520, y: 216), control1: CGPoint(x: 230, y: 312), control2: CGPoint(x: 360, y: 214))
    ground.addCurve(to: CGPoint(x: 934, y: 258), control1: CGPoint(x: 680, y: 218), control2: CGPoint(x: 780, y: 306))
    ground.addLine(to: CGPoint(x: 934, y: 90)); ground.closeSubpath()
    snow(ground, 290, 100)
    c.restoreGState()
}

func png(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(c)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let catalog = root.appendingPathComponent("SnowDesk/Resources/Assets.xcassets")
let set = catalog.appendingPathComponent("AppIcon.appiconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)@\(scale)x.png"
        try png(size * scale).write(to: set.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
let info: [String: Any] = ["author": "xcode", "version": 1]
func json(_ o: [String: Any], _ u: URL) throws { try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]).write(to: u) }
try json(["info": info], catalog.appendingPathComponent("Contents.json"))
try json(["info": info, "images": images], set.appendingPathComponent("Contents.json"))
print("Wrote \(set.path)")
