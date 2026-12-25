import Foundation

enum RendererError: LocalizedError {
    case noDevice, resource(String), shader(String)
    var errorDescription: String? {
        switch self {
        case .noDevice: return "This Mac has no Metal-capable graphics processor."
        case .resource(let n): return "Could not create a graphics resource (\(n))."
        case .shader(let m): return "Could not prepare the shaders: \(m)"
        }
    }
}
