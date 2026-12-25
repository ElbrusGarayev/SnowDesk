import CoreGraphics
import Metal
import simd

/// Santa's sleigh with two reindeer, facing right, as a short looping picture sequence.
/// Original vector drawing, painted with Core Graphics like the tools.
enum SantaArt {
    static let size = CGSize(width: 252, height: 114)
    static let frames = 10
    private typealias Pen = ToolArt.Pen

    static func draw(frame: Int, in c: CGContext) {
        let p = Pen(c: c), a = CGFloat(frame) / CGFloat(frames) * 2 * .pi
        c.translateBy(x: 4, y: 10)
        // Reins behind everything.
        let rein = p.path {
            $0.move(to: pt(88, 52)); $0.addQuadCurve(to: pt(140, 50 + sin(a) * 2), control: pt(114, 63 + sin(a) * 2))
            $0.addQuadCurve(to: pt(196, 46 - sin(a) * 2), control: pt(168, 57))
        }
        p.stroke(rein, Pen.rgb(0x5B2A12), 2.2)
        p.stroke(rein, Pen.rgb(0xE0AC4A), 1.1)
        deer(p, at: pt(142, 54 + sin(a) * 2), phase: a, redNose: false)
        deer(p, at: pt(194, 50 - sin(a) * 2), phase: a + 2.2, redNose: true)
        sleigh(p, a)
    }

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func sleigh(_ p: Pen, _ a: CGFloat) {
        let gold: [(CGFloat, CGColor)] = [(0, Pen.rgb(0xFFF0B0)), (0.5, Pen.rgb(0xE9B541)), (1, Pen.rgb(0x9A6A17))]
        // Sack with a few presents.
        p.fill(p.round(20, 20, 13, 13, 2), [(0, Pen.rgb(0x58B8E8)), (1, Pen.rgb(0x1F6FA8))]); p.line(pt(26.5, 20), pt(26.5, 33), Pen.rgb(0xFFFFFF), 2)
        p.fill(p.round(33, 15, 12, 16, 2), [(0, Pen.rgb(0x6CCB6A)), (1, Pen.rgb(0x21803A))]); p.line(pt(39, 15), pt(39, 31), Pen.rgb(0xFFD85A), 2)
        let sack = p.path {
            $0.move(to: pt(18, 62)); $0.addCurve(to: pt(22, 30), control1: pt(8, 48), control2: pt(12, 34))
            $0.addQuadCurve(to: pt(46, 29), control: pt(34, 35)); $0.addCurve(to: pt(50, 62), control1: pt(58, 38), control2: pt(56, 52)); $0.closeSubpath()
        }
        p.fill(sack, [(0, Pen.rgb(0xC79356)), (0.5, Pen.rgb(0x9A6532)), (1, Pen.rgb(0x623A18))], edge: Pen.rgb(0x3B200B, 0.8))
        p.glow(in: sack, at: pt(26, 40), radius: 14, Pen.rgb(0xFFE2B0, 0.5))

        santa(p, a)

        // Runner and struts.
        for x in [36, 60, 84] as [CGFloat] { p.line(pt(x, 76), pt(x - 2, 90), Pen.rgb(0x9A6A17), 3) }
        let runner = p.path { $0.move(to: pt(12, 88)); $0.addQuadCurve(to: pt(22, 91), control: pt(14, 91)); $0.addLine(to: pt(94, 91)); $0.addCurve(to: pt(108, 74), control1: pt(110, 91), control2: pt(116, 78)) }
        p.stroke(runner, Pen.rgb(0x6B460C), 5); p.stroke(runner, Pen.rgb(0xF3C658), 3)
        // Body with a curled front.
        let body = p.path {
            $0.move(to: pt(10, 44)); $0.addCurve(to: pt(30, 79), control1: pt(12, 62), control2: pt(16, 79))
            $0.addLine(to: pt(82, 79)); $0.addCurve(to: pt(106, 46), control1: pt(100, 79), control2: pt(112, 62))
            $0.addCurve(to: pt(95, 53), control1: pt(102, 39), control2: pt(93, 44)); $0.addCurve(to: pt(82, 62), control1: pt(96, 60), control2: pt(90, 62))
            $0.addLine(to: pt(50, 62)); $0.addCurve(to: pt(10, 44), control1: pt(30, 62), control2: pt(26, 46)); $0.closeSubpath()
        }
        p.fill(body, [(0, Pen.rgb(0xF0524A)), (0.45, Pen.rgb(0xC81E22)), (1, Pen.rgb(0x7E0B14))], edge: Pen.rgb(0x4B050B, 0.9), width: 1.2)
        p.glow(in: body, at: pt(58, 64), radius: 36, squash: 0.2, Pen.rgb(0xFFFFFF, 0.5))
        let trim = p.path { $0.move(to: pt(10, 44)); $0.addCurve(to: pt(50, 62), control1: pt(26, 46), control2: pt(30, 62)); $0.addLine(to: pt(82, 62)); $0.addCurve(to: pt(95, 53), control1: pt(90, 62), control2: pt(96, 60)) }
        p.stroke(trim, Pen.rgb(0x7A5210), 3.8); p.stroke(trim, Pen.rgb(0xFFD873), 2.4)
        p.fill(p.ellipse(54, 66, 8, 8), gold, width: 0.6)
        for x in [38, 74] as [CGFloat] { p.fill(p.ellipse(x, 68, 5, 5), gold, width: 0.6) }
    }

