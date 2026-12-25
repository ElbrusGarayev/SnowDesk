import AppKit
import CoreGraphics

/// Separately drawn parts of a tool, so that they can move or be clipped on their own.
struct ToolArtLayer: Hashable {
    enum Part { case containerFill, body, load }
    var tool: ToolKind
    var part: Part
}

/// Original vector illustrations of the tools, painted with Core Graphics.
/// Aimed tools point right; upright tools have their working end at the bottom. y is down.
/// The same drawings are used on the desktop and in the palette.
enum ToolArt {
    static func size(_ k: ToolKind) -> CGSize {
        switch k {
        case .leafBlower: return CGSize(width: 270, height: 170)
        case .flamethrower: return CGSize(width: 260, height: 160)
        case .broom: return CGSize(width: 130, height: 310)
        case .shovel: return CGSize(width: 130, height: 310)
        case .vacuum: return CGSize(width: 250, height: 160)
        case .hairDryer: return CGSize(width: 190, height: 190)
        case .sprayer: return CGSize(width: 230, height: 190)
        case .magicClean: return CGSize(width: 90, height: 210)
        }
    }

    /// The point that follows the cursor: nozzle opening, bristle tips, blade edge, wand tip.
    static func anchor(_ k: ToolKind) -> CGPoint {
        switch k {
        case .leafBlower: return CGPoint(x: 264, y: 92)
        case .flamethrower: return CGPoint(x: 252, y: 66)
        case .broom: return CGPoint(x: 65, y: 300)
        case .shovel: return CGPoint(x: 65, y: 300)
        case .vacuum: return CGPoint(x: 244, y: 96)
        case .hairDryer: return CGPoint(x: 182, y: 58)
        case .sprayer: return CGPoint(x: 224, y: 104)
        case .magicClean: return CGPoint(x: 45, y: 34)
        }
    }

    static let bristleStart: Float = 0.72
    static let containerRect = CGRect(x: 92, y: 62, width: 78, height: 62)
    static let loadBase = CGPoint(x: 65, y: 286)

    static func layers(_ k: ToolKind) -> [ToolArtLayer] {
        switch k {
        case .vacuum: return [.init(tool: k, part: .containerFill), .init(tool: k, part: .body)]
        case .shovel: return [.init(tool: k, part: .body), .init(tool: k, part: .load)]
        default: return [.init(tool: k, part: .body)]
        }
    }

    static func draw(_ l: ToolArtLayer, in c: CGContext) {
        let p = Pen(c: c)
        switch (l.tool, l.part) {
        case (.vacuum, .containerFill): vacuumFill(p)
        case (.shovel, .load): shovelLoad(p)
        case (.leafBlower, _): leafBlower(p)
        case (.flamethrower, _): flamethrower(p)
        case (.broom, _): broom(p)
        case (.shovel, _): shovel(p)
        case (.vacuum, _): vacuum(p)
        case (.hairDryer, _): hairDryer(p)
        case (.sprayer, _): sprayer(p)
        case (.magicClean, _): wand(p)
        }
    }

