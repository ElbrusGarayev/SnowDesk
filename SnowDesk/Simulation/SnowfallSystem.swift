import CoreGraphics
import Foundation
import simd

/// Weather values the simulation actually uses; they ease towards the user's settings.
struct WeatherParameters: Equatable {
    var density: Float = 1, flakeSize: Float = 1, fallSpeed: Float = 1, opacity: Float = 0.9
    var rotation: Float = 1, depth: Float = 1, gravity: Float = 1, turbulence: Float = 1
    var largeFlakes: Float = 1, dust: Float = 1, sparkle: Float = 0.3
    var windDirection: Float = 0.6, windStrength: Float = 0.5
    var gustFrequency: Float = 0.4, gustIntensity: Float = 0.5

    init() {}

    init(_ s: AppSettings) {
        let f = s.snowfall, w = s.wind
        density = f.density; flakeSize = f.flakeSize; fallSpeed = f.fallSpeed; opacity = f.opacity
        rotation = f.rotation; depth = f.depth; gravity = f.gravity; turbulence = f.turbulence
        largeFlakes = f.largeFlakes; dust = f.dust; sparkle = f.sparkle
        windDirection = w.direction; windStrength = w.strength
        gustFrequency = w.gustFrequency; gustIntensity = w.gustIntensity
    }

    mutating func ease(to t: WeatherParameters, _ a: Float) {
        density = mix(density, t.density, a); flakeSize = mix(flakeSize, t.flakeSize, a)
        fallSpeed = mix(fallSpeed, t.fallSpeed, a); opacity = mix(opacity, t.opacity, a)
        rotation = mix(rotation, t.rotation, a); depth = mix(depth, t.depth, a)
        gravity = mix(gravity, t.gravity, a); turbulence = mix(turbulence, t.turbulence, a)
        largeFlakes = mix(largeFlakes, t.largeFlakes, a); dust = mix(dust, t.dust, a)
        sparkle = mix(sparkle, t.sparkle, a)
        windDirection = mix(windDirection, t.windDirection, a)
        windStrength = mix(windStrength, t.windStrength, a)
        gustFrequency = mix(gustFrequency, t.gustFrequency, a)
        gustIntensity = mix(gustIntensity, t.gustIntensity, a)
    }
}

/// Creates natural snowflakes along the top of each display.
struct SnowfallSystem {
    /// Flakes per 1512×982 pt display at density 1.
    static let baseCount: Float = 520
    static let referenceArea: Float = 1512 * 982

    private struct Category {
        var kind: SnowKind, layer: DepthLayer, weight: Float
        var size: ClosedRange<Float>, opacity: ClosedRange<Float>, terminal: ClosedRange<Float>
        /// Chance of landing on a window edge rather than drifting past in front of it.
        var landing: Float
    }

    private static let categories: [Category] = [
        Category(kind: .distant, layer: .background, weight: 0.33, size: 1.3...2.3, opacity: 0.28...0.52, terminal: 22...38, landing: 0.35),
        Category(kind: .small, layer: .midground, weight: 0.30, size: 2.2...3.6, opacity: 0.5...0.75, terminal: 34...56, landing: 0.5),
        Category(kind: .medium, layer: .midground, weight: 0.21, size: 3.6...6, opacity: 0.65...0.9, terminal: 46...74, landing: 0.5),
        Category(kind: .large, layer: .foreground, weight: 0.045, size: 7...12, opacity: 0.5...0.78, terminal: 66...100, landing: 0.2),
        Category(kind: .crystal, layer: .foreground, weight: 0.025, size: 8...13, opacity: 0.65...0.9, terminal: 42...66, landing: 0.3),
        Category(kind: .dust, layer: .background, weight: 0.09, size: 0.8...1.4, opacity: 0.25...0.45, terminal: 10...20, landing: 0)
    ]

    private var carry: [CGDirectDisplayID: Float] = [:]
    var rng = FastRandom(seed: 31337)

