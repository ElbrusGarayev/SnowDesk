import CoreGraphics
import Foundation
import simd

/// One crossing of a display: a gently curved path from one edge to the opposite side.
struct SantaFlight {
    enum Entry: CaseIterable { case side, above, below }

    var display: CGDirectDisplayID
    var frame: CGRect
    var entry: Entry
    var start: V2
    var control: V2
    var end: V2
    var duration: Float
    var age: Float = 0
    var previousAge: Float = 0

    /// Half the length of the drawing, so that Santa starts and ends out of sight.
    static let margin: Float = 110

    var isFinished: Bool { age >= duration }
    var facesRight: Bool { end.x > start.x }

    func position(at age: Float) -> V2 {
        let t = clamp(age / duration, 0, 1), u = 1 - t
        return start * (u * u) + control * (2 * u * t) + end * (t * t) + V2(0, sin(age * 2.3) * 5)
    }
    /// Lean along the path; limited, so nobody falls out of the sleigh.
    func slope(at age: Float) -> Float {
        let t = clamp(age / duration, 0, 1), d = (control - start) * (1 - t) + (end - control) * t
        return clamp(atan2(d.y, abs(d.x)), -0.42, 0.42)
    }
}

/// Sends Santa across a display now and then, every time from another place. Purely visual:
/// he touches neither snow nor windows.
struct SantaSystem {
    /// Seconds between two visits.
    static let pause: ClosedRange<Float> = 90...210
    private(set) var flight: SantaFlight?
    private var rng: FastRandom
    private var wait: Float
    private var last: SantaFlight?
    private var glitter: Float = 0

    init(seed: UInt64 = .random(in: 1 ... .max)) {
        rng = FastRandom(seed: seed)
        wait = rng.range(20, 45)      // the first visit comes soon
    }

    mutating func step(dt: Float, displays: [DisplayInfo], isWelcome: Bool, effects: EffectSystem) {
        if var f = flight {
            f.previousAge = f.age
            f.age += dt
            let gone = f.isFinished || !displays.contains { $0.id == f.display && $0.frame == f.frame }
            flight = gone ? nil : f
            if gone { wait = rng.range(Self.pause.lowerBound, Self.pause.upperBound) } else { trail(f, dt, effects) }
        } else if isWelcome {
            wait -= dt
            if wait <= 0, let d = displays.isEmpty ? nil : displays[rng.int(displays.count)] { launch(on: d) }
        }
    }

    mutating func launch(on d: DisplayInfo) {
        guard flight == nil else { return }
        var f = plan(d)
        // Never twice in a row from about the same place.
        for _ in 0..<20 {
            guard let l = last, l.display == d.id, simd_distance(l.start, f.start) < Float(d.frame.height) * 0.3 else { break }
            f = plan(d)
        }
        last = f
        flight = f
    }

    private mutating func plan(_ d: DisplayInfo) -> SantaFlight {
        let w = Float(d.frame.width), h = Float(d.frame.height), m = SantaFlight.margin
        let entry = SantaFlight.Entry.allCases[rng.int(3)]
        var a: V2, b = V2(w + m, h * rng.range(0.1, 0.7))
        switch entry {
        case .side: a = V2(-m, h * rng.range(0.1, 0.75))
        case .above: a = V2(w * rng.range(0.05, 0.35), -m)
        case .below: a = V2(w * rng.range(0.05, 0.35), h + m); b.y = h * rng.range(0.08, 0.45)
        }
        var c = (a + b) / 2 + V2(0, h * rng.signed() * 0.16)
        if rng.chance(0.5) { a.x = w - a.x; b.x = w - b.x; c.x = w - c.x }     // from the right
        let o = V2(Float(d.frame.minX), Float(d.frame.minY))
        return SantaFlight(display: d.id, frame: d.frame, entry: entry, start: a + o, control: c + o, end: b + o,
                           duration: simd_distance(a, b) / rng.range(115, 155))
    }

    /// Stardust behind the sleigh.
    private mutating func trail(_ f: SantaFlight, _ dt: Float, _ effects: EffectSystem) {
        glitter += dt * 16 * effects.amount
        let back: Float = f.facesRight ? -1 : 1, p = f.position(at: f.age)
        while glitter >= 1 {
            glitter -= 1
            var e = EffectParticle()
            e.position = p + V2(back * rng.range(66, 84), 18 + rng.signed() * 12 - f.slope(at: f.age) * 70)
            e.velocity = V2(-back * 18, 6)
            e.size = rng.range(6, 14); e.lifetime = rng.range(0.7, 1.6); e.lift = 14; e.drag = 0.8
            e.rotation = rng.range(0, 1.5); e.angularVelocity = rng.signed()
            e.kind = .sparkle
            effects.emit(e)
        }
    }
}
