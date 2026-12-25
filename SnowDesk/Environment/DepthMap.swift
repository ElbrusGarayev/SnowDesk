import Foundation
import simd

/// Size of the simulation grid laid over the picture. The width matches the shaders.
struct GridSize: Equatable, Codable {
    static let width = 448
    var width = GridSize.width
    var height: Int
    var count: Int { width * height }
    init(aspect: Float) { height = max(64, Int((Float(GridSize.width) / aspect).rounded())) }

    func index(_ uv: V2) -> Int {
        clamp(Int(uv.y * Float(height)), 0, height - 1) * width + clamp(Int(uv.x * Float(width)), 0, width - 1)
    }
    func uv(_ i: Int) -> V2 { V2((Float(i % width) + 0.5) / Float(width), (Float(i / width) + 0.5) / Float(height)) }
}

/// World position, depth and slope of what each cell shows. Produced from the rendered maps.
struct DepthMap {
    var position: [V3]
    /// Distance along the view axis; 0 where the sky is visible.
    var depth: [Float]
    /// Vertical part of the surface normal.
    var up: [Float]
    /// Share of open sky straight above.
    var open: [Float]
    init(count n: Int) {
        position = .init(repeating: .zero, count: n); depth = .init(repeating: 0, count: n)
        up = .init(repeating: 0, count: n); open = .init(repeating: 0, count: n)
    }
}