    /// - Parameters:
    ///   - quality: 0...1 particle budget factor. Fewer flakes each carry more snow, so
    ///     accumulation speed does not depend on rendering quality.
    /// - Returns: total mass created.
    mutating func spawn(displays: [DisplayInfo], weather w: WeatherParameters, style: FlakeStyle, wind: V2,
                        quality: Float, massScale: Float, maximum: Int, pool: ParticlePool<SnowParticle>,
                        dt: Float) -> Float {
        guard w.density > 0.001 else { return 0 }
        var created: Float = 0
        for d in displays {
            let f = d.frame
            let width = Float(f.width), height = Float(f.height)
            let fall = max(12, 48 * w.fallSpeed)
            // Wind carries flakes sideways, so also seed the upwind side.
            let drift = clamp(wind.x / fall * height * 0.8, -width * 1.2, width * 1.2)
            let x0 = Float(f.minX) + min(0, -drift) - 30, x1 = Float(f.maxX) + max(0, -drift) + 30
            let target = Self.baseCount * w.density * quality * (width * height / Self.referenceArea)
            let rate = target * fall / height * ((x1 - x0) / width)
            var n = (carry[d.id] ?? 0) + rate * dt
            while n >= 1 {
                n -= 1
                guard pool.count < maximum, pool.free > 0 else { break }
                var p = make(w, style: style, massScale: massScale / quality)
                p.position = V2(rng.range(x0, x1), Float(f.minY) - 14 - rng.unit() * 20)
                p.previous = p.position
                p.velocity = V2(wind.x * p.windSensitivity, SimulationEngine.gravity / p.airResistance)
                created += p.mass
                pool.add(p)
            }
            carry[d.id] = min(n, 1)
        }
        return created
    }

    mutating func make(_ w: WeatherParameters, style: FlakeStyle, massScale: Float) -> SnowParticle {
        func weight(_ c: Category) -> Float {
            switch c.kind {
            case .large: return c.weight * w.largeFlakes
            case .crystal: return c.weight * w.largeFlakes * (style == .crystalline ? 3 : style == .soft ? 0 : 1)
            case .dust: return c.weight * w.dust
            default: return c.weight
            }
        }
        var pick = rng.unit() * Self.categories.reduce(0) { $0 + weight($1) }
        var c = Self.categories[0]
        for cat in Self.categories {
            c = cat
            pick -= weight(cat)
            if pick <= 0 { break }
        }

        var p = SnowParticle()
        p.kind = c.kind
        p.layer = c.layer
        let t = rng.unit()
        // The depth effect scales how different the layers are from each other.
        let depthBias: Float = c.layer == .background ? -1 : c.layer == .foreground ? 1 : 0
        let depthScale = pow(1.25, depthBias * (w.depth - 1))
        p.size = mix(c.size.lowerBound, c.size.upperBound, t) * w.flakeSize * depthScale
        p.opacity = rng.range(c.opacity.lowerBound, c.opacity.upperBound) * w.opacity
        let speed = (mix(c.terminal.lowerBound, c.terminal.upperBound, t) * 0.7
            + rng.range(c.terminal.lowerBound, c.terminal.upperBound) * 0.3) * w.fallSpeed * depthScale
        p.airResistance = SimulationEngine.gravity / max(4, speed)
        p.mass = 0.785 * p.size * p.size * 0.165 * massScale
        p.windSensitivity = (c.layer == .background ? 0.7 : c.layer == .foreground ? 1.15 : 1) * rng.range(0.8, 1.2)
        if c.kind == .dust { p.windSensitivity *= 1.4 }
        p.turbulenceSensitivity = rng.range(0.6, 1.3) * (c.kind == .dust ? 1.7 : c.layer == .background ? 0.7 : 1)
        p.rotation = rng.range(0, 6.28)
        p.angularVelocity = rng.signed() * 0.9 * w.rotation
        p.seed = rng.unit()
        let crystalChance: Float = style == .crystalline ? 0.6 : style == .soft ? 0 : 0.22
        switch c.kind {
        case .crystal: p.sprite = Sprite.crystals.lowerBound + UInt8(rng.int(Sprite.crystals.count))
        case .medium where rng.chance(crystalChance):
            p.sprite = Sprite.crystals.lowerBound + UInt8(rng.int(Sprite.crystals.count))
        case .large: p.sprite = Sprite.blurred
        case .medium: p.sprite = Sprite.flakes.lowerBound + UInt8(rng.int(Sprite.flakes.count))
        default: p.sprite = Sprite.dot
        }
        if rng.chance(c.landing) { p.flags = .hitsWindows }
        return p
    }
}

/// Slice numbers in the particle texture array (see TextureManager).
enum Sprite {
    static let dot: UInt8 = 0
    static let blurred: UInt8 = 1
    static let flakes: Range<UInt8> = 2..<5
    static let crystals: Range<UInt8> = 5..<9
    static let chunks: Range<UInt8> = 9..<13
    static let puffs: Range<UInt8> = 13..<16
    static let glint: UInt8 = 16
    static let streak: UInt8 = 17
    static let droplet: UInt8 = 18
    static let count = 19
}
