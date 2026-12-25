import Foundation

/// Every sound is a filtered-noise or motor voice whose level is steered from outside.
enum Voice: Int, CaseIterable {
    case wind, blower, flame, brush, scrape, vacuum, dryer, spray, steam, landing, avalanche
}

/// Real-time procedural synthesiser. `render` runs on the audio thread: it takes no locks,
/// allocates nothing and touches only preallocated memory. Levels are single aligned floats
/// written by the main thread and smoothed here, so sounds always fade in and out.
final class SoundSynthesizer {
    private struct State {
        var level: Float = 0
        var pitch: Float = 1
        var low: Float = 0, band: Float = 0        // main filter
        var low2: Float = 0, band2: Float = 0      // second filter
        var phase: Float = 0
        var drift: Float = 0, driftTarget: Float = 0
        var grain: Float = 0
        var counter: Int32 = 0
    }

    private let target: UnsafeMutablePointer<Float>
    private let pitchTarget: UnsafeMutablePointer<Float>
    private let master: UnsafeMutablePointer<Float>
    private let states: UnsafeMutablePointer<State>
    private let n = Voice.allCases.count
    private var masterLevel: Float = 0
    private var seed: UInt32 = 0x1234_5678
    private let sampleRate: Float

    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        target = .allocate(capacity: n); target.initialize(repeating: 0, count: n)
        pitchTarget = .allocate(capacity: n); pitchTarget.initialize(repeating: 1, count: n)
        master = .allocate(capacity: 1); master.initialize(to: 0)
        states = .allocate(capacity: n); states.initialize(repeating: State(), count: n)
    }

    deinit { target.deallocate(); pitchTarget.deallocate(); master.deallocate(); states.deallocate() }

    // Main thread.
    func set(_ v: Voice, level: Float, pitch: Float = 1) {
        target[v.rawValue] = clamp(level, 0, 1)
        pitchTarget[v.rawValue] = pitch
    }
    func setMaster(_ v: Float) { master.pointee = clamp(v, 0, 1) }

    @inline(__always) private func noise() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(Int32(bitPattern: seed)) * (1 / 2_147_483_648)
    }

    /// State-variable filter step. Returns (low, band).
    @inline(__always) private func filter(_ x: Float, _ hz: Float, _ damping: Float, _ low: inout Float, _ band: inout Float) {
        let f = min(1.2, 2 * .pi * hz / sampleRate)
        low += f * band
        let high = x - low - damping * band
        band += f * high
    }

    /// Soft, buzzing motor waveform.
    @inline(__always) private func motor(_ s: inout State, _ hz: Float) -> Float {
        s.phase += hz * (1 + s.drift * 0.02) / sampleRate
        if s.phase >= 1 { s.phase -= 1 }
        let p = s.phase * 2 * .pi
        return sin(p) * 0.5 + sin(p * 2 + 0.6) * 0.28 + sin(p * 3 + 1.1) * 0.16 + sin(p * 6) * 0.06
    }

    func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        for i in 0..<frames { left[i] = 0; right[i] = 0 }
        let k = 1 - exp(-1 / (sampleRate * 0.09))
        let kd = 1 - exp(-1 / (sampleRate * 0.35))
        for v in Voice.allCases {
            let j = v.rawValue
            let goal = target[j], pitch = pitchTarget[j]
            guard goal > 0.0005 || states[j].level > 0.0005 else { continue }
            var s = states[j]
            for i in 0..<frames {
                s.level += (goal - s.level) * k
                s.pitch += (pitch - s.pitch) * k
                // A random walk keeps every voice moving, so nothing sounds looped.
                s.counter -= 1
                if s.counter <= 0 { s.counter = Int32(sampleRate * (0.12 + 0.35 * abs(noise()))); s.driftTarget = noise() }
                s.drift += (s.driftTarget - s.drift) * kd
                let w = noise()
                var out: Float = 0
                switch v {
                case .wind:
                    filter(w, 340 * s.pitch * (1 + 0.55 * s.drift), 0.55, &s.low, &s.band)
                    filter(w, 90, 1.1, &s.low2, &s.band2)
                    out = s.band * 0.16 * (1 + 0.5 * s.drift) + s.low2 * 0.5
                case .blower:
                    filter(w, 1500 * s.pitch, 1.0, &s.low, &s.band)
                    filter(w, 420 * s.pitch, 0.9, &s.low2, &s.band2)
                    out = motor(&s, 104 * s.pitch) * 0.2 + s.band * 0.2 + s.band2 * 0.2
                case .flame:
                    filter(w, 210 * (1 + 0.5 * s.drift), 0.9, &s.low, &s.band)
                    filter(w, 900, 1.2, &s.low2, &s.band2)
                    if noise() > 0.9994 { s.grain = 1 }
                    s.grain *= 0.994
                    out = s.low * 1.1 * (0.8 + 0.4 * s.drift) + s.band2 * 0.09 + w * s.grain * 0.18
                case .brush:
                    filter(w, 3400 * s.pitch, 1.3, &s.low, &s.band)
                    out = s.band * 0.24 * (0.7 + 0.5 * s.drift)
                case .scrape:
                    filter(w, 1900 * s.pitch, 0.35, &s.low, &s.band)
                    s.grain += (abs(noise()) - s.grain) * 0.04
                    out = s.band * 0.13 * (0.3 + 1.4 * s.grain)
                case .vacuum:
                    filter(w, 1100 * s.pitch, 0.8, &s.low, &s.band)
                    out = motor(&s, 236 * s.pitch) * 0.12 + s.band * 0.22
                case .dryer:
                    filter(w, 1700 * s.pitch, 1.2, &s.low, &s.band)
                    out = motor(&s, 148 * s.pitch) * 0.08 + s.band * 0.24
                case .spray:
                    filter(w, 4200 * s.pitch, 1.1, &s.low, &s.band)
                    out = s.band * 0.2
                case .steam:
                    filter(w, 6200, 1.4, &s.low, &s.band)
                    out = s.band * 0.16 * (0.75 + 0.4 * s.drift)
                case .landing:
                    filter(w, 360, 1.0, &s.low, &s.band)
                    out = s.low * 0.8
                case .avalanche:
                    filter(w, 170, 0.8, &s.low, &s.band)
                    filter(w, 1300, 1.2, &s.low2, &s.band2)
                    out = s.low * 1.4 + s.band2 * 0.1 * (0.6 + 0.6 * s.drift)
                }
                out *= s.level
                let pan = v == .wind ? s.drift * 0.3 : 0
                left[i] += out * (1 - pan)
                right[i] += out * (1 + pan)
            }
            states[j] = s
        }
        let goal = master.pointee
        for i in 0..<frames {
            masterLevel += (goal - masterLevel) * k
            left[i] = tanh(left[i] * masterLevel)
            right[i] = tanh(right[i] * masterLevel)
        }
    }

    var isSilent: Bool { masterLevel < 0.001 }
}
