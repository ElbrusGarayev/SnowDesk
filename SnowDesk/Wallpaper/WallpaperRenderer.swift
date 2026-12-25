import CoreGraphics
import Foundation
import Metal
import simd

/// Layout matches `EnvUniforms` in Environment.metal.
struct EnvUniforms {
    var viewProjection = matrix_identity_float4x4
    var eye = SIMD4<Float>.zero, right = SIMD4<Float>.zero, up = SIMD4<Float>.zero, forward = SIMD4<Float>.zero
    var size = SIMD4<Float>.zero
    var sunDirection = SIMD4<Float>.zero, sunColor = SIMD4<Float>.zero, moonDirection = SIMD4<Float>.zero, moonColor = SIMD4<Float>.zero
    var skyTop = SIMD4<Float>.zero, skyHorizon = SIMD4<Float>.zero, ambient = SIMD4<Float>.zero, fogColor = SIMD4<Float>.zero
    var wind = SIMD4<Float>.zero
    var sunShadow = SIMD4<Float>.zero, moonShadow = SIMD4<Float>.zero
    var atmosphere = SIMD4<Float>.zero, pointer = SIMD4<Float>.zero, grade = SIMD4<Float>.zero, meteor = SIMD4<Float>.zero
    var quality = SIMD4<Float>.zero, map = SIMD4<Float>.zero
}

private struct BakeLight { var matrix: simd_float4x4; var direction: SIMD4<Float>; var info: SIMD4<Float> }

/// Pipelines shared by all wallpapers. Compiled once, on first use.
final class EnvironmentGPU {
    static let files = ["Environment", "SnowSurface", "Ice", "Water", "Vegetation", "Fog", "Aurora", "Lighting", "Smoke"]
    static let output = MTLPixelFormat.bgra8Unorm, hdr = MTLPixelFormat.rg11b10Float

    let device: MTLDevice
    let queue: MTLCommandQueue
    let maps, shadow, shadowLeaf, key, sky, pack, analysis, lit, litPlant, skyColor, frame, moving, falling, particles, bright, blur, shafts, finish: MTLRenderPipelineState
    let depthWrite, depthOff: MTLDepthStencilState

    init(device d: MTLDevice, queue q: MTLCommandQueue, bundle: Bundle = .main) throws {
        device = d; queue = q
        let source = try Self.files.map { n -> String in
            guard let u = bundle.url(forResource: n, withExtension: "metal", subdirectory: "Shaders/Environment") else { throw RendererError.shader("\(n).metal is missing from the application") }
            return try String(contentsOf: u, encoding: .utf8)
        }.joined(separator: "\n")
        let lib: MTLLibrary
        do { lib = try d.makeLibrary(source: source, options: nil) } catch { throw RendererError.shader(error.localizedDescription) }
        enum Blend { case none, over, add }
        func make(_ v: String, _ f: String?, _ colors: [MTLPixelFormat], depth: Bool = false, _ blend: Blend = .none) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.label = f ?? v
            p.vertexFunction = lib.makeFunction(name: v)
            if let f { p.fragmentFunction = lib.makeFunction(name: f) }
            for (i, c) in colors.enumerated() {
                let a = p.colorAttachments[i]!
                a.pixelFormat = c
                switch blend {
                case .none: break
                case .over: a.isBlendingEnabled = true; a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                case .add: a.isBlendingEnabled = true; a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = .one; a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .one
                }
            }
            if depth { p.depthAttachmentPixelFormat = .depth32Float }
            do { return try d.makeRenderPipelineState(descriptor: p) } catch { throw RendererError.shader(error.localizedDescription) }
        }
        maps = try make("surfaceMapVertex", "surfaceMapFragment", [.rgba8Unorm_srgb, .rgba16Float, .rg8Unorm], depth: true)
        shadow = try make("shadowVertex", nil, [], depth: true)
        shadowLeaf = try make("shadowVertex", "shadowFragment", [], depth: true)
        key = try make("fullVertex", "bakeLightFragment", [.rgba8Unorm], .add)
        sky = try make("fullVertex", "bakeLightFragment", [.rg16Float], .add)
        pack = try make("fullVertex", "packSkyFragment", [.rg8Unorm])
        analysis = try make("fullVertex", "analysisFragment", [.rgba32Float, .rgba32Float])
        lit = try make("fullVertex", "litFragment", [.rgba16Float, Self.hdr])
        litPlant = try make("fullVertex", "litPlantFragment", [.rgba16Float])
        skyColor = try make("fullVertex", "skyFragment", [.rgba16Float])
        frame = try make("fullVertex", "environmentFragment", [Self.hdr, .r16Float])
        moving = try make("movingVertex", "movingFragment", [Self.hdr], depth: true)
        falling = try make("fallingVertex", "particleFragment", [Self.hdr], depth: true, .over)
        particles = try make("particleVertex", "particleFragment", [Self.hdr], depth: true, .over)
        bright = try make("fullVertex", "brightFragment", [Self.hdr])
        blur = try make("fullVertex", "blurFragment", [Self.hdr])
        shafts = try make("fullVertex", "shaftFragment", [Self.hdr])
        finish = try make("fullVertex", "finishFragment", [Self.output], .over)
        let s = MTLDepthStencilDescriptor()
        s.depthCompareFunction = .lessEqual; s.isDepthWriteEnabled = true
        depthWrite = d.makeDepthStencilState(descriptor: s)!
        s.depthCompareFunction = .always; s.isDepthWriteEnabled = false
        depthOff = d.makeDepthStencilState(descriptor: s)!
    }

    func texture(_ f: MTLPixelFormat, _ w: Int, _ h: Int, shared: Bool = false, compress: Bool = false, target: Bool = true) throws -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: false)
        t.usage = target ? [.renderTarget, .shaderRead] : .shaderRead
        t.storageMode = shared ? (device.hasUnifiedMemory ? .shared : MTLStorageMode(rawValue: 1)!)   // managed, for Intel Macs with their own graphics memory
            : .private
        // Hardware colour compression halves the memory of maps that hold no exact values.
        if compress, !shared, device.supportsFamily(.apple8) { t.compressionType = .lossy }
        guard let x = device.makeTexture(descriptor: t) else { throw RendererError.noDevice }
        return x
    }
    func buffer<T>(_ a: [T]) throws -> MTLBuffer {
        guard let b = a.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { throw RendererError.noDevice }
        return b
    }
}

