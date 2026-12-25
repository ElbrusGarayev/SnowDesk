import CoreGraphics
import Foundation
import Metal

/// Compiles the shaders and paints every texture once at launch, with Core Graphics.
final class TextureManager {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private(set) var atlas: MTLTexture
    private var toolTextures: [ToolArtLayer: MTLTexture] = [:]
    private var santaTextures: [Int: MTLTexture] = [:]

    static let atlasSize = 128

    init(device: MTLDevice, queue: MTLCommandQueue) throws {
        self.device = device
        self.queue = queue
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rgba8Unorm
        d.width = Self.atlasSize
        d.height = Self.atlasSize
        d.arrayLength = Sprite.count
        d.mipmapLevelCount = 7
        d.usage = [.shaderRead]
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.resource("particle atlas") }
        atlas = t
        for i in 0..<Sprite.count {
            Self.paint(width: Self.atlasSize, height: Self.atlasSize) { SpriteArt.draw(UInt8(i), in: $0, size: CGFloat(Self.atlasSize)) }
                .upload(to: t, slice: i)
        }
        generateMipmaps(t)
    }

    /// Tool art is painted on first use and only the active tool's layers are kept.
    func texture(for layer: ToolArtLayer) -> MTLTexture? {
        if let t = toolTextures[layer] { return t }
        guard let t = picture(ToolArt.size(layer.tool), { ToolArt.draw(layer, in: $0) }) else { return nil }
        toolTextures = toolTextures.filter { $0.key.tool == layer.tool }
        toolTextures[layer] = t
        return t
    }

    /// Painted one by one on the first round, so no single frame has to wait for all of them.
    func santa(frame: Int) -> MTLTexture? {
        if let t = santaTextures[frame] { return t }
        let t = picture(SantaArt.size) { SantaArt.draw(frame: frame, in: $0) }
        santaTextures[frame] = t
        return t
    }
    func releaseSanta() { if !santaTextures.isEmpty { santaTextures.removeAll() } }

    private func picture(_ size: CGSize, _ draw: (CGContext) -> Void) -> MTLTexture? {
        let scale: CGFloat = 3
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        Self.paint(width: w, height: h) { c in
            c.scaleBy(x: scale, y: scale)
            draw(c)
        }.upload(to: t, slice: 0)
        generateMipmaps(t)
        return t
    }

    func releaseToolTextures() { toolTextures.removeAll() }

    private func generateMipmaps(_ t: MTLTexture) {
        guard let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        cb.commit()
    }

    struct Bitmap {
        var context: CGContext
        func upload(to t: MTLTexture, slice: Int) {
            guard let p = context.data else { return }
            t.replace(region: MTLRegionMake2D(0, 0, context.width, context.height), mipmapLevel: 0, slice: slice,
                      withBytes: p, bytesPerRow: context.bytesPerRow, bytesPerImage: 0)
        }
    }

    /// Bitmap with premultiplied RGBA and a y-down coordinate system.
    static func paint(width: Int, height: Int, _ body: (CGContext) -> Void) -> Bitmap {
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1, y: -1)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        body(c)
        return Bitmap(context: c)
    }
}


