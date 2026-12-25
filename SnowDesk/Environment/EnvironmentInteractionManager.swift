import Foundation
import simd

/// Applies hands and cleaning tools to a scene. Works in picture coordinates and touches only
/// surfaces that are visible and at about the depth the tool points at.
final class EnvironmentInteractionManager {
    /// One simulation step of a tool, in picture coordinates.
    struct ToolStep {
        var kind: ToolKind
        var uv: V2
        /// Movement in uv heights per second.
        var velocity = V2.zero
        var aim = V2(1, 0)
        var isDown = false
        var activation: Float = 0
        var power: Float = 0.6
        var spread: Float = 0.35
        var scale: Float = 1
        var hot = true
        var magic = MagicCleanStyle.wave
    }

    private unowned let e: EnvironmentEngine
    /// Snow on the shovel, as volume.
    private(set) var carried: Float = 0
    private var magic: (style: MagicCleanStyle, progress: Float)?
    private var wasDown = false
    private var lastStep: V2?
    private var leftFoot = false
    private var grabbed = 0
    private var rng = FastRandom(seed: 5150)

    init(engine: EnvironmentEngine) { e = engine }

    private var size: GridSize { e.analysis.size }
    private var aspect: V2 { V2(e.aspect, 1) }
    /// Radius in cells for a radius in picture heights.
    private func cells(_ h: Float) -> Float { h * Float(size.height) }

    /// Depth of the surface the user points at.
    private func focus(_ uv: V2) -> Float {
        for k in [Float(0), 0.03, 0.07] { if let h = e.hit(uv + V2(0, k)) { return h.depth } }
        return 15
    }
    private func near(_ i: Int, _ d: Float) -> Float {
        let k = (e.analysis.depth.depth[i] - d) / (1 + d * 0.4)
        return exp(-k * k)
    }

    // MARK: Tools

    func step(_ t: ToolStep, dt: Float) {
        defer { wasDown = t.isDown }
        if !t.isDown, wasDown || carried > 0, t.kind == .shovel { dump(t) }
        guard t.activation > 0.05 || t.isDown else { e.jet = nil; return }
        switch t.kind {
        case .leafBlower: blow(t, range: 0.28 + 0.3 * t.power, half: 0.36, speed: 9 + 20 * t.power, heat: 0, dt: dt)
        case .hairDryer: blow(t, range: 0.17 + 0.12 * t.power, half: 0.42, speed: 3 + 5 * t.power, heat: t.hot ? 46 : 0, dt: dt)
        case .flamethrower: burn(t, dt: dt)
        case .broom: sweep(t, dt: dt)
        case .shovel: scoop(t)
        case .vacuum: suck(t, dt: dt)
        case .sprayer: spray(t, dt: dt)
        case .magicClean: break
        }
    }

    func putAway() { if carried > 0, let h = e.hit(V2(0.5, 0.9)) { e.snow.arrive(h.cell, volume: carried); carried = 0 }; e.jet = nil }

    private func cone(_ t: ToolStep, range: Float, half: Float, _ body: (Int, Float, V2) -> Void) {
        // The stream reaches what lies under the nozzle and what it points at, but not a post
        // that merely stands in front of the distance.
        let r = range * t.scale, under = focus(t.uv), ahead = focus(t.uv + t.aim * r * 0.3 / aspect)
        e.snow.forEach(around: t.uv, radius: cells(r)) { i, _ in
            let q = (size.uv(i) - t.uv) * aspect, l = simd_length(q)
            let along = l > 0.012 ? simd_dot(q / l, t.aim) : 1
            let k = smoothstep(cos(half * 1.25), cos(half * 0.4), along) * (1 - l / r) * max(near(i, under), near(i, ahead))
            if k > 0.02 { body(i, k * t.activation, q) }
        }
    }

