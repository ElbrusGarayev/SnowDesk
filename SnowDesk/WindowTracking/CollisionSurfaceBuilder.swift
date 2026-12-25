import CoreGraphics
import Foundation

/// Converts a window list into surfaces for the simulation. Pure function, fully tested.
struct CollisionSurfaceBuilder {
    var displays: [DisplayInfo]
    var useWindows = true
    var useFloor = true
    /// Dock tiles area in desktop space, when known and enabled.
    var dock: CGRect?
    /// Radius of window corners. macOS 26 made them noticeably rounder.
    var cornerRadius: Float = {
        if #available(macOS 26, *) { return 16 } else { return 10 }
    }()

    static let minimumHeadroom: Float = 5

    func build(_ windows: [WindowSnapshot], excluding pids: Set<pid_t> = []) -> [SurfaceDescriptor] {
        var out: [SurfaceDescriptor] = []
        let ordinary = windows.filter(\.isOrdinary)
        let frames = displays.map(\.frame)

        if useWindows {
            for (i, w) in ordinary.enumerated() where !pids.contains(w.pid) {
                guard let d = display(under: w.frame) else { continue }
                let y = Float(w.frame.minY)
                // Room between the window and the menu bar. Maximised and full-screen windows
                // have none, so snow falls past them instead of piling onto the menu bar.
                let headroom = y - Float(d.menuBarBottom)
                guard headroom >= Self.minimumHeadroom else { continue }
                let x = Float(w.frame.minX), width = Float(w.frame.width)
                let front = ordinary[..<i].map(\.frame)
                var segs = WindowOcclusionResolver.visibleSegments(edge: x...(x + width), y: y, front: front)
                segs = WindowOcclusionResolver.clip(segs, to: frames, y: y)
                let band = CGRect(x: w.frame.minX - 12, y: w.frame.minY - 170, width: w.frame.width + 24, height: 200)
                let occluders = front.filter { $0.intersects(band) }.prefix(12).map { r in
                    Occluder(rect: SIMD4(Float(r.minX), Float(r.minY), Float(r.maxX), Float(r.maxY)), radius: cornerRadius)
                }
                out.append(SurfaceDescriptor(kind: .window(w.id), x: x, y: y, width: width, cornerRadius: cornerRadius,
                                             visible: segs, occluders: Array(occluders), order: i, headroom: headroom,
                                             ownerName: w.owner, ownerPID: w.pid))
            }
        }
        if useFloor {
            for d in displays {
                let x = Float(d.frame.minX), w = Float(d.frame.width), y = Float(d.frame.maxY)
                out.append(SurfaceDescriptor(kind: .floor(d.id), x: x, y: y, width: w, visible: [x...(x + w)],
                                             order: .max, headroom: Float(d.frame.height) * 0.6))
            }
        }
        if let dock, useFloor || useWindows {
            let x = Float(dock.minX), w = Float(dock.width)
            out.append(SurfaceDescriptor(kind: .dock, x: x, y: Float(dock.minY), width: w, cornerRadius: 18,
                                         visible: [x...(x + w)], order: -1, headroom: 24, ownerName: "Dock"))
        }
        return out
    }

    /// The display that contains the window's top edge.
    private func display(under r: CGRect) -> DisplayInfo? {
        let edge = CGRect(x: r.minX, y: r.minY, width: r.width, height: 2)
        return CoordinateSpace.display(for: edge, in: displays)
    }
}
