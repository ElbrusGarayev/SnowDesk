import Foundation
import simd

typealias V3 = SIMD3<Float>
@inline(__always) func v3(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(x, y, z) }

/// Layout shared with Environment.metal (`MeshVertex`).
struct MeshVertex {
    var px: Float, py: Float, pz: Float
    var nx: Float, ny: Float, nz: Float
    /// Material coordinates in metres.
    var u: Float, v: Float
    /// material | light << 8 | object << 16 | flags << 24
    var attributes: UInt32
    /// rgb tint, a = flexibility
    var tint: UInt32
}

/// Layout shared with Environment.metal (`MeshInstance`).
struct MeshInstance {
    var transform: simd_float4x4 = matrix_identity_float4x4
    var tint = SIMD4<Float>(1, 1, 1, 1)
    /// x: object id added to the vertex's, y: snow load for moving meshes, z: glow, w: seed
    var data = SIMD4<Float>(0, 0, 1, 0)
}

/// Smooth value noise for terrain and rocks.
enum Noise {
    @inline(__always) static func hash(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
        var h = UInt32(bitPattern: x) &* 374_761_393 &+ UInt32(bitPattern: y) &* 668_265_263 &+ UInt32(bitPattern: z) &* 2_147_483_647
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Float(h & 0xFFFFFF) / Float(0xFFFFFF) * 2 - 1
    }
    static func value(_ p: V3) -> Float {
        let i = floor(p), f = p - i
        let u = f * f * f * (f * (f * 6 - 15) + 10)
        let x = Int32(i.x), y = Int32(i.y), z = Int32(i.z)
        func l(_ dy: Int32, _ dz: Int32) -> Float { mix(hash(x, y + dy, z + dz), hash(x + 1, y + dy, z + dz), u.x) }
        return mix(mix(l(0, 0), l(1, 0), u.y), mix(l(0, 1), l(1, 1), u.y), u.z)
    }
    static func fbm(_ p: V3, octaves: Int = 5) -> Float {
        var a: Float = 0.5, s: Float = 0, q = p
        for _ in 0..<octaves { s += a * value(q); a *= 0.5; q = v3(q.x * 1.62 + q.z * 1.21 + 7.1, q.y * 2.02 + 3.3, q.z * 1.62 - q.x * 1.21 + 1.7) }
        return s
    }
    /// Sharp crests, for mountains.
    static func ridged(_ p: V3, octaves: Int = 7) -> Float {
        var a: Float = 0.5, s: Float = 0, w: Float = 1, q = p
        for _ in 0..<octaves {
            var n = 1 - abs(value(q)); n *= n
            s += n * a * w
            w = clamp(n * 1.6, 0, 1); a *= 0.5
            q = v3(q.x * 1.6 + q.z * 1.2 + 5.1, q.y * 2 + 1.3, q.z * 1.6 - q.x * 1.2 + 9.7)
        }
        return s
    }
}

/// Collects triangles. All shapes carry real normals and metric material coordinates.
struct MeshBuilder {
    var vertices: [MeshVertex] = []
    var indices: [UInt32] = []
    var material = SurfaceMaterial.wood
    var tint = V3(1, 1, 1)
    /// 0 = none; otherwise the glow of this surface follows the light table entry (object, light).
    var light: UInt32 = 0
    var object: UInt32 = 0
    var flex: Float = 0
    var transform = matrix_identity_float4x4

    init() {}

    @discardableResult
    mutating func vertex(_ p: V3, _ n: V3, _ uv: V2, flex f: Float? = nil) -> UInt32 {
        let q = transform * SIMD4(p, 1), m = transform * SIMD4(n, 0)
        let nn = simd_normalize(v3(m.x, m.y, m.z))
        let c = simd_clamp(tint, V3(repeating: 0), V3(repeating: 1)) * 255
        let a = clamp(f ?? flex, 0, 1) * 255
        vertices.append(MeshVertex(px: q.x, py: q.y, pz: q.z, nx: nn.x, ny: nn.y, nz: nn.z, u: uv.x, v: uv.y,
                                   attributes: material.rawValue | (light & 255) << 8 | (object & 127) << 16,
                                   tint: UInt32(c.x) | UInt32(c.y) << 8 | UInt32(c.z) << 16 | UInt32(a) << 24))
        return UInt32(vertices.count - 1)
    }

    mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) { indices.append(a); indices.append(b); indices.append(c) }

    /// Runs `body` with an additional local transform.
    mutating func with(_ t: simd_float4x4, _ body: (inout MeshBuilder) -> Void) {
        let old = transform
        transform = old * t
        body(&self)
        transform = old
    }

    /// Counter-clockwise quad seen from the front.
    mutating func quad(_ a: V3, _ b: V3, _ c: V3, _ d: V3, uv scale: Float = 1) {
        let n = simd_normalize(simd_cross(b - a, d - a))
        let w = simd_length(b - a) * scale, h = simd_length(d - a) * scale
        let i = vertex(a, n, V2(0, 0)); vertex(b, n, V2(w, 0)); vertex(c, n, V2(w, h)); vertex(d, n, V2(0, h))
        triangle(i, i + 1, i + 2); triangle(i, i + 2, i + 3)
    }

    mutating func box(_ c: V3, _ s: V3) {
        let h = s / 2
        func p(_ x: Float, _ y: Float, _ z: Float) -> V3 { c + v3(x * h.x, y * h.y, z * h.z) }
        quad(p(-1, -1, 1), p(1, -1, 1), p(1, 1, 1), p(-1, 1, 1))
        quad(p(1, -1, -1), p(-1, -1, -1), p(-1, 1, -1), p(1, 1, -1))
        quad(p(1, -1, 1), p(1, -1, -1), p(1, 1, -1), p(1, 1, 1))
        quad(p(-1, -1, -1), p(-1, -1, 1), p(-1, 1, 1), p(-1, 1, -1))
        quad(p(-1, 1, 1), p(1, 1, 1), p(1, 1, -1), p(-1, 1, -1))
        quad(p(-1, -1, -1), p(1, -1, -1), p(1, -1, 1), p(-1, -1, 1))
    }

    /// Tapered tube between two points, with optional end caps.
    mutating func tube(_ a: V3, _ b: V3, _ r0: Float, _ r1: Float, sides: Int = 10, caps: Bool = true) {
        let d = simd_normalize(b - a), len = simd_length(b - a)
        let s = simd_normalize(simd_cross(d, abs(d.y) > 0.9 ? v3(1, 0, 0) : v3(0, 1, 0))), t = simd_cross(d, s)
        let base = UInt32(vertices.count)
        for i in 0...sides {
            let g = Float(i) / Float(sides) * 2 * .pi
            let n = s * cos(g) + t * sin(g)
            vertex(a + n * r0, n, V2(g * max(r0, r1), 0)); vertex(b + n * r1, n, V2(g * max(r0, r1), len))
        }
        for i in 0..<UInt32(sides) {
            let k = base + i * 2
            triangle(k, k + 1, k + 2); triangle(k + 1, k + 3, k + 2)
        }
        guard caps else { return }
        for (c, r, n) in [(a, r0, -d), (b, r1, d)] where r > 0.004 {
            let m = vertex(c, n, V2(0, 0))
            for i in 0...sides {
                let g = Float(i) / Float(sides) * 2 * .pi
                vertex(c + (s * cos(g) + t * sin(g)) * r, n, V2(cos(g) * r, sin(g) * r))
            }
            for i in 1...UInt32(sides) { triangle(m, m + i, m + i + 1) }
        }
    }

    /// Rectangular beam between two points.
    mutating func beam(_ a: V3, _ b: V3, _ w: Float, _ h: Float) {
        let d = simd_normalize(b - a)
        let s = simd_normalize(simd_cross(abs(d.y) > 0.95 ? v3(0, 0, 1) : v3(0, 1, 0), d)), u = simd_cross(d, s)
        let m = simd_float4x4(SIMD4(s, 0), SIMD4(d, 0), SIMD4(u, 0), SIMD4((a + b) / 2, 1))
        with(m) { $0.box(.zero, v3(w, simd_length(b - a), h)) }
    }

    /// Smooth grid over a parametric surface.
    mutating func surface(_ nu: Int, _ nv: Int, uv scale: V2 = V2(1, 1), flip: Bool = false, _ f: (Float, Float) -> V3) {
        let base = UInt32(vertices.count)
        var p = [V3](repeating: .zero, count: (nu + 1) * (nv + 1))
        for j in 0...nv { for i in 0...nu { p[j * (nu + 1) + i] = f(Float(i) / Float(nu), Float(j) / Float(nv)) } }
        for j in 0...nv {
            for i in 0...nu {
                let a = p[j * (nu + 1) + max(0, i - 1)], b = p[j * (nu + 1) + min(nu, i + 1)]
                let c = p[max(0, j - 1) * (nu + 1) + i], d = p[min(nv, j + 1) * (nu + 1) + i]
                var n = simd_cross(b - a, d - c)
                n = simd_length(n) > 1e-12 ? simd_normalize(n) : v3(0, 1, 0)
                vertex(p[j * (nu + 1) + i], flip ? -n : n, V2(Float(i) / Float(nu), Float(j) / Float(nv)) * scale)
            }
        }
        let w = UInt32(nu + 1)
        for j in 0..<UInt32(nv) {
            for i in 0..<UInt32(nu) {
                let k = base + j * w + i
                triangle(k, k + 1, k + w + 1); triangle(k, k + w + 1, k + w)
            }
        }
    }

    /// Ground as a height field, denser towards the camera at +z.
    mutating func terrain(x: ClosedRange<Float>, z: ClosedRange<Float>, _ nx: Int, _ nz: Int, bias: Float = 1, _ h: (Float, Float) -> Float) {
        surface(nx, nz, uv: V2(x.upperBound - x.lowerBound, z.upperBound - z.lowerBound)) { u, v in
            let px = mix(x.lowerBound, x.upperBound, u), pz = mix(z.upperBound, z.lowerBound, pow(v, bias))
            return v3(px, h(px, pz), pz)
        }
    }

    mutating func rock(_ c: V3, _ r: V3, seed: Float, detail: Int = 20) {
        surface(detail * 2, detail, uv: V2(6 * r.x, 3 * r.y)) { u, v in
            let a = u * 2 * .pi, b = (v - 0.5) * .pi
            let d = v3(cos(b) * cos(-a), sin(b), cos(b) * sin(-a))
            // Flattened by a few random planes, which gives broken, angular faces.
            var k: Float = 1
            for i in 0..<9 {
                let s = seed * 13.1 + Float(i) * 7.7
                let n = simd_normalize(v3(sin(s), sin(s * 1.7 + 1), cos(s * 2.3)))
                let q = simd_dot(d, n)
                if q > 0.1 { k = min(k, (0.72 + 0.16 * sin(s * 3.1)) / q) }
            }
            k = min(k, 1.05) + 0.1 * Noise.fbm(d * 2.4 + V3(repeating: seed * 9), octaves: 5)
            return c + d * r * k
        }
    }

    /// Solid of revolution about the y axis; `profile` holds (radius, height) from bottom to top.
    mutating func lathe(_ c: V3, _ profile: [V2], sides: Int = 16) {
        surface(sides, profile.count - 1, uv: V2(1, 1)) { u, v in
            let i = v * Float(profile.count - 1), p = profile[Int(i.rounded())], a = -u * 2 * .pi
            return c + v3(cos(a) * p.x, p.y, sin(a) * p.x)
        }
    }
}