    private func blow(_ t: ToolStep, range: Float, half: Float, speed: Float, heat: Float, dt: Float) {
        let push = e.direction(t.aim), origin = t.uv, r = range * t.scale
        e.jet = { [unowned e, aspect] p in
            let q = (e.project(p).uv - origin) * aspect, l = simd_length(q)
            guard l < r * 1.3, simd_dot(q, t.aim) > l * cos(half * 1.4) else { return .zero }
            return push * speed * t.activation * (1 - l / (r * 1.3))
        }
        var shaken: [Int: Float] = [:], ripple: [(V2, Float)] = [], bundle: Float = 0, bundleCell = 0, n = 0
        cone(t, range: range, half: half) { i, k, q in
            let m = e.analysis.mask.surface(i), object = Int(e.analysis.mask.object[i])
            if e.analysis.mask.plant[i] { shaken[object] = max(shaken[object] ?? 0, k) }
            if m == .water { if rng.chance(k * dt * 1.5) { ripple.append((size.uv(i), k * 0.12)) }; return }
            if heat > 0 { e.snow.heat(i, heat * k * dt) }
            // Wet and icy snow holds on to the ground.
            let lift = k - 0.05 - 0.35 * e.snow.wet[i]
            guard lift > 0, e.snow.snow[i] > 0.0005 else { return }
            let v = e.snow.take(i, lift * speed * 0.055 * dt)
            guard v > 0 else { return }
            bundle += v; n += 1
            if rng.chance(1 / Float(n)) { bundleCell = i }
            if n >= 14 { throwSnow(bundle, from: bundleCell, dir: t.aim, world: push * speed * 0.45); bundle = 0; n = 0 }
        }
        if bundle > 0 { throwSnow(bundle, from: bundleCell, dir: t.aim, world: push * speed * 0.45) }
        for (o, k) in shaken { e.vegetation.push(o, sway: t.aim.x * k * speed * 0.16 * dt * 8, shake: k * dt * 3.2) ; dropSnow(from: o, near: origin + t.aim * r * 0.5 / aspect, radius: r * 0.6, share: k * dt * 1.6) }
        for p in ripple { e.water.disturb(p.0, strength: p.1) }
        for i in e.pendulums.indices {
            let q = (e.project(e.pendulums[i].pivot).uv - origin) * aspect, l = simd_length(q)
            if l < r, simd_dot(q, t.aim) > l * 0.8 { e.pendulums[i].speed += t.aim.x * speed * 0.5 * (1 - l / r) * dt }
        }
    }

    /// Loose snow flies off as powder and settles further along; some is carried out of view.
    private func throwSnow(_ v: Float, from i: Int, dir: V2, world: V3) {
        let p = e.analysis.depth.position[i], d = e.analysis.depth.depth[i]
        let target = size.uv(i) + dir * rng.range(0.05, 0.2) / aspect + V2(0, rng.range(0, 0.05))
        let s = clamp(0.1 + d * 0.012, 0.08, 0.5)
        if rng.chance(0.55) { e.particles.powder(at: p + v3(0, 0.06, 0), velocity: world + v3(0, rng.range(0.3, 1.4), 0), size: s, alpha: 0.42) }
        if let h = e.hit(target), abs(h.depth - d) < 3 + d * 0.4 {
            e.particles.clump(at: p + v3(0, 0.05, 0), velocity: world * rng.range(0.5, 0.9) + v3(0, rng.range(1, 2.4), 0), volume: v, landing: h.cell, groundY: h.position.y, size: clamp(pow(v, 1 / 3) * 0.16, 0.012, 0.07))
        } else { e.snow.lose(v) }
    }

    private func burn(_ t: ToolStep, dt: Float) {
        var steam: Float = 0, at = 0
        cone(t, range: 0.2 + 0.14 * t.power, half: 0.3) { i, k, _ in
            let m = e.analysis.mask.surface(i)
            if m == .water { return }
            let had = e.snow.snow[i]
            e.snow.heat(i, 260 * k * (0.5 + t.power) * dt)
            if had > 0.002 || e.snow.wet[i] > 0.2 { steam += k; if rng.chance(0.1) { at = i } }
            // Direct flame melts snow at once; what is left runs off as water.
            e.snow.melt(i, k * (0.35 + t.power) * 0.95 * dt)
        }
        if steam > 0, at > 0, rng.chance(min(0.3, steam * dt * 0.5)) {
            let p = e.analysis.depth.position[at], d = e.analysis.depth.depth[at]
            e.particles.smoke(at: p + v3(0, 0.1, 0), steam: true, size: 0.08 + d * 0.012, wind: e.wind.velocity)
        }
    }

