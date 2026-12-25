import Foundation
import simd

typealias V2 = SIMD2<Float>

@inline(__always) func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }
@inline(__always) func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
}
@inline(__always) func rotated(_ v: V2, by a: Float) -> V2 {
    let c = cos(a), s = sin(a)
    return V2(v.x * c - v.y * s, v.x * s + v.y * c)
}
@inline(__always) func safeNormalize(_ v: V2, fallback: V2 = V2(1, 0)) -> V2 {
    let l = simd_length(v)
    return l > 1e-4 ? v / l : fallback
}

/// Small, fast, seedable generator. Deterministic so that tests are repeatable.
struct FastRandom {
    private var state: UInt64
    init(seed: UInt64 = 0x9E37_79B9_7F4A_7C15) { state = seed == 0 ? 1 : seed }

    @inline(__always) mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
    /// Uniform in 0..<1
    @inline(__always) mutating func unit() -> Float { Float(next() >> 40) * (1 / 16_777_216) }
    @inline(__always) mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    /// Uniform in -1..<1
    @inline(__always) mutating func signed() -> Float { unit() * 2 - 1 }
    @inline(__always) mutating func chance(_ p: Float) -> Bool { unit() < p }
    @inline(__always) mutating func int(_ n: Int) -> Int { n <= 1 ? 0 : Int(next() >> 33) % n }
}
