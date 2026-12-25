// Renders the promotional video off screen with the application's own simulation and renderers.
//   Scripts/make_video.sh                 both languages into video/
//   Scripts/make_video.sh sheet out.png   sixteen frames on one sheet, for a quick look
// Nothing on the real screen is recorded; the windows in the picture are drawn here.
import AppKit
import AVFoundation
import Metal
import simd

let W = 1920, H = 1080, FPS = 60, S: CGFloat = 1.5
let desk = CGRect(x: 0, y: 0, width: 1280, height: 720)
let display = DisplayInfo(id: 1, uuid: "video", name: "Video", frame: desk, scale: 2, menuBarBottom: 26)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let langs = ["az", "en"]
typealias Text2 = [String]      // one per language

func ramp(_ t: Double, _ a: Double, _ b: Double) -> CGFloat { let x = min(1, max(0, (t - a) / (b - a))); return CGFloat(x * x * (3 - 2 * x)) }
func pulse(_ t: Double, _ a: Double, _ b: Double, _ f: Double = 0.45) -> CGFloat { ramp(t, a, a + f) * (1 - ramp(t, b - f, b)) }

final class GPU {
    let snow: MetalRenderer, scenes: EnvironmentGPU, bundle: Bundle
    init(_ path: String) throws { bundle = Bundle(path: path)!; snow = try MetalRenderer(bundle: bundle); scenes = try EnvironmentGPU(device: snow.device, queue: snow.queue, bundle: bundle) }
    func target() -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
        t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        return snow.device.makeTexture(descriptor: t)!
    }
}
func image(_ t: MTLTexture, alpha: Bool) -> CGImage {
    var d = Data(count: W * H * 4)
    d.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0) }
    let i: CGImageAlphaInfo = alpha ? .premultipliedFirst : .noneSkipFirst
    return CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: i.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                   provider: CGDataProvider(data: d as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}
func canvas() -> CGContext {
    CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
}
let whole = CGRect(x: 0, y: 0, width: W, height: H)

/// A wallpaper with desktop snow in front of it.
final class World {
    let gpu: GPU, r: WallpaperRenderer, e: EnvironmentEngine, engine = SimulationEngine(), tools: ToolManager
    let back: MTLTexture, front: MTLTexture, buffers: MetalRenderer.FrameBuffers
    var time = TimeSettings(), weather = SharedWeather(), windows: CGImage?, windowAlpha: CGFloat = 0

    init(_ gpu: GPU, _ id: String, snow density: Float = 1.1, warm: Double = 9, change: (inout AppSettings) -> Void = { _ in }) throws {
        self.gpu = gpu
        let scene = SceneCatalog.make(id)!, c = try SceneConfiguration.load(id, bundle: gpu.bundle), m = SceneModel(), a = Float(W) / Float(H)
        scene.build(m)
        r = try WallpaperRenderer(gpu: gpu.scenes, model: m, configuration: c, aspect: a, pixelWidth: 3072, budget: WallpaperQuality.ultra.budget)
        e = EnvironmentEngine(scene: scene, configuration: c, model: m, analysis: r.analysis, aspect: a)
        back = gpu.target(); front = gpu.target(); buffers = MetalRenderer.FrameBuffers(gpu.snow.device, instances: 9500)!
        tools = ToolManager(engine: engine)
        var s = AppSettings(); s.snowfall.density = density; s.snowfall.flakeSize = 1.05; s.general.santa = false; change(&s)
        engine.apply(s, immediately: true); engine.displays = [display]
        let v = c.weather.values ?? EnvironmentWeather.gentleSnow.values!
        weather.air = v.air; weather.snowfall = v.density; weather.turbulence = v.turbulence; weather.gust = 0.15
        for _ in 0..<Int(warm * 30) { step(1 / 30) }
    }
    func step(_ dt: Float) {
        engine.step(dt)
        weather.wind = engine.wind.velocity
        e.step(weather, time: time, dt: dt)
    }
    func place(_ list: [WindowSnapshot], floor: Bool) { engine.registry.reconcile(CollisionSurfaceBuilder(displays: [display], useFloor: floor).build(list), now: engine.time, emitter: engine.emitter) }