    private func sweep(_ t: ToolStep, dt: Float) {
        let speed = simd_length(t.velocity)
        guard t.isDown, speed > 0.02 else { return }
        let dir = t.velocity / speed, d = focus(t.uv), r = 0.034 * t.scale
        var moved: Float = 0
        e.snow.forEach(around: t.uv, radius: cells(r * 1.2)) { i, f in
            let k = f * near(i, d)
            guard k > 0.05 else { return }
            if e.analysis.mask.plant[i] { let o = Int(e.analysis.mask.object[i]); e.vegetation.push(o, sway: dir.x * speed * 0.25 * dt * 10, shake: dt * 2) }
            // Bristles leave fine stripes.
            let q = simd_dot((size.uv(i) - t.uv) * aspect, V2(-dir.y, dir.x)) * Float(size.height)
            let bristle: Float = 0.72 + 0.28 * sin(q * 2.6)
            let v = e.snow.take(i, e.snow.snow[i] * min(1, min(1, k * 2.2) * bristle * dt * (24 + speed * 60)))
            guard v > 0 else { return }
            moved += v
            let to = size.uv(i) + dir * (r * 0.9 + speed * 0.012) / aspect
            if let h = e.hit(to), abs(h.depth - e.analysis.depth.depth[i]) < 1.2 + d * 0.15 { e.snow.arrive(h.cell, volume: v, towards: dir) } else {
                e.particles.clump(at: e.analysis.depth.position[i] + v3(0, 0.03, 0.1), velocity: e.direction(dir) * 1.2, volume: v, landing: e.snow.landingCell(i), groundY: e.analysis.depth.position[i].y - 2.5, size: clamp(pow(v, 1 / 3) * 0.3, 0.015, 0.09))
            }
        }
        if moved > 0, rng.chance(min(0.7, speed * dt * 16)), let h = e.hit(t.uv) {
            e.particles.powder(at: h.position + v3(0, 0.08, 0), velocity: e.direction(dir) * min(2.5, speed * 2) + v3(0, 0.5, 0), size: 0.05 + h.depth * 0.012, alpha: 0.35)
        }
    }

    /// Depth of snow, in metres, over the blade's own footprint that fills the shovel.
    private static let shovelLoad: Float = 0.8

    private func scoop(_ t: ToolStep) {
        guard t.isDown else { return }
        guard let h = e.hit(t.uv) else { return }
        let d = focus(t.uv), r = cells(0.034 * t.scale), limit = Self.shovelLoad * .pi * r * r * e.snow.snow.area[h.cell]
        guard carried < limit else { return }
        e.snow.forEach(around: t.uv, radius: r) { i, f in
            guard near(i, d) > 0.3, carried < limit else { return }
            carried += e.snow.take(i, e.snow.snow[i] * min(1, 0.5 * f + 0.1))
        }
    }
    private func dump(_ t: ToolStep) {
        guard carried > 0 else { return }
        let to = t.uv + t.velocity * 0.16 / aspect
        let from = e.hit(t.uv)?.position, h = e.hit(to) ?? e.hit(t.uv)
        guard let h else { e.snow.lose(carried); carried = 0; return }
        let n = 7, v = carried / Float(n)
        for _ in 0..<n {
            let spot = e.hit(h.uv + V2(rng.signed(), rng.signed()) * 0.016) ?? h, start = (from ?? h.position) + v3(rng.signed() * 0.1, 0.7, 0.1)
            let flight: Float = 0.55, gap = spot.position - start
            e.particles.clump(at: start, velocity: v3(gap.x / flight, gap.y / flight + 9.8 * flight / 2, gap.z / flight), volume: v, landing: spot.cell, groundY: spot.position.y, size: clamp(pow(v, 1 / 3) * 0.26, 0.04, 0.16))
        }
        carried = 0
    }