    private static func santa(_ p: Pen, _ a: CGFloat) {
        let red: [(CGFloat, CGColor)] = [(0, Pen.rgb(0xFF5A50)), (0.5, Pen.rgb(0xDB2228)), (1, Pen.rgb(0x920F18))]
        let fur: [(CGFloat, CGColor)] = [(0, Pen.rgb(0xFFFFFF)), (1, Pen.rgb(0xD3DEEA))], furEdge = Pen.rgb(0x8297AE, 0.7)
        // Waving arm, behind the head.
        p.c.saveGState()
        p.c.translateBy(x: 56, y: 41); p.c.rotate(by: -2.25 + sin(a) * 0.3)
        p.fill(p.round(-4, -4.5, 21, 9, 4.5), red, edge: Pen.rgb(0x5E0810, 0.8))
        p.fill(p.round(13, -5.5, 5, 11, 2.5), fur, edge: furEdge, width: 0.7)
        p.fill(p.ellipse(17, -4.5, 9, 9), [(0, Pen.rgb(0x3FA35A)), (1, Pen.rgb(0x175A2C))])
        p.c.restoreGState()
        // Coat and belt.
        let coat = p.path {
            $0.move(to: pt(48, 68)); $0.addCurve(to: pt(58, 35), control1: pt(43, 52), control2: pt(47, 37)); $0.addLine(to: pt(70, 35))
            $0.addCurve(to: pt(82, 68), control1: pt(82, 38), control2: pt(86, 54)); $0.closeSubpath()
        }
        p.fill(coat, red, edge: Pen.rgb(0x5E0810, 0.8))
        p.glow(in: coat, at: pt(60, 42), radius: 16, Pen.rgb(0xFFFFFF, 0.3))
        p.line(pt(47, 57.5), pt(83, 57.5), Pen.rgb(0x22201F), 4.5)
        p.stroke(p.round(65, 54.5, 7, 6, 1), Pen.rgb(0xF7CB57), 1.6)
        // Arm holding the reins.
        p.line(pt(66, 44), pt(82, 51), Pen.rgb(0x7E0B14), 9.5); p.line(pt(66, 44), pt(82, 51), Pen.rgb(0xE1302F), 8)
        p.fill(p.ellipse(79, 46.5, 7, 9), fur, edge: furEdge, width: 0.7)
        p.fill(p.ellipse(83, 47.5, 9, 8.5), [(0, Pen.rgb(0x3FA35A)), (1, Pen.rgb(0x175A2C))])
        // Head.
        p.fill(p.ellipse(56, 16, 19, 20), [(0, Pen.rgb(0xFFDCC0)), (1, Pen.rgb(0xF0AE88))], edge: Pen.rgb(0x8A4B2A, 0.6))
        p.glow(in: p.ellipse(56, 16, 19, 20), at: pt(70, 28), radius: 5, Pen.rgb(0xF0605A, 0.65))
        let beard = p.path {
            $0.move(to: pt(57, 25)); $0.addCurve(to: pt(68, 47), control1: pt(53, 38), control2: pt(60, 47)); $0.addCurve(to: pt(76, 28.5), control1: pt(77, 46), control2: pt(80, 36))
            $0.addQuadCurve(to: pt(66, 29), control: pt(71, 32)); $0.addQuadCurve(to: pt(57, 25), control: pt(61, 30)); $0.closeSubpath()
        }
        p.fill(beard, fur, edge: furEdge, width: 0.8)
        p.fill(p.ellipse(72.5, 24, 5.4, 4.8), [(0, Pen.rgb(0xFFB59A)), (1, Pen.rgb(0xE07A60))], edge: Pen.rgb(0x8A4B2A, 0.5), width: 0.6)
        p.fill(p.ellipse(68.6, 21, 2.6, 3), [(0, Pen.rgb(0x20262E)), (1, Pen.rgb(0x20262E))], edge: nil)
        // Hat, its tip fluttering in the wind.
        let tip = pt(38 + cos(a) * 1.5, 11 + sin(a + 0.7) * 3)
        let hat = p.path {
            $0.move(to: pt(55, 19)); $0.addCurve(to: tip, control1: pt(53, 6), control2: pt(46, 5)); $0.addCurve(to: pt(76, 17), control1: pt(46, -1), control2: pt(70, -3)); $0.closeSubpath()
        }
        p.fill(hat, red, edge: Pen.rgb(0x5E0810, 0.8))
        p.c.saveGState(); p.c.translateBy(x: 65.5, y: 18); p.c.rotate(by: -0.08); p.fill(p.round(-12.5, -3, 25, 6.4, 3.2), fur, edge: furEdge, width: 0.8); p.c.restoreGState()
        p.fill(p.ellipse(tip.x - 4.5, tip.y - 4, 9, 9), fur, edge: furEdge, width: 0.8)
    }