    func draw(_ c: CGContext, alpha: CGFloat) throws {
        let cb = gpu.snow.queue.makeCommandBuffer()!
        try r.encode(e, to: back, into: cb)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = front; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let v = tools.tool.map { ToolVisual(kind: $0.kind, state: tools.state, readout: $0.readout, opacity: 1, showRadius: false) }
        gpu.snow.encode(RenderScene(engine: engine, alpha: 1, tool: v), view: desk, pixelsPerPoint: S, pass: pass, buffers: buffers, into: cb)
        cb.commit(); cb.waitUntilCompleted()
        if let x = cb.error { throw x }
        c.saveGState(); c.setAlpha(alpha); c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.draw(image(back, alpha: false), in: whole)
        if let windows, windowAlpha > 0 { c.saveGState(); c.setAlpha(windowAlpha); c.draw(windows, in: whole); c.restoreGState() }
        c.draw(image(front, alpha: true), in: whole)
        c.endTransparencyLayer(); c.restoreGState()
    }
}

// MARK: Drawn windows

let mockWindows: [WindowSnapshot] = [(1, 130.0, 236.0, 560.0, 330.0), (2, 610, 156, 540, 350)].map { WindowSnapshot(id: CGWindowID($0.0), pid: pid_t(100 + $0.0), owner: "Window", frame: CGRect(x: $0.1, y: $0.2, width: $0.3, height: $0.4)) }

func drawWindows() -> CGImage {
    let c = canvas()
    c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: S, y: -S)
    func col(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { SpriteArt.color(h, a) }
    func box(_ r: CGRect, _ k: CGFloat, _ f: CGColor) { c.addPath(CGPath(roundedRect: r, cornerWidth: min(k, r.height / 2), cornerHeight: min(k, r.height / 2), transform: nil)); c.setFillColor(f); c.fillPath() }
    for (n, w) in mockWindows.enumerated().reversed() {
        let f = w.frame, dark = n == 1
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -14 * S), blur: 34 * S, color: col(0, 0.5)); box(f, 16, col(dark ? 0x1D2027 : 0xFBFBFD)); c.restoreGState()
        for (i, h) in [UInt32(0xFF5F57), 0xFEBC2E, 0x28C840].enumerated() { box(CGRect(x: f.minX + 18 + CGFloat(i) * 20, y: f.minY + 16, width: 12, height: 12), 6, col(h)) }
        if dark {
            var g = FastRandom(seed: 8); let hues: [UInt32] = [0x7FB4FF, 0xC792EA, 0x9BD88A, 0xF2C879, 0x8A93A6]
            for l in 0..<17 {
                let y = f.minY + 50 + CGFloat(l) * 17; var x = f.minX + 50 + CGFloat([0, 1, 1, 2, 2, 1, 0][l % 7]) * 20
                box(CGRect(x: f.minX + 22, y: y + 1, width: 12, height: 5), 2.5, col(0x4A5060))
                if l % 7 != 6 { for _ in 0..<(2 + g.int(3)) { let k = CGFloat(g.range(26, 92)); box(CGRect(x: x, y: y, width: k, height: 7), 3.5, col(hues[g.int(5)], 0.9)); x += k + 9 } }
            }
        } else {
            box(CGRect(x: f.minX + 96, y: f.minY + 12, width: f.width - 120, height: 20), 10, col(0xECEDF1))
            box(CGRect(x: f.minX + 34, y: f.minY + 58, width: 250, height: 18), 6, col(0x2B2F38))
            let pic = CGRect(x: f.minX + 34, y: f.minY + 94, width: 190, height: 130)
            c.saveGState(); c.addPath(CGPath(roundedRect: pic, cornerWidth: 10, cornerHeight: 10, transform: nil)); c.clip()
            c.drawLinearGradient(CGGradient(colorsSpace: sRGB, colors: [col(0xF7B27A), col(0x8F9BD4)] as CFArray, locations: nil)!, start: pic.origin, end: CGPoint(x: pic.minX, y: pic.maxY), options: [])
            for (x, h, k) in [(CGFloat(40), CGFloat(70), UInt32(0x7C86BC)), (120, 90, 0x6672AB), (175, 60, 0x8791C6)] { c.move(to: CGPoint(x: pic.minX + x - 90, y: pic.maxY)); c.addLine(to: CGPoint(x: pic.minX + x, y: pic.maxY - h)); c.addLine(to: CGPoint(x: pic.minX + x + 90, y: pic.maxY)); c.setFillColor(col(k)); c.fillPath() }
            c.restoreGState()
            for l in 0..<11 { box(CGRect(x: f.minX + (l < 7 ? 246 : 34), y: f.minY + 98 + CGFloat(l) * 19, width: (l < 7 ? 280 : 492) * (l == 6 || l == 10 ? 0.55 : [1, 0.94, 0.98][l % 3]), height: 7), 3.5, col(0xC9CDD6)) }
        }
    }
    return c.makeImage()!
}

