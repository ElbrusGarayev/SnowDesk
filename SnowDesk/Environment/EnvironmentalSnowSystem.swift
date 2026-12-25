import Foundation
import simd

/// Snow on roofs, branches, rocks, ice and ground of a scene. Runs on the CPU over the grid of
/// visible surfaces, so tools can only touch what can be seen.
final class EnvironmentalSnowSystem {
    struct Conditions {
        /// Snowfall on the desktop's density scale.
        var snowfall: Float = 1
        var speed: Float = 1
        var air = AirState()
        var wind: Float = 0
        var gust: Float = 0
        /// Extra depth allowed by the user, 1 = the material's own capacity.
        var depth: Float = 1
    }
    /// Metres per second at snowfall 1 and speed 1: about 20 cm in half an hour.
    static let fallRate: Float = 0.00011

    let size: GridSize
    let depth: DepthMap
    let mask: ObjectMask
    private(set) var snow: SnowThicknessMap
    private(set) var wet: [Float]
    /// 1 = solid ice; only meaningful on ice and water.
    private(set) var frozen: [Float]
    private(set) var temperature: TemperatureMap
    let capacity: [Float]
    /// How strongly the wind reaches a cell.
    let exposure: [Float]
    private let response: [Float], melt: [Float], grip: [Float]
    /// Next cell down the same surface, or -1 at its edge.
    private let downhill: [Int32]
    /// Cell that catches what falls from here, or -1.
    private let landing: [Int32]
    private var sliding: [Float]
    private var rng = FastRandom(seed: 77)

    // Volume ledger; `added - melted - removed` equals what is lying around.
    private(set) var added = 0.0, melted = 0.0, removed = 0.0
    /// Bumped on every change, so the renderer knows when to upload.
    private(set) var revision = 1
    /// Snow load per object, 0...1, for bending branches.
    private(set) var load = [Float](repeating: 0, count: 128)
    private let loadCapacity: [Float]
    private(set) var active: [Int32]

    /// Lumps that came loose since the last look: cell, volume.
    var falling: [(cell: Int, volume: Float)] = []
    /// Snow that reached open water.
    var splashes: [(cell: Int, volume: Float)] = []

    init(size: GridSize, depth: DepthMap, mask: ObjectMask) {
        self.size = size; self.depth = depth; self.mask = mask
        let n = size.count, w = size.width
        var cap = [Float](repeating: 0, count: n), resp = cap, ml = cap, gr = cap, ex = cap, area = [Float](repeating: 1, count: n)
        var down = [Int32](repeating: -1, count: n), land = down, act: [Int32] = [], lc = [Float](repeating: 0, count: 128)
        let topY = (0..<n).filter { depth.depth[$0] > 0 && depth.depth[$0] < 60 }.map { depth.position[$0].y }.max() ?? 1
        for i in 0..<n where depth.depth[i] > 0 {
            let p = SurfaceMaterial.table[Int(mask.material[i])]
            let face = mask.plant[i] ? smoothstep(-0.2, 0.6, depth.up[i]) : smoothstep(0.2, 0.6, depth.up[i])
            cap[i] = p.capacity * face * smoothstep(0.08, 0.6, depth.open[i])
            resp[i] = p.response; ml[i] = p.melt; gr[i] = p.grip
            area[i] = clamp(depth.depth[i] * depth.depth[i] * 0.01 / max(0.25, depth.up[i]), 0.02, 40)
            ex[i] = clamp(depth.open[i] * (0.35 + 0.65 * depth.position[i].y / max(1, topY)), 0, 1)
            if cap[i] > 0.004 || mask.material[i] == UInt8(SurfaceMaterial.ice.rawValue) { act.append(Int32(i)) }
        }
        // A thin rail cannot carry as much as a roof: limit the depth by the width of the support.
        let full = cap
        for c in act where !mask.plant[Int(c)] {
            let i = Int(c)
            func end(_ step: Int) -> Int {
                var j = i
                for _ in 0..<10 { let k = j + step; guard k >= 0, k < n, full[k] > 0.01, mask.object[k] == mask.object[i], abs(depth.position[k].y - depth.position[j].y) < 0.12 + depth.depth[i] * 0.012, abs(depth.depth[k] - depth.depth[j]) < 0.5 + depth.depth[i] * 0.06 else { break }; j = k }
                return j
            }
            let a = end(-w), b = end(w)
            cap[i] = min(cap[i], 0.03 + 0.75 * simd_length(depth.position[a] - depth.position[b]))
        }
        for c in act {
            let i = Int(c), x = i % w, y = i / w
            var best = depth.position[i].y - 0.004
            for dy in -1...2 { for dx in -2...2 where (dx, dy) != (0, 0) {
                let xx = x + dx, yy = y + dy
                guard xx >= 0, xx < w, yy >= 0, yy < size.height else { continue }
                let j = yy * w + xx
                if mask.object[j] == mask.object[i], mask.material[j] == mask.material[i], cap[j] > 0.01, abs(depth.depth[j] - depth.depth[i]) < 0.6 + depth.depth[i] * 0.03,
                   depth.position[j].y < best { best = depth.position[j].y; down[i] = Int32(j) }
            } }
            // Straight down in the picture until something lower and level enough appears.
            var yy = y + 1
            while yy < size.height {
                let j = yy * w + x
                if depth.depth[j] > 0, depth.position[j].y < depth.position[i].y - 0.5, mask.object[j] != mask.object[i] || mask.object[i] == 0,
                   cap[j] > 0.05 || mask.material[j] == UInt8(SurfaceMaterial.water.rawValue), abs(depth.depth[j] - depth.depth[i]) < 2.5 + depth.depth[i] * 0.2 { land[i] = Int32(j); break }
                yy += 1
            }
        }
        for c in act { lc[Int(mask.object[Int(c)])] += cap[Int(c)] * area[Int(c)] }
        capacity = cap; response = resp; melt = ml; grip = gr; exposure = ex; downhill = down; landing = land; active = act; loadCapacity = lc
        snow = SnowThicknessMap(area: area)
        wet = .init(repeating: 0, count: n); frozen = .init(repeating: 1, count: n); sliding = .init(repeating: 0, count: n)
        temperature = TemperatureMap(count: n, air: -4)
    }