/// Draws one wallpaper on one display: surface maps once, lit layers when light or snow has
/// changed, and the moving picture every frame.
final class WallpaperRenderer {
    private struct Layer { var albedo, geometry, extra, shadow, sky: MTLTexture }
    private struct Mesh { var vertices: MTLBuffer, indices: MTLBuffer, count: Int }
    private struct Slot { var movers: MTLBuffer; var particles: MTLBuffer; var motion: MTLBuffer; var lamps: MTLBuffer; var lights: MTLBuffer; var state: MTLTexture; var ripples: MTLTexture; var stateRevision = -1, rippleRevision = -1 }

    let gpu: EnvironmentGPU
    let configuration: SceneConfiguration
    let aspect: Float
    let mapSize: (w: Int, h: Int)
    private(set) var analysis: SceneAnalysis!
    private var solid: Layer!, plant: Layer!
    private let litBase, litGlow, litPlants, motionMap: MTLTexture
    private var movingMeshes: [Mesh] = []
    private var slots: [Slot] = []
    private var slot = 0
    private var hdr, depth, half, quarterA, quarterB, smallA, smallB, shaft, zBuffer: MTLTexture!
    private var outputSize = (w: 0, h: 0)
    private var lastRelight: Float = -100
    private var relitState = -1
    private var lastLightKey = SIMD8<Float>.zero
    var budget: WallpaperQuality.Budget
    /// Counters for the statistics display.
    private(set) var relights = 0

    static let lightLimit = 48

