import Foundation

/// What a visible surface is made of. Raw values are shared with Environment.metal.
enum SurfaceMaterial: UInt32, CaseIterable {
    case wood, metal, rock, ice, vegetation, water, soil, asphalt, plaster, tile, glass, paper, bark, paint, facade, stone

    struct Physics {
        /// Deepest snow the surface can hold, metres.
        var capacity: Float
        /// Snow slides when the surface is steeper than this (1 - normal.y).
        var grip: Float
        /// Relative melting speed.
        var melt: Float
        /// How quickly the surface follows the air temperature, 1/s.
        var response: Float
        /// Unevenness of the cover, 0...1.
        var patchy: Float
    }

    var physics: Physics {
        switch self {
        case .wood: return Physics(capacity: 0.45, grip: 0.42, melt: 1, response: 0.02, patchy: 0.15)
        case .metal: return Physics(capacity: 0.22, grip: 0.16, melt: 1.9, response: 0.09, patchy: 0.1)
        case .rock, .stone: return Physics(capacity: 0.4, grip: 0.5, melt: 0.8, response: 0.012, patchy: 0.6)
        case .ice: return Physics(capacity: 0.25, grip: 0.06, melt: 0.5, response: 0.02, patchy: 0.25)
        case .vegetation: return Physics(capacity: 0.14, grip: 0.9, melt: 1.2, response: 0.03, patchy: 0.35)
        case .water: return Physics(capacity: 0, grip: 0, melt: 8, response: 0.05, patchy: 0)
        case .soil: return Physics(capacity: 0.6, grip: 0.7, melt: 0.9, response: 0.01, patchy: 0.1)
        case .asphalt: return Physics(capacity: 0.35, grip: 0.7, melt: 1.3, response: 0.02, patchy: 0.15)
        case .plaster, .facade: return Physics(capacity: 0.3, grip: 0.4, melt: 1.1, response: 0.02, patchy: 0.15)
        case .tile: return Physics(capacity: 0.4, grip: 0.34, melt: 1.1, response: 0.03, patchy: 0.12)
        case .glass: return Physics(capacity: 0.1, grip: 0.12, melt: 2.2, response: 0.08, patchy: 0.2)
        case .paper: return Physics(capacity: 0.08, grip: 0.3, melt: 1.6, response: 0.05, patchy: 0.2)
        case .bark: return Physics(capacity: 0.2, grip: 0.6, melt: 0.9, response: 0.015, patchy: 0.4)
        case .paint: return Physics(capacity: 0.3, grip: 0.24, melt: 1.7, response: 0.07, patchy: 0.08)
        }
    }

    static let table: [Physics] = allCases.map(\.physics)
}
