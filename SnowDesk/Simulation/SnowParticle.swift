import simd

enum SnowKind: UInt8 {
    case distant, small, medium, large, crystal, dust   // natural snowfall
    case powder, chunk                                  // released from surfaces or tools
}

enum DepthLayer: UInt8 { case background, midground, foreground }

struct ParticleFlags: OptionSet {
    let rawValue: UInt8
    /// Lands on window edges; otherwise it falls in front of windows, down to the floor.
    static let hitsWindows = ParticleFlags(rawValue: 1)
    /// Never lands anywhere (used when Magic Clean throws snow off the desktop).
    static let ghost = ParticleFlags(rawValue: 2)
}

/// One mass-carrying piece of snow, airborne.
/// Units: points, seconds; y grows downwards. Mass is in "square points of fresh snow".
struct SnowParticle {
    var position = V2.zero
    var previous = V2.zero
    var velocity = V2.zero
    var acceleration = V2.zero
    var mass: Float = 1
    var size: Float = 3
    var opacity: Float = 1
    var rotation: Float = 0
    var angularVelocity: Float = 0
    /// Linear drag coefficient (1/s). Terminal velocity is gravity / airResistance.
    var airResistance: Float = 8
    var windSensitivity: Float = 1
    var turbulenceSensitivity: Float = 1
    var age: Float = 0
    var lifetime: Float = .greatestFiniteMagnitude
    var seed: Float = 0
    var kind: SnowKind = .small
    var layer: DepthLayer = .midground
    var sprite: UInt8 = 0
    var flags: ParticleFlags = []
    /// Surface that must not catch this particle (the one it just fell from).
    var ignoredSurface: UInt32 = 0
}

/// Exact solution of dv/dt = accel - k * (v - air) over `dt`, so the path does not depend on
/// the frame rate.
@inline(__always)
func integrateParticle(position: inout V2, velocity: inout V2, air: V2, accel: V2, k: Float, dt: Float) {
    let decay = exp(-k * dt)
    let terminal = air + accel / k
    let delta = velocity - terminal
    position += terminal * dt + delta * ((1 - decay) / k)
    velocity = terminal + delta * decay
}