enum Transform {
    static func move(_ p: V3) -> simd_float4x4 { var m = matrix_identity_float4x4; m.columns.3 = SIMD4(p, 1); return m }
    static func scale(_ s: V3) -> simd_float4x4 { simd_float4x4(diagonal: SIMD4(s, 1)) }
    static func rotate(_ a: Float, _ axis: V3) -> simd_float4x4 { simd_float4x4(simd_quatf(angle: a, axis: axis)) }
    static func place(_ p: V3, yaw: Float = 0, scale s: Float = 1) -> simd_float4x4 { move(p) * rotate(yaw, v3(0, 1, 0)) * scale(V3(repeating: s)) }
}

/// Reusable plants, vehicles and creatures.
enum Prototypes {
    /// A conifer built from whorls of drooping branches covered in needle twigs.
    static func pine(seed: UInt64, height h: Float = 10, density: Float = 1, bare: Float = 0.07) -> MeshBuilder {
        var m = MeshBuilder(), r = FastRandom(seed: seed)
        m.material = .bark
        m.tint = v3(0.9, 0.8, 0.72)
        let radius = h * 0.022
        for i in 0..<8 {
            let a = Float(i) / 8, b = Float(i + 1) / 8
            m.flex = a * a * 0.35
            m.tube(v3(0, a * h, 0), v3(0, b * h, 0), radius * (1.05 - a), radius * (1.05 - b), sides: 12, caps: false)
        }
        // Sparse trees for the distance get broader twigs, so their crowns stay closed.
        let wide = max(1, 0.9 / density)
        let whorls = Int(h * 3.4 * density)
        for w in 0..<whorls {
            let t = bare + (1 - bare) * pow(Float(w) / Float(whorls), 0.92)
            let y = t * h
            let reach = h * 0.24 * pow(1 - t, 0.8) * r.range(0.8, 1.12) + 0.12
            let n = Int(5 + 3 * (1 - t))
            let spin = r.range(0, 6.28)
            for k in 0..<n {
                let a = spin + Float(k) / Float(n) * 2 * .pi + r.signed() * 0.25
                let out = v3(cos(a), 0, sin(a)), side = v3(-sin(a), 0, cos(a))
                let len = reach * r.range(0.7, 1.12)
                let droop = mix(0.42, -0.25, t) * r.range(0.7, 1.2)
                func at(_ s: Float) -> V3 { v3(0, y, 0) + out * (len * s) + v3(0, -len * (droop * s + 0.16 * s * s) + 0.12 * len * s * s * s, 0) }
                let green = r.range(0.75, 1.15)
                m.material = .bark
                m.tint = v3(0.7, 0.62, 0.56)
                m.flex = 0.25 + t * 0.3
                m.tube(at(0), at(0.55), 0.012 * len + 0.006, 0.006 * len + 0.004, sides: 5, caps: false)
                m.material = .vegetation
                m.tint = v3(0.115 * green, 0.19 * green, 0.105 * green)
                let twigs = max(5, Int(len * 6.5 * density))
                for j in 0..<twigs {
                    let s = 0.1 + 0.92 * Float(j) / Float(twigs)
                    let p = at(s)
                    let d = simd_normalize(at(min(1.05, s + 0.05)) - p)
                    let l = (0.2 + 0.32 * len * (1.05 - s)) * r.range(0.75, 1.2)
                    let f0 = 0.2 + 0.5 * s + t * 0.2
                    for q in [Float(-1), 1] {
                        let dir = simd_normalize(d * 0.75 + side * q * r.range(0.6, 1) + v3(0, r.range(-0.35, 0.05), 0))
                        twig(&m, p, dir, l, f0, &r, width: wide)
                    }
                    if j == twigs - 1 { twig(&m, p, d, l * 1.3, f0, &r, width: wide) }
                }
            }
        }
        m.flex = 0.8
        twig(&m, v3(0, h * 0.97, 0), v3(0, 1, 0), h * 0.05, 0.8, &r)
        return m
    }

