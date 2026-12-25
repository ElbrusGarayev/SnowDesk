import Foundation
import simd

/// Something in a scene that reacts on its own or to the user.
struct EnvironmentalObject {
    enum Kind: Equatable {
        /// Flexible plant; stiffness 1 is a heavy trunk, 0.2 a thin twig.
        case plant(stiffness: Float)
        /// Switches the given light table entries.
        case lamp([Int])
        /// Every window has its own switch.
        case facade
        /// Fire below: smoke and warmth.
        case chimney
        case solid
    }
    var id: Int
    var name: String
    var kind: Kind
    /// Middle of the object, for wind and sound.
    var position = V3.zero
    /// Size of the moving part, metres.
    var reach: Float = 1
}

struct SceneLight {
    var position: V3
    var radius: Float
    var color: V3
    /// Light table entry that drives it.
    var object: Int
    var light: Int
    /// 0 steady ... 1 open fire
    var flicker: Float = 0
    /// Stays on by day.
    var always = false
}

struct SmokeSource {
    var position: V3
    var object: Int
    /// White steam instead of grey wood smoke.
    var steam = false
    var rate: Float = 9
    var size: Float = 0.3
}

/// Warm surface that slowly melts snow around it while its object is active.
struct WarmSpot { var position: V3; var radius: Float; var power: Float; var object: Int }

/// A rigid mesh that moves: lanterns, vehicles, birds, animals, people.
struct Mover {
    var mesh: Int
    var transform = matrix_identity_float4x4
    var tint = SIMD4<Float>(1, 1, 1, 1)
    /// Wing beat for birds; otherwise 0.
    var flap: Float = 0
    var snow: Float = 0
    var glow: Float = 0
    var visible = true
}

/// Lantern hanging from a fixed point.
struct Pendulum {
    var mover: Int
    var pivot: V3
    var length: Float = 0.6
    var scale: Float = 1
    var object: Int
    var angle: Float = 0, speed: Float = 0
    var yaw: Float = 0
}

/// Everything a scene consists of, before it is turned into surface maps.
final class SceneModel {
    struct Batch { var mesh: MeshBuilder; var instances: [MeshInstance]; var isPlant: Bool }
    var batches: [Batch] = []
    var movingMeshes: [MeshBuilder] = []
    var movers: [Mover] = []
    var pendulums: [Pendulum] = []
    var objects: [EnvironmentalObject] = []
    var lights: [SceneLight] = []
    var smoke: [SmokeSource] = []
    var warm: [WarmSpot] = []
    /// Region that casts shadows.
    var shadowCenter = v3(0, 2, -10), shadowRadius: Float = 34
    var waterLevel: Float = -100
    /// Settled snow at the start, 0...1 of each surface's capacity, by position and material.
    var initialSnow: (V3, SurfaceMaterial) -> Float = { _, _ in 0.55 }

    func object(_ name: String, _ kind: EnvironmentalObject.Kind, at p: V3 = .zero, reach: Float = 1) -> Int {
        precondition(objects.count < 126, "object ids are 7 bits")
        objects.append(EnvironmentalObject(id: objects.count + 1, name: name, kind: kind, position: p, reach: reach))
        return objects.count
    }
    func add(_ m: MeshBuilder, instances: [MeshInstance] = [MeshInstance()], plant: Bool = false) {
        guard !m.indices.isEmpty, !instances.isEmpty else { return }
        batches.append(Batch(mesh: m, instances: instances, isPlant: plant))
    }
    /// Places one plant per transform, each its own object.
    func plants(_ m: MeshBuilder, _ name: String, stiffness: Float, height: Float, at list: [(V3, yaw: Float, scale: Float)], tint: V3 = v3(1, 1, 1), shared: Bool = false) {
        var one = 0
        let inst = list.enumerated().map { i, e -> MeshInstance in
            let id = shared && one > 0 ? one : object(name, .plant(stiffness: stiffness), at: e.0 + v3(0, height * e.scale * 0.6, 0), reach: height * e.scale * 0.3)
            one = id
            let k = 0.86 + 0.28 * Float((i * 37) % 11) / 10
            return MeshInstance(transform: Transform.place(e.0, yaw: e.yaw, scale: e.scale), tint: SIMD4(tint * k, 1), data: SIMD4(Float(id), 0, 1, Float(i)))
        }
        add(m, instances: inst, plant: true)
    }
    func mover(_ m: Mover) -> Int { movers.append(m); return movers.count - 1 }
    func movingMesh(_ m: MeshBuilder) -> Int { movingMeshes.append(m); return movingMeshes.count - 1 }
    func light(_ p: V3, _ color: V3, radius: Float, object: Int, light: Int, flicker: Float = 0, always: Bool = false) {
        lights.append(SceneLight(position: p, radius: radius, color: color, object: object, light: light, flicker: flicker, always: always))
    }
    func lantern(mesh: Int, pivot: V3, scale: Float = 1, color: V3, radius: Float = 5, name: String = "Lantern") {
        let id = object(name, .lamp([1]), at: pivot - v3(0, 0.5 * scale, 0), reach: 0.4 * scale)
        let m = mover(Mover(mesh: mesh, transform: Transform.place(pivot, scale: scale)))
        pendulums.append(Pendulum(mover: m, pivot: pivot, length: 0.55 * scale, scale: scale, object: id, yaw: Float(id)))
        light(pivot - v3(0, 0.55 * scale, 0), color, radius: radius, object: id, light: 1, flicker: 0.25)
    }
}