    /// `at` is the middle of the trunk.
    private static func deer(_ p: Pen, at m: CGPoint, phase: CGFloat, redNose: Bool) {
        let c = p.c
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: m.x, y: m.y); c.rotate(by: sin(phase) * 0.05)
        let coat: [(CGFloat, CGColor)] = [(0, Pen.rgb(0xC98F58)), (0.5, Pen.rgb(0x9C6335)), (1, Pen.rgb(0x6B3E1C))], rim = Pen.rgb(0x3B200D, 0.8)
        func leg(_ x: CGFloat, _ swing: CGFloat, far: Bool, hind: Bool) {
            let a = swing * 0.75 + (hind ? -0.12 : 0.18), k = pt(x + sin(a) * 13, 5 + cos(a) * 13)
            let b = a + (hind ? -0.35 - 0.45 * max(0, swing) : -0.2 - 0.75 * max(0, -swing)), f = pt(k.x + sin(b) * 14, k.y + cos(b) * 14)
            let col = far ? Pen.rgb(0x5F3819) : Pen.rgb(0x94602F)
            for (w, q) in [(CGFloat(1.4), rim), (0, col)] {
                p.line(pt(x, 3), k, q, 5.4 + w); p.line(k, f, q, 3.4 + w)
            }
            p.line(pt(f.x - sin(b) * 2, f.y - cos(b) * 2), f, Pen.rgb(0x2B1A10), 4)
        }
        leg(-13, sin(phase + 0.5), far: true, hind: true); leg(13, sin(phase + 3.6), far: true, hind: false)
        p.fill(p.path { $0.move(to: pt(-18, -5)); $0.addQuadCurve(to: pt(-27, -9), control: pt(-24, -3)); $0.addQuadCurve(to: pt(-18, -1), control: pt(-26, 0)); $0.closeSubpath() }, [(0, Pen.rgb(0xFFFFFF)), (1, Pen.rgb(0xE2D2BF))], edge: rim, width: 0.7)
        let trunk = p.path {
            $0.move(to: pt(-20, -3)); $0.addCurve(to: pt(10, -8), control1: pt(-19, -12), control2: pt(-4, -8)); $0.addCurve(to: pt(24, -24), control1: pt(17, -10), control2: pt(19, -17))
            $0.addLine(to: pt(32, -18)); $0.addCurve(to: pt(18, 7), control1: pt(28, -8), control2: pt(27, 3)); $0.addCurve(to: pt(-12, 7), control1: pt(8, 9), control2: pt(-2, 6)); $0.addCurve(to: pt(-20, -3), control1: pt(-18, 8), control2: pt(-21, 3)); $0.closeSubpath()
        }
        leg(-13, sin(phase), far: false, hind: true); leg(14, sin(phase + 3.1), far: false, hind: false)
        p.fill(trunk, coat, edge: rim)
        p.glow(in: trunk, at: pt(-2, -7), radius: 18, squash: 0.35, Pen.rgb(0xFFE6C4, 0.5))
        p.glow(in: trunk, at: pt(24, 0), radius: 9, Pen.rgb(0xF6E6D2, 0.7))
        // Harness with a bell.
        let strap = p.path { $0.move(to: pt(8, -8)); $0.addQuadCurve(to: pt(8, 8), control: pt(12, 0)) }
        p.stroke(strap, Pen.rgb(0x7E0B14), 4); p.stroke(strap, Pen.rgb(0xE8393A), 2.6)
        p.line(pt(19, -14), pt(29, -8), Pen.rgb(0x7E0B14), 4); p.line(pt(19, -14), pt(29, -8), Pen.rgb(0xE8393A), 2.6)
        p.fill(p.ellipse(26, -8, 5.5, 5.5), [(0, Pen.rgb(0xFFF0B0)), (1, Pen.rgb(0xC08A20))], width: 0.6)
        // Antlers.
        for (dx, col) in [(CGFloat(-2.5), Pen.rgb(0xA98A62)), (0, Pen.rgb(0xEBD3A8))] {
            let antler = p.path {
                $0.move(to: pt(25 + dx, -28)); $0.addCurve(to: pt(19 + dx, -47), control1: pt(17 + dx, -33), control2: pt(15 + dx, -40))
                $0.move(to: pt(20 + dx, -34)); $0.addQuadCurve(to: pt(12 + dx, -40), control: pt(15 + dx, -35))
                $0.move(to: pt(18 + dx, -39)); $0.addQuadCurve(to: pt(26 + dx, -44), control: pt(23 + dx, -39))
            }
            p.stroke(antler, Pen.rgb(0x4A3216, 0.85), 3.4); p.stroke(antler, col, 2.1)
        }
        // Ear and head.
        p.fill(p.path { $0.move(to: pt(23, -26)); $0.addQuadCurve(to: pt(13, -27), control: pt(17, -31)); $0.addQuadCurve(to: pt(23, -22), control: pt(17, -22)); $0.closeSubpath() }, coat, edge: rim, width: 0.8)
        let head = p.path {
            $0.move(to: pt(22, -26)); $0.addCurve(to: pt(32, -28), control1: pt(24, -31), control2: pt(29, -31)); $0.addCurve(to: pt(42, -18), control1: pt(37, -25), control2: pt(42, -23))
            $0.addCurve(to: pt(31, -15), control1: pt(42, -13), control2: pt(35, -13)); $0.addCurve(to: pt(22, -26), control1: pt(25, -16), control2: pt(20, -20)); $0.closeSubpath()
        }
        p.fill(head, coat, edge: rim)
        p.glow(in: head, at: pt(38, -16), radius: 6, Pen.rgb(0xF6E6D2, 0.8))
        p.fill(p.ellipse(29.5, -25.5, 3, 3.4), [(0, Pen.rgb(0x17100B)), (1, Pen.rgb(0x17100B))], edge: nil)
        if redNose {
            p.glow(in: p.ellipse(32, -30, 20, 20), at: pt(42, -20), radius: 9, Pen.rgb(0xFF3B30, 0.75))
            p.fill(p.ellipse(38.6, -23, 6.6, 6.6), [(0, Pen.rgb(0xFF9A8E)), (0.4, Pen.rgb(0xF3261F)), (1, Pen.rgb(0xA80D10))], edge: Pen.rgb(0x5E0810, 0.7), width: 0.6)
        } else { p.fill(p.ellipse(39, -21.5, 4.6, 4.2), [(0, Pen.rgb(0x4A3A32)), (1, Pen.rgb(0x15100D))], edge: nil) }
    }
}

enum SantaRenderer {
    static let scale: Float = 0.72

    static func draw(_ f: SantaFlight, alpha: Float, encoder e: MTLRenderCommandEncoder, textures: TextureManager, pipeline: MTLRenderPipelineState) {
        let age = f.previousAge + (f.age - f.previousAge) * alpha
        guard let t = textures.santa(frame: Int(age * 15) % SantaArt.frames) else { return }
        let side: Float = f.facesRight ? 1 : -1, a = f.slope(at: age)
        var l = ToolLayerUniforms()
        l.size = V2(Float(SantaArt.size.width), Float(SantaArt.size.height))
        l.anchor = l.size / 2
        l.position = f.position(at: age)
        // Mirrored for the way to the left, so he is never upside down.
        l.axisX = V2(side * cos(a), sin(a)) * scale
        l.axisY = V2(-side * sin(a), cos(a)) * scale
        var shadow = l
        shadow.shadow = 0.28
        shadow.position += V2(5, 9)
        e.setRenderPipelineState(pipeline)
        ToolRenderer.submit(&shadow, t, e)
        ToolRenderer.submit(&l, t, e)
    }
}
