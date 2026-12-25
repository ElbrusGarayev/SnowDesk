import Foundation
import simd

/// Divergence-free (curl) noise, precomputed on a periodic grid and sampled bilinearly.
/// Two drifting octaves of the same grid keep it from ever visibly repeating.
struct TurbulenceField {
    static let n = 64
    private let grid: [V2]
    private var time: Float = 0

    init(seed: UInt64 = 77) {
        var rng = FastRandom(seed: seed)
        struct Wave { var kx: Float, ky: Float, a: Float, p: Float }
        let waves: [Wave] = (0..<18).map { _ in
            let kx = Float(rng.int(9) - 4), ky = Float(rng.int(9) - 4)
            let k = max(1, sqrt(kx * kx + ky * ky))
            return Wave(kx: kx, ky: ky, a: 1 / pow(k, 1.2), p: rng.range(0, 2 * .pi))
        }
        let n = Self.n
        var g = [V2](repeating: .zero, count: n * n)
        var sum: Float = 0
        for j in 0..<n {
            for i in 0..<n {
                let x = Float(i) / Float(n) * 2 * .pi, y = Float(j) / Float(n) * 2 * .pi
                var v = V2.zero
                for w in waves {
                    // Velocity = curl of the stream function sin(kx·x + ky·y + p).
                    let c = w.a * cos(w.kx * x + w.ky * y + w.p)
                    v += V2(w.ky * c, -w.kx * c)
                }
                g[j * n + i] = v
                sum += simd_length_squared(v)
            }
        }
        let rms = sqrt(sum / Float(n * n))
        grid = g.map { $0 / rms }
    }

    mutating func advance(_ dt: Float) { time += dt }

    @inline(__always)
    private func lookup(_ p: V2) -> V2 {
        let f = simd.floor(p)
        let t = p - f
        let mask = Self.n - 1
        let x0 = Int(f.x) & mask, y0 = Int(f.y) & mask
        let x1 = (x0 + 1) & mask, y1 = (y0 + 1) & mask
        return grid.withUnsafeBufferPointer { b in
            let a = b[y0 * Self.n + x0] * (1 - t.x) + b[y0 * Self.n + x1] * t.x
            let c = b[y1 * Self.n + x0] * (1 - t.x) + b[y1 * Self.n + x1] * t.x
            return a * (1 - t.y) + c * t.y
        }
    }

    /// Roughly unit RMS velocity at a point in desktop space.
    @inline(__always)
    func sample(_ p: V2) -> V2 {
        let a = lookup(p * 0.028 + V2(time * 0.55, -time * 0.35))
        let b = lookup(p * 0.0113 + V2(-time * 0.21, time * 0.17) + V2(19.3, 7.1))
        return a * 0.55 + b * 0.8
    }
}