    /// Two crossed cards; the shader cuts individual needles out of them.
    static func twig(_ m: inout MeshBuilder, _ p: V3, _ d: V3, _ l: Float, _ flex: Float, _ r: inout FastRandom, width: Float = 1) {
        let w = min(0.1, 0.05 + l * 0.09) * width
        var s = simd_cross(d, v3(0, 1, 0))
        s = simd_length(s) > 0.05 ? simd_normalize(s) : v3(1, 0, 0)
        let up = simd_cross(s, d)
        let sag = v3(0, -l * 0.18, 0)
        for (e, n) in [(s, simd_normalize(up + d * 0.25)), (up, simd_normalize(s * 0.4 + up * 0.8))] {
            let o = r.unit() * 13
            let i = m.vertex(p - e * w, n, V2(-1, o), flex: flex)
            m.vertex(p + e * w, n, V2(1, o), flex: flex)
            m.vertex(p + d * l + sag + e * w * 0.45, n, V2(1, o + l), flex: min(1, flex + 0.2))
            m.vertex(p + d * l + sag - e * w * 0.45, n, V2(-1, o + l), flex: min(1, flex + 0.2))
            m.triangle(i, i + 1, i + 2); m.triangle(i, i + 2, i + 3)
        }
    }

    static func bamboo(seed: UInt64, height h: Float = 7) -> MeshBuilder {
        var m = MeshBuilder(), r = FastRandom(seed: seed)
        for _ in 0..<9 {
            let base = v3(r.signed() * 0.8, 0, r.signed() * 0.8), lean = v3(r.signed() * 0.16, 0, r.signed() * 0.16)
            let hh = h * r.range(0.7, 1.1)
            func at(_ t: Float) -> V3 { base + v3(0, hh * t, 0) + lean * (hh * t * t) }
            m.material = .bark
            m.tint = v3(0.55, 0.72, 0.36) * r.range(0.75, 1.05)
            let n = Int(hh / 0.42)
            for i in 0..<n {
                let a = Float(i) / Float(n), b = Float(i + 1) / Float(n)
                m.flex = a * a * 0.8
                m.tube(at(a), at(b - 0.004), 0.042 * (1.1 - a), 0.040 * (1.1 - b), sides: 9, caps: false)
                m.tube(at(b - 0.006), at(b), 0.048 * (1.1 - b), 0.048 * (1.1 - b), sides: 9, caps: false)
            }
            m.material = .vegetation
            for _ in 0..<150 {
                let t = r.range(0.35, 1), a = r.range(0, 6.28)
                let p = at(t) + v3(cos(a), r.signed() * 0.3, sin(a)) * r.range(0.05, 0.75) * (1.25 - t * 0.6)
                m.tint = v3(0.16, 0.3, 0.09) * r.range(0.7, 1.35)
                leaf(&m, p, simd_normalize(v3(cos(a), -0.9, sin(a))), r.range(0.16, 0.3), 0.022, 0.55 + 0.4 * t)
            }
        }
        return m
    }