    private func suck(_ t: ToolStep, dt: Float) {
        let d = focus(t.uv), r = (0.05 + 0.035 * t.power) * t.scale, origin = t.uv
        e.jet = { [unowned e, aspect] p in
            let q = (origin - e.project(p).uv) * aspect, l = simd_length(q)
            return l < r * 2.4 && l > 0.001 ? e.direction(q / l) * 14 * (1 - l / (r * 2.4)) : .zero
        }
        e.snow.forEach(around: t.uv, radius: cells(r)) { i, f in
            let k = f * near(i, d) * t.activation
            guard k > 0.03 else { return }
            if e.analysis.mask.plant[i] { e.vegetation.push(Int(e.analysis.mask.object[i]), sway: 0, shake: dt * 0.8) }
            e.snow.lose(e.snow.take(i, k * (0.25 + 0.55 * t.power) * dt))
        }
        if rng.chance(dt * 14), let h = e.hit(t.uv + V2(rng.signed(), rng.signed()) * r / aspect), e.snow.snow[h.cell] > 0.004 { e.particles.powder(at: h.position, velocity: .zero, size: 0.04 + d * 0.006, alpha: 0.4) }
    }

    private func spray(_ t: ToolStep, dt: Float) {
        cone(t, range: 0.26, half: 0.12 + t.spread * 0.6) { i, k, _ in
            guard e.snow.capacity[i] > 0.004 || e.analysis.mask.surface(i) == .water else { return }
            if e.analysis.mask.surface(i) == .water { if rng.chance(k * dt) { e.water.disturb(size.uv(i), strength: 0.06) }; return }
            e.snow.addFresh(i, k * (0.05 + 0.16 * t.power) * dt)
        }
        if rng.chance(dt * 40 * t.power), let h = e.hit(t.uv + t.aim * rng.range(0.02, 0.2) / aspect) {
            e.particles.powder(at: h.position + v3(0, 0.15, 0.1), velocity: e.direction(t.aim) * 3, size: 0.05 + h.depth * 0.01, alpha: 0.4)
        }
    }

    // MARK: Magic Clean

    func startMagic(_ s: MagicCleanStyle) { if s == .instant { e.snow.clearAll() } else { magic = (s, 0) } }
    var isMagicRunning: Bool { magic != nil }

    func stepMagic(_ dt: Float) {
        guard var m = magic else { return }
        m.progress += dt / 2.4
        let front = m.progress * 1.25 - 0.1
        for a in e.snow.active {
            let i = Int(a)
            guard e.snow.snow[i] > 0 else { continue }
            let uv = size.uv(i), noise = Noise.value(v3(uv.x * 30, uv.y * 30, 3)) * 0.5 + 0.5
            switch m.style {
            case .melt: e.snow.melt(i, dt * 0.35); if m.progress > 0.9 { e.snow.melt(i, 10) }
            case .sparkle: if noise < m.progress * 1.1 { e.snow.lose(e.snow.take(i, 10)); if rng.chance(0.004) { e.particles.powder(at: e.analysis.depth.position[i], velocity: v3(0, 0.8, 0), size: 0.2) } }
            case .fall:
                if uv.y < front + noise * 0.1 { let v = e.snow.take(i, 10); if rng.chance(0.03) { e.particles.clump(at: e.analysis.depth.position[i], velocity: .zero, volume: 0, landing: nil, groundY: e.analysis.depth.position[i].y - 2, size: 0.07) }; e.snow.lose(v) }
            default:
                if uv.x < front + noise * 0.06 { let v = e.snow.take(i, 10); e.snow.lose(v); if rng.chance(0.006) { e.particles.powder(at: e.analysis.depth.position[i], velocity: v3(m.style == .gust ? 7 : 2, 1, 0), size: 0.25 + e.analysis.depth.depth[i] * 0.02) } }
            }
        }
        magic = m.progress > 1.15 ? nil : m
    }

    // MARK: Hand

    /// Object under the pointer that would react to a click.
    func hover(_ uv: V2) {
        e.pointer = uv
        e.pointerTarget = e.hit(uv) == nil ? 1 : 0
        if let l = lantern(at: uv) { e.hovered = l; return }
        guard let h = e.hit(uv), let o = e.object(h.object) else { e.hovered = 0; return }
        e.hovered = o.kind == .solid || o.kind == .facade ? 0 : o.id
    }
    func leave() { e.hovered = 0; e.pointerTarget = 0; lastStep = nil; grabbed = 0 }

    private func lantern(at uv: V2) -> Int? {
        for p in e.pendulums {
            let c = e.project(p.pivot - v3(0, p.length, 0))
            if simd_length((c.uv - uv) * aspect) < max(0.014, 0.42 * p.scale / e.metres(at: c.depth)) { return p.object }
        }
        return nil
    }

