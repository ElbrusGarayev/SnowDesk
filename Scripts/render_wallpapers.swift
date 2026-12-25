// Renders wallpapers off screen with the application's own code.
//   Scripts/wallpapers.sh view <id> <out.png> [key=value …]   one picture
//   Scripts/wallpapers.sh previews                            gallery images in Resources
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import simd

@main enum Tool {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let bundle = Bundle(path: args[0]), let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { fatalError("no bundle or GPU") }
        let gpu = try EnvironmentGPU(device: device, queue: queue, bundle: bundle)
        if args[1] == "previews" { for id in args.count > 2 ? Array(args[2...]) : SceneCatalog.ids { try previews(gpu, bundle, id, resources: args[0] + "/Wallpapers") } } else { try view(gpu, bundle, args[2], args[3], Array(args.dropFirst(4))) }
    }

    static func load(_ gpu: EnvironmentGPU, _ bundle: Bundle, _ id: String, width: Int, aspect: Float, budget: WallpaperQuality.Budget) throws -> (WallpaperRenderer, EnvironmentEngine) {
        let scene = SceneCatalog.make(id)!, c = try SceneConfiguration.load(id, bundle: bundle), m = SceneModel()
        let t0 = Date(); scene.build(m); let t1 = Date()
        let r = try WallpaperRenderer(gpu: gpu, model: m, configuration: c, aspect: aspect, pixelWidth: width, budget: budget)
        let e = EnvironmentEngine(scene: scene, configuration: c, model: m, analysis: r.analysis, aspect: aspect)
        print(String(format: "%@: geometry %.2fs, maps %.2fs, %.0f MB, %d k triangles, %d objects", id, t1.timeIntervalSince(t0), Date().timeIntervalSince(t1), Double(r.memory) / 1e6, m.batches.reduce(0) { $0 + $1.mesh.indices.count / 3 * $1.instances.count } / 1000, m.objects.count))
        return (r, e)
    }

    static func footprint() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.phys_footprint) / 1_048_576
    }

    static func target(_ gpu: EnvironmentGPU, _ w: Int, _ h: Int) throws -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: EnvironmentGPU.output, width: w, height: h, mipmapped: false)
        t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        return gpu.device.makeTexture(descriptor: t)!
    }
    @discardableResult static func draw(_ r: WallpaperRenderer, _ e: EnvironmentEngine, _ t: MTLTexture) throws -> Double {
        let cb = r.gpu.queue.makeCommandBuffer()!
        try r.encode(e, to: t, into: cb); cb.commit(); cb.waitUntilCompleted()
        if let x = cb.error { throw x }
        return (cb.gpuEndTime - cb.gpuStartTime) * 1000
    }
    static func image(_ t: MTLTexture) -> CGImage {
        var d = [UInt8](repeating: 0, count: t.width * t.height * 4)
        t.getBytes(&d, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
        let p = CGDataProvider(data: Data(d) as CFData)!
        return CGImage(width: t.width, height: t.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: t.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
    static func write(_ i: CGImage, _ path: String, quality: Double = 0.9) {
        let u = URL(fileURLWithPath: path), png = path.hasSuffix("png")
        let d = CGImageDestinationCreateWithURL(u as CFURL, (png ? UTType.png : UTType.jpeg).identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary); CGImageDestinationFinalize(d)
    }

    static func shared(_ k: EnvironmentWeather) -> SharedWeather {
        var w = SharedWeather()
        let v = k.values ?? EnvironmentWeather.gentleSnow.values!
        w.air = v.air; w.snowfall = v.density; w.turbulence = v.turbulence
        w.wind = V2(v.strength * 32, 0); w.gust = v.gustIntensity * 0.3
        return w
    }

    static func view(_ gpu: EnvironmentGPU, _ bundle: Bundle, _ id: String, _ out: String, _ options: [String]) throws {
        var o: [String: String] = [:]
        for x in options { let p = x.split(separator: "="); o[String(p[0])] = String(p[1]) }
        let w = Int(o["w"] ?? "1512")!, aspect = Float(o["aspect"] ?? "1.54")!, h = Int(Float(w) / aspect), q = WallpaperQuality(rawValue: o["q"] ?? "ultra")!
        let (r, e) = try load(gpu, bundle, id, width: Int(o["map"] ?? "\(w * 2)")!, aspect: aspect, budget: q.budget)
        var ts = TimeSettings()
        if let x = o["hour"] { ts.mode = .fixed; ts.fixedHour = Float(x)! }
        var sw = shared(o["weather"].flatMap(EnvironmentWeather.init) ?? e.configuration.weather)
        if let x = o["wind"] { sw.wind.x = Float(x)! }
        if o["clean"] != nil { e.snow.clearAll() }
        if o["memory"] != nil { for i in 0..<4 { print(String(format: "memory after %d s: %.0f MB, Metal %.0f MB", i, footprint(), Double(gpu.device.currentAllocatedSize) / 1_048_576)); Thread.sleep(forTimeInterval: 1) } }
        let tools = EnvironmentInteractionManager(engine: e), seconds = Float(o["seconds"] ?? "6")!
        for i in 0..<Int(seconds * 60) {
            if let t = o["tool"], let k = ToolKind(rawValue: t) {
                let a = Float(i) / (seconds * 60), at = V2(Float(o["x"] ?? "0.5")! + (a - 0.5) * Float(o["sweep"] ?? "0.3")!, Float(o["y"] ?? "0.5")!)
                e.isTouched = true
                var s = EnvironmentInteractionManager.ToolStep(kind: k, uv: at)
                s.velocity = V2(Float(o["sweep"] ?? "0.3")! / seconds * aspect, 0); s.aim = simd_normalize(V2(1, 0.5)); s.isDown = true; s.activation = 1; s.power = 0.9
                tools.step(s, dt: 1 / 60)
            }
            e.step(sw, time: ts, dt: 1 / 60)
        }
        let t = try target(gpu, w, h)
        for _ in 0..<2 { try draw(r, e, t) }
        write(image(t), out)
        var ms: [Double] = [], cpu = 0.0
        for i in 0..<120 {
            e.isTouched = o["tool"] != nil
            let t0 = Date(); e.step(sw, time: ts, dt: 1 / 60); cpu += Date().timeIntervalSince(t0)
            if i < 24 { ms.append(try draw(r, e, t)) }
        }
        print(String(format: "simulation: %.2f ms per frame at 60 fps (CPU)", cpu * 1000 / 120))
        if let x = o["loop"] {      // steady 30 fps for a profiler
            let end = Date().addingTimeInterval(Double(x)!), c0 = clock(), t0 = Date()
            var n = 0
            while Date() < end {
                let next = Date().addingTimeInterval(1 / 30)
                e.isTouched = false; e.step(sw, time: ts, dt: 1 / 30)
                let cb = gpu.queue.makeCommandBuffer()!
                try r.encode(e, to: t, into: cb); cb.commit(); n += 1
                Thread.sleep(until: next)
            }
            print(String(format: "steady: %.1f %% CPU at %.0f fps", Double(clock() - c0) / Double(CLOCKS_PER_SEC) / Date().timeIntervalSince(t0) * 100, Double(n) / Date().timeIntervalSince(t0)))
        }
        ms.sort()
        if o["memory"] != nil { print(String(format: "memory while drawing: %.0f MB, Metal %.0f MB", footprint(), Double(gpu.device.currentAllocatedSize) / 1_048_576)) }
        print(String(format: "frame %dx%d: median %.2f ms, worst %.2f ms (GPU)", w, h, ms[12], ms[23]))
    }

    /// `preview.jpg` for the cards and `motion.jpg`, a strip of small frames played on hover.
    static func previews(_ gpu: EnvironmentGPU, _ bundle: Bundle, _ id: String, resources: String) throws {
        let (r, e) = try load(gpu, bundle, id, width: 2560, aspect: 1.6, budget: WallpaperQuality.ultra.budget), w = shared(e.configuration.weather)
        for _ in 0..<(60 * 9) { e.step(w, time: TimeSettings(), dt: 1 / 60) }
        let t = try target(gpu, 1600, 1000), s = try target(gpu, 480, 300)
        for _ in 0..<2 { try draw(r, e, t) }
        write(image(t), "\(resources)/\(id)/preview.jpg", quality: 0.86)
        let strip = CGContext(data: nil, width: 480 * 4, height: 300 * 6, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for f in 0..<24 {
            for _ in 0..<5 { e.step(w, time: TimeSettings(), dt: 1 / 60) }
            try draw(r, e, s)
            strip.draw(image(s), in: CGRect(x: f % 4 * 480, y: (5 - f / 4) * 300, width: 480, height: 300))
        }
        write(strip.makeImage()!, "\(resources)/\(id)/motion.jpg", quality: 0.72)
    }
}