    /// Starts with a lived-in winter instead of bare ground.
    func seed(_ share: (V3, SurfaceMaterial) -> Float) {
        for c in active {
            let i = Int(c), p = depth.position[i]
            let n = 0.85 + 0.35 * Noise.fbm(p * 0.7, octaves: 3)
            put(i, volume: capacity[i] * clamp(share(p, mask.surface(i)) * n, 0, 1) * snow.area[i], fresh: true)
        }
        updateLoad()
        revision += 1
    }

    func clearAll() {
        for c in active { removed += Double(snow.take(Int(c), 10)); wet[Int(c)] = 0; frozen[Int(c)] = 1; sliding[Int(c)] = 0 }
        updateLoad(); revision += 1
    }

    // MARK: Time

    func step(_ c: Conditions, warm: [(cell: Int, power: Float)] = [], dt: Float) {
        temperature.relax(to: c.air.temperature, response: response, dt: dt)
        for w in warm { temperature.heat(w.cell, w.power * dt) }
        let fall = Self.fallRate * c.snowfall * c.speed * dt
        let strong = max(0, abs(c.wind) - 3.5) * (0.4 + c.gust)
        let freeze = clamp(-c.air.temperature / 12, 0.05, 1.6) * dt / 45
        for a in active {
            let i = Int(a), cap = capacity[i] * c.depth
            var t = snow[i]
            let temp = temperature[i]
            if fall > 0, cap > 0.004, mask.material[i] != 5 {
                // Wind keeps exposed surfaces thinner and fills sheltered ones.
                let k = fall * (1.12 - 0.5 * exposure[i] * min(1, abs(c.wind) / 9)) * smoothstep(0, 0.15, 1.02 - t / cap)
                if mask.material[i] == 3, frozen[i] < 0.6 { wet[i] = min(1, wet[i] + k * 20) }   // falls into the melted patch
                else { put(i, volume: k * snow.area[i], fresh: true); t = snow[i] }
            }
            if t > 0 {
                if temp > 0 {
                    let m = min(t, temp * melt[i] * 0.00075 * dt * (1 + 1.5 * wet[i]))
                    melted += Double(snow.take(i, m))
                    wet[i] = min(1, wet[i] + m * 14)
                } else if strong > 0, t > 0.02, rng.chance(strong * exposure[i] * 0.0004 * dt * 60) {
                    falling.append((i, snow.take(i, min(0.012, t * 0.2))))
                }
                slide(i, cap, dt)
            }
            if mask.material[i] == 3 {
                if temp > 4 { frozen[i] = max(0, frozen[i] - (temp - 4) * 0.012 * dt) } else if temp < 0 { frozen[i] = min(1, frozen[i] + freeze) }
            }
            if wet[i] > 0 {
                // Dries slowly, and freezes over when it is cold.
                wet[i] = max(0, wet[i] - dt * (temp > 0 ? 0.004 + (1 - c.air.humidity) * 0.01 : 0.012 + freeze * 0.4))
            }
        }
        if !active.isEmpty { letGo(c, dt) }
        updateLoad()
        revision += 1
    }

