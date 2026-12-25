import SwiftUI

/// Compact slider row with a trailing value.
struct ValueSlider: View {
    var title: String
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    var symbol: String?
    var format: (Float) -> String = { "\(Int(($0 * 100).rounded()))%" }

    var body: some View {
        HStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary) }
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { value = Float($0) }), in: Double(range.lowerBound)...Double(range.upperBound))
                .frame(width: symbol == nil ? 220 : 120)
                .accessibilityLabel(title)
                .accessibilityValue(format(value))
            Text(format(value)).font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
        }
    }
}

/// Miniature snowfall for the popover header. Runs only while it is on screen.
struct SnowPreview: View {
    var density: Float
    var wind: Float
    var active: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { t in
            Canvas { g, size in
                let time = t.date.timeIntervalSinceReferenceDate
                let sky = Gradient(colors: scheme == .dark
                    ? [Color(red: 0.07, green: 0.11, blue: 0.22), Color(red: 0.2, green: 0.3, blue: 0.46)]
                    : [Color(red: 0.36, green: 0.53, blue: 0.75), Color(red: 0.73, green: 0.84, blue: 0.94)])
                g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                hill(&g, size, base: 0.72, amp: 9, phase: 0.6, color: Color(red: 0.62, green: 0.75, blue: 0.88).opacity(0.7))
                let n = active ? Int(24 + 60 * min(2, density)) : 0
                for i in 0..<n {
                    let s = Double(i)
                    let r1 = fract(sin(s * 12.9898) * 43758.5), r2 = fract(sin(s * 78.233) * 12543.1), r3 = fract(sin(s * 39.42) * 9713.7)
                    let speed = 9 + 22 * r3
                    let y = fract(r2 + time * speed / (size.height + 12)) * (size.height + 12) - 6
                    let x = fract(r1 + time * Double(wind) * (0.02 + 0.03 * r3) + sin(time * 0.7 + s) * 0.012) * size.width
                    let d = 1.2 + 3.2 * r3
                    g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity(0.45 + 0.5 * r3)))
                }
                hill(&g, size, base: 0.84, amp: 6, phase: 2.4, color: .white)
            }
        }
        .accessibilityHidden(true)
    }

    private func fract(_ x: Double) -> Double { x - x.rounded(.down) }

    private func hill(_ g: inout GraphicsContext, _ s: CGSize, base: Double, amp: Double, phase: Double, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: s.height))
        for x in stride(from: 0.0, through: s.width, by: 4) {
            p.addLine(to: CGPoint(x: x, y: s.height * base + sin(x * 0.021 + phase) * amp + sin(x * 0.047 + phase * 2) * amp * 0.35))
        }
        p.addLine(to: CGPoint(x: s.width, y: s.height))
        p.closeSubpath()
        g.fill(p, with: .color(color))
    }
}

/// Tool artwork at icon size, painted once per tool and size.
@MainActor
enum ToolIconCache {
    private static var cache: [String: NSImage] = [:]
    static func image(_ k: ToolKind, _ size: CGFloat) -> NSImage {
        let key = "\(k.rawValue)-\(Int(size))"
        if let i = cache[key] { return i }
        let i = ToolArt.image(k, size: size)
        cache[key] = i
        return i
    }
}
