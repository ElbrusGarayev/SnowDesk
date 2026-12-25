import Foundation

/// Which object and material each cell shows, and whether it belongs to a plant.
struct ObjectMask {
    var object: [UInt8]
    var material: [UInt8]
    var plant: [Bool]
    init(count n: Int) {
        object = .init(repeating: 0, count: n); material = .init(repeating: 0, count: n); plant = .init(repeating: false, count: n)
    }
    func surface(_ i: Int) -> SurfaceMaterial { SurfaceMaterial(rawValue: UInt32(material[i])) ?? .soil }
}

/// What lies under a point of the picture.
struct SurfaceHit {
    var cell: Int
    var uv: V2
    var object: Int
    var material: SurfaceMaterial
    var position: V3
    var depth: Float
}