    /// Builds the maps. Takes about a second; call away from the main thread.
    init(gpu: EnvironmentGPU, model: SceneModel, configuration c: SceneConfiguration, aspect a: Float, pixelWidth: Int, budget b: WallpaperQuality.Budget) throws {
        self.gpu = gpu; configuration = c; aspect = a; budget = b
        let longest = min(b.mapSize, pixelWidth)
        let w = a >= 1 ? longest : Int(Float(longest) * a), h = a >= 1 ? Int(Float(longest) / a) : longest
        mapSize = (w, h)
        litBase = try gpu.texture(.rgba16Float, w, h, compress: true)
        litGlow = try gpu.texture(EnvironmentGPU.hdr, w, h)
        litPlants = try gpu.texture(.rgba16Float, w, h, compress: true)
        let grid = GridSize(aspect: a)
        motionMap = try gpu.texture(.rgba16Float, grid.width, grid.height, shared: true, target: false)
        try bake(model, grid)
        movingMeshes = try model.movingMeshes.map { Mesh(vertices: try gpu.buffer($0.vertices), indices: try gpu.buffer($0.indices), count: $0.indices.count) }
        for _ in 0..<2 {
            func buf(_ n: Int) throws -> MTLBuffer { guard let x = gpu.device.makeBuffer(length: max(64, n), options: .storageModeShared) else { throw RendererError.noDevice }; return x }
            slots.append(Slot(movers: try buf(max(1, model.movers.count) * MemoryLayout<MeshInstance>.stride), particles: try buf(EnvironmentParticles.limit * MemoryLayout<EnvParticleInstance>.stride),
                              motion: try buf(128 * 16), lamps: try buf(128 * 256), lights: try buf(Self.lightLimit * 32),
                              state: try gpu.texture(.rgba16Float, grid.width, grid.height, shared: true, target: false),
                              ripples: try gpu.texture(.r16Float, WaterSimulation.width, WaterSimulation.height, shared: true, target: false)))
        }
    }

    // MARK: Surface maps

    private func projection(near n: Float, far f: Float) -> simd_float4x4 {
        let cam = configuration.camera, b = cam.basis(aspect: aspect)
        let r = simd_normalize(b.right), u = simd_normalize(b.up), e = cam.position, z = b.forward
        let view = simd_float4x4(rows: [SIMD4(r, -simd_dot(r, e)), SIMD4(u, -simd_dot(u, e)), SIMD4(z, -simd_dot(z, e)), SIMD4(0, 0, 0, 1)])
        let q = f / (f - n)
        let p = simd_float4x4(rows: [SIMD4(1 / simd_length(b.right), 0, 0, 0), SIMD4(0, 1 / simd_length(b.up), 0, 0), SIMD4(0, 0, q, -q * n), SIMD4(0, 0, 1, 0)])
        return p * view
    }

    private func cameraUniforms(_ w: Int, _ h: Int) -> EnvUniforms {
        var u = EnvUniforms()
        let b = configuration.camera.basis(aspect: aspect)
        u.viewProjection = projection(near: 0.15, far: 4000)
        u.eye = SIMD4(configuration.camera.position, 0)
        u.right = SIMD4(b.right, Float(h) / (2 * simd_length(b.up)))
        u.up = SIMD4(b.up, 0); u.forward = SIMD4(b.forward, 0)
        u.size = SIMD4(Float(w), Float(h), 1 / Float(w), 1 / Float(h))
        u.map = SIMD4(Float(mapSize.w), Float(mapSize.h), 1 / Float(mapSize.w), 1 / Float(mapSize.h))
        return u
    }

