import CoreGraphics
import ImageIO
import Metal
import UniformTypeIdentifiers
import XCTest
@testable import SnowDesk

/// Renders real frames on the GPU into images. When SNOWDESK_RENDER_DIR is set (or the
/// default folder can be created) they are saved for visual inspection.
final class RenderTests: XCTestCase {
    private var renderer: MetalRenderer!
    private let scale: CGFloat = 2
    private lazy var folder: URL = {
        let u = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNOWDESK_RENDER_DIR"] ?? NSTemporaryDirectory() + "SnowDeskRenders")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    override func setUpWithError() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("no GPU") }
        renderer = try MetalRenderer()
    }

    /// Returns premultiplied BGRA pixels.
    private func render(_ e: SimulationEngine, tool: ToolVisual? = nil, view: CGRect = testDisplay.frame) throws -> [UInt8] {
        let w = Int(view.width * scale), h = Int(view.height * scale)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: MetalRenderer.pixelFormat, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget]
        d.storageMode = .shared
        let t = try XCTUnwrap(renderer.device.makeTexture(descriptor: d))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = t
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let cb = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        let b = try XCTUnwrap(MetalRenderer.FrameBuffers(renderer.device, instances: 9500))
        renderer.encode(RenderScene(engine: e, alpha: 1, tool: tool), view: view, pixelsPerPoint: scale, pass: pass, buffers: b, into: cb)
        cb.commit()
        cb.waitUntilCompleted()
        XCTAssertNil(cb.error)
        var out = [UInt8](repeating: 0, count: w * h * 4)
        t.getBytes(&out, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return out
    }