    /// Bare branching tree with a few leaves left.
    static func maple(seed: UInt64, height h: Float = 5, leaves: Int, color: V3) -> MeshBuilder {
        var m = MeshBuilder(), r = FastRandom(seed: seed), ends: [(V3, V3, Float)] = []
        func branch(_ m: inout MeshBuilder, _ p: V3, _ d: V3, _ l: Float, _ w: Float, _ depth: Int) {
            m.material = .bark
            m.tint = v3(0.62, 0.52, 0.46)
            var q = p, dir = d
            for i in 0..<3 {
                let nx = simd_normalize(dir + v3(r.signed(), r.signed() * 0.5 + 0.12, r.signed()) * 0.28)
                let e = q + nx * l / 3
                m.flex = clamp(q.y / h, 0, 1) * (depth < 2 ? 0.25 : 0.7)
                m.tube(q, e, w * (1 - Float(i) * 0.15), w * (0.85 - Float(i) * 0.15), sides: depth < 2 ? 10 : 5, caps: false)
                q = e; dir = nx
            }
            if depth >= 4 { ends.append((q, dir, 0.8)); return }
            for _ in 0..<(depth == 0 ? 4 : 3) {
                branch(&m, q, simd_normalize(dir * 0.8 + v3(r.signed(), r.signed() * 0.35 + 0.2, r.signed())), l * r.range(0.62, 0.8), w * 0.6, depth + 1)
            }
        }
        branch(&m, .zero, v3(0.05, 1, 0.02), h * 0.3, h * 0.026, 0)
        m.material = .vegetation
        guard leaves > 0 else { return m }
        for _ in 0..<leaves {
            let e = ends[r.int(ends.count)]
            m.tint = color * r.range(0.6, 1.25)
            let p = e.0 + v3(r.signed(), r.signed(), r.signed()) * 0.32
            leaf(&m, p, simd_normalize(v3(r.signed(), -0.6, r.signed())), r.range(0.07, 0.12), 0.05, 0.85)
        }
        return m
    }