    private func limit(_ i: Int, _ cap: Float) -> Float { cap * clamp(1.15 - (1 - depth.up[i] - grip[i]) * 0.9 - wet[i] * 0.4, 0.3, 1.05) }

    /// Now and then one roof or branch sheds part of its load; thaw makes that more likely.
    private func letGo(_ c: Conditions, _ dt: Float) {
        let thaw = 1 + max(0, c.air.temperature + 1) * 2
        for (plant, every) in [(false, Float(75)), (true, 5)] where rng.chance(dt / every * thaw) {
            for _ in 0..<60 {
                let i = Int(active[rng.int(active.count)]), cap = capacity[i] * c.depth
                guard mask.plant[i] == plant, isSteep(i), snow[i] > limit(i, cap) * 0.85, depth.depth[i] < 40 else { continue }
                sliding[i] = 1; break
            }
        }
    }

    /// Whether snow can slide off a cell at all.
    private func isSteep(_ i: Int) -> Bool { 1 - depth.up[i] > grip[i] * 0.55 }

    /// Object 0 is all ordinary scenery, so the number alone does not say that two cells touch.
    private func isSameSlope(_ n: Int, _ i: Int) -> Bool {
        guard mask.object[n] == mask.object[i], mask.plant[n] == mask.plant[i] else { return false }
        if mask.plant[i] { return true }
        return isSteep(n) && mask.material[n] == mask.material[i] && abs(depth.depth[n] - depth.depth[i]) < 0.5 + depth.depth[i] * 0.06
    }

    /// Slopes let go when they carry too much; the release runs down the surface.
    private func slide(_ i: Int, _ cap: Float, _ dt: Float) {
        let t = snow[i]
        if sliding[i] <= 0 {
            // On its own only what is clearly overloaded gives way, e.g. under a sprayer.
            guard isSteep(i), t > limit(i, cap) * 1.35, rng.chance(dt * 0.4) else { return }
            sliding[i] = 1
        }
        sliding[i] -= dt * 0.9
        let v = snow.take(i, t * min(1, dt * 3.2))
        let j = Int(downhill[i])
        if j >= 0, !mask.plant[i] {
            let left = snow.put(j, volume: v, capacity: cap * 1.5)
            if left > 0 { release(i, left) }
            if sliding[j] <= 0, isSteep(j), snow[j] > capacity[j] * 0.3 { sliding[j] = 1 }
        } else { release(i, v) }
        // Neighbours on the same slope are torn along. Level ground keeps its snow: without that
        // check one tilted block of ice would empty the whole lake around it.
        for n in [i - 1, i + 1, i - size.width] where n >= 0 && n < size.count && sliding[n] <= 0 && isSameSlope(n, i) && snow[n] > capacity[n] * 0.45 && rng.chance(dt * 9) { sliding[n] = 1 }
    }

    private func release(_ i: Int, _ v: Float) {
        falling.append((i, v))
    }

    /// Where something that falls from a cell ends up. Snow from the lowest places vanishes from view.
    func landingCell(_ i: Int) -> Int? { landing[i] >= 0 ? Int(landing[i]) : nil }

    /// Snow arriving on a surface after a fall. Water swallows it.
    func arrive(_ i: Int, volume v: Float, towards: V2? = nil) {
        if mask.material[i] == UInt8(SurfaceMaterial.water.rawValue) || (mask.material[i] == 3 && frozen[i] < 0.4) { melted += Double(v); splashes.append((i, v)); return }
        spread(i, volume: v, towards: towards)
    }
    func lose(_ v: Float) { removed += Double(v) }

    // MARK: Changes by tools and visitors

    private func put(_ i: Int, volume: Float, fresh: Bool, over: Float = 1) {
        let left = snow.put(i, volume: volume, capacity: max(capacity[i] * over, 0.0001))
        if fresh { added += Double(volume - left) } else { removed += Double(left) }
    }

    /// Distributes snow over a cell and its neighbours, up to twice the natural depth.
    /// With `towards` (a pushed pile) nothing goes back to where it came from.
    func spread(_ i: Int, volume: Float, fresh: Bool = false, towards: V2? = nil) {
        let w = size.width, x = i % w
        var v = volume
        for r in 0..<7 where v > 1e-7 {
            let each = v / Float(r == 0 ? 1 : 8 * r) * (r == 0 ? 0.25 : 1)
            for dy in -r...r { for dx in -r...r where max(abs(dx), abs(dy)) == r {
                if let t = towards, Float(dx) * t.x + Float(dy) * t.y < -0.5 { continue }
                let j = i + dy * w + dx
                guard x + dx >= 0, x + dx < w, j >= 0, j < size.count, capacity[j] > 0.03, abs(depth.depth[j] - depth.depth[i]) < 1 + depth.depth[i] * 0.08 else { continue }
                let left = snow.put(j, volume: min(each, v), capacity: capacity[j] * 2)
                v -= min(each, v) - left
            } }
        }
        if fresh { added += Double(volume - v) } else { removed += Double(v) }
        revision += 1
    }

