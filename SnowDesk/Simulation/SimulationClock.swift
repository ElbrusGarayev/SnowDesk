import Foundation

/// Fixed-timestep accumulator with an interpolation factor for rendering between steps.
struct SimulationClock {
    var step: Double = 1.0 / 60
    /// A longer gap (sleep, a stall, a hidden display) is dropped instead of being caught up.
    var maximumGap: Double = 0.12
    private(set) var accumulator: Double = 0
    private(set) var lastTime: Double?

    /// Number of fixed steps to run to catch up with `time`.
    mutating func advance(to time: Double) -> Int {
        guard let last = lastTime else { lastTime = time; return 0 }
        guard time > last else { return 0 }
        lastTime = time
        accumulator += min(time - last, maximumGap)
        let n = Int(accumulator / step + 1e-9)
        accumulator = max(0, accumulator - Double(n) * step)
        return n
    }

    var alpha: Float { Float(clamp(accumulator / step, 0, 1)) }

    mutating func reset() { lastTime = nil; accumulator = 0 }
}