    static func leaf(_ m: inout MeshBuilder, _ p: V3, _ d: V3, _ l: Float, _ w: Float, _ flex: Float) {
        var s = simd_cross(d, v3(0.3, 1, 0.2)); s = simd_normalize(s)
        let n = simd_normalize(simd_cross(s, d) * 0.7 + v3(0, 0.6, 0.3))
        // u = 9 marks a solid leaf for the shader.
        let i = m.vertex(p, n, V2(9, 0), flex: flex)
        m.vertex(p + d * l * 0.45 + s * w, n, V2(9, 0), flex: flex); m.vertex(p + d * l, n, V2(9, 0), flex: flex); m.vertex(p + d * l * 0.45 - s * w, n, V2(9, 0), flex: flex)
        m.triangle(i, i + 1, i + 2); m.triangle(i, i + 2, i + 3)
    }

    /// Sedan or cab, 4.7 m long, facing +z, wheels on y = 0. Light 1 = headlights, 2 = tail lights.
    static func car(taxi: Bool, tint: V3, seed: Float = 0) -> MeshBuilder {
        var m = MeshBuilder()
        // (z, sill, waist, roof, half width at waist, half width at roof)
        let s: [[Float]] = [[-2.34, 0.42, 0.72, 0.72, 0.74, 0.7], [-2.25, 0.3, 0.92, 0.92, 0.86, 0.8], [-1.75, 0.26, 0.99, 1.0, 0.91, 0.82],
                            [-1.35, 0.25, 1.0, 1.1, 0.92, 0.76], [-0.75, 0.25, 0.98, 1.43, 0.93, 0.63], [-0.1, 0.25, 0.96, 1.48, 0.93, 0.62],
                            [0.45, 0.25, 0.94, 1.42, 0.93, 0.63], [1.12, 0.25, 0.93, 0.98, 0.92, 0.78], [1.8, 0.26, 0.86, 0.88, 0.89, 0.78],
                            [2.2, 0.28, 0.74, 0.76, 0.83, 0.74], [2.36, 0.4, 0.6, 0.6, 0.72, 0.66]]
        func ring(_ k: Int, _ j: Int) -> V3 {
            let q = s[k]
            let pts: [V2] = [V2(q[4] * 0.93, q[1]), V2(q[4], mix(q[1], q[2], 0.45)), V2(q[4] * 0.97, q[2]), V2(q[5], q[3] - 0.05 * (q[3] - q[2])),
                             V2(q[5] * 0.8, q[3] + 0.02), V2(0, q[3] + 0.045)]
            let i = j < 6 ? j : 10 - j
            return v3(j < 6 ? pts[i].x : -pts[i].x, pts[i].y, q[0])
        }
        for k in 0..<(s.count - 1) {
            for j in 0..<10 {
                let a = ring(k, j), b = ring(k, j + 1), c = ring(k + 1, j + 1), d = ring(k + 1, j)
                let glass = (j == 2 || j == 7) && k >= 3 && k <= 6 || (3...6).contains(j) && (k == 3 || k == 6)
                m.material = glass ? .glass : .paint
                m.tint = glass ? v3(0.05, 0.06, 0.075) : tint
                m.quad(d, c, b, a)
            }
        }
        m.material = .paint; m.tint = tint
        for k in [0, s.count - 1] {
            let c = v3(0, (s[k][1] + s[k][3]) / 2, s[k][0])
            for j in 0..<10 {
                let n = v3(0, 0, k == 0 ? -1 : 1), i = m.vertex(c, n, .zero)
                m.vertex(ring(k, j), n, .zero); m.vertex(ring(k, j + 1), n, .zero)
                m.triangle(i, i + 1, i + 2)
            }
        }
        m.tint = v3(0.03, 0.03, 0.035)
        m.material = .metal
        m.box(v3(0, 0.3, 0), v3(1.6, 0.18, 4.3))
        for z in [Float(-1.42), 1.45] {
            for x in [Float(-0.82), 0.82] {
                m.material = .asphalt; m.tint = v3(0.05, 0.05, 0.055)
                m.tube(v3(x - 0.12, 0.33, z), v3(x + 0.12, 0.33, z), 0.33, 0.33, sides: 22)
                m.material = .metal; m.tint = v3(0.5, 0.5, 0.52)
                m.tube(v3(x - 0.125, 0.33, z), v3(x + 0.125, 0.33, z), 0.2, 0.2, sides: 16)
            }
        }
        m.material = .glass
        for x in [Float(-0.6), 0.6] {
            m.light = 1; m.tint = v3(1, 0.93, 0.8); m.box(v3(x, 0.64, 2.27), v3(0.34, 0.14, 0.14))
            m.light = 2; m.tint = v3(1, 0.06, 0.03); m.box(v3(x, 0.8, -2.27), v3(0.36, 0.14, 0.1))
        }
        m.light = 0
        if taxi {
            m.material = .paper; m.light = 3; m.tint = v3(1, 0.85, 0.5); m.box(v3(0, 1.62, -0.15), v3(0.62, 0.17, 0.2)); m.light = 0
        }
        return m
    }