// MARK: Words

func font(_ size: CGFloat, _ w: NSFont.Weight) -> NSFont { let f = NSFont.systemFont(ofSize: size, weight: w); return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f }
func write(_ s: String, _ c: CGContext, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .semibold, alpha: CGFloat) {
    guard alpha > 0.004 else { return }
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font(size, weight), .foregroundColor: NSColor.white])), w = CTLineGetTypographicBounds(l, nil, nil, nil)
    c.saveGState(); c.setAlpha(alpha); c.setShadow(offset: CGSize(width: 0, height: -3), blur: 22, color: SpriteArt.color(0x0A1630, 0.9))
    c.beginTransparencyLayer(auxiliaryInfo: nil); c.textPosition = CGPoint(x: (CGFloat(W) - w) / 2, y: y); CTLineDraw(l, c); c.endTransparencyLayer(); c.restoreGState()
}
struct Caption { var from: Double, to: Double, big: Text2, small: Text2 = [] }

// MARK: Story

final class Story {
    static let length = 46.0
    let gpu: GPU
    struct Shot { var from: Double, to: Double; var make: () throws -> World; var update: (World, Double, Float) -> Void }
    var shots: [Shot] = [], live: [Int: World] = [:]
    let captions: [Caption] = [
        Caption(from: 4.6, to: 11.6, big: ["Qar pəncərələrin üstünə yığılır", "Snow settles on your windows"]),
        Caption(from: 12, to: 18.6, big: ["Səkkiz alətlə təmizləyin", "Clean it up with eight tools"]),
        Caption(from: 19.2, to: 21.9, big: ["Winter Kyoto", "Winter Kyoto"], small: ["Beş canlı divar kağızı", "Five living wallpapers"]),
        Caption(from: 22.2, to: 24.9, big: ["Nordic Aurora", "Nordic Aurora"], small: ["Beş canlı divar kağızı", "Five living wallpapers"]),
        Caption(from: 25.2, to: 27.9, big: ["New York Winter", "New York Winter"], small: ["Beş canlı divar kağızı", "Five living wallpapers"]),
        Caption(from: 28.2, to: 30.9, big: ["Frozen Forest", "Frozen Forest"], small: ["Beş canlı divar kağızı", "Five living wallpapers"]),
        Caption(from: 31.4, to: 36.6, big: ["Səhərdən gecəyə", "From dawn to night"]),
        Caption(from: 37.3, to: 41.2, big: ["Arabir qonaq da gəlir", "And now and then, a visitor"])
    ]

