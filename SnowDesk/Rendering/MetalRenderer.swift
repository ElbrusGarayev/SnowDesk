import CoreGraphics
import Metal
import QuartzCore
import simd

/// Everything needed to draw one frame. The renderer only reads from it.
struct RenderScene {
    let engine: SimulationEngine
    var alpha: Float = 1
    var tool: ToolVisual?
}

/// Layout matches `FrameUniforms` in Common.metal.
struct FrameUniforms {
    var origin = V2.zero
    var size = V2.zero
    var time: Float = 0
    var pixel: Float = 0.5
    var sparkle: Float = 0
    var lightRadius: Float = 1
    var light = SIMD4<Float>.zero
    var lightColor = SIMD4<Float>.zero
}

/// Shared GPU state: device, pipelines and textures.
final class MetalRenderer {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    let queue: MTLCommandQueue
    let textures: TextureManager
    private let sprite: MTLRenderPipelineState
    private let surface: MTLRenderPipelineState
    private let tool: MTLRenderPipelineState
    private let ring: MTLRenderPipelineState

    init(bundle: Bundle = .main) throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw RendererError.noDevice }
        device = d
        queue = q
        let lib = try ShaderLibrary.make(d, bundle: bundle)
        func pipeline(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: v)
            p.fragmentFunction = lib.makeFunction(name: f)
            let c = p.colorAttachments[0]!
            c.pixelFormat = Self.pixelFormat
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            do { return try d.makeRenderPipelineState(descriptor: p) } catch { throw RendererError.shader(error.localizedDescription) }
        }
        sprite = try pipeline("spriteVertex", "spriteFragment")
        surface = try pipeline("surfaceVertex", "surfaceFragment")
        tool = try pipeline("toolVertex", "toolFragment")
        ring = try pipeline("ringVertex", "ringFragment")
        textures = try TextureManager(device: d, queue: q)
    }

    func makeCanvas(layer: CAMetalLayer) -> MetalCanvas { MetalCanvas(renderer: self, layer: layer) }

    /// Buffers for one frame in flight, reused forever.
    final class FrameBuffers {
        static let cellCapacity = 12_000
        let instances: MTLBuffer
        let cells: MTLBuffer
        let instanceCapacity: Int
        init?(_ d: MTLDevice, instances n: Int) {
            instanceCapacity = n
            guard let a = d.makeBuffer(length: n * MemoryLayout<SpriteInstance>.stride, options: .storageModeShared),
                  let b = d.makeBuffer(length: Self.cellCapacity * 16, options: .storageModeShared) else { return nil }
            instances = a
            cells = b
        }
    }

    func encode(_ scene: RenderScene, view: CGRect, pixelsPerPoint: CGFloat, pass: MTLRenderPassDescriptor,
                buffers: FrameBuffers, into cb: MTLCommandBuffer) {
        guard let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { e.endEncoding() }
        let engine = scene.engine
        var f = FrameUniforms()
        f.origin = V2(Float(view.minX), Float(view.minY))
        f.size = V2(Float(view.width), Float(view.height))
        // Wrapped so that float precision stays fine after days of running.
        f.time = Float(engine.time.truncatingRemainder(dividingBy: 3600))
        f.pixel = Float(1 / pixelsPerPoint)
        f.sparkle = engine.weather.sparkle
        if let t = scene.tool, t.kind == .flamethrower, t.state.activation > 0.02 {
            let c = t.state.position + t.state.aim * t.readout.radius * 0.45
            let flicker = 0.88 + 0.12 * sin(f.time * 31) * sin(f.time * 17.3)
            f.light = SIMD4(c.x, c.y, t.state.activation * flicker * (0.7 + 0.5 * t.state.power), 0)
            f.lightRadius = t.readout.radius * 1.25
            f.lightColor = SIMD4(1, 0.52, 0.16, 1)
        }
        e.setVertexBytes(&f, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        e.setFragmentBytes(&f, length: MemoryLayout<FrameUniforms>.stride, index: 1)

        e.setRenderPipelineState(surface)
        SnowSurfaceRenderer.draw(engine.registry.surfaces, view: view, encoder: e, cells: buffers.cells, capacity: FrameBuffers.cellCapacity)

        let out = buffers.instances.contents().bindMemory(to: SpriteInstance.self, capacity: buffers.instanceCapacity)
        let snow = ParticleRenderer.write(engine.snow, alpha: scene.alpha, view: view, into: out, limit: buffers.instanceCapacity)
        let fx = EffectsRenderer.write(engine.effects.pool, alpha: scene.alpha, view: view, into: out + snow, limit: buffers.instanceCapacity - snow)
        if snow + fx > 0 {
            e.setRenderPipelineState(sprite)
            e.setVertexBuffer(buffers.instances, offset: 0, index: 0)
            e.setFragmentTexture(textures.atlas, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: snow + fx)
        }

        // Only on his own display: he starts beyond its edge, where another one may follow.
        if let s = engine.santa.flight {
            if s.frame.intersects(view) { SantaRenderer.draw(s, alpha: scene.alpha, encoder: e, textures: textures, pipeline: tool) }
        } else { textures.releaseSanta() }

        if let t = scene.tool, view.insetBy(dx: -300, dy: -300).contains(CGPoint(x: CGFloat(t.state.position.x), y: CGFloat(t.state.position.y))) {
            ToolRenderer.draw(t, alpha: scene.alpha, time: f.time, encoder: e, textures: textures, toolPipeline: tool, ringPipeline: ring)
        }
    }
}

/// One display's drawable surface.
final class MetalCanvas {
    private let renderer: MetalRenderer
    private let layer: CAMetalLayer
    private var frames: [MetalRenderer.FrameBuffers] = []
    private var next = 0
    private let inFlight = DispatchSemaphore(value: 2)
    private var view = CGRect.zero
    private var pixelsPerPoint: CGFloat = 2

    init(renderer: MetalRenderer, layer: CAMetalLayer) {
        self.renderer = renderer
        self.layer = layer
        layer.device = renderer.device
        layer.pixelFormat = MetalRenderer.pixelFormat
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        layer.framebufferOnly = true
        // Two drawables instead of three saves a full-screen buffer per display.
        layer.maximumDrawableCount = 2
        layer.allowsNextDrawableTimeout = true
        layer.contentsGravity = .resize
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "contentsScale": NSNull()]
        frames = (0..<2).compactMap { _ in MetalRenderer.FrameBuffers(renderer.device, instances: 9500) }
    }

    func configure(frame: CGRect, scale: CGFloat) {
        view = frame
        pixelsPerPoint = scale
        layer.contentsScale = scale
        let s = CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
        if layer.drawableSize != s { layer.drawableSize = s }
    }

    func draw(_ scene: RenderScene) {
        guard frames.count == 2, view.width > 0 else { return }
        // If the GPU is behind, drop this frame rather than blocking the main thread.
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let drawable = layer.nextDrawable(), let cb = renderer.queue.makeCommandBuffer() else { inFlight.signal(); return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderer.encode(scene, view: view, pixelsPerPoint: pixelsPerPoint, pass: pass, buffers: frames[next], into: cb)
        next = (next + 1) % 2
        let semaphore = inFlight
        cb.addCompletedHandler { _ in semaphore.signal() }
        cb.present(drawable)
        cb.commit()
    }
}