    /// Red paper lantern hanging from the origin.
    static func lantern(red: Bool) -> MeshBuilder {
        var m = MeshBuilder()
        m.material = .wood; m.tint = v3(0.08, 0.06, 0.05)
        m.tube(v3(0, 0, 0), v3(0, -0.22, 0), 0.008, 0.008, sides: 4)
        m.tube(v3(0, -0.2, 0), v3(0, -0.26, 0), 0.11, 0.11, sides: 14)
        m.tube(v3(0, -0.75, 0), v3(0, -0.8, 0), 0.1, 0.1, sides: 14)
        m.material = .paper; m.light = 1; m.tint = red ? v3(1, 0.2, 0.06) : v3(1, 0.56, 0.2)
        m.lathe(.zero, (0...24).map { i in
            let t = Float(i) / 24, a = (t - 0.5) * 2.5
            return V2(0.2 * cos(a) + 0.03 + 0.006 * sin(t * 75), -0.75 + 0.5 * t)
        }, sides: 24)
        m.light = 0
        return m
    }

    static func deer() -> MeshBuilder {
        var m = MeshBuilder()
        m.material = .bark; m.tint = v3(0.5, 0.33, 0.2)
        func limb(_ a: V3, _ b: V3, _ r0: Float, _ r1: Float) { m.tube(a, b, r0, r1, sides: 10) }
        m.surface(18, 14, uv: V2(1, 1)) { u, v in
            let a = u * 2 * .pi, z = (v - 0.5) * 1.15, w = sqrt(max(0, 1 - pow(abs(v - 0.5) * 2, 3.2)))
            return v3(cos(a) * 0.17 * w, 0.92 + sin(a) * 0.21 * w + 0.05 * z, z)
        }
        for (x, z) in [(Float(-0.1), Float(0.4)), (0.1, 0.42), (-0.1, -0.42), (0.1, -0.4)] {
            limb(v3(x, 0.86, z), v3(x, 0.45, z + 0.03), 0.065, 0.034); limb(v3(x, 0.46, z + 0.03), v3(x, 0, z), 0.032, 0.022)
        }
        limb(v3(0, 1.0, 0.45), v3(0, 1.42, 0.72), 0.12, 0.07)
        limb(v3(0, 1.42, 0.66), v3(0, 1.36, 0.98), 0.085, 0.04)
        for x in [Float(-1), 1] {
            limb(v3(x * 0.05, 1.48, 0.68), v3(x * 0.17, 1.58, 0.64), 0.035, 0.008)
            m.tint = v3(0.45, 0.37, 0.27)
            let a = v3(x * 0.05, 1.5, 0.7), b = v3(x * 0.22, 1.78, 0.58), c = v3(x * 0.2, 1.98, 0.74)
            limb(a, b, 0.016, 0.012); limb(b, c, 0.012, 0.006); limb(b, v3(x * 0.32, 1.92, 0.5), 0.011, 0.005)
            limb((a + b) / 2, v3(x * 0.12, 1.74, 0.82), 0.011, 0.005)
            m.tint = v3(0.5, 0.33, 0.2)
        }
        m.tint = v3(0.85, 0.8, 0.72); limb(v3(0, 1, -0.56), v3(0, 0.84, -0.64), 0.045, 0.02)
        return m
    }