    init(_ g: GPU) {
        gpu = g
        let pics = drawWindows()
        // One continuous take: title, windows, tools.
        shots.append(Shot(from: 0, to: 19, make: {
            let w = try World(g, "AlpineCabin", snow: 1.3) { $0.accumulation.maxWindowHeight = 34 }
            w.windows = pics
            return w
        }, update: { w, t, dt in
            w.windowAlpha = ramp(t, 4.2, 5)
            if t >= 4.6, w.engine.registry.surfaces.isEmpty { var s = w.engine.settings; s.accumulation.speed = 75; s.snowfall.density = 3; s.snowfall.dust = 3; w.engine.apply(s); w.place(mockWindows, floor: false) }
            if t >= 11.5, w.engine.settings.accumulation.speed > 2 { var s = w.engine.settings; s.accumulation.speed = 1; s.snowfall.density = 1.2; s.snowfall.dust = 1; w.engine.apply(s) }
            let a = mockWindows[0].frame, b = mockWindows[1].frame
            func work(_ k: ToolKind, _ t0: Double, _ t1: Double, _ from: V2, _ to: V2) {
                guard t >= t0, t < t1 else { return }
                let p = from + (to - from) * Float(ramp(t, t0 + 0.3, t1 - 0.2))
                if w.tools.active != k { w.tools.activate(k, at: from, settings: AppSettings.Tools()); w.tools.power = 0.85; w.tools.pointerDown() }
                w.tools.pointerMoved(to: p)
            }
            work(.leafBlower, 12, 15.1, V2(Float(a.minX) - 10, Float(a.minY) - 22), V2(Float(b.minX) - 40, Float(a.minY) - 22))
            work(.flamethrower, 15.3, 18.5, V2(Float(b.minX) - 30, Float(b.minY) - 30), V2(Float(b.maxX) - 110, Float(b.minY) - 30))
            if (t >= 15.1 && t < 15.3) || t >= 18.5 { w.tools.pointerUp(); w.tools.deactivate() }
        }))
        for (i, id) in ["WinterKyoto", "NordicAurora", "NewYorkWinter", "FrozenForest"].enumerated() {
            shots.append(Shot(from: 18.5 + Double(i) * 3, to: 22 + Double(i) * 3, make: { try World(g, id, snow: 0.7) }, update: { _, _, _ in }))
        }
        shots.append(Shot(from: 30.5, to: 37, make: {
            let w = try World(g, "AlpineCabin", snow: 0.6); w.time.mode = .fixed; w.time.fixedHour = 6.2; w.e.resume(hour: 6.2); return w
        }, update: { w, t, _ in let h = 6.2 + Float(min(1, max(0, (t - 31) / 5.4))) * 15.6; w.time.fixedHour = h; w.e.resume(hour: h) }))
        shots.append(Shot(from: 36.5, to: Story.length, make: {
            let w = try World(g, "NordicAurora", snow: 0.9)
            // A low, level flight from the left leaves the sky to the closing title.
            for seed in 1...4000 as ClosedRange<UInt64> {
                w.engine.santa = SantaSystem(seed: seed); w.engine.santa.launch(on: display)
                let f = w.engine.santa.flight!
                if f.entry == .side, f.facesRight, f.start.y > 330, f.start.y < 400, f.end.y > 200, f.end.y < 290, f.duration < 10.5 { break }
            }
            return w
        }, update: { _, _, _ in }))
    }

    /// Draws the picture at `t`; time must only move forward.
    func frame(_ t: Double, dt: Float, draw: Bool) throws -> CGContext? {
        let c = draw ? canvas() : nil
        for (i, s) in shots.enumerated() {
            if t >= s.to { live[i] = nil; continue }
            guard t >= s.from else { continue }
            if live[i] == nil { live[i] = try s.make() }
            let w = live[i]!
            s.update(w, t, dt); w.step(dt)
            if let c { try w.draw(c, alpha: i == 0 ? 1 : ramp(t, s.from, s.from + 0.5)) }
        }
        return c
    }

    func words(_ base: CGImage, _ t: Double, _ lang: Int) -> CGContext {
        let c = canvas()
        c.draw(base, in: whole)
        let shown = captions.map { pulse(t, $0.from, $0.to) }.max() ?? 0
        if shown > 0 { c.saveGState(); c.setAlpha(shown); c.drawLinearGradient(CGGradient(colorsSpace: sRGB, colors: [SpriteArt.color(0x081226, 0.62), SpriteArt.color(0x081226, 0)] as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 0, y: 330), options: []); c.restoreGState() }
        for k in captions {
            let a = pulse(t, k.from, k.to)
            write(k.big[lang], c, y: 84, size: 60, alpha: a)
            if !k.small.isEmpty { write(k.small[lang], c, y: 164, size: 32, weight: .medium, alpha: a * 0.9) }
        }
        let a = pulse(t, 0.5, 4.2, 0.6), z = ramp(t, 41.6, 42.4)
        write("SnowDesk", c, y: 700, size: 150, weight: .bold, alpha: max(a, z))
        write(["Mac masaüstünüzə qar yağır", "It’s snowing on your Mac desktop"][lang], c, y: 622, size: 46, weight: .medium, alpha: a)
        write(["macOS üçün", "for macOS"][lang], c, y: 622, size: 46, weight: .medium, alpha: z)
        let black = max(1 - ramp(t, 0, 0.6), ramp(t, Story.length - 0.8, Story.length - 0.1))
        if black > 0 { c.setFillColor(SpriteArt.color(0, black)); c.fill(whole) }
        return c
    }
}