    private func pass(_ colors: [(MTLTexture, MTLLoadAction)], depth: MTLTexture? = nil, keepDepth: Bool = false) -> MTLRenderPassDescriptor {
        let p = MTLRenderPassDescriptor()
        for (i, c) in colors.enumerated() {
            p.colorAttachments[i].texture = c.0; p.colorAttachments[i].loadAction = c.1; p.colorAttachments[i].storeAction = .store
            p.colorAttachments[i].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        if let d = depth { p.depthAttachment.texture = d; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = keepDepth ? .store : .dontCare; p.depthAttachment.clearDepth = 1 }
        return p
    }

    private func bake(_ m: SceneModel, _ grid: GridSize) throws {
        // Millions of triangles go through here once. An own queue, used one pass at a time,
        // lets the driver give its working memory back afterwards.
        guard let queue = gpu.device.makeCommandQueue(maxCommandBufferCount: 2) else { throw RendererError.noDevice }
        struct Drawn { var mesh: Mesh; var instances: MTLBuffer; var n: Int; var plant: Bool; var leaves: Bool }
        let drawn = try m.batches.map { b in
            Drawn(mesh: Mesh(vertices: try gpu.buffer(b.mesh.vertices), indices: try gpu.buffer(b.mesh.indices), count: b.mesh.indices.count), instances: try gpu.buffer(b.instances), n: b.instances.count, plant: b.isPlant,
                  leaves: b.isPlant)
        }
        func draw(_ e: MTLRenderCommandEncoder, _ d: Drawn) {
            e.setVertexBuffer(d.mesh.vertices, offset: 0, index: 0); e.setVertexBuffer(d.instances, offset: 0, index: 1)
            e.drawIndexedPrimitives(type: .triangle, indexCount: d.mesh.count, indexType: .uint32, indexBuffer: d.mesh.indices, indexBufferOffset: 0, instanceCount: d.n)
        }
        func command() throws -> MTLCommandBuffer { guard let c = queue.makeCommandBuffer() else { throw RendererError.noDevice }; return c }
        func encoder(_ c: MTLCommandBuffer, _ p: MTLRenderPassDescriptor) throws -> MTLRenderCommandEncoder { guard let e = c.makeRenderCommandEncoder(descriptor: p) else { throw RendererError.noDevice }; return e }
        let (w, h) = mapSize
        var u = cameraUniforms(w, h)
        let z = try gpu.texture(.depth32Float, w, h)
        var skyAccumulation: [MTLTexture] = []
        func layer() throws -> Layer {
            Layer(albedo: try gpu.texture(.rgba8Unorm_srgb, w, h, compress: true), geometry: try gpu.texture(.rgba16Float, w, h), extra: try gpu.texture(.rg8Unorm, w, h),
                  shadow: try gpu.texture(.rgba8Unorm, w, h, compress: true), sky: try gpu.texture(.rg8Unorm, w, h))
        }
        solid = try layer(); plant = try layer()
        var cb = try command()
        for (l, isPlant) in [(solid!, false), (plant!, true)] {
            let e = try encoder(cb, pass([(l.albedo, .clear), (l.geometry, .clear), (l.extra, .clear)], depth: z))
            e.setRenderPipelineState(gpu.maps); e.setDepthStencilState(gpu.depthWrite)
            var vp = u.viewProjection
            e.setVertexBytes(&vp, length: 64, index: 2); e.setFragmentBytes(&u, length: MemoryLayout<EnvUniforms>.stride, index: 0)
            for d in drawn where d.plant == isPlant { draw(e, d) }
            e.endEncoding()
            let s = try gpu.texture(.rg16Float, w, h)
            skyAccumulation.append(s)
            for t in [s, l.shadow] { try encoder(cb, pass([(t, .clear)])).endEncoding() }
        }
        cb.commit()

        // Light from the whole sky, one shadow map per direction: this is what gives the
        // scenes their soft contact shadows. Four more directions follow sun and moon.
        let shadow = try gpu.texture(.depth32Float, budget.shadowSize, budget.shadowSize)
        var lights: [BakeLight] = []
        func light(_ d: V3, weight: Float, mode: Float, soft: Float, radius: Float) {
            let c = m.shadowCenter, r = radius
            let x = simd_normalize(simd_cross(abs(d.y) > 0.98 ? v3(0, 0, 1) : v3(0, 1, 0), d)), y = simd_cross(d, x)
            // Snapped so that nothing depends on the exact centre.
            let mat = simd_float4x4(rows: [SIMD4(x / r, -simd_dot(x, c) / r), SIMD4(y / r, -simd_dot(y, c) / r), SIMD4(-d / (r * 4), simd_dot(d, c) / (r * 4) + 0.5), SIMD4(0, 0, 0, 1)])
            lights.append(BakeLight(matrix: mat, direction: SIMD4(d, 0), info: SIMD4(weight, mode, 0.0006, soft)))
        }
        let n = budget.skyDirections
        for i in 0..<n {
            let f = (Float(i) + 0.5) / Float(n), y = sqrt(1 - f * 0.985), r = sqrt(max(0, 1 - y * y)), g = Float(i) * 2.399963
            light(v3(cos(g) * r, y, sin(g) * r), weight: 1.75 / Float(n), mode: 1, soft: 0, radius: m.shadowRadius)
        }
        light(simd_normalize(v3(0.05, 1, 0.03)), weight: 1, mode: 2, soft: 0.0045, radius: m.shadowRadius)
        for s in LightArc.samples { light(configuration.arc.direction(s), weight: 1, mode: 0, soft: 0.0016, radius: m.shadowRadius) }
        for (i, l) in lights.enumerated() {
            cb = try command()
            var l = l
            let e = try encoder(cb, pass([], depth: shadow, keepDepth: true))
            e.setDepthStencilState(gpu.depthWrite); e.setDepthBias(1.5, slopeScale: 2, clamp: 0.01); e.setDepthClipMode(.clamp)
            e.setVertexBytes(&l.matrix, length: 64, index: 2)
            for d in drawn { e.setRenderPipelineState(d.leaves ? gpu.shadowLeaf : gpu.shadow); draw(e, d) }
            e.endEncoding()
            let k = i - n - 1
            for (j, layer) in [solid!, plant!].enumerated() {
                let e = try encoder(cb, pass([(k >= 0 ? layer.shadow : skyAccumulation[j], .load)]))
                e.setRenderPipelineState(k >= 0 ? gpu.key : gpu.sky)
                var q = l
                if k >= 0 { q.info.x = Float(k) }
                e.setFragmentBytes(&u, length: MemoryLayout<EnvUniforms>.stride, index: 0); e.setFragmentBytes(&q, length: MemoryLayout<BakeLight>.stride, index: 1)
                e.setFragmentTexture(layer.geometry, index: 0); e.setFragmentTexture(shadow, index: 1)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
            }
            cb.commit(); cb.waitUntilCompleted()
        }
        cb = try command()
        for (j, layer) in [solid!, plant!].enumerated() {
            let e = try encoder(cb, pass([(layer.sky, .dontCare)]))
            e.setRenderPipelineState(gpu.pack); e.setFragmentTexture(skyAccumulation[j], index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        }

        // One value per simulation cell, read back for the CPU side.
        var read: [(MTLBuffer, MTLBuffer)] = []
        let row = grid.width * 16
        for (j, layer) in [solid!, plant!].enumerated() {
            let a = try gpu.texture(.rgba32Float, grid.width, grid.height), b = try gpu.texture(.rgba32Float, grid.width, grid.height)
            let e = try encoder(cb, pass([(a, .clear), (b, .clear)]))
            var cell = SIMD4<Float>(1 / Float(grid.width), 1 / Float(grid.height), j == 1 ? 1 : 0, 0)
            e.setRenderPipelineState(gpu.analysis); e.setFragmentBytes(&u, length: MemoryLayout<EnvUniforms>.stride, index: 0); e.setFragmentBytes(&cell, length: 16, index: 1)
            e.setFragmentTexture(layer.geometry, index: 0); e.setFragmentTexture(layer.sky, index: 1); e.setFragmentTexture(layer.extra, index: 2)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
            guard let p = gpu.device.makeBuffer(length: row * grid.height, options: .storageModeShared), let q = gpu.device.makeBuffer(length: row * grid.height, options: .storageModeShared),
                  let blit = cb.makeBlitCommandEncoder() else { throw RendererError.noDevice }
            for (t, o) in [(a, p), (b, q)] {
                blit.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: grid.width, height: grid.height, depth: 1), to: o, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * grid.height)
            }
            blit.endEncoding()
            read.append((p, q))
        }
        cb.commit(); cb.waitUntilCompleted()
        if let e = cb.error { throw RendererError.shader(e.localizedDescription) }
        analyse(read, grid)
    }

