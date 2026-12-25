import CoreGraphics

/// Works out which stretches of each window's top edge can be seen.
enum WindowOcclusionResolver {
    /// - Parameters:
    ///   - edge: x-range of the edge.
    ///   - y: height of the edge.
    ///   - front: frames of all windows in front of it.
    static func visibleSegments(edge: ClosedRange<Float>, y: Float, front: [CGRect], minimum: Float = 6) -> [ClosedRange<Float>] {
        var parts = [edge]
        for r in front {
            // An occluder counts if it covers the point just inside the edge.
            guard Float(r.minY) <= y + 0.5, Float(r.maxY) > y + 0.5 else { continue }
            let a = Float(r.minX), b = Float(r.maxX)
            var next: [ClosedRange<Float>] = []
            for p in parts {
                if b <= p.lowerBound || a >= p.upperBound { next.append(p); continue }
                if a > p.lowerBound { next.append(p.lowerBound...a) }
                if b < p.upperBound { next.append(b...p.upperBound) }
            }
            parts = next
            if parts.isEmpty { break }
        }
        return parts.filter { $0.upperBound - $0.lowerBound >= minimum }
    }

    /// Intersects segments with the horizontal extent of the displays.
    static func clip(_ segs: [ClosedRange<Float>], to frames: [CGRect], y: Float) -> [ClosedRange<Float>] {
        frames.filter { Float($0.minY) <= y && Float($0.maxY) > y }.flatMap { f in
            segs.compactMap { s -> ClosedRange<Float>? in
                let a = max(s.lowerBound, Float(f.minX)), b = min(s.upperBound, Float(f.maxX))
                return b - a > 1 ? a...b : nil
            }
        }
    }
}
