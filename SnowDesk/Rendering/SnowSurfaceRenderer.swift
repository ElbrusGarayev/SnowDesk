import Metal
import simd

/// Layout matches `SurfaceUniforms` in SnowSurface.metal.
struct SurfaceUniforms {
    var origin = V2.zero
    var width: Float = 0
    var cornerRadius: Float = 0
    var bandHeight: Float = 0
    var bandDrop: Float = 0
    var seed: Float = 0
    var isFloor: Float = 0
    var cellOffset: UInt32 = 0
    var cellCount: Int32 = 0
    var cellWidth: Float = 4
    var occluderCount: UInt32 = 0
    var occluders: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                    SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    var occluderRadius = SIMD4<Float>.zero
}

/// Draws settled snow. The height profile is uploaded as one small buffer; a single quad per
/// surface evaluates the smooth outline and the shading per pixel.
enum SnowSurfaceRenderer {
    static func draw(_ surfaces: [SnowSurface], view: CGRect, encoder: MTLRenderCommandEncoder, cells: MTLBuffer, capacity: Int) {
        let out = cells.contents().bindMemory(to: SIMD4<Float>.self, capacity: capacity)
        var used = 0
        encoder.setFragmentBuffer(cells, offset: 0, index: 2)
        for s in surfaces where s.isActive || s.missingSince != nil {
            let n = s.field.count
            let peak = s.field.maximumHeight
            guard peak > 0.04, used + n <= capacity else { continue }
            guard CGFloat(s.originX) - 14 < view.maxX, CGFloat(s.maxX) + 14 > view.minX,
                  CGFloat(s.topY - peak) - 6 < view.maxY, CGFloat(s.topY) + 40 > view.minY else { continue }
            // A surface with nothing in view (fully covered window) costs nothing.
            if s.visible.isEmpty && s.isWindow && s.occluders.isEmpty { continue }
            for i in 0..<n {
                out[used + i] = SIMD4(s.field.height[i], s.field.moisture[i],
                                      clamp((s.field.temperature[i] + 2) / 10, 0, 1), s.field.compaction[i])
            }
            var u = SurfaceUniforms()
            u.origin = V2(s.originX, s.topY)
            u.width = s.width
            u.cornerRadius = s.cornerRadius
            u.bandHeight = peak + 8
            u.bandDrop = s.isFloor ? 0 : s.cornerRadius + 22
            u.seed = Float(s.id % 61) / 61
            u.isFloor = s.isFloor ? 1 : 0
            u.cellOffset = UInt32(used)
            u.cellCount = Int32(n)
            u.cellWidth = SnowHeightField.cellWidth
            u.occluderCount = UInt32(min(12, s.occluders.count))
            withUnsafeMutableBytes(of: &u.occluders) { raw in
                let r = raw.bindMemory(to: SIMD4<Float>.self)
                for (i, o) in s.occluders.prefix(12).enumerated() { r[i] = o.rect }
            }
            u.occluderRadius.x = s.occluders.first?.radius ?? 0
            encoder.setVertexBytes(&u, length: MemoryLayout<SurfaceUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<SurfaceUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            used += n
        }
    }
}
