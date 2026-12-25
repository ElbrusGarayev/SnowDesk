import SwiftUI

/// Compact panel shown only while a tool is in use.
struct ToolControlsView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var tools: ToolManager

    var body: some View {
        if let k = tools.active {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Image(nsImage: ToolIconCache.image(k, 30)).frame(width: 30, height: 30)
                    Text(k.title).font(.headline)
                    if k.hasPower { power }
                    mode(k)
                    Button { app.deactivateTool() } label: { Label("Exit", systemImage: "xmark.circle.fill") }
                        .help("Exit tool mode (Esc or right-click)")
                }
                Text(k.instructions + " · Esc: exit").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .paletteBackground(16)
            .fixedSize()
        }
    }

    private var power: some View {
        HStack(spacing: 6) {
            Image(systemName: "gauge.with.dots.needle.50percent").foregroundStyle(.secondary)
            Slider(value: Binding(get: { Double(tools.power) }, set: { tools.power = Float($0) }), in: 0.1...1).frame(width: 110)
                .accessibilityLabel("Power")
            Text("\(Int((tools.power * 100).rounded()))%").font(.callout.monospacedDigit()).frame(width: 40, alignment: .trailing)
            // Three quick levels next to the continuous control.
            ForEach([(1, Float(0.3)), (2, Float(0.6)), (3, Float(1))], id: \.0) { n, v in
                Button(["Low", "Mid", "Max"][n - 1]) { tools.power = v }
                    .controlSize(.small)
                    .tint(abs(tools.power - v) < 0.03 ? .accentColor : nil)
            }
        }
    }

    @ViewBuilder private func mode(_ k: ToolKind) -> some View {
        switch k {
        case .hairDryer:
            Picker("Mode", selection: Binding(get: { tools.modeName == "Hot" }, set: { if $0 != (tools.modeName == "Hot") { tools.toggleMode() } })) {
                Label("Cold", systemImage: "snowflake").tag(false)
                Label("Hot", systemImage: "flame").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .vacuum:
            Button(tools.modeName ?? "") { tools.secondaryAction() }.help("Empty the container (E)")
        case .magicClean:
            Button { tools.toggleMode() } label: { Label(tools.modeName ?? "", systemImage: "arrow.triangle.2.circlepath") }.help("Next animation (M)")
            Button("Clear all") { app.clear(scope: .everything) }
        case .sprayer:
            Text(tools.modeName ?? "").font(.callout).foregroundStyle(.secondary)
        default: EmptyView()
        }
    }
}
