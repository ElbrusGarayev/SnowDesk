import Foundation
import simd

struct AvalancheParameters {
    var sensitivity: Float = 1
    /// Horizontal wind, pt/s, and how readily it lifts snow.
    var wind: Float = 0
    var erosion: Float = 1
}

/// What a step did, for sound and statistics.
struct SurfaceEvents {
    var avalancheMass: Float = 0
    var removed: Float = 0
    var melted: Float = 0
}

/// Gravity-driven redistribution: slopes relax to their angle of repose, excess snow rolls
/// off window ends, and now and then a slab lets go.
enum AvalancheSystem {
    static func step(_ s: SnowSurface, _ p: AvalancheParameters, emitter: SnowEmitter, dt: Float) -> SurfaceEvents {
        var ev = SurfaceEvents()
        relax(s, sensitivity: p.sensitivity, dt: dt)
        limit(s, emitter: emitter, dt: dt, events: &ev)
        if !s.isFloor { slab(s, p, emitter: emitter, dt: dt, events: &ev) }
        erode(s, p, emitter: emitter, dt: dt)
        return ev
    }

    /// Moves mass downhill wherever a slope is steeper than the local angle of repose.
    static func relax(_ s: SnowSurface, sensitivity: Float, dt: Float) {
        let n = s.field.count
        guard n > 1 else { return }
        let cw = SnowHeightField.cellWidth
        let ease = 1 / sqrt(max(0.2, sensitivity))
        let k = min(0.42, dt * 24)
        for pass in 0..<2 {
            for step in 0..<(n - 1) {
                let i = pass == 0 ? step : n - 2 - step
                let dh = s.field.height[i] - s.field.height[i + 1]
                let from = dh > 0 ? i : i + 1, to = dh > 0 ? i + 1 : i
                let critical = cw * (0.35 + 0.65 * s.field.stability[from]) * ease
                let excess = abs(dh) - critical
                // Fresh snow also creeps a little on gentle slopes, which rounds off spikes.
                let creep = abs(dh) * 0.02 * (1 - s.field.compaction[from]) * dt
                let moved = (max(0, excess) * k + creep) * cw * s.field.density[from]
                if moved > 1e-5 { s.field.move(moved, from: from, to: to) }
            }
        }
    }

    private static func limit(_ s: SnowSurface, emitter: SnowEmitter, dt: Float, events: inout SurfaceEvents) {
        let cw = SnowHeightField.cellWidth
        let n = s.field.count
        let rate = min(1, dt * 1.6)
        if s.isFloor {
            for i in 0..<n where s.field.height[i] > s.maxHeight {
                // At the limit, the pile packs down first and then the oldest snow goes.
                s.field.compaction[i] = min(0.85, s.field.compaction[i] + dt * 0.02)
                let over = (s.field.height[i] - s.maxHeight) * cw * s.field.density[i]
                events.removed += s.field.take(over * rate, from: i)
            }
            return
        }
        var run: Float = 0, runX: Float = 0
        func flush() {
            guard run > 0 else { return }
            let lx = runX / run
            let atEnd = lx < 24 ? -1 : lx > s.width - 24 ? 1 : 0
            let x = s.originX + (atEnd < 0 ? -2 : atEnd > 0 ? s.width + 2 : lx)
            // From the middle of the edge, snow slumps over the front of the window.
            let y = s.topY + (atEnd == 0 ? 2 : -min(6, s.field.height(at: lx) * 0.4))
            let v = V2(Float(atEnd) * emitter.rng.range(12, 40), emitter.rng.range(5, 30))
            let chunk = run > 45 ? run * 0.6 : 0
            var out: Float = 0
            if chunk > 0 { out += emitter.chunks(mass: chunk, at: V2(x, y), velocity: v, jitter: 14, ignoring: s.id) }
            out += emitter.powder(mass: run - chunk, at: V2(x, y), spread: V2(4, 3), velocity: v, jitter: 10, ignoring: s.id)
            if out < run { s.field.add(run - out, to: s.field.index(at: lx)) }
            if run > 60 { events.avalancheMass += run }
            run = 0; runX = 0
        }
        for i in 0..<n {
            let lx = s.field.center(i)
            let over = s.field.height[i] - s.allowedHeight(lx)
            // Hidden snow stays put: nothing should visibly spill from behind another window.
            guard over > 0.6, s.isVisible(s.originX + lx) else { flush(); continue }
            // Let small amounts collect first, so snow falls in clumps, not a constant dribble.
            guard emitter.rng.chance(min(1, over * dt * 0.5)) || run > 0 else { continue }
            let m = s.field.take((over + 0.8) * cw * s.field.density[i] * max(rate, 0.5), from: i)
            run += m
            runX += m * lx
            if run > 260 { flush() }
        }
        flush()
    }