    func click(_ uv: V2) {
        if let l = lantern(at: uv) { e.toggle(object: l, light: 1); return }
        let h = e.hit(uv)
        guard let h, let o = e.object(h.object) else { _ = e.scene.clicked(e, uv: uv, hit: h); return }
        let light = Int(e.analysis.detail[h.cell])
        switch o.kind {
        case .lamp(let l): let on = l.first.map { e.isOn(object: o.id, light: $0) } ?? true; for x in l { e.set(object: o.id, light: x, on: !on) }
        case .facade: if light > 0, !e.analysis.mask.plant[h.cell] { e.toggle(object: o.id, light: light) } else { _ = e.scene.clicked(e, uv: uv, hit: h) }
        case .chimney: e.toggle(object: o.id, light: 1)
        case .plant: e.vegetation.push(o.id, sway: 0.5, shake: 0.7); dropSnow(from: o.id, near: uv, radius: 0.09, share: 0.6)
        case .solid: _ = e.scene.clicked(e, uv: uv, hit: h)
        }
        if h.material == .water { e.water.disturb(uv, strength: 0.5, radius: 3) }
    }

    func beginDrag(_ uv: V2) { grabbed = lantern(at: uv) ?? e.hit(uv).map { e.analysis.mask.plant[$0.cell] ? $0.object : 0 } ?? 0; lastStep = nil }
    func endDrag() { grabbed = 0; lastStep = nil }

    func drag(_ uv: V2, delta d: V2) {
        e.pointer = uv
        if grabbed > 0 {
            if let i = e.pendulums.firstIndex(where: { $0.object == grabbed }) { e.pendulums[i].speed += d.x * 26; return }
            let k = simd_length(d)
            e.vegetation.push(grabbed, sway: d.x * 14, shake: min(0.3, k * 5))
            dropSnow(from: grabbed, near: uv, radius: 0.09, share: min(0.5, k * 7))
            return
        }
        guard let h = e.hit(uv) else { return }
        if h.material == .water || (h.material == .ice && e.snow.frozen[h.cell] < 0.4) { e.water.disturb(uv, strength: 0.16); return }
        footprint(uv, h)
    }

    /// Alternating prints along the path of the pointer, sized by distance.
    private func footprint(_ uv: V2, _ h: SurfaceHit) {
        let stride = 0.62 / e.metres(at: h.depth)
        guard let last = lastStep else { lastStep = uv; return }
        let way = (uv - last) * aspect, l = simd_length(way)
        guard l > stride else { return }
        lastStep = uv; leftFoot.toggle()
        let dir = way / l, side = V2(-dir.y, dir.x) * (leftFoot ? 1 : -1) * stride * 0.2
        let c = uv + side / aspect, r = max(1.6 / Float(size.height), 0.17 / e.metres(at: h.depth))
        guard e.snow.snow[h.cell] > 0.03 else { return }
        e.snow.forEach(around: c, radius: cells(r)) { i, f in if abs(e.analysis.depth.depth[i] - h.depth) < 1.5 { e.snow.press(i, to: 1 - 0.8 * smoothstep(0, 0.45, f)) } }
    }

    /// Lets part of a plant's snow go around a point.
    func dropSnow(from object: Int, near uv: V2, radius: Float, share: Float) {
        guard share > 0.001 else { return }
        var v: Float = 0, at = 0, n = 0
        e.snow.forEach(around: uv, radius: cells(radius)) { i, f in
            guard Int(e.analysis.mask.object[i]) == object, e.analysis.mask.plant[i], e.snow.snow[i] > 0.002 else { return }
            v += e.snow.take(i, e.snow.snow[i] * min(1, share * (0.4 + f))); n += 1
            if rng.chance(1 / Float(n)) { at = i }
            if n >= 10 { e.snow.falling.append((at, v)); v = 0; n = 0 }
        }
        if v > 0 { e.snow.falling.append((at, v)) }
    }
}

extension EnvironmentEngine {
    func set(object: Int, light: Int, on: Bool) { if isOn(object: object, light: light) != on { toggle(object: object, light: light) } }
    func isOn(object: Int, light: Int) -> Bool { switches[entry(object, light)] ?? true }
}