/// Small procedural pictures used by the particle renderer.
enum SpriteArt {
    static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    static func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        color(CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, a)
    }

    static func radial(_ c: CGContext, _ p: CGPoint, _ r: CGFloat, _ stops: [(CGFloat, CGColor)]) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
        c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }

    static func draw(_ index: UInt8, in c: CGContext, size s: CGFloat) {
        let m = CGPoint(x: s / 2, y: s / 2)
        var rng = FastRandom(seed: UInt64(index) * 7919 + 13)
        func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat(rng.range(Float(a), Float(b))) }
        // Snow is white in the middle with a cool grey-blue rim, so it reads on light windows too.
        let rim = color(0.52, 0.64, 0.79, 0)

        switch index {
        case Sprite.dot:
            radial(c, m, s * 0.48, [(0, color(1, 1, 1)), (0.42, color(0.97, 0.985, 1, 0.95)), (0.68, color(0.55, 0.67, 0.82, 0.5)), (1, rim)])
        case Sprite.blurred:
            radial(c, m, s * 0.5, [(0, color(0.93, 0.96, 1, 0.9)), (0.35, color(0.88, 0.93, 0.99, 0.7)), (0.65, color(0.76, 0.85, 0.95, 0.3)), (1, color(0.7, 0.8, 0.92, 0))])
        case Sprite.flakes:
            // Clumped, irregular flakes.
            for _ in 0..<9 {
                let p = CGPoint(x: m.x + r(-0.16, 0.16) * s, y: m.y + r(-0.16, 0.16) * s)
                radial(c, p, r(0.16, 0.3) * s, [(0, color(0.72, 0.81, 0.91, 0.4)), (1, rim)])
            }
            for _ in 0..<8 {
                let p = CGPoint(x: m.x + r(-0.14, 0.14) * s, y: m.y + r(-0.14, 0.14) * s)
                radial(c, p, r(0.13, 0.24) * s, [(0, color(1, 1, 1, 0.9)), (0.55, color(0.97, 0.985, 1, 0.5)), (1, color(0.9, 0.95, 1, 0))])
            }
        case Sprite.crystals:
            crystal(c, m, s * 0.44, &rng)
        case Sprite.chunks:
            lump(c, m, s, &rng)
        case Sprite.puffs:
            c.setAlpha(0.8)
            for _ in 0..<16 {
                let a = r(0, 6.28), d = r(0, 0.24) * s
                radial(c, CGPoint(x: m.x + cos(a) * d, y: m.y + sin(a) * d), r(0.12, 0.25) * s,
                       [(0, color(1, 1, 1, 0.34)), (0.5, color(1, 1, 1, 0.15)), (1, color(1, 1, 1, 0))])
            }
        case Sprite.glint:
            radial(c, m, s * 0.5, [(0, color(1, 1, 1, 0.6)), (0.12, color(1, 1, 1, 0.22)), (0.5, color(1, 1, 1, 0.04)), (1, color(1, 1, 1, 0))])
            for k in 0..<2 {
                c.saveGState()
                c.translateBy(x: m.x, y: m.y)
                c.rotate(by: CGFloat(k) * .pi / 2)
                c.scaleBy(x: 1, y: 0.07)
                radial(c, .zero, s * 0.5, [(0, color(1, 1, 1)), (0.35, color(1, 1, 1, 0.55)), (1, color(1, 1, 1, 0))])
                c.restoreGState()
            }
        case Sprite.streak:
            c.translateBy(x: m.x, y: m.y)
            c.scaleBy(x: 1, y: 0.16)
            radial(c, .zero, s * 0.5, [(0, color(1, 1, 1, 0.9)), (0.5, color(0.95, 0.98, 1, 0.4)), (1, color(0.8, 0.9, 1, 0))])
        case Sprite.droplet:
            // A lens of water: dark rim, bright lower caustic, small highlight.
            let path = CGMutablePath()
            path.move(to: CGPoint(x: m.x, y: s * 0.08))
            path.addCurve(to: CGPoint(x: m.x, y: s * 0.92), control1: CGPoint(x: s * 0.62, y: s * 0.34), control2: CGPoint(x: s * 0.96, y: s * 0.9))
            path.addCurve(to: CGPoint(x: m.x, y: s * 0.08), control1: CGPoint(x: s * 0.04, y: s * 0.9), control2: CGPoint(x: s * 0.38, y: s * 0.34))
            c.addPath(path)
            c.clip()
            c.setFillColor(color(0.55, 0.74, 0.9, 0.5))
            c.fill(CGRect(x: 0, y: 0, width: s, height: s))
            radial(c, CGPoint(x: s * 0.56, y: s * 0.76), s * 0.3, [(0, color(0.93, 0.98, 1, 0.85)), (1, color(0.8, 0.92, 1, 0))])
            c.addPath(path)
            c.setStrokeColor(color(0.22, 0.4, 0.6, 0.6))
            c.setLineWidth(s * 0.07)
            c.strokePath()
            radial(c, CGPoint(x: s * 0.38, y: s * 0.52), s * 0.1, [(0, color(1, 1, 1)), (1, color(1, 1, 1, 0))])
        default: break
        }
    }

    /// Six-fold dendrite. All arms share the same random branching, as in real crystals.
    private static func crystal(_ c: CGContext, _ m: CGPoint, _ radius: CGFloat, _ rng: inout FastRandom) {
        let branches = (0..<4).map { i -> (at: CGFloat, len: CGFloat) in
            let at = 0.28 + CGFloat(i) * 0.17
            return (at, (0.38 - CGFloat(i) * 0.06) * CGFloat(rng.range(0.55, 1.1)))
        }
        let plate = CGFloat(rng.range(0.14, 0.26))
        func strokeAll(_ width: CGFloat, _ col: CGColor) {
            c.setStrokeColor(col)
            for k in 0..<6 {
                c.saveGState()
                c.translateBy(x: m.x, y: m.y)
                c.rotate(by: CGFloat(k) * .pi / 3)
                c.setLineWidth(width)
                c.move(to: .zero)
                c.addLine(to: CGPoint(x: radius, y: 0))
                c.strokePath()
                c.setLineWidth(width * 0.75)
                for b in branches {
                    for sign in [-1.0, 1.0] as [CGFloat] {
                        c.move(to: CGPoint(x: radius * b.at, y: 0))
                        c.addLine(to: CGPoint(x: radius * (b.at + b.len * 0.5), y: sign * radius * b.len * 0.87))
                    }
                }
                c.strokePath()
                c.restoreGState()
            }
            let hex = CGMutablePath()
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3 + .pi / 6
                let p = CGPoint(x: m.x + cos(a) * radius * plate, y: m.y + sin(a) * radius * plate)
                if k == 0 { hex.move(to: p) } else { hex.addLine(to: p) }
            }
            hex.closeSubpath()
            c.setLineWidth(width * 0.8)
            c.addPath(hex)
            c.strokePath()
        }
        strokeAll(radius * 0.23, color(0.42, 0.56, 0.75, 0.42))
        strokeAll(radius * 0.14, color(0.78, 0.87, 0.96, 0.6))
        strokeAll(radius * 0.085, color(1, 1, 1, 1))
    }

    /// A broken-off piece of packed snow, lit from above.
    private static func lump(_ c: CGContext, _ m: CGPoint, _ s: CGFloat, _ rng: inout FastRandom) {
        let path = CGMutablePath()
        let n = 11
        let pts = (0..<n).map { i -> CGPoint in
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi
            let r = s * 0.4 * CGFloat(rng.range(0.72, 1.08))
            return CGPoint(x: m.x + cos(a) * r, y: m.y + sin(a) * r * 0.86)
        }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n { path.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
        c.saveGState()
        c.setShadow(offset: .zero, blur: s * 0.05, color: color(0.4, 0.53, 0.7, 0.6))
        c.addPath(path)
        c.setFillColor(color(0xEAF4FF))
        c.fillPath()
        c.restoreGState()
        c.addPath(path)
        c.clip()
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: [color(0xFFFFFF), color(0xEAF4FF), color(0xBCD1E7)] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: s * 0.35, y: s * 0.1), end: CGPoint(x: s * 0.62, y: s * 0.9), options: [.drawsAfterEndLocation])
        for _ in 0..<16 {
            let p = CGPoint(x: m.x + CGFloat(rng.signed()) * s * 0.34, y: m.y + CGFloat(rng.signed()) * s * 0.3)
            let bright = p.y < m.y
            radial(c, p, s * CGFloat(rng.range(0.05, 0.13)), [(0, bright ? color(1, 1, 1, 0.7) : color(0.62, 0.74, 0.87, 0.35)), (1, color(1, 1, 1, 0))])
        }
    }
}

/// Loads the Metal sources that ship in the bundle and compiles them with the system compiler.
/// This needs no Metal toolchain at build time; macOS caches the result between launches.
enum ShaderLibrary {
    static let files = ["Common", "Particles", "SnowSurface", "Tools"]

    static func make(_ device: MTLDevice, bundle: Bundle = .main) throws -> MTLLibrary {
        let source = try files.map { name -> String in
            guard let u = bundle.url(forResource: name, withExtension: "metal", subdirectory: "Shaders") else {
                throw RendererError.shader("\(name).metal is missing from the application")
            }
            return try String(contentsOf: u, encoding: .utf8)
        }.joined(separator: "\n")
        do { return try device.makeLibrary(source: source, options: nil) } catch { throw RendererError.shader(error.localizedDescription) }
    }
}
