import CoreGraphics
import Foundation
import simd

/// Desired state of a surface, produced from a window snapshot.
struct SurfaceDescriptor: Equatable {
    var kind: SurfaceKind
    var x: Float
    var y: Float
    var width: Float
    var cornerRadius: Float = 0
    var visible: [ClosedRange<Float>] = []
    var occluders: [Occluder] = []
    var order = 0
    /// Free space above the edge (menu bar or top of the display).
    var headroom: Float = .greatestFiniteMagnitude
    var ownerName = ""
    var ownerPID: pid_t = 0
}

/// Owns all surfaces and reconciles them with what is really on screen.
final class SurfaceRegistry {
    /// Back to front: floors first, then windows.
    private(set) var surfaces: [SnowSurface] = []
    private(set) var index = SpatialIndex()
    private var byKind: [SurfaceKind: SnowSurface] = [:]
    var maxWindowHeight: Float = 35
    var maxFloorHeight: Float = 100

    /// Grace period before a vanished window's snow is dropped; long enough to notice that
    /// the user has merely switched to another Space.
    static let releaseDelay = 0.22

    func surface(_ kind: SurfaceKind) -> SnowSurface? { byKind[kind] }

    /// Applies a new set of descriptors.
    /// - Returns: mass dropped because windows shrank.
    @discardableResult
    func reconcile(_ list: [SurfaceDescriptor], now: Double, emitter: SnowEmitter) -> Float {
        var released: Float = 0
        var seen = Set<SurfaceKind>()
        for d in list {
            seen.insert(d.kind)
            let s: SnowSurface
            if let existing = byKind[d.kind] {
                s = existing
                if s.isDormant || s.missingSince != nil {
                    s.isDormant = false
                    s.missingSince = nil
                    s.velocity = .zero
                    if s.width == d.width { s.place(x: d.x, y: d.y) }
                }
                if s.width != d.width {
                    released += resize(s, d, emitter: emitter)
                    s.lastMoveTime = now
                } else if s.originX != d.x || s.topY != d.y {
                    WindowInertiaSystem.moved(s, x: d.x, y: d.y, now: now)
                }
            } else {
                s = SnowSurface(kind: d.kind, originX: d.x, topY: d.y, width: d.width)
                byKind[d.kind] = s
            }
            s.cornerRadius = d.cornerRadius
            s.visible = d.visible
            s.occluders = d.occluders
            s.order = d.order
            s.ownerName = d.ownerName
            s.ownerPID = d.ownerPID
            s.maxHeight = min(s.isFloor ? maxFloorHeight : maxWindowHeight, d.headroom)
        }
        for (kind, s) in byKind where !seen.contains(kind) && s.missingSince == nil && !s.isDormant {
            s.missingSince = now
        }
        rebuild()
        return released
    }

    private func resize(_ s: SnowSurface, _ d: SurfaceDescriptor, emitter: SnowEmitter) -> Float {
        let overlap = min(s.maxX, d.x + d.width) - max(s.originX, d.x)
        var x = d.x
        if overlap < 40 {
            // Jumped somewhere else entirely (tiling, zoom): carry the snow along first.
            s.place(x: d.x, y: d.y)
            x = d.x
        }
        let lost = s.resize(x: x, y: d.y, width: d.width)
        guard lost.left + lost.right > 0 else { return 0 }
        // Part of the unsupported snow is pushed inwards, the rest falls.
        let n = s.field.count
        let reach = min(80, s.width * 0.3)
        s.field.deposit(lost.left * 0.4, at: reach * 0.5, radius: reach * 0.5)
        s.field.deposit(lost.right * 0.4, at: Float(n) * SnowHeightField.cellWidth - reach * 0.5, radius: reach * 0.5)
        s.field.refreshAll()
        return WindowInertiaSystem.spill(s, (lost.left * 0.6, lost.right * 0.6), emitter: emitter)
    }