    /// Icon for the palette and menus.
    static func image(_ k: ToolKind, size s: CGFloat) -> NSImage {
        let px = Int(s * 3)
        let art = size(k)
        let tilt: CGFloat = k == .broom || k == .shovel ? 0.62 : k == .magicClean ? 0.6 : -0.32
        let w = art.width * abs(cos(tilt)) + art.height * abs(sin(tilt)), h = art.width * abs(sin(tilt)) + art.height * abs(cos(tilt))
        let scale = CGFloat(px) / max(w, h) * 1.04
        let bmp = TextureManager.paint(width: px, height: px) { c in
            c.interpolationQuality = .high
            c.translateBy(x: CGFloat(px) / 2, y: CGFloat(px) / 2)
            c.rotate(by: tilt)
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: -art.width / 2, y: -art.height / 2)
            for l in layers(k) where l.part == .body { draw(l, in: c) }
        }
        guard let cg = bmp.context.makeImage() else { return NSImage() }
        return NSImage(cgImage: cg, size: CGSize(width: s, height: s))
    }

    // MARK: Drawing helpers

    struct Pen {
        let c: CGContext
        static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor { SpriteArt.color(hex, a) }

        func gradient(_ colors: [(CGFloat, CGColor)]) -> CGGradient {
            CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors.map(\.1) as CFArray, locations: colors.map(\.0))!
        }

        /// Fills a path with a linear gradient; by default from top to bottom.
        func fill(_ p: CGPath, _ colors: [(CGFloat, CGColor)], horizontal: Bool = false, edge: CGColor? = Pen.rgb(0x000000, 0.35), width: CGFloat = 1) {
            let b = p.boundingBoxOfPath
            c.saveGState()
            c.addPath(p)
            c.clip()
            c.drawLinearGradient(gradient(colors), start: CGPoint(x: b.minX, y: b.minY),
                                 end: horizontal ? CGPoint(x: b.maxX, y: b.minY) : CGPoint(x: b.minX, y: b.maxY),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
            if let edge { stroke(p, edge, width) }
        }

        func stroke(_ p: CGPath, _ col: CGColor, _ w: CGFloat) {
            c.addPath(p)
            c.setStrokeColor(col)
            c.setLineWidth(w)
            c.strokePath()
        }

        func line(_ a: CGPoint, _ b: CGPoint, _ col: CGColor, _ w: CGFloat) {
            c.move(to: a)
            c.addLine(to: b)
            c.setStrokeColor(col)
            c.setLineWidth(w)
            c.strokePath()
        }

        /// Soft blurred highlight or shade inside a clip path.
        func glow(in clip: CGPath, at p: CGPoint, radius r: CGFloat, squash: CGFloat = 1, _ col: CGColor) {
            c.saveGState()
            c.addPath(clip)
            c.clip()
            c.translateBy(x: p.x, y: p.y)
            c.scaleBy(x: 1, y: squash)
            c.drawRadialGradient(gradient([(0, col), (1, col.copy(alpha: 0)!)]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: [])
            c.restoreGState()
        }

        func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
            let q = min(r, w / 2, h / 2)
            return CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: q, cornerHeight: q, transform: nil)
        }

        func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x, y: y, width: w, height: h), transform: nil)
        }

        func path(_ build: (CGMutablePath) -> Void) -> CGPath {
            let p = CGMutablePath()
            build(p)
            return p
        }

        func screw(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat = 3) {
            fill(ellipse(x - r, y - r, r * 2, r * 2), [(0, Pen.rgb(0xE3E7EB)), (1, Pen.rgb(0x7D858D))], edge: Pen.rgb(0x22272C, 0.7), width: 0.6)
            line(CGPoint(x: x - r * 0.55, y: y - r * 0.4), CGPoint(x: x + r * 0.55, y: y + r * 0.4), Pen.rgb(0x2A3036), 0.9)
        }

        func text(_ s: String, at p: CGPoint, size: CGFloat, color: CGColor, weight: NSFont.Weight = .heavy) {
            let font = NSFont.systemFont(ofSize: size, weight: weight)
            let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color) ?? .white, .kern: 0.8])
            let l = CTLineCreateWithAttributedString(str)
            c.saveGState()
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            c.textPosition = p
            CTLineDraw(l, c)
            c.restoreGState()
        }
    }

    private static let graphite: [(CGFloat, CGColor)] = [(0, Pen.rgb(0x6B737C)), (0.16, Pen.rgb(0x4A5159)), (0.6, Pen.rgb(0x2B3036)), (1, Pen.rgb(0x15181B))]
    private static let orange: [(CGFloat, CGColor)] = [(0, Pen.rgb(0xFFB45C)), (0.22, Pen.rgb(0xFF8A24)), (0.65, Pen.rgb(0xEA6410)), (1, Pen.rgb(0xA63F05))]
    private static let steel: [(CGFloat, CGColor)] = [(0, Pen.rgb(0x9AA4AE)), (0.18, Pen.rgb(0xF4F7FA)), (0.45, Pen.rgb(0xA9B3BD)), (0.8, Pen.rgb(0x68727C)), (1, Pen.rgb(0x8D97A1))]
    private static let rubber: [(CGFloat, CGColor)] = [(0, Pen.rgb(0x4B5056)), (0.4, Pen.rgb(0x26292D)), (1, Pen.rgb(0x101214))]

    // MARK: Leaf blower

    private static func leafBlower(_ p: Pen) {
        // Rear handle loop with trigger.
        let loop = p.path {
            $0.move(to: CGPoint(x: 26, y: 62))
            $0.addCurve(to: CGPoint(x: 66, y: 14), control1: CGPoint(x: 18, y: 26), control2: CGPoint(x: 36, y: 12))
            $0.addLine(to: CGPoint(x: 108, y: 18))
            $0.addCurve(to: CGPoint(x: 126, y: 62), control1: CGPoint(x: 124, y: 20), control2: CGPoint(x: 128, y: 40))
        }
        p.stroke(loop, Pen.rgb(0x0E1012), 19)
        p.stroke(loop, Pen.rgb(0x33383E), 16)
        p.stroke(loop, Pen.rgb(0x5B626A, 0.8), 5)
        for i in 0..<7 {
            let x = 64 + CGFloat(i) * 6
            p.line(CGPoint(x: x, y: 9 + CGFloat(i) * 0.5), CGPoint(x: x, y: 21 + CGFloat(i) * 0.5), Pen.rgb(0x000000, 0.35), 1.6)
        }
        p.fill(p.path {
            $0.move(to: CGPoint(x: 88, y: 26)); $0.addQuadCurve(to: CGPoint(x: 97, y: 41), control: CGPoint(x: 88, y: 38))
            $0.addLine(to: CGPoint(x: 103, y: 27)); $0.closeSubpath()
        }, orange)

        // Tube, three telescoping sections.
        let tube = p.path {
            $0.move(to: CGPoint(x: 116, y: 66)); $0.addLine(to: CGPoint(x: 188, y: 75)); $0.addLine(to: CGPoint(x: 188, y: 109))
            $0.addLine(to: CGPoint(x: 116, y: 122)); $0.closeSubpath()
        }
        p.fill(tube, graphite)
        let tube2 = p.path {
            $0.move(to: CGPoint(x: 184, y: 73)); $0.addLine(to: CGPoint(x: 242, y: 79)); $0.addLine(to: CGPoint(x: 242, y: 105))
            $0.addLine(to: CGPoint(x: 184, y: 111)); $0.closeSubpath()
        }
        p.fill(tube2, [(0, Pen.rgb(0x7B848D)), (0.2, Pen.rgb(0x555D66)), (0.65, Pen.rgb(0x30363C)), (1, Pen.rgb(0x191C20))])
        p.line(CGPoint(x: 122, y: 74), CGPoint(x: 240, y: 84.5), Pen.rgb(0xFFFFFF, 0.28), 2.4)
        p.fill(p.round(180, 70, 9, 44, 3), orange)
        // Flared nozzle.
        let nozzle = p.path {
            $0.move(to: CGPoint(x: 239, y: 77)); $0.addQuadCurve(to: CGPoint(x: 264, y: 71), control: CGPoint(x: 254, y: 77))
            $0.addLine(to: CGPoint(x: 264, y: 113)); $0.addQuadCurve(to: CGPoint(x: 239, y: 107), control: CGPoint(x: 254, y: 107)); $0.closeSubpath()
        }
        p.fill(nozzle, orange)
        p.fill(p.ellipse(260, 71, 8, 42), [(0, Pen.rgb(0x1B1E22)), (0.5, Pen.rgb(0x050607)), (1, Pen.rgb(0x2A2E33))], edge: Pen.rgb(0xFFC37D, 0.7))

        // Motor housing.
        let body = p.path {
            $0.move(to: CGPoint(x: 20, y: 74))
            $0.addCurve(to: CGPoint(x: 78, y: 46), control1: CGPoint(x: 24, y: 50), control2: CGPoint(x: 50, y: 46))
            $0.addCurve(to: CGPoint(x: 140, y: 68), control1: CGPoint(x: 108, y: 46), control2: CGPoint(x: 124, y: 62))
            $0.addLine(to: CGPoint(x: 140, y: 118))
            $0.addCurve(to: CGPoint(x: 80, y: 152), control1: CGPoint(x: 124, y: 140), control2: CGPoint(x: 108, y: 152))
            $0.addCurve(to: CGPoint(x: 20, y: 74), control1: CGPoint(x: 34, y: 152), control2: CGPoint(x: 12, y: 118)); $0.closeSubpath()
        }
        p.fill(body, orange, edge: Pen.rgb(0x5A2203, 0.8), width: 1.4)
        p.glow(in: body, at: CGPoint(x: 72, y: 56), radius: 58, squash: 0.28, Pen.rgb(0xFFFFFF, 0.6))
        p.glow(in: body, at: CGPoint(x: 90, y: 156), radius: 70, squash: 0.4, Pen.rgb(0x4A1A00, 0.55))
        // Fan intake.
        p.fill(p.ellipse(38, 62, 76, 76), rubber, edge: Pen.rgb(0x000000, 0.6), width: 1.5)
        p.fill(p.ellipse(44, 68, 64, 64), [(0, Pen.rgb(0x14171A)), (1, Pen.rgb(0x33393F))], edge: Pen.rgb(0x7A838C, 0.6))
        for i in 0..<12 {
            let a = CGFloat(i) / 12 * 2 * .pi
            let q = p.path {
                $0.move(to: CGPoint(x: 76 + cos(a) * 9, y: 100 + sin(a) * 9))
                $0.addQuadCurve(to: CGPoint(x: 76 + cos(a + 0.5) * 29, y: 100 + sin(a + 0.5) * 29),
                                control: CGPoint(x: 76 + cos(a) * 21, y: 100 + sin(a) * 21))
            }
            p.stroke(q, Pen.rgb(0x6B747D), 2.6)
            p.stroke(q, Pen.rgb(0xA8B1BA, 0.45), 0.8)
        }
        p.fill(p.ellipse(66, 90, 20, 20), steel, edge: Pen.rgb(0x000000, 0.5))
        p.fill(p.ellipse(71, 95, 10, 10), orange)
        // Ventilation slots and trim.
        for i in 0..<5 {
            let y = 80 + CGFloat(i) * 8
            p.fill(p.round(118, y, 15, 3.6, 1.8), [(0, Pen.rgb(0x2A0F00)), (1, Pen.rgb(0x6A2A05))], edge: Pen.rgb(0xFFC68B, 0.35), width: 0.6)
        }
        p.screw(32, 80); p.screw(116, 134); p.screw(110, 60)
        p.fill(p.round(136, 62, 9, 62, 3), steel, edge: Pen.rgb(0x22272C, 0.7))
    }

    // MARK: Flamethrower

    private static func flamethrower(_ p: Pen) {
        // Fuel canister below the body.
        let tank = p.round(30, 92, 104, 42, 20)
        p.fill(tank, [(0, Pen.rgb(0xD0533A)), (0.2, Pen.rgb(0xF0785A)), (0.5, Pen.rgb(0xB0331F)), (1, Pen.rgb(0x581208))], edge: Pen.rgb(0x2E0803, 0.8), width: 1.3)
        p.line(CGPoint(x: 48, y: 101), CGPoint(x: 116, y: 101), Pen.rgb(0xFFFFFF, 0.55), 3)
        for x in [54, 104] as [CGFloat] { p.fill(p.round(x, 90, 8, 46, 2), steel) }
        // Hose from canister to barrel.
        let hose = p.path {
            $0.move(to: CGPoint(x: 134, y: 112)); $0.addCurve(to: CGPoint(x: 168, y: 78), control1: CGPoint(x: 164, y: 114), control2: CGPoint(x: 150, y: 86))
        }
        p.stroke(hose, Pen.rgb(0x0B0D0F), 9)
        p.stroke(hose, Pen.rgb(0x3E454C), 6)
        p.stroke(hose, Pen.rgb(0x87919B, 0.7), 1.6)

        // Grip and trigger guard.
        let grip = p.path {
            $0.move(to: CGPoint(x: 66, y: 74)); $0.addLine(to: CGPoint(x: 94, y: 74)); $0.addLine(to: CGPoint(x: 82, y: 146))
            $0.addQuadCurve(to: CGPoint(x: 52, y: 146), control: CGPoint(x: 66, y: 156)); $0.closeSubpath()
        }
        p.fill(grip, rubber)
        for i in 0..<6 {
            let y = 92 + CGFloat(i) * 8.5
            p.line(CGPoint(x: 63 - CGFloat(i) * 1.4, y: y), CGPoint(x: 86 - CGFloat(i) * 1.4, y: y), Pen.rgb(0x6A727A, 0.7), 1.8)
        }
        p.stroke(p.path {
            $0.move(to: CGPoint(x: 92, y: 84)); $0.addCurve(to: CGPoint(x: 122, y: 80), control1: CGPoint(x: 96, y: 110), control2: CGPoint(x: 122, y: 106))
        }, Pen.rgb(0x23282D), 4)
        p.fill(p.path {
            $0.move(to: CGPoint(x: 100, y: 78)); $0.addQuadCurve(to: CGPoint(x: 99, y: 96), control: CGPoint(x: 108, y: 88))
            $0.addLine(to: CGPoint(x: 108, y: 78)); $0.closeSubpath()
        }, steel)

        // Receiver.
        let body = p.path {
            $0.move(to: CGPoint(x: 16, y: 52)); $0.addLine(to: CGPoint(x: 34, y: 42)); $0.addLine(to: CGPoint(x: 142, y: 42))
            $0.addLine(to: CGPoint(x: 158, y: 52)); $0.addLine(to: CGPoint(x: 158, y: 80)); $0.addLine(to: CGPoint(x: 30, y: 84))
            $0.addLine(to: CGPoint(x: 14, y: 74)); $0.closeSubpath()
        }
        p.fill(body, [(0, Pen.rgb(0x7A838C)), (0.14, Pen.rgb(0x4C545C)), (0.6, Pen.rgb(0x2A2F35)), (1, Pen.rgb(0x121417))], edge: Pen.rgb(0x000000, 0.7), width: 1.4)
        p.line(CGPoint(x: 38, y: 45.5), CGPoint(x: 140, y: 45.5), Pen.rgb(0xFFFFFF, 0.35), 1.8)
        // Glowing heat gauge.
        p.fill(p.round(48, 56, 60, 14, 5), [(0, Pen.rgb(0x1A0B04)), (1, Pen.rgb(0x351405))], edge: Pen.rgb(0x000000, 0.8))
        for i in 0..<5 {
            p.fill(p.round(52 + CGFloat(i) * 11, 59, 8, 8, 2), [(0, Pen.rgb(0xFFD27A)), (1, Pen.rgb(0xFF6A10))], edge: nil)
        }
        p.screw(28, 62); p.screw(146, 50, 2.6); p.screw(146, 74, 2.6)
        // Barrel with cooling shroud.
        p.fill(p.round(152, 52, 74, 28, 5), steel, edge: Pen.rgb(0x1E2328, 0.8))
        p.fill(p.round(160, 48, 56, 36, 8), [(0, Pen.rgb(0x5C646C)), (0.3, Pen.rgb(0x3B4148)), (1, Pen.rgb(0x16191C))])
        for i in 0..<4 {
            p.fill(p.round(166 + CGFloat(i) * 12, 57, 7, 18, 3.5), [(0, Pen.rgb(0x2A0D02)), (0.5, Pen.rgb(0xFF7A1E)), (1, Pen.rgb(0x8A2C04))], edge: Pen.rgb(0x000000, 0.6))
        }
        // Burner head, heat-tinted.
        let head = p.path {
            $0.move(to: CGPoint(x: 220, y: 55)); $0.addLine(to: CGPoint(x: 250, y: 47)); $0.addLine(to: CGPoint(x: 250, y: 85))
            $0.addLine(to: CGPoint(x: 220, y: 77)); $0.closeSubpath()
        }
        p.fill(head, [(0, Pen.rgb(0x8B7A9A)), (0.3, Pen.rgb(0xD9A56E)), (0.6, Pen.rgb(0x7A5136)), (1, Pen.rgb(0x2C2430))])
        p.fill(p.ellipse(246, 47, 8, 38), [(0, Pen.rgb(0xFF9B3D)), (0.5, Pen.rgb(0x3A1002)), (1, Pen.rgb(0xFF7A1E))], edge: Pen.rgb(0x1A0A04, 0.8))
        // Pilot tube.
        p.line(CGPoint(x: 170, y: 88), CGPoint(x: 236, y: 90), Pen.rgb(0x1C2024), 5)
        p.line(CGPoint(x: 170, y: 87), CGPoint(x: 236, y: 89), Pen.rgb(0xAEB8C2), 2)
        p.fill(p.ellipse(233, 85, 8, 8), [(0, Pen.rgb(0xFFE3A0)), (1, Pen.rgb(0xFF7A1E))])
    }

    // MARK: Broom

    private static func broom(_ p: Pen) {
        let handle = p.round(58.5, 4, 13, 212, 6.5)
        p.fill(handle, [(0, Pen.rgb(0x8A5A2C)), (0.25, Pen.rgb(0xE0AE6E)), (0.5, Pen.rgb(0xC98F4E)), (1, Pen.rgb(0x7A4A20))], horizontal: true, edge: Pen.rgb(0x3E220B, 0.8))
        p.c.saveGState()
        p.c.addPath(handle); p.c.clip()
        // Wood grain.
        var rng = FastRandom(seed: 88)
        for _ in 0..<26 {
            let x = CGFloat(rng.range(59, 71)), y = CGFloat(rng.range(0, 200)), l = CGFloat(rng.range(20, 70))
            p.stroke(p.path {
                $0.move(to: CGPoint(x: x, y: y))
                $0.addQuadCurve(to: CGPoint(x: x + 0.6, y: y + l), control: CGPoint(x: x + CGFloat(rng.signed()) * 2.4, y: y + l / 2))
            }, Pen.rgb(0x5E3512, CGFloat(rng.range(0.15, 0.42))), 0.8)
        }
        p.c.restoreGState()
        p.fill(p.round(57.5, 4, 15, 16, 6), [(0, Pen.rgb(0xC8543A)), (0.4, Pen.rgb(0xA8321F)), (1, Pen.rgb(0x5E140B))], horizontal: true)
        p.stroke(p.ellipse(62, 7, 6, 6), Pen.rgb(0x2A0A05, 0.8), 1.6)

        // Bristles: many individually shaded straws fanning out from the binding.
        let left: CGFloat = 65, top: CGFloat = 214
        let under = p.path {
            $0.move(to: CGPoint(x: 51, y: top)); $0.addCurve(to: CGPoint(x: 23, y: 292), control1: CGPoint(x: 40, y: 240), control2: CGPoint(x: 27, y: 262))
            $0.addLine(to: CGPoint(x: 107, y: 292)); $0.addCurve(to: CGPoint(x: 79, y: top), control1: CGPoint(x: 103, y: 262), control2: CGPoint(x: 90, y: 240))
            $0.closeSubpath()
        }
        p.fill(under, [(0, Pen.rgb(0x7D5118)), (0.5, Pen.rgb(0xB07A2A)), (1, Pen.rgb(0x8E5F1D))], edge: nil)
        let tones: [UInt32] = [0x8B5A1A, 0xA8701F, 0xC98E33, 0xE0AC4E, 0xF1C877, 0xB67D28, 0x6E4512]
        for i in 0..<300 {
            let t = CGFloat(rng.signed()), depth = CGFloat(i) / 300
            let x0 = left + t * 13, x1 = left + t * 42 + CGFloat(rng.signed()) * 3
            let y1 = 292 + CGFloat(rng.range(-7, 8)) - abs(t) * 3
            let tone = tones[rng.int(tones.count)]
            p.stroke(p.path {
                $0.move(to: CGPoint(x: x0, y: top + 2))
                $0.addQuadCurve(to: CGPoint(x: x1, y: y1), control: CGPoint(x: left + t * 24, y: 246))
            }, Pen.rgb(tone, 0.55 + 0.4 * depth), CGFloat(rng.range(0.7, 1.7)))
        }
        // Side shading gives the bundle volume.
        p.glow(in: under, at: CGPoint(x: 24, y: 262), radius: 34, squash: 1.8, Pen.rgb(0x3A1F04, 0.55))
        p.glow(in: under, at: CGPoint(x: 108, y: 262), radius: 34, squash: 1.8, Pen.rgb(0x3A1F04, 0.6))
        p.glow(in: under, at: CGPoint(x: 58, y: 240), radius: 26, squash: 2, Pen.rgb(0xFFE9B0, 0.35))
        // Binding with twine.
        let neck = p.path {
            $0.move(to: CGPoint(x: 56, y: 200)); $0.addLine(to: CGPoint(x: 74, y: 200))
            $0.addCurve(to: CGPoint(x: 82, y: 226), control1: CGPoint(x: 77, y: 208), control2: CGPoint(x: 81, y: 216))
            $0.addLine(to: CGPoint(x: 48, y: 226)); $0.addCurve(to: CGPoint(x: 56, y: 200), control1: CGPoint(x: 49, y: 216), control2: CGPoint(x: 53, y: 208)); $0.closeSubpath()
        }
        p.fill(neck, [(0, Pen.rgb(0x7D5118)), (0.35, Pen.rgb(0xDDAA55)), (1, Pen.rgb(0x7A4B14))], horizontal: true)
        for i in 0..<4 {
            let y = 203 + CGFloat(i) * 6.4, w = 11 + CGFloat(i) * 2
            let wrap = p.path {
                $0.move(to: CGPoint(x: left - w, y: y)); $0.addQuadCurve(to: CGPoint(x: left + w, y: y), control: CGPoint(x: left, y: y + 4))
            }
            p.stroke(wrap, Pen.rgb(0x4F0F0A), 4.2)
            p.stroke(wrap, Pen.rgb(0xC4392A), 2.8)
            p.stroke(wrap, Pen.rgb(0xFF9A83, 0.6), 0.8)
        }
        for y in [240, 252] as [CGFloat] {
            let w = 15 + (y - 214) * 0.62
            p.stroke(p.path {
                $0.move(to: CGPoint(x: left - w, y: y)); $0.addQuadCurve(to: CGPoint(x: left + w, y: y), control: CGPoint(x: left, y: y + 5))
            }, Pen.rgb(0x9E2A1D, 0.85), 1.8)
        }
    }

    // MARK: Shovel

    private static func shovel(_ p: Pen) {
        // D-grip.
        let grip = p.path {
            $0.move(to: CGPoint(x: 45, y: 12)); $0.addLine(to: CGPoint(x: 85, y: 12))
            $0.addCurve(to: CGPoint(x: 68, y: 46), control1: CGPoint(x: 88, y: 30), control2: CGPoint(x: 76, y: 36))
            $0.addLine(to: CGPoint(x: 62, y: 46)); $0.addCurve(to: CGPoint(x: 45, y: 12), control1: CGPoint(x: 54, y: 36), control2: CGPoint(x: 42, y: 30)); $0.closeSubpath()
        }
        p.stroke(grip, Pen.rgb(0x0F1113), 10)
        p.stroke(grip, Pen.rgb(0x3A4047), 7)
        p.stroke(grip, Pen.rgb(0x828B95, 0.6), 1.8)
        p.fill(p.round(43, 6, 44, 12, 6), [(0, Pen.rgb(0xF05A46)), (0.4, Pen.rgb(0xCB2E22)), (1, Pen.rgb(0x73120B))])
        // Shaft.
        p.fill(p.round(59, 42, 12, 172, 5), [(0, Pen.rgb(0x8A5A2C)), (0.28, Pen.rgb(0xE8BA7C)), (0.55, Pen.rgb(0xC98F4E)), (1, Pen.rgb(0x754619))], horizontal: true, edge: Pen.rgb(0x3E220B, 0.8))
        var rng = FastRandom(seed: 41)
        for _ in 0..<14 {
            let x = CGFloat(rng.range(61, 69)), y = CGFloat(rng.range(48, 170))
            p.line(CGPoint(x: x, y: y), CGPoint(x: x + CGFloat(rng.signed()), y: y + CGFloat(rng.range(16, 40))), Pen.rgb(0x5E3512, 0.3), 0.8)
        }
        // Socket.
        p.fill(p.round(56, 188, 18, 32, 4), steel.map { ($0.0, $0.1) }, horizontal: true, edge: Pen.rgb(0x22272C, 0.7))
        p.screw(65, 197, 2.4); p.screw(65, 210, 2.4)
        // Curved blade.
        let blade = p.path {
            $0.move(to: CGPoint(x: 34, y: 216)); $0.addQuadCurve(to: CGPoint(x: 96, y: 216), control: CGPoint(x: 65, y: 207))
            $0.addQuadCurve(to: CGPoint(x: 104, y: 224), control: CGPoint(x: 103, y: 217))
            $0.addLine(to: CGPoint(x: 101, y: 292)); $0.addQuadCurve(to: CGPoint(x: 29, y: 292), control: CGPoint(x: 65, y: 301))
            $0.addLine(to: CGPoint(x: 26, y: 224)); $0.addQuadCurve(to: CGPoint(x: 34, y: 216), control: CGPoint(x: 27, y: 217)); $0.closeSubpath()
        }
        p.fill(blade, [(0, Pen.rgb(0x2F6FB5)), (0.25, Pen.rgb(0x4C93DC)), (0.62, Pen.rgb(0x2C6AB0)), (1, Pen.rgb(0x1C4A82))], edge: Pen.rgb(0x0D2747, 0.85), width: 1.5)
        p.glow(in: blade, at: CGPoint(x: 44, y: 236), radius: 40, squash: 1.2, Pen.rgb(0xCBE6FF, 0.55))
        p.glow(in: blade, at: CGPoint(x: 66, y: 270), radius: 42, squash: 0.7, Pen.rgb(0x0A2242, 0.4))
        for x in [44, 58, 72, 86] as [CGFloat] {
            p.line(CGPoint(x: x, y: 228), CGPoint(x: x + (x - 65) * 0.03, y: 282), Pen.rgb(0x123A6B, 0.6), 2.4)
            p.line(CGPoint(x: x + 1.6, y: 228), CGPoint(x: x + 1.6, y: 282), Pen.rgb(0x9CCBFA, 0.45), 1)
        }
        // Metal wear strip.
        let strip = p.path {
            $0.move(to: CGPoint(x: 29, y: 287)); $0.addQuadCurve(to: CGPoint(x: 101, y: 287), control: CGPoint(x: 65, y: 296))
            $0.addLine(to: CGPoint(x: 101, y: 294)); $0.addQuadCurve(to: CGPoint(x: 29, y: 294), control: CGPoint(x: 65, y: 303)); $0.closeSubpath()
        }
        p.fill(strip, steel, edge: Pen.rgb(0x22272C, 0.7))
    }

    private static func shovelLoad(_ p: Pen) {
        let heap = p.path {
            $0.move(to: CGPoint(x: 23, y: 286))
            $0.addCurve(to: CGPoint(x: 40, y: 236), control1: CGPoint(x: 12, y: 262), control2: CGPoint(x: 24, y: 240))
            $0.addCurve(to: CGPoint(x: 72, y: 220), control1: CGPoint(x: 46, y: 222), control2: CGPoint(x: 60, y: 216))
            $0.addCurve(to: CGPoint(x: 98, y: 242), control1: CGPoint(x: 88, y: 216), control2: CGPoint(x: 94, y: 230))
            $0.addCurve(to: CGPoint(x: 107, y: 286), control1: CGPoint(x: 116, y: 252), control2: CGPoint(x: 114, y: 274))
            $0.addQuadCurve(to: CGPoint(x: 23, y: 286), control: CGPoint(x: 65, y: 297)); $0.closeSubpath()
        }
        p.c.saveGState()
        p.c.setShadow(offset: .zero, blur: 6, color: Pen.rgb(0x5B7DA6, 0.6))
        p.c.addPath(heap); p.c.setFillColor(Pen.rgb(0xEAF4FF)); p.c.fillPath()
        p.c.restoreGState()
        p.fill(heap, [(0, Pen.rgb(0xFFFFFF)), (0.45, Pen.rgb(0xF0F7FF)), (1, Pen.rgb(0xB4CAE2))], edge: nil)
        var rng = FastRandom(seed: 17)
        for _ in 0..<34 {
            let q = CGPoint(x: CGFloat(rng.range(24, 106)), y: CGFloat(rng.range(224, 284)))
            let up = q.y < 252
            p.glow(in: heap, at: q, radius: CGFloat(rng.range(6, 15)), up ? Pen.rgb(0xFFFFFF, 0.8) : Pen.rgb(0x9DB8D6, 0.32))
        }
    }

    // MARK: Vacuum

    private static func vacuum(_ p: Pen) {
        // Handle arch.
        let arch = p.path {
            $0.move(to: CGPoint(x: 30, y: 74)); $0.addCurve(to: CGPoint(x: 62, y: 20), control1: CGPoint(x: 22, y: 38), control2: CGPoint(x: 34, y: 20))
            $0.addLine(to: CGPoint(x: 112, y: 22)); $0.addCurve(to: CGPoint(x: 142, y: 58), control1: CGPoint(x: 134, y: 24), control2: CGPoint(x: 140, y: 40))
        }
        p.stroke(arch, Pen.rgb(0x12375B), 21)
        p.stroke(arch, Pen.rgb(0x3E82C4), 18)
        p.stroke(arch, Pen.rgb(0x9FCDF6, 0.7), 5)
        p.stroke(p.path { $0.move(to: CGPoint(x: 66, y: 22)); $0.addLine(to: CGPoint(x: 104, y: 23)) }, Pen.rgb(0x202428), 12)
        p.fill(p.round(112, 15, 14, 9, 4), [(0, Pen.rgb(0xFFB45C)), (1, Pen.rgb(0xE8610F))])

        // Motor block.
        let motor = p.path {
            $0.move(to: CGPoint(x: 14, y: 82)); $0.addCurve(to: CGPoint(x: 52, y: 54), control1: CGPoint(x: 16, y: 62), control2: CGPoint(x: 32, y: 54))
            $0.addLine(to: CGPoint(x: 94, y: 54)); $0.addLine(to: CGPoint(x: 94, y: 134)); $0.addLine(to: CGPoint(x: 40, y: 134))
            $0.addCurve(to: CGPoint(x: 14, y: 82), control1: CGPoint(x: 16, y: 134), control2: CGPoint(x: 10, y: 104)); $0.closeSubpath()
        }
        p.fill(motor, [(0, Pen.rgb(0x8CC4F5)), (0.2, Pen.rgb(0x4B93D6)), (0.65, Pen.rgb(0x2A67A6)), (1, Pen.rgb(0x163E6B))], edge: Pen.rgb(0x0C2644, 0.85), width: 1.4)
        p.glow(in: motor, at: CGPoint(x: 52, y: 62), radius: 42, squash: 0.3, Pen.rgb(0xFFFFFF, 0.65))
        for i in 0..<6 { p.fill(p.round(28 + CGFloat(i) * 9, 92, 4.4, 26, 2.2), [(0, Pen.rgb(0x0A1D33)), (1, Pen.rgb(0x1E4B7D))], edge: Pen.rgb(0xA6D2FA, 0.35), width: 0.6) }
        p.screw(26, 80, 2.6); p.screw(84, 126, 2.6)

        // Transparent container: glass tint, rims and reflections; the snow is a separate layer beneath.
        let glass = p.round(90, 56, 84, 74, 12)
        p.fill(glass, [(0, Pen.rgb(0xCFE9FF, 0.34)), (0.5, Pen.rgb(0x9CC6EA, 0.18)), (1, Pen.rgb(0x6E9CC6, 0.36))], edge: Pen.rgb(0x35618D, 0.9), width: 2)
        p.stroke(p.round(93, 59, 78, 68, 10), Pen.rgb(0xFFFFFF, 0.5), 1)
        p.line(CGPoint(x: 102, y: 66), CGPoint(x: 102, y: 112), Pen.rgb(0xFFFFFF, 0.7), 4)
        p.line(CGPoint(x: 109, y: 66), CGPoint(x: 109, y: 88), Pen.rgb(0xFFFFFF, 0.45), 2)
        // Level marks.
        for i in 0..<4 {
            let y = 74 + CGFloat(i) * 13
            p.line(CGPoint(x: 158, y: y), CGPoint(x: 167, y: y), Pen.rgb(0x1E4B7D, 0.75), 1.4)
        }
        p.fill(p.round(86, 52, 8, 82, 3), rubber)

        // Nozzle.
        let nozzle = p.path {
            $0.move(to: CGPoint(x: 172, y: 66)); $0.addCurve(to: CGPoint(x: 212, y: 78), control1: CGPoint(x: 190, y: 68), control2: CGPoint(x: 198, y: 76))
            $0.addLine(to: CGPoint(x: 242, y: 66)); $0.addLine(to: CGPoint(x: 246, y: 128)); $0.addLine(to: CGPoint(x: 212, y: 116))
            $0.addCurve(to: CGPoint(x: 172, y: 124), control1: CGPoint(x: 198, y: 118), control2: CGPoint(x: 190, y: 124)); $0.closeSubpath()
        }
        p.fill(nozzle, graphite, edge: Pen.rgb(0x000000, 0.7), width: 1.3)
        p.glow(in: nozzle, at: CGPoint(x: 204, y: 80), radius: 40, squash: 0.2, Pen.rgb(0xFFFFFF, 0.5))
        p.fill(p.path {
            $0.move(to: CGPoint(x: 238, y: 65)); $0.addLine(to: CGPoint(x: 246, y: 63)); $0.addLine(to: CGPoint(x: 249, y: 131)); $0.addLine(to: CGPoint(x: 241, y: 128)); $0.closeSubpath()
        }, [(0, Pen.rgb(0xFFB45C)), (0.3, Pen.rgb(0xF47B1C)), (1, Pen.rgb(0x9C3C05))])
        p.fill(p.round(170, 60, 8, 68, 3), steel, edge: Pen.rgb(0x22272C, 0.7))
    }

    private static func vacuumFill(_ p: Pen) {
        let r = p.round(92, 58, 80, 70, 11)
        p.fill(r, [(0, Pen.rgb(0xFFFFFF)), (0.6, Pen.rgb(0xE4EFFB)), (1, Pen.rgb(0xB4CAE2))], edge: nil)
        var rng = FastRandom(seed: 5)
        for _ in 0..<44 {
            let q = CGPoint(x: CGFloat(rng.range(92, 172)), y: CGFloat(rng.range(58, 128)))
            p.glow(in: r, at: q, radius: CGFloat(rng.range(4, 11)), rng.chance(0.55) ? Pen.rgb(0xFFFFFF, 0.8) : Pen.rgb(0x9DB8D6, 0.4))
        }
    }

    // MARK: Hair dryer

    private static func hairDryer(_ p: Pen) {
        // Handle.
        let handle = p.path {
            $0.move(to: CGPoint(x: 56, y: 82)); $0.addLine(to: CGPoint(x: 92, y: 84)); $0.addCurve(to: CGPoint(x: 80, y: 172), control1: CGPoint(x: 90, y: 118), control2: CGPoint(x: 86, y: 146))
            $0.addQuadCurve(to: CGPoint(x: 48, y: 170), control: CGPoint(x: 64, y: 184)); $0.addCurve(to: CGPoint(x: 56, y: 82), control1: CGPoint(x: 52, y: 140), control2: CGPoint(x: 56, y: 112)); $0.closeSubpath()
        }
        p.fill(handle, [(0, Pen.rgb(0x9C2F55)), (0.3, Pen.rgb(0xE8648E)), (0.6, Pen.rgb(0xC23F6B)), (1, Pen.rgb(0x741D3C))], horizontal: true, edge: Pen.rgb(0x3E0A1D, 0.85), width: 1.4)
        p.line(CGPoint(x: 63, y: 96), CGPoint(x: 58, y: 164), Pen.rgb(0xFFFFFF, 0.4), 4)
        p.fill(p.round(66, 100, 14, 32, 5), rubber)
        p.fill(p.round(68, 104, 10, 12, 3), [(0, Pen.rgb(0x9AD5FF)), (1, Pen.rgb(0x3B8FE0))])
        p.fill(p.round(68, 118, 10, 11, 3), [(0, Pen.rgb(0xFFB45C)), (1, Pen.rgb(0xE8610F))])
        // Cord stub.
        p.stroke(p.path { $0.move(to: CGPoint(x: 63, y: 176)); $0.addQuadCurve(to: CGPoint(x: 54, y: 188), control: CGPoint(x: 62, y: 186)) }, Pen.rgb(0x1A1D20), 7)

        // Barrel.
        let barrel = p.path {
            $0.move(to: CGPoint(x: 62, y: 14)); $0.addCurve(to: CGPoint(x: 138, y: 32), control1: CGPoint(x: 100, y: 14), control2: CGPoint(x: 116, y: 28))
            $0.addLine(to: CGPoint(x: 138, y: 84)); $0.addCurve(to: CGPoint(x: 62, y: 102), control1: CGPoint(x: 116, y: 88), control2: CGPoint(x: 100, y: 102))
            $0.addCurve(to: CGPoint(x: 62, y: 14), control1: CGPoint(x: 4, y: 102), control2: CGPoint(x: 4, y: 14)); $0.closeSubpath()
        }
        p.fill(barrel, [(0, Pen.rgb(0xFFB3CB)), (0.2, Pen.rgb(0xF27BA3)), (0.62, Pen.rgb(0xC9426F)), (1, Pen.rgb(0x7A1F40))], edge: Pen.rgb(0x3E0A1D, 0.85), width: 1.4)
        p.glow(in: barrel, at: CGPoint(x: 74, y: 26), radius: 52, squash: 0.24, Pen.rgb(0xFFFFFF, 0.8))
        // Rear intake grille.
        p.fill(p.ellipse(22, 30, 50, 56), rubber)
        for i in 0..<4 {
            let d = CGFloat(i) * 6
            p.stroke(p.ellipse(27 + d, 35 + d, 40 - d * 2, 46 - d * 2), Pen.rgb(0x858E97, 0.85), 1.7)
        }
        p.line(CGPoint(x: 47, y: 35), CGPoint(x: 47, y: 81), Pen.rgb(0x858E97, 0.85), 1.7)
        p.line(CGPoint(x: 27, y: 58), CGPoint(x: 67, y: 58), Pen.rgb(0x858E97, 0.85), 1.7)
        // Chrome ring and concentrator.
        p.fill(p.round(133, 29, 10, 58, 3), steel, edge: Pen.rgb(0x22272C, 0.7))
        let nozzle = p.path {
            $0.move(to: CGPoint(x: 142, y: 33)); $0.addLine(to: CGPoint(x: 180, y: 41)); $0.addLine(to: CGPoint(x: 180, y: 75)); $0.addLine(to: CGPoint(x: 142, y: 83)); $0.closeSubpath()
        }
        p.fill(nozzle, graphite)
        p.line(CGPoint(x: 146, y: 40), CGPoint(x: 177, y: 46), Pen.rgb(0xFFFFFF, 0.35), 2.2)
        // Heating coil visible in the opening.
        p.fill(p.ellipse(176, 41, 8, 34), [(0, Pen.rgb(0x2A0D06)), (0.5, Pen.rgb(0xE8610F)), (1, Pen.rgb(0x2A0D06))], edge: Pen.rgb(0x0C0D0F, 0.9), width: 1.4)
    }

    // MARK: Snow sprayer

    private static func sprayer(_ p: Pen) {
        // Hopper filled with snow.
        let hopper = p.path {
            $0.move(to: CGPoint(x: 62, y: 20)); $0.addLine(to: CGPoint(x: 146, y: 20)); $0.addLine(to: CGPoint(x: 124, y: 78)); $0.addLine(to: CGPoint(x: 84, y: 78)); $0.closeSubpath()
        }
        let heap = p.path {
            $0.move(to: CGPoint(x: 66, y: 24)); $0.addCurve(to: CGPoint(x: 142, y: 24), control1: CGPoint(x: 80, y: -4), control2: CGPoint(x: 126, y: -2)); $0.addLine(to: CGPoint(x: 126, y: 74)); $0.addLine(to: CGPoint(x: 84, y: 74)); $0.closeSubpath()
        }
        p.fill(heap, [(0, Pen.rgb(0xFFFFFF)), (0.5, Pen.rgb(0xEAF4FF)), (1, Pen.rgb(0xA9C2DC))], edge: Pen.rgb(0x7F9CBC, 0.5))
        p.glow(in: heap, at: CGPoint(x: 90, y: 16), radius: 20, Pen.rgb(0xFFFFFF, 0.9))
        p.glow(in: heap, at: CGPoint(x: 122, y: 20), radius: 16, Pen.rgb(0xA9C2DC, 0.5))
        p.fill(hopper, [(0, Pen.rgb(0xC9F0F2, 0.42)), (1, Pen.rgb(0x5FB4BC, 0.5))], edge: Pen.rgb(0x145E66, 0.9), width: 2)
        p.line(CGPoint(x: 76, y: 28), CGPoint(x: 92, y: 70), Pen.rgb(0xFFFFFF, 0.65), 4)
        p.fill(p.round(56, 14, 96, 9, 4), [(0, Pen.rgb(0x57CBD2)), (1, Pen.rgb(0x12707A))])

        // Grip.
        let grip = p.path {
            $0.move(to: CGPoint(x: 44, y: 116)); $0.addLine(to: CGPoint(x: 78, y: 116)); $0.addLine(to: CGPoint(x: 66, y: 176)); $0.addQuadCurve(to: CGPoint(x: 32, y: 174), control: CGPoint(x: 48, y: 186)); $0.closeSubpath()
        }
        p.fill(grip, rubber)
        for i in 0..<5 { p.line(CGPoint(x: 43 - CGFloat(i) * 1.6, y: 132 + CGFloat(i) * 8), CGPoint(x: 69 - CGFloat(i) * 1.6, y: 132 + CGFloat(i) * 8), Pen.rgb(0x6A727A, 0.7), 1.8) }
        p.stroke(p.path { $0.move(to: CGPoint(x: 76, y: 124)); $0.addCurve(to: CGPoint(x: 112, y: 122), control1: CGPoint(x: 80, y: 152), control2: CGPoint(x: 112, y: 150)) }, Pen.rgb(0x23282D), 4.5)
        p.fill(p.path { $0.move(to: CGPoint(x: 86, y: 120)); $0.addQuadCurve(to: CGPoint(x: 85, y: 140), control: CGPoint(x: 95, y: 131)); $0.addLine(to: CGPoint(x: 96, y: 120)); $0.closeSubpath() }, orange)

        // Body.
        let body = p.path {
            $0.move(to: CGPoint(x: 26, y: 90)); $0.addQuadCurve(to: CGPoint(x: 48, y: 76), control: CGPoint(x: 28, y: 76)); $0.addLine(to: CGPoint(x: 150, y: 76))
            $0.addLine(to: CGPoint(x: 166, y: 86)); $0.addLine(to: CGPoint(x: 166, y: 122)); $0.addLine(to: CGPoint(x: 150, y: 130)); $0.addLine(to: CGPoint(x: 42, y: 130)); $0.addQuadCurve(to: CGPoint(x: 26, y: 90), control: CGPoint(x: 22, y: 124)); $0.closeSubpath()
        }
        p.fill(body, [(0, Pen.rgb(0x9BEDEF)), (0.2, Pen.rgb(0x45BFC7)), (0.65, Pen.rgb(0x1B8792)), (1, Pen.rgb(0x0B4E57))], edge: Pen.rgb(0x05333A, 0.85), width: 1.4)
        p.glow(in: body, at: CGPoint(x: 86, y: 82), radius: 62, squash: 0.16, Pen.rgb(0xFFFFFF, 0.8))
        // Emblem.
        p.fill(p.ellipse(84, 88, 32, 32), [(0, Pen.rgb(0xFFFFFF)), (1, Pen.rgb(0xCDE7F2))], edge: Pen.rgb(0x05333A, 0.6))
        for k in 0..<6 {
            p.c.saveGState()
            p.c.translateBy(x: 100, y: 104)
            p.c.rotate(by: CGFloat(k) * .pi / 3)
            p.line(.zero, CGPoint(x: 12, y: 0), Pen.rgb(0x1B8792), 2)
            p.line(CGPoint(x: 7, y: 0), CGPoint(x: 10, y: 3.4), Pen.rgb(0x1B8792), 1.5)
            p.line(CGPoint(x: 7, y: 0), CGPoint(x: 10, y: -3.4), Pen.rgb(0x1B8792), 1.5)
            p.c.restoreGState()
        }
        p.screw(44, 90, 2.8); p.screw(140, 120, 2.8)
        // Barrel, frosted at the tip.
        p.fill(p.round(162, 88, 36, 32, 4), steel, edge: Pen.rgb(0x22272C, 0.7))
        let bell = p.path {
            $0.move(to: CGPoint(x: 194, y: 90)); $0.addQuadCurve(to: CGPoint(x: 222, y: 80), control: CGPoint(x: 212, y: 90)); $0.addLine(to: CGPoint(x: 222, y: 128)); $0.addQuadCurve(to: CGPoint(x: 194, y: 118), control: CGPoint(x: 212, y: 118)); $0.closeSubpath()
        }
        p.fill(bell, [(0, Pen.rgb(0x9BEDEF)), (0.3, Pen.rgb(0x38AEB7)), (1, Pen.rgb(0x0B4E57))], edge: Pen.rgb(0x05333A, 0.85))
        p.glow(in: bell, at: CGPoint(x: 220, y: 86), radius: 18, Pen.rgb(0xFFFFFF, 0.95))
        p.glow(in: bell, at: CGPoint(x: 220, y: 122), radius: 14, Pen.rgb(0xFFFFFF, 0.8))
        p.fill(p.ellipse(218, 80, 9, 48), [(0, Pen.rgb(0xE9F6FF)), (0.5, Pen.rgb(0x0B2A30)), (1, Pen.rgb(0xD5EAF8))], edge: Pen.rgb(0xFFFFFF, 0.8))
    }

    // MARK: Magic wand

    private static func wand(_ p: Pen) {
        let stick = p.path {
            $0.move(to: CGPoint(x: 42, y: 52)); $0.addLine(to: CGPoint(x: 48, y: 52)); $0.addLine(to: CGPoint(x: 51, y: 200)); $0.addQuadCurve(to: CGPoint(x: 39, y: 200), control: CGPoint(x: 45, y: 207)); $0.closeSubpath()
        }
        p.fill(stick, [(0, Pen.rgb(0x17233F)), (0.3, Pen.rgb(0x5C76B8)), (0.55, Pen.rgb(0x2C3E70)), (1, Pen.rgb(0x0C1428))], horizontal: true, edge: Pen.rgb(0x050914, 0.8))
        for y in [62, 148, 192] as [CGFloat] { p.fill(p.round(38, y, 14, 6, 2.5), [(0, Pen.rgb(0xFFF0B8)), (0.5, Pen.rgb(0xE7B84A)), (1, Pen.rgb(0x8E6414))]) }
        // Spiral inlay.
        for i in 0..<6 {
            let y = 76 + CGFloat(i) * 11
            p.line(CGPoint(x: 41, y: y + 5), CGPoint(x: 49, y: y), Pen.rgb(0xBFD8FF, 0.7), 1.3)
        }
        // Ice crystal head.
        let m = CGPoint(x: 45, y: 34)
        p.c.saveGState()
        p.c.setShadow(offset: .zero, blur: 14, color: Pen.rgb(0x8FD0FF, 1))
        for (w, col) in [(9, Pen.rgb(0x2D6FB5, 0.9)), (6, Pen.rgb(0x9AD5FF)), (2.4, Pen.rgb(0xFFFFFF))] as [(CGFloat, CGColor)] {
            for k in 0..<6 {
                p.c.saveGState()
                p.c.translateBy(x: m.x, y: m.y)
                p.c.rotate(by: CGFloat(k) * .pi / 3 + .pi / 6)
                p.line(.zero, CGPoint(x: 27, y: 0), col, w * 0.7)
                p.line(CGPoint(x: 14, y: 0), CGPoint(x: 21, y: 8), col, w * 0.52)
                p.line(CGPoint(x: 14, y: 0), CGPoint(x: 21, y: -8), col, w * 0.52)
                p.c.restoreGState()
            }
            p.c.setShadow(offset: .zero, blur: 0, color: nil)
        }
        p.c.restoreGState()
        p.fill(p.ellipse(m.x - 7, m.y - 7, 14, 14), [(0, Pen.rgb(0xFFFFFF)), (0.5, Pen.rgb(0xBFE4FF)), (1, Pen.rgb(0x5AA4E6))], edge: Pen.rgb(0x2D6FB5, 0.8))
        p.fill(p.ellipse(m.x - 4, m.y - 5, 5, 4), [(0, Pen.rgb(0xFFFFFF)), (1, Pen.rgb(0xFFFFFF, 0.4))], edge: nil)
    }
}