    func take(_ i: Int, _ metres: Float) -> Float { revision += 1; return snow.take(i, metres) }
    /// Turns up to `metres` of snow into water at once.
    func melt(_ i: Int, _ metres: Float) {
        guard snow[i] > 0 else { return }
        melted += Double(snow.take(i, metres)); wet[i] = min(1, wet[i] + metres * 6); revision += 1
    }
    /// New snow from the sprayer, up to twice the natural depth.
    func addFresh(_ i: Int, _ metres: Float) { put(i, volume: metres * snow.area[i], fresh: true, over: 2); revision += 1 }
    func heat(_ i: Int, _ degrees: Float) { temperature.heat(i, degrees); revision += 1 }
    func moisten(_ i: Int, _ v: Float) { wet[i] = clamp(wet[i] + v, 0, 1) }

    /// Presses snow down, as a boot or tyre does. What gives way forms a rim around the print.
    func press(_ i: Int, to share: Float) {
        guard snow[i] > 0.02 else { return }
        removed += Double(snow.take(i, snow[i] * (1 - share)))
        revision += 1
    }

    /// Visits cells within `radius` (in cells). `body` gets the cell and a 0...1 falloff.
    func forEach(around uv: V2, radius: Float, _ body: (Int, Float) -> Void) {
        let cx = uv.x * Float(size.width), cy = uv.y * Float(size.height)
        let x0 = max(0, Int(cx - radius)), x1 = min(size.width - 1, Int(cx + radius)), y0 = max(0, Int(cy - radius)), y1 = min(size.height - 1, Int(cy + radius))
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 { for x in x0...x1 {
            let dx = Float(x) + 0.5 - cx, dy = Float(y) + 0.5 - cy, d = sqrt(dx * dx + dy * dy)
            if d < radius { let i = y * size.width + x; if depth.depth[i] > 0 { body(i, 1 - d / radius) } }
        } }
    }

    private func updateLoad() {
        for k in 0..<load.count { load[k] = 0 }
        for a in active { let i = Int(a); load[Int(mask.object[i])] += snow[i] * snow.area[i] }
        for k in 0..<load.count { load[k] = loadCapacity[k] > 0 ? min(1.5, load[k] / loadCapacity[k]) : 0 }
    }

    // MARK: State

    struct Saved: Codable, Equatable { var width: Int; var height: Int; var thickness: Data; var wet: Data; var frozen: Data }

    func save() -> Saved {
        func pack(_ a: [Float], _ scale: Float) -> Data {
            let raw = Data(a.map { UInt8(clamp(($0 * scale).rounded(), 0, 255)) })
            return (try? (raw as NSData).compressed(using: .lzfse) as Data) ?? raw
        }
        return Saved(width: size.width, height: size.height, thickness: pack(snow.value, 200), wet: pack(wet, 255), frozen: pack(frozen, 255))
    }

    /// Returns false if the state belongs to a display of another shape.
    @discardableResult
    func restore(_ s: Saved) -> Bool {
        guard s.width == size.width, s.height == size.height else { return false }
        func unpack(_ d: Data, _ scale: Float) -> [Float]? {
            guard let raw = try? (d as NSData).decompressed(using: .lzfse) as Data, raw.count == size.count else { return nil }
            return raw.map { Float($0) / scale }
        }
        guard let t = unpack(s.thickness, 200), let w = unpack(s.wet, 255), let f = unpack(s.frozen, 255) else { return false }
        removed += snow.volume
        snow.replace(t); wet = w; frozen = f
        added += snow.volume
        updateLoad(); revision += 1
        return true
    }

    /// Snow that fell while the app was closed. One bounded calculation, not a replay.
    func accumulateOffline(seconds: Double, snowfall: Float, speed: Float) {
        let t = Float(min(seconds, 12 * 3600)) * Self.fallRate * snowfall * speed
        guard t > 0 else { return }
        for a in active where mask.material[Int(a)] != 5 {
            let i = Int(a)
            put(i, volume: min(t, max(0, capacity[i] * 0.9 - snow[i])) * snow.area[i], fresh: true)
            wet[i] = 0; frozen[i] = 1
        }
        updateLoad(); revision += 1
    }

    var volume: Double { snow.volume }
}