    /// Drops the snow of windows that were closed, minimised or hidden.
    /// - Parameter spaceChangedAt: windows that vanished around a Space switch are only
    ///   elsewhere, not gone; their snow is kept.
    func releaseMissing(now: Double, spaceChangedAt: Double, emitter: SnowEmitter, effects: EffectSystem) -> Float {
        guard surfaces.contains(where: { $0.missingSince != nil }) else { return 0 }
        // When every window disappears together, a Space switch is the likely reason, and its
        // notification may still be on the way. Wait a little longer for it.
        let allGone = !surfaces.contains { $0.isWindow && $0.missingSince == nil }
        let delay = allGone ? 0.8 : Self.releaseDelay
        var released: Float = 0
        var changed = false
        for s in surfaces {
            guard let since = s.missingSince else { continue }
            if s.isWindow, abs(spaceChangedAt - since) < 1.2 {
                s.missingSince = nil
                s.isDormant = true
                changed = true
                continue
            }
            guard now - since > delay else { continue }
            changed = true
            released += drop(s, emitter: emitter, effects: effects)
            if s.field.totalMass < 0.5 { byKind[s.kind] = nil }
        }
        if changed { rebuild() }
        return released
    }

    /// While the simulation is paused, snow of vanished windows is hidden instead of dropped.
    func hideMissing() {
        var changed = false
        for s in surfaces where s.missingSince != nil { s.missingSince = nil; s.isDormant = true; changed = true }
        if changed { rebuild() }
    }

    /// Releases everything on a surface as falling powder and chunks.
    func drop(_ s: SnowSurface, emitter: SnowEmitter, effects: EffectSystem, flags: ParticleFlags = .hitsWindows) -> Float {
        var total: Float = 0
        var i = 0
        while i < s.field.count {
            let n = min(8, s.field.count - i)
            var m: Float = 0, h: Float = 0
            for j in i..<(i + n) { h = max(h, s.field.height[j]); m += s.field.take(s.field.mass[j], from: j) }
            if m > 0.01 {
                let x = s.originX + s.field.center(i + n / 2)
                let at = V2(x, s.edgeY(x) - h * 0.5)
                let v = V2(emitter.rng.signed() * 14, emitter.rng.range(0, 40))
                let spread = V2(Float(n) * 2, max(2, h * 0.5))
                let chunk = m > 60 ? m * 0.6 : 0
                var out: Float = 0
                if chunk > 0 { out += emitter.chunks(mass: chunk, at: at, spread: spread, velocity: v, jitter: 18, ignoring: s.id, flags: flags) }
                out += emitter.powder(mass: m - chunk, at: at, spread: spread, velocity: v, jitter: 22, ignoring: s.id, flags: flags)
                if m > 30 { effects.dustPuff(at: at, velocity: V2(0, 20)) }
                if out < m { s.field.add(m - out, to: i) }
                total += out
            }
            i += n
        }
        return total
    }

    func remove(_ kind: SurfaceKind) { byKind[kind] = nil; rebuild() }

    var totalMass: Float { byKind.values.reduce(0) { $0 + $1.field.totalMass } }

    func forEachStored(_ body: (SnowSurface) -> Void) { byKind.values.forEach(body) }

    /// Forgets snow on windows that were closed while they were on another Space.
    func pruneDormant(exists: (CGWindowID) -> Bool) -> Float {
        var lost: Float = 0
        for (kind, s) in byKind where s.isDormant {
            if case .window(let id) = kind, !exists(id) { lost += s.field.totalMass; byKind[kind] = nil }
        }
        return lost
    }

    private func rebuild() {
        surfaces = byKind.values.filter { !$0.isDormant }.sorted {
            if $0.isFloor != $1.isFloor { return $0.isFloor }
            if $0.order != $1.order { return $0.order > $1.order }
            return $0.id < $1.id
        }
        var segs: [CollisionSegment] = []
        for (i, s) in surfaces.enumerated() where s.isActive {
            for r in s.visible { segs.append(CollisionSegment(x0: r.lowerBound, x1: r.upperBound, surface: i)) }
        }
        index.rebuild(segs)
    }
}