    private func analyse(_ read: [(MTLBuffer, MTLBuffer)], _ grid: GridSize) {
        let n = grid.count
        func p(_ b: MTLBuffer) -> UnsafeMutablePointer<SIMD4<Float>> { b.contents().bindMemory(to: SIMD4<Float>.self, capacity: n) }
        let sp = p(read[0].0), ss = p(read[0].1), pp = p(read[1].0), ps = p(read[1].1)
        var a = SceneAnalysis(size: grid, depth: DepthMap(count: n), mask: ObjectMask(count: n), detail: .init(repeating: 0, count: n))
        for i in 0..<n {
            let isPlant = ps[i].z > 0 && (ss[i].z <= 0 || ps[i].z < ss[i].z)
            let q = isPlant ? pp[i] : sp[i], s = isPlant ? ps[i] : ss[i]
            guard s.z > 0 else { continue }
            let id = Int(q.w.rounded())
            a.depth.position[i] = v3(q.x, q.y, q.z); a.depth.up[i] = s.x; a.depth.open[i] = s.y; a.depth.depth[i] = s.z
            a.mask.object[i] = UInt8(id & 127); a.mask.material[i] = UInt8(id >> 7); a.mask.plant[i] = isPlant; a.detail[i] = s.w
        }
        analysis = a
        // Plant motion map: flexibility, object, depth, spread a little beyond the silhouettes
        // so that branches can move outwards as well.
        var m = (0..<n).map { ps[$0].z > 0 ? SIMD4(ps[$0].w, Float(Int(pp[$0].w.rounded()) & 127), ps[$0].z, 1) : SIMD4<Float>.zero }
        for _ in 0..<4 {
            let old = m
            for y in 0..<grid.height { for x in 0..<grid.width where old[y * grid.width + x].w == 0 {
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where x + dx >= 0 && x + dx < grid.width && y + dy >= 0 && y + dy < grid.height && old[(y + dy) * grid.width + x + dx].w > 0 {
                    m[y * grid.width + x] = old[(y + dy) * grid.width + x + dx]; break
                }
            } }
        }
        let packed = m.map { SIMD4<UInt16>(HalfFloat.pack($0.x), HalfFloat.pack($0.y), HalfFloat.pack($0.z), HalfFloat.pack($0.w)) }
        packed.withUnsafeBytes { motionMap.replace(region: MTLRegionMake2D(0, 0, grid.width, grid.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: grid.width * 8) }
    }

    // MARK: Frames

    private func resize(_ w: Int, _ h: Int) throws {
        guard outputSize != (w, h) else { return }
        outputSize = (w, h)
        // Clouds and aurora are soft; stars and the moon are drawn sharply elsewhere.
        let skyWidth = min(w / 2, 800)
        hdr = try gpu.texture(EnvironmentGPU.hdr, w, h); depth = try gpu.texture(.r16Float, w, h); half = try gpu.texture(.rgba16Float, skyWidth, skyWidth * h / max(1, w))
        quarterA = try gpu.texture(EnvironmentGPU.hdr, w / 4, h / 4); quarterB = try gpu.texture(EnvironmentGPU.hdr, w / 4, h / 4)
        smallA = try gpu.texture(EnvironmentGPU.hdr, w / 16, h / 16); smallB = try gpu.texture(EnvironmentGPU.hdr, w / 16, h / 16)
        shaft = try gpu.texture(EnvironmentGPU.hdr, w / 4, h / 4)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = gpu.device.supportsFamily(.apple1) ? .memoryless : .private
        zBuffer = gpu.device.makeTexture(descriptor: d)
    }

    func uniforms(_ e: EnvironmentEngine, _ w: Int, _ h: Int) -> EnvUniforms {
        var u = cameraUniforms(w, h)
        let c = configuration, l = e.lighting, a = e.weather.air
        let fog = FogSystem.evaluate(a, snowfall: e.weather.snowfall, hour: e.clock.hour, base: c.fog)
        u.eye.w = e.time.truncatingRemainder(dividingBy: 7200); u.forward.w = Float(SceneCatalog.ids.firstIndex(of: c.id) ?? 0); u.up.w = e.model.waterLevel
        let sun = DayNightCycle.sunProgress(e.clock.hour), moon = DayNightCycle.moonProgress(e.clock.hour)
        u.sunDirection = SIMD4(c.arc.direction(sun), l.sunPower); u.sunColor = SIMD4(l.sun, sun > 0 && sun < 1 ? 1 - a.cloud * 0.9 : 0); u.sunShadow = c.arc.weights(sun)
        u.moonDirection = SIMD4(c.arc.direction(moon), l.moonPower); u.moonColor = SIMD4(l.moon, 1); u.moonShadow = c.arc.weights(moon)
        u.skyTop = SIMD4(l.skyTop, l.stars); u.skyHorizon = SIMD4(l.horizon, a.cloud); u.ambient = SIMD4(l.ambient, l.ambientPower)
        u.fogColor = SIMD4(simd_mix(l.horizon, l.ambient, V3(repeating: 0.35)), fog.density)
        u.wind = SIMD4(e.wind.velocity, e.wind.gust, e.wind.travelled, e.wind.turbulence)
        u.atmosphere = SIMD4(c.aurora * l.stars, e.weather.snowfall, fog.mist, 0.4 + 1.6 * e.weather.sparkle)
        u.pointer = SIMD4(e.pointer.x, e.pointer.y, e.pointerStrength, Float(e.hovered))
        u.grade = SIMD4(l.exposure * c.exposure, c.saturation, c.vignette, c.warmth)
        u.meteor = e.meteor
        u.quality = SIMD4(budget.reflectionSteps, Float(min(Self.lightLimit, e.lights.count)), budget.snowSteps, c.shafts * (1 - a.cloud * 0.5) * (budget.reflectionSteps > 11 ? 1 : 0))
        return u
    }

    /// - Parameter opacity: below 1 while crossfading; the target's content shows through.
    func encode(_ e: EnvironmentEngine, to target: MTLTexture, load: MTLLoadAction = .clear, opacity: Float = 1, into cb: MTLCommandBuffer) throws {
        let w = target.width, h = target.height
        try resize(w, h)
        slot = (slot + 1) % slots.count
        upload(e)
        let s = slots[slot]
        var u = uniforms(e, w, h)
        func full(_ colors: [(MTLTexture, MTLLoadAction)], _ p: MTLRenderPipelineState, _ textures: [MTLTexture], _ more: (MTLRenderCommandEncoder) -> Void = { _ in }) {
            guard let q = cb.makeRenderCommandEncoder(descriptor: pass(colors)) else { return }
            q.setRenderPipelineState(p)
            q.setFragmentBytes(&u, length: MemoryLayout<EnvUniforms>.stride, index: 0)
            for (i, t) in textures.enumerated() { q.setFragmentTexture(t, index: i) }
            more(q)
            q.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); q.endEncoding()
        }

        // The lit layers are kept until something they show has changed.
        let key = SIMD8<Float>(u.sunDirection.w, u.moonDirection.w, u.sunDirection.x, u.moonDirection.x, u.ambient.x, u.skyTop.z, 0, 0)
        let elapsed = e.time - lastRelight, light = (0..<8).contains { abs(key[$0] - lastLightKey[$0]) > 0.004 }
        if elapsed >= budget.relight || elapsed < 0 || (e.isTouched && relitState != e.snow.revision) || relights == 0 || (light && elapsed > 0.1) {
            lastRelight = e.time; relitState = e.snow.revision; lastLightKey = key; relights += 1
            let bind: (MTLRenderCommandEncoder) -> Void = { $0.setFragmentBuffer(s.lights, offset: 0, index: 1) }
            // Sized to the maps, not to the output.
            let keep = u.size, focal = u.right.w
            u.size = u.map; u.right.w = focal * u.map.y / keep.y
            full([(litBase, .dontCare), (litGlow, .dontCare)], gpu.lit, [solid.albedo, solid.geometry, solid.extra, solid.shadow, solid.sky, s.state], bind)
            full([(litPlants, .dontCare)], gpu.litPlant, [plant.albedo, plant.geometry, plant.extra, plant.shadow, plant.sky, s.state], bind)
            u.size = keep; u.right.w = focal
        }
        full([(half, .dontCare)], gpu.skyColor, [])
        full([(hdr, .dontCare), (depth, .dontCare)], gpu.frame, [litBase, litGlow, solid.geometry, litPlants, plant.geometry, motionMap, half, s.state, solid.albedo, solid.extra, s.ripples]) {
            $0.setFragmentBuffer(s.lights, offset: 0, index: 1); $0.setFragmentBuffer(s.motion, offset: 0, index: 2); $0.setFragmentBuffer(s.lamps, offset: 0, index: 3)
        }
        life(e, s, &u, cb)
        // Glow around lamps and light shafts.
        full([(quarterA, .dontCare)], gpu.bright, [hdr])
        func blur(_ a: MTLTexture, _ b: MTLTexture) {
            for (from, to, axis) in [(a, b, V2(1 / Float(a.width), 0)), (b, a, V2(0, 1 / Float(a.height)))] {
                var d = axis
                full([(to, .dontCare)], gpu.blur, [from]) { $0.setFragmentBytes(&d, length: 8, index: 0) }
            }
        }
        blur(quarterA, quarterB)
        var none = V2.zero
        full([(smallA, .dontCare)], gpu.blur, [quarterA]) { $0.setFragmentBytes(&none, length: 8, index: 0) }
        blur(smallA, smallB); blur(smallA, smallB)
        if u.quality.w > 0, u.sunDirection.w > 0.05 { full([(shaft, .dontCare)], gpu.shafts, [depth, hdr]) } else { clear(shaft, cb) }
        var o = opacity
        full([(target, load)], gpu.finish, [hdr, quarterA, smallA, shaft]) { $0.setFragmentBytes(&o, length: 4, index: 1) }
    }