    private static func slab(_ s: SnowSurface, _ p: AvalancheParameters, emitter: SnowEmitter, dt: Float,
                             events: inout SurfaceEvents) {
        guard p.sensitivity > 0, s.maxHeight > 4 else { return }
        let load = s.field.averageHeight / s.maxHeight
        guard load > 0.35 else { return }
        let chance = p.sensitivity * dt * (load - 0.35) * 0.03 * (s.width / 800)
        guard emitter.rng.chance(chance) else { return }
        let i = emitter.rng.int(s.field.count)
        guard s.field.height[i] > s.maxHeight * 0.45, s.isVisible(s.originX + s.field.center(i)) else { return }
        events.avalancheMass += detach(s, center: i, halfWidth: 5 + emitter.rng.int(11), fraction: emitter.rng.range(0.4, 0.75),
                                       velocity: V2(emitter.rng.signed() * 12, 15), emitter: emitter)
    }

    /// Breaks a bell-shaped piece out of the snow and drops it. Returns the released mass.
    @discardableResult
    static func detach(_ s: SnowSurface, center: Int, halfWidth: Int, fraction: Float, velocity: V2,
                       emitter: SnowEmitter, flags: ParticleFlags = .hitsWindows, onlyVisible: Bool = true) -> Float {
        var total: Float = 0
        let lo = max(0, center - halfWidth), hi = min(s.field.count - 1, center + halfWidth)
        guard lo <= hi else { return 0 }
        for i in lo...hi {
            let x = s.originX + s.field.center(i)
            if onlyVisible && !s.isVisible(x) { continue }
            let t = Float(i - center) / Float(halfWidth + 1)
            let m = s.field.take(s.field.mass[i] * fraction * (1 - t * t), from: i)
            guard m > 0 else { continue }
            let at = V2(x, s.edgeY(x) - s.field.height[i])
            let chunk = m > 12 ? m * 0.55 : 0
            var out: Float = 0
            if chunk > 0 { out += emitter.chunks(mass: chunk, at: at, spread: V2(3, 3), velocity: velocity, jitter: 22, ignoring: s.id) }
            out += emitter.powder(mass: m - chunk, at: at, velocity: velocity, jitter: 26, ignoring: s.id, flags: flags)
            if out < m { s.field.add(m - out, to: i) }
            total += out
        }
        return total
    }

    /// Strong wind strips powder from exposed crests.
    private static func erode(_ s: SnowSurface, _ p: AvalancheParameters, emitter: SnowEmitter, dt: Float) {
        let speed = abs(p.wind)
        guard p.erosion > 0, speed > 80 else { return }
        let expected = (speed - 80) / 100 * p.erosion * s.width / 90 * dt * 2.2
        var n = Int(expected) + (emitter.rng.chance(expected - expected.rounded(.down)) ? 1 : 0)
        let dir: Float = p.wind > 0 ? 1 : -1
        while n > 0 {
            n -= 1
            let i = emitter.rng.int(s.field.count)
            let h = s.field.height[i]
            // Windward slopes and high points are exposed, hollows are sheltered.
            let exposure = clamp(0.4 + dir * s.field.slope[i], 0, 1) * (1 - s.field.compaction[i])
            let x = s.originX + s.field.center(i)
            guard h > 1.5, s.isVisible(x), emitter.rng.chance(exposure) else { continue }
            let m = s.field.take(min(s.field.mass[i] * 0.2, 5), from: i)
            let out = emitter.powder(mass: m, at: V2(x, s.edgeY(x) - h - 1), velocity: V2(p.wind * 0.5, -25), jitter: 22,
                                     ignoring: s.id, grain: 1.6)
            if out < m { s.field.add(m - out, to: i) }
        }
    }
}