// MARK: Sound: an original little tune for music box, with wind and tool noise. No recordings.

func soundtrack() -> [Float] {
    let rate = 44100.0, n = Int(Story.length * rate)
    var l = [Float](repeating: 0, count: n), r = l
    func tone(_ midi: Double, _ at: Double, _ vol: Double, decay: Double, pan: Double, partials: [(Double, Double)]) {
        let f = 440 * pow(2, (midi - 69) / 12), i0 = Int(at * rate)
        for i in 0..<Int(decay * 5 * rate) where i0 + i < n && i0 >= 0 {
            let t = Double(i) / rate; var v = 0.0
            for (m, a) in partials { v += a * sin(2 * .pi * f * m * t) * exp(-t / decay * (0.7 + 0.3 * m)) }
            v *= vol * min(1, t / 0.003)
            l[i0 + i] += Float(v * (1 - pan)); r[i0 + i] += Float(v * (1 + pan))
        }
    }
    let box = [(1.0, 1.0), (3.0, 0.28), (5.4, 0.1)], beat = 60 / 92.0
    // D, Bm, G, A with a stepwise melody, eight bars, varied the second time.
    let chords: [[Double]] = [[50, 57, 62, 66], [47, 54, 62, 66], [43, 55, 59, 62], [45, 57, 61, 64]]
    let tune: [[Double?]] = [[81, nil, 78, 81, 83, nil], [81, 78, 74, nil, 76, 78], [79, nil, 83, 81, 79, nil], [76, 78, 76, nil, 73, nil],
                             [78, nil, 81, 86, 85, nil], [83, 81, 78, nil, 81, 83], [79, 81, 83, nil, 86, nil], [85, 83, 81, nil, 76, nil]]
    var bar = 0
    while Double(bar) * beat * 3 < Story.length - 3 {
        let t0 = 0.6 + Double(bar) * beat * 3, c = chords[bar % 4]
        for (k, m) in c.enumerated() { tone(m, t0 + Double(k) * 0.02, 0.055, decay: 1.3, pan: Double(k) * 0.2 - 0.3, partials: [(1, 1), (2, 0.35)]) }
        for k in 0..<6 { tone(c[1 + (k * 2) % 3] + 12, t0 + Double(k) * beat / 2, 0.028, decay: 0.5, pan: k % 2 == 0 ? -0.4 : 0.4, partials: box) }
        for (k, m) in tune[bar % 8].enumerated() { if let m { tone(m, t0 + Double(k) * beat / 2, 0.095, decay: 0.75, pan: 0.05, partials: box) } }
        bar += 1
    }
    tone(74, Story.length - 2.6, 0.08, decay: 1, pan: 0, partials: box); tone(86, Story.length - 2.3, 0.07, decay: 1, pan: 0.1, partials: box)
    var g = FastRandom(seed: 3), a: (Float, Float) = (0, 0), hi: Float = 0, fl: Float = 0
    for i in 0..<n {
        let t = Double(i) / rate, x = g.signed(), y = g.signed()
        let k = Float(0.012 + 0.008 * sin(t * 0.7) + 0.004 * sin(t * 1.9))
        a.0 += (x - a.0) * k; a.1 += (y - a.1) * k; hi += (x - hi) * 0.16; fl += (y - fl) * 0.035
        let blow = Float(pulse(t, 12.1, 15.2, 0.25)) * 0.1, fire = Float(pulse(t, 15.4, 18.6, 0.25)) * 0.34 * (0.8 + 0.2 * sin(Float(t) * 47) * sin(Float(t) * 31))
        let bed = hi * blow + fl * fire
        l[i] += a.0 * 0.16 + bed; r[i] += a.1 * 0.16 + bed
        // Sleigh bells while Santa passes.
        let s = Float(pulse(t, 37.4, 45, 1.6))
        if s > 0 { let q = (t - 37.4).truncatingRemainder(dividingBy: beat / 2), e = Float(exp(-q * 22)) * s * 0.012; let v = (sin(Float(q) * 2 * .pi * 5200) + sin(Float(q) * 2 * .pi * 6730) + x) * e; l[i] += v; r[i] += v }
        let fade = Float(min(1, t / 0.8, (Story.length - t) / 1.6)); l[i] *= fade; r[i] *= fade
    }
    let peak = zip(l, r).reduce(Float(0)) { max($0, abs($1.0), abs($1.1)) }, gain = 0.7 / peak
    var out = [Float](repeating: 0, count: n * 2)
    for i in 0..<n { out[i * 2] = l[i] * gain; out[i * 2 + 1] = r[i] * gain }
    return out
}

