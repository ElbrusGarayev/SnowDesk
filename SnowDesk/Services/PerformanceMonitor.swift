import Foundation
import QuartzCore

/// What the renderer and the simulation are allowed to spend.
struct PerformanceBudget: Equatable {
    var fps: Float = 60
    /// 0...1 share of particles.
    var particles: Float = 1
    /// 0...1 share of decorative effects.
    var effects: Float = 1
    /// Upper bound for the drawable's pixels per point.
    var renderScale: CGFloat = 2
    var isPaused = false
}

enum PerformancePolicy {
    /// Pure decision function: settings + power state + load -> budget.
    static func budget(_ s: AppSettings.Performance, power: PowerManager.State, toolActive: Bool, load: Float) -> PerformanceBudget {
        var b = PerformanceBudget()
        b.fps = Float(clamp(s.targetFPS, 15, 120))
        switch s.quality {
        case .low: b.particles = 0.5; b.effects = 0.5; b.renderScale = 1
        case .balanced: b.particles = 0.8; b.effects = 0.8; b.renderScale = 1.5
        case .high: break
        }
        if power.isAway { b.isPaused = true }
        if power.onBattery, s.pauseBelowBattery > 0, power.batteryLevel < s.pauseBelowBattery { b.isPaused = true }

        if s.lowPowerMode || power.lowPowerMode {
            b.fps = min(b.fps, 24); b.particles *= 0.45; b.effects *= 0.4; b.renderScale = min(b.renderScale, 1)
        } else if power.onBattery && s.reduceOnBattery {
            b.fps = min(b.fps, 30); b.particles *= 0.8; b.renderScale = min(b.renderScale, 1.5)
        }
        if s.automaticQuality {
            switch power.thermal {
            case .serious: b.fps = min(b.fps, 30); b.particles *= 0.6; b.effects *= 0.6; b.renderScale = min(b.renderScale, 1.5)
            case .critical: b.fps = min(b.fps, 15); b.particles *= 0.3; b.effects *= 0.3; b.renderScale = min(b.renderScale, 1)
            default: break
            }
            // `load` is the share of the frame time spent on the CPU.
            if load > 0.5 { b.particles *= 0.7; b.effects *= 0.7 }
            if load > 0.8 { b.particles *= 0.6; b.effects *= 0.5; b.renderScale = min(b.renderScale, 1.5) }
        }
        // Tools are held in the hand: they stay fluid unless the Mac is in real trouble.
        if toolActive, power.thermal != .critical { b.fps = max(b.fps, 60) }
        return b
    }
}

/// Measures frame rate, CPU time and memory of this process.
@MainActor
final class PerformanceMonitor {
    private(set) var fps: Float = 0
    private(set) var cpuPercent: Float = 0
    /// Smoothed share of the frame interval used by simulation and encoding.
    private(set) var load: Float = 0
    private var frames = 0
    private var windowStart = CACurrentMediaTime()
    private var lastCPU = PerformanceMonitor.cpuTime()

    func frame(duration: Double, interval: Double) {
        frames += 1
        load += (Float(duration / max(interval, 0.001)) - load) * 0.03
        let now = CACurrentMediaTime()
        if now - windowStart >= 1 {
            let cpu = Self.cpuTime()
            fps = Float(Double(frames) / (now - windowStart))
            cpuPercent = Float((cpu - lastCPU) / (now - windowStart) * 100)
            lastCPU = cpu
            frames = 0
            windowStart = now
        }
    }

    func paused() { fps = 0; frames = 0; windowStart = CACurrentMediaTime(); lastCPU = Self.cpuTime() }

    static func cpuTime() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
