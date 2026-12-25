import CoreGraphics
import Metal
import simd

/// Snapshot of the active tool for drawing. Built from ToolState/ToolReadout; the physics
/// never sees it.
struct ToolVisual {
    var kind: ToolKind
    var state: ToolState
    var readout: ToolReadout
    var opacity: Float
    var showRadius: Bool
}

/// Layout matches `ToolLayer` in Tools.metal.
struct ToolLayerUniforms {
    var position = V2.zero
    var axisX = V2(1, 0)
    var axisY = V2(0, 1)
    var size = V2.zero
    var anchor = V2.zero
    var bend: Float = 0
    var bendStart: Float = 1
    var opacity: Float = 1
    var shadow: Float = 0
    var glow: Float = 0
    var clipTop: Float = -1
    var pad = V2.zero
}

struct RingUniforms {
    var center = V2.zero
    var radius: Float = 0
    var opacity: Float = 0
    var direction = V2(1, 0)
    var halfAngle: Float = 4
    var phase: Float = 0
}

enum ToolRenderer {
    static func draw(_ v: ToolVisual, alpha: Float, time: Float, encoder: MTLRenderCommandEncoder, textures: TextureManager,
                     toolPipeline: MTLRenderPipelineState, ringPipeline: MTLRenderPipelineState) {
        let s = v.state
        let pos = s.previous + (s.position - s.previous) * alpha

        if v.showRadius {
            var r = RingUniforms()
            r.center = pos
            r.radius = v.readout.radius * (v.kind.isAimed ? s.scale : 1)
            r.opacity = (s.isDown ? 0.22 : 0.4) * v.opacity
            r.phase = time * 2
            if v.kind.isAimed {
                r.direction = s.aim
                r.halfAngle = v.kind == .vacuum ? 0.85 : v.kind == .sprayer ? max(0.15, s.spread) : v.kind == .flamethrower && s.boost ? 0.6 : 0.42
            } else if v.kind == .broom || v.kind == .shovel {
                r.radius *= s.scale
            }
            encoder.setRenderPipelineState(ringPipeline)
            encoder.setVertexBytes(&r, length: MemoryLayout<RingUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&r, length: MemoryLayout<RingUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        var u = ToolLayerUniforms()
        let size = ToolArt.size(v.kind), anchor = ToolArt.anchor(v.kind)
        u.size = V2(Float(size.width), Float(size.height))
        u.anchor = V2(Float(anchor.x), Float(anchor.y))
        u.opacity = v.opacity
        u.glow = v.readout.glow

        // Motor vibration grows with power.
        var p = pos
        let shake: Float = v.kind == .leafBlower ? 1.1 : v.kind == .vacuum ? 0.8 : v.kind == .hairDryer ? 0.45 : v.kind == .flamethrower ? 0.6 : 0
        p += V2(sin(time * 171), cos(time * 143)) * shake * s.activation * (0.5 + 0.7 * s.effectivePower) * 0.7
        u.position = p

        if v.kind.isAimed {
            let d = s.aim
            let squash = max(0.12, abs(s.turn))
            u.axisX = d * s.scale * squash
            // Perpendicular that always points down, so the tool is never held upside down.
            u.axisY = V2(-d.y * s.facing, d.x * s.facing) * s.scale
        } else {
            let lean: Float
            switch v.kind {
            case .broom: lean = clamp(s.velocity.x / 2600, -0.42, 0.42) + 0.1 * s.turn
            case .shovel: lean = clamp(s.velocity.x / 3200, -0.3, 0.3) + (s.isDown ? -0.1 : 0.04) * s.turn
            default: lean = 0.25 + sin(time * 2.2) * 0.05 + (s.isDown ? -0.4 : 0)
            }
            let flip: Float = v.kind == .shovel ? (s.turn >= 0 ? 1 : -1) * max(0.2, abs(s.turn)) : 1
            // Leaning rotates the handle about the working end.
            u.axisX = V2(cos(lean), sin(lean)) * s.scale * flip
            u.axisY = V2(-sin(lean), cos(lean)) * s.scale
        }
        if v.kind == .broom {
            u.bend = v.readout.bend * 24
            u.bendStart = ToolArt.bristleStart
            // Pressed bristles splay and shorten slightly.
            if s.isDown { u.axisY *= 0.985 }
        }

        encoder.setRenderPipelineState(toolPipeline)
        for layer in ToolArt.layers(v.kind) {
            guard let t = textures.texture(for: layer) else { continue }
            var l = u
            switch layer.part {
            case .containerFill:
                guard v.readout.level > 0.01 else { continue }
                let r = ToolArt.containerRect
                l.clipTop = Float(r.maxY) - Float(r.height) * min(1, v.readout.level) + sin(time * 40) * 0.4 * s.activation
            case .load:
                let k = v.readout.level
                guard k > 0.01 else { continue }
                // The heap grows from its base on the blade.
                let grow = 0.35 + 0.65 * min(1, k * 1.3)
                let base = V2(Float(ToolArt.loadBase.x), Float(ToolArt.loadBase.y))
                l.position += l.axisX * (base.x - l.anchor.x) + l.axisY * (base.y - l.anchor.y)
                l.anchor = base
                l.axisX *= min(1, 0.55 + k)
                l.axisY *= grow
            case .body:
                var sh = l
                sh.shadow = 0.34 * v.opacity
                sh.position += V2(7, 11) * s.scale
                submit(&sh, t, encoder)
            }
            submit(&l, t, encoder)
        }
    }

    static func submit(_ l: inout ToolLayerUniforms, _ t: MTLTexture, _ e: MTLRenderCommandEncoder) {
        e.setVertexBytes(&l, length: MemoryLayout<ToolLayerUniforms>.stride, index: 0)
        e.setFragmentBytes(&l, length: MemoryLayout<ToolLayerUniforms>.stride, index: 0)
        e.setFragmentTexture(t, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 30)
    }
}