// MARK: File

final class Movie {
    let w: AVAssetWriter, v: AVAssetWriterInput, a: AVAssetWriterInput, p: AVAssetWriterInputPixelBufferAdaptor, sound: [Float]; var sent = 0
    init(_ path: String, _ sound: [Float]) throws {
        self.sound = sound
        try? FileManager.default.removeItem(atPath: path)
        w = try AVAssetWriter(outputURL: URL(fileURLWithPath: path), fileType: .mp4); w.shouldOptimizeForNetworkUse = true
        v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: FPS]])
        a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
        p = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        w.add(v); w.add(a); w.startWriting(); w.startSession(atSourceTime: .zero)
    }
    func add(_ c: CGContext, _ i: Int) {
        // Sound goes ahead of the picture, or the writer waits for it.
        while sent < sound.count / 2, Double(sent) / 44100 < Double(i) / Double(FPS) + 1 { audio() }
        while !v.isReadyForMoreMediaData { usleep(1000) }
        var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, p.pixelBufferPool!, &b)
        CVPixelBufferLockBaseAddress(b!, []); let d = CVPixelBufferGetBaseAddress(b!)!, row = CVPixelBufferGetBytesPerRow(b!)
        for y in 0..<H { memcpy(d + y * row, c.data! + y * c.bytesPerRow, W * 4) }
        CVPixelBufferUnlockBaseAddress(b!, [])
        if !p.append(b!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(FPS))) { fatalError("\(String(describing: w.error))") }
    }
    private func audio() {
        while !a.isReadyForMoreMediaData { usleep(1000) }
        let n = min(4410, sound.count / 2 - sent), f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 2, interleaved: true)!
        var block: CMBlockBuffer?, s: CMSampleBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 8, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 8, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        sound.withUnsafeBufferPointer { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress! + sent * 2, blockBuffer: block!, offsetIntoDestination: 0, dataLength: n * 8) }
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: f.formatDescription, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(sent), timescale: 44100), packetDescriptions: nil, sampleBufferOut: &s)
        a.append(s!); sent += n
        // Without this the writer keeps the picture waiting for more sound.
        if sent == sound.count / 2 { a.markAsFinished() }
    }
    func finish() {
        while sent < sound.count / 2 { audio() }
        v.markAsFinished()
        let d = DispatchSemaphore(value: 0); w.finishWriting { d.signal() }; d.wait()
        if w.status != .completed { fatalError("\(String(describing: w.error))") }
    }
}

@main enum Video {
    static func main() throws {
        let args = CommandLine.arguments, story = Story(try GPU(args[1])), total = Int(Story.length * Double(FPS))
        if args[2] == "sheet" {
            let times: [Double] = [2.2, 5.5, 8.5, 11.3, 13.3, 14.6, 16.4, 18, 20.5, 23.5, 26.5, 29.5, 31.8, 34, 39.5, 43.5]
            let sheet = CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            sheet.interpolationQuality = .high
            var k = 0
            for i in 0..<total where k < times.count {
                try autoreleasepool {
                    let t = Double(i) / Double(FPS), hit = t >= times[k]
                    if let c = try story.frame(t, dt: 1 / Float(FPS), draw: hit) { sheet.draw(story.words(c.makeImage()!, t, k % 2).makeImage()!, in: CGRect(x: k % 4 * 480, y: (3 - k / 4) * 270, width: 480, height: 270)); k += 1 }
                }
            }
            try NSBitmapImageRep(cgImage: sheet.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
            return
        }
        let sound = soundtrack(), movies = try langs.map { try Movie("\(args[2])/SnowDesk-\($0).mp4", sound) }
        for i in 0..<total {
            try autoreleasepool {
                let t = Double(i) / Double(FPS), base = try story.frame(t, dt: 1 / Float(FPS), draw: true)!.makeImage()!
                for (l, m) in movies.enumerated() { m.add(story.words(base, t, l), i) }
            }
        }
        movies.forEach { $0.finish() }
    }
}