    /// One bird; the vertex shader flaps vertices by |x|.
    static func bird() -> MeshBuilder {
        var m = MeshBuilder()
        m.material = .soil; m.tint = v3(0.05, 0.05, 0.06)
        m.tube(v3(0, 0, -0.2), v3(0, 0, 0.18), 0.02, 0.05, sides: 6)
        for s in [Float(-1), 1] {
            m.quad(v3(0, 0.01, -0.09), v3(s * 0.3, 0.04, -0.05), v3(s * 0.32, 0.04, 0.05), v3(0, 0.01, 0.1))
            m.quad(v3(s * 0.3, 0.04, -0.05), v3(s * 0.62, 0.02, -0.12), v3(s * 0.6, 0.02, -0.07), v3(s * 0.32, 0.04, 0.05))
        }
        return m
    }

    static func person(coat: V3) -> MeshBuilder {
        var m = MeshBuilder()
        m.material = .soil; m.tint = coat
        m.lathe(.zero, [V2(0.2, 0.72), V2(0.23, 0.9), V2(0.2, 1.15), V2(0.23, 1.38), V2(0.14, 1.5), V2(0.05, 1.54)], sides: 12)
        for x in [Float(-1), 1] { m.tube(v3(x * 0.25, 1.4, 0), v3(x * 0.27, 0.88, 0.08), 0.065, 0.05, sides: 7) }
        m.tint = v3(0.06, 0.06, 0.08)
        for x in [Float(-1), 1] { m.tube(v3(x * 0.09, 0.8, 0), v3(x * 0.1, 0, x * 0.13), 0.085, 0.06, sides: 7) }
        m.tint = v3(0.55, 0.38, 0.3); m.lathe(v3(0, 1.62, 0), [V2(0.02, -0.11), V2(0.09, -0.04), V2(0.095, 0.05), V2(0.02, 0.12)], sides: 10)
        m.tint = coat * 0.6; m.lathe(v3(0, 1.66, 0), [V2(0.103, 0), V2(0.1, 0.06), V2(0.02, 0.12)], sides: 10)
        return m
    }
}
