import AppKit
import ImageIO

/// Gallery pictures, decoded at the size they are shown and dropped when the gallery closes.
@MainActor
enum PreviewCache {
    private static var images: [String: NSImage] = [:]
    private static var strips: [String: CGImage] = [:]
    static let columns = 4, rows = 6

    static func image(_ id: String, width: Int, bundle: Bundle = .main) -> NSImage? {
        let key = "\(id)-\(width)"
        if let i = images[key] { return i }
        guard let u = SceneConfiguration.url(id, "preview.jpg", bundle: bundle), let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let c = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: width] as CFDictionary) else { return nil }
        let i = NSImage(cgImage: c, size: NSSize(width: c.width / 2, height: c.height / 2))
        images[key] = i
        return i
    }

    /// One frame of the short clip shown while the pointer is over a card.
    static func frame(_ id: String, _ n: Int, bundle: Bundle = .main) -> CGImage? {
        if strips[id] == nil {
            // Only the hovered card's clip is kept.
            strips = [:]
            guard let u = SceneConfiguration.url(id, "motion.jpg", bundle: bundle), let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
            strips[id] = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        guard let s = strips[id] else { return nil }
        let w = s.width / columns, h = s.height / rows, k = n % (columns * rows)
        return s.cropping(to: CGRect(x: k % columns * w, y: k / columns * h, width: w, height: h))
    }

    static func empty() { images = [:]; strips = [:] }

    /// Titles and texts from the scene files, in catalogue order.
    static let configurations: [SceneConfiguration] = SceneCatalog.ids.compactMap { try? SceneConfiguration.load($0) }
}