    private func save(_ name: String, _ px: [UInt8], windows: [WindowSnapshot], view: CGRect = testDisplay.frame) {
        let w = Int(view.width * scale), h = Int(view.height * scale)
        let bmp = TextureManager.paint(width: w, height: h) { c in
            c.saveGState()
            defer { c.restoreGState() }
            c.scaleBy(x: self.scale, y: self.scale)
            c.translateBy(x: -view.minX, y: -view.minY)
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [SpriteArt.color(0x2B4A78), SpriteArt.color(0x7FA3C7)] as CFArray, locations: nil)!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: testDisplay.frame.height), options: [])
            for (i, win) in windows.enumerated().reversed() {
                c.saveGState()
                c.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: SpriteArt.color(0, 0.4))
                c.addPath(CGPath(roundedRect: win.frame, cornerWidth: 16, cornerHeight: 16, transform: nil))
                c.setFillColor(i % 2 == 0 ? SpriteArt.color(0xFFFFFF) : SpriteArt.color(0x1E1F24))
                c.fillPath()
                c.restoreGState()
            }
        }
        let overlay = CGContext(data: UnsafeMutableRawPointer(mutating: px), width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.makeImage()!
        // The canvas is y-down; draw the picture upright.
        let c = bmp.context
        c.scaleBy(x: 1, y: -1)
        c.draw(overlay, in: CGRect(x: 0, y: -CGFloat(h), width: CGFloat(w), height: CGFloat(h)))
        guard let img = c.makeImage(), let dst = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dst, img, nil)
        CGImageDestinationFinalize(dst)
        print("RENDER \(folder.path)/\(name).png")
    }

    private func coverage(_ px: [UInt8]) -> Double {
        var n = 0
        for i in stride(from: 3, to: px.count, by: 4) where px[i] > 8 { n += 1 }
        return Double(n) / Double(px.count / 4)
    }

    private let windows = [window(1, 520, 330, 640, 420), window(2, 160, 180, 620, 430), window(3, 1040, 200, 380, 300)]

    private func snowy(minutes: Double) -> SimulationEngine {
        let e = SimulationEngine.testing({ $0 = AppSettings(); $0.accumulation.speed = 8 }, snowing: true)
        var b = CollisionSurfaceBuilder(displays: [testDisplay]); b.cornerRadius = 16
        e.registry.reconcile(b.build(windows), now: 0, emitter: e.emitter)
        for _ in 0..<Int(minutes * 60 * 30 / 8) { e.step(1 / 30) }
        return e
    }

    func testEmptyOverlayIsFullyTransparent() throws {
        XCTAssertEqual(coverage(try render(SimulationEngine.testing())), 0)
    }

    func testSnowyDesktop() throws {
        for m in [5.0, 30.0] {
            let e = snowy(minutes: m)
            let px = try render(e)
            let c = coverage(px)
            XCTAssertGreaterThan(c, 0.003)
            XCTAssertLessThan(c, 0.3, "the desktop stays visible")
            save("snow-\(Int(m))min", px, windows: windows)
            let zoom = CGRect(x: 480, y: 150, width: 420, height: 280)
            save("snow-\(Int(m))min-zoom", try render(e, view: zoom), windows: windows, view: zoom)
        }
    }

    func testSnowIsHiddenBehindFrontWindow() throws {
        let e = SimulationEngine.testing(windows: [window(1, 600, 200, 500, 500), window(2, 300, 400, 900, 300)])
        e.pile(e.window(2), height: 20)
        let px = try render(e)
        func alpha(_ x: Int, _ y: Int) -> UInt8 { px[(y * 2 * 3024 + x * 2) * 4 + 3] }
        XCTAssertGreaterThan(alpha(450, 392), 200, "visible part")
        XCTAssertEqual(alpha(850, 392), 0, "covered part")
    }

    func testEveryToolRenders() throws {
        let view = CGRect(x: 420, y: 560, width: 760, height: 422)
        for k in ToolKind.allCases {
            let e = snowy(minutes: 25)
            let m = ToolManager(engine: e)
            let y: Float = k == .broom || k == .shovel ? 965 : 900
            m.activate(k, at: V2(660, y), settings: AppSettings.Tools())
            if k == .hairDryer { m.toggleMode() }
            m.power = 0.8
            m.pointerDown()
            for i in 0..<80 { m.pointerMoved(to: V2(660 + Float(i) * 2.2, y)); e.step(1 / 60) }
            let v = ToolVisual(kind: k, state: m.state, readout: m.tool!.readout, opacity: 1, showRadius: true)
            let px = try render(e, tool: v, view: view)
            XCTAssertGreaterThan(coverage(px), 0.05)
            save("tool-\(k.rawValue)", px, windows: windows, view: view)
        }
    }

    func testSantaIsDrawnOnlyOnHisDisplay() throws {
        let e = SimulationEngine.testing()
        var k = 0
        for seed in 1...40 as ClosedRange<UInt64> where k < 4 {
            e.santa = SantaSystem(seed: seed)
            e.santa.launch(on: testDisplay)
            let f = e.santa.flight!
            guard f.facesRight == (k % 2 == 0), k < 3 || f.entry == .below else { continue }
            e.run(Double(f.duration * (0.25 + 0.15 * Float(k))))
            let s = e.santa.flight!, p = s.position(at: s.age), view = CGRect(x: CGFloat(p.x) - 170, y: CGFloat(p.y) - 90, width: 340, height: 180)
            let px = try render(e, view: view)
            XCTAssertGreaterThan(coverage(px), 0.03)
            save("santa-\(k)", px, windows: k == 1 ? [window(1, 0, 0, 1512, 982)] : [], view: view)
            XCTAssertEqual(coverage(try render(e, view: testDisplay.frame.offsetBy(dx: 3000, dy: 0))), 0)
            k += 1
        }
        XCTAssertEqual(k, 4)
    }

    func testFrameCost() throws {
        let e = SimulationEngine.testing({ $0 = AppSettings(); $0.accumulation.speed = 8 }, windows: windows, snowing: true)
        e.run(120, dt: 1.0 / 30)
        let clock = ContinuousClock()
        let d = clock.measure { for _ in 0..<600 { e.step(1 / 60) } }
        print("STEP COST (\(e.snow.count) particles): \(d / 600) per step")
    }
}
