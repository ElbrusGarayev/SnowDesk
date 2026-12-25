import simd

enum CollisionSystem {
    /// The surface a particle came to rest on during the last step, if any.
    @inline(__always)
    static func landing(of p: SnowParticle, in registry: SurfaceRegistry, dt: Float) -> SnowSurface? {
        guard p.velocity.y > 0 || p.kind == .chunk || p.kind == .powder else { return nil }
        var hit: SnowSurface?
        var hitY = Float.greatestFiniteMagnitude
        let reach = max(7, (p.position.y - p.previous.y) + 5)
        let released = p.kind == .chunk || p.kind == .powder
        registry.index.forEach(at: p.position.x) { seg in
            let s = registry.surfaces[seg.surface]
            guard s.isFloor || p.flags.contains(.hitsWindows), s.id != p.ignoredSurface || p.age > 0.35 && s.isFloor else { return }
            let y = s.surfaceY(p.position.x)
            guard p.position.y >= y, y < hitY else { return }
            // Falling flakes must have just crossed the surface. Released snow that is blown
            // sideways into a drift is caught by it as well.
            let depth = p.position.y - y
            let inside = released && p.age > 0.12 && p.position.y <= s.edgeY(p.position.x)
            if depth <= reach || inside { hit = s; hitY = y }
        }
        return hit
    }
}
