import Foundation
import simd

struct WindParameters: Equatable {
    var direction: Float = 0.6
    var strength: Float = 0.5
    var gustFrequency: Float = 0.4
    var gustIntensity: Float = 0.5
    var randomChanges = true
}

/// Global wind: a slowly wandering base flow plus random gusts with a soft attack and decay.
struct WindSystem {
    /// Points per second of horizontal wind at strength 1.
    static let unit: Float = 55

    private(set) var velocity = V2.zero
    private(set) var gust: Float = 0
    /// Extra wind requested by Magic Clean's gust.
    var override = V2.zero

    private var time: Float = 0
    private var gustTarget: Float = 0
    private var gustRemaining: Float = 0
    private var nextGust: Float = 6
    private var directionOffset: Float = 0
    private var directionTarget: Float = 0
    private var nextDirectionChange: Float = 25
    private var rng: FastRandom

    init(seed: UInt64 = 5) { rng = FastRandom(seed: seed) }

    mutating func step(_ p: WindParameters, dt: Float) {
        time += dt

        nextGust -= dt * p.gustFrequency
        if nextGust <= 0 {
            nextGust = rng.range(3, 11)
            gustRemaining = rng.range(1.2, 4)
            gustTarget = rng.range(0.5, 1) * p.gustIntensity
        }
        if gustRemaining > 0 { gustRemaining -= dt } else { gustTarget = 0 }
        gust += (gustTarget - gust) * (1 - exp(-dt / (gustTarget > gust ? 0.7 : 1.8)))

        if p.randomChanges {
            nextDirectionChange -= dt * max(0.4, p.strength)
            if nextDirectionChange <= 0 {
                nextDirectionChange = rng.range(15, 50)
                directionTarget = rng.range(-0.7, 0.7)
            }
        } else {
            directionTarget = 0
        }
        directionOffset += (directionTarget - directionOffset) * (1 - exp(-dt / 5))

        // Incommensurate sines: smooth, bounded and never visibly periodic.
        let wander = 0.55 + 0.3 * sin(time * 0.13) + 0.22 * sin(time * 0.071 + 1.7) + 0.12 * sin(time * 0.37 + 0.4)
        let dir = clamp(p.direction + directionOffset, -1, 1)
        let speed = (p.strength * wander + gust * (0.6 + p.strength)) * Self.unit
        velocity = V2(dir * speed, sin(time * 0.23) * speed * 0.06) + override
    }
}