    private func clear(_ t: MTLTexture, _ cb: MTLCommandBuffer) { cb.makeRenderCommandEncoder(descriptor: pass([(t, .clear)]))?.endEncoding() }

    private func life(_ e: EnvironmentEngine, _ s: Slot, _ u: inout EnvUniforms, _ cb: MTLCommandBuffer) {
        guard let q = cb.makeRenderCommandEncoder(descriptor: pass([(hdr, .load)], depth: zBuffer)) else { return }
        let size = MemoryLayout<EnvUniforms>.stride
        q.setFragmentBytes(&u, length: size, index: 0); q.setFragmentBuffer(s.lights, offset: 0, index: 1); q.setFragmentTexture(depth, index: 0)
        // Movers are grouped by mesh into one instanced draw each.
        let out = s.movers.contents().bindMemory(to: MeshInstance.self, capacity: max(1, e.movers.count))
        var n = 0
        q.setRenderPipelineState(gpu.moving); q.setDepthStencilState(gpu.depthWrite); q.setVertexBytes(&u, length: size, index: 2); q.setVertexBuffer(s.movers, offset: 0, index: 1)
        for (k, mesh) in movingMeshes.enumerated() {
            let first = n
            for m in e.movers where m.mesh == k && m.visible {
                out[n] = MeshInstance(transform: m.transform, tint: m.tint, data: SIMD4(m.flap, m.snow, m.glow, Float(k)))
                n += 1
            }
            guard n > first else { continue }
            q.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
            q.setVertexBufferOffset(first * MemoryLayout<MeshInstance>.stride, index: 1)
            q.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint32, indexBuffer: mesh.indices, indexBufferOffset: 0, instanceCount: n - first)
        }
        q.setDepthStencilState(gpu.depthOff)
        q.setVertexBytes(&u, length: size, index: 0); q.setVertexBuffer(s.lights, offset: 0, index: 1)
        let p = s.particles.contents().bindMemory(to: EnvParticleInstance.self, capacity: EnvironmentParticles.limit)
        let count = e.particles.write(to: p, limit: EnvironmentParticles.limit, eye: configuration.camera.position, forward: configuration.camera.forward)
        if count > 0 {
            q.setRenderPipelineState(gpu.particles); q.setVertexBuffer(s.particles, offset: 0, index: 2)
            q.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        let flakes = Int(Float(budget.flakes) * min(1, e.weather.snowfall / 2.4))
        if flakes > 0 {
            q.setRenderPipelineState(gpu.falling)
            q.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: flakes)
        }
        q.endEncoding()
    }

    private func upload(_ e: EnvironmentEngine) {
        let s = slots[slot]
        e.vegetation.motion.withUnsafeBytes { s.motion.contents().copyMemory(from: $0.baseAddress!, byteCount: 128 * 16) }
        e.lightTable.withUnsafeBytes { s.lamps.contents().copyMemory(from: $0.baseAddress!, byteCount: 128 * 256) }
        let l = s.lights.contents().bindMemory(to: SIMD4<Float>.self, capacity: Self.lightLimit * 2)
        for (i, x) in e.lights.prefix(Self.lightLimit).enumerated() { l[i * 2] = x.0; l[i * 2 + 1] = x.1 }
        if s.stateRevision != e.snow.revision {
            let n = e.analysis.size.count
            var data = [UInt16](repeating: 0, count: n * 4)
            for i in 0..<n {
                data[i * 4] = HalfFloat.pack(e.snow.snow[i]); data[i * 4 + 1] = HalfFloat.pack(e.snow.wet[i]); data[i * 4 + 2] = HalfFloat.pack(e.snow.frozen[i])
            }
            data.withUnsafeBytes { s.state.replace(region: MTLRegionMake2D(0, 0, e.analysis.size.width, e.analysis.size.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: e.analysis.size.width * 8) }
            slots[slot].stateRevision = e.snow.revision
        }
        if s.rippleRevision != e.water.revision {
            let data = e.water.level.map(HalfFloat.pack)
            data.withUnsafeBytes { s.ripples.replace(region: MTLRegionMake2D(0, 0, WaterSimulation.width, WaterSimulation.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: WaterSimulation.width * 2) }
            slots[slot].rippleRevision = e.water.revision
        }
    }

    /// Bytes of GPU memory in this wallpaper's textures.
    var memory: Int {
        var t: [MTLTexture?] = [litBase, litGlow, litPlants, motionMap, hdr, depth, half, quarterA, quarterB, smallA, smallB, shaft]
        for l in [solid!, plant!] { t += [l.albedo, l.geometry, l.extra, l.shadow, l.sky] }
        return t.compactMap { $0?.allocatedSize }.reduce(0, +)
    }
}

/// Half floats without `Float16`, which Intel Macs lack.
enum HalfFloat {
    @inline(__always) static func pack(_ f: Float) -> UInt16 {
        let b = f.bitPattern, s = UInt16(truncatingIfNeeded: (b >> 16) & 0x8000), e = Int((b >> 23) & 255) - 112
        if e <= 0 { return s }
        if e >= 31 { return s | 0x7BFF }
        return s | UInt16(e << 10) | UInt16(truncatingIfNeeded: (b >> 13) & 0x3FF)
    }
}
