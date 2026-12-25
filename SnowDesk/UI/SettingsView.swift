import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case general, snowfall, wind, accumulation, tools, sound, shortcuts, performance, exclusions, privacy
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .snowfall: return "snowflake"
            case .wind: return "wind"
            case .accumulation: return "square.3.layers.3d.down.right"
            case .tools: return "wand.and.stars"
            case .sound: return "speaker.wave.2"
            case .shortcuts: return "keyboard"
            case .performance: return "gauge.with.dots.needle.67percent"
            case .exclusions: return "nosign"
            case .privacy: return "hand.raised"
            }
        }
    }

    @State private var section: Section?

    init(section: Section = .general) { _section = State(initialValue: section) }

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $section) { s in Label(s.title, systemImage: s.symbol).tag(s) }
                .navigationSplitViewColumnWidth(190)
        } detail: {
            Form { content }.formStyle(.grouped).navigationTitle((section ?? .general).title)
        }
        .frame(minWidth: 700, minHeight: 460)
    }

    @ViewBuilder private var content: some View {
        switch section ?? .general {
        case .general: GeneralSettings()
        case .snowfall: SnowfallSettings()
        case .wind: WindSettings()
        case .accumulation: AccumulationSettings()
        case .tools: ToolSettings()
        case .sound: SoundSettings()
        case .shortcuts: ShortcutSettings()
        case .performance: PerformanceSettings()
        case .exclusions: ExclusionSettings()
        case .privacy: PrivacySettings()
        }
    }
}

private let times: (Float) -> String = { String(format: "%.1f×", $0) }

private struct GeneralSettings: View {
    @EnvironmentObject var app: AppCoordinator
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section("Startup") {
            Toggle("Launch at login", isOn: $prefs.settings.general.launchAtLogin)
            if let e = app.launchAtLoginError { Text(e).font(.callout).foregroundStyle(.orange) }
            Toggle("Start snowfall automatically", isOn: $prefs.settings.general.startAutomatically)
            Toggle("Restore accumulated snow after relaunch", isOn: $prefs.settings.general.restoreSnow)
        }
        Section {
            Toggle("Show menu bar icon", isOn: $prefs.settings.general.showMenuBarIcon)
            Toggle("Show Dock icon", isOn: $prefs.settings.general.showDockIcon)
            Toggle("Show statistics in the menu", isOn: $prefs.settings.general.showStatistics)
        } header: { Text("Appearance") } footer: {
            if !prefs.settings.general.showMenuBarIcon { Text("To return here, open SnowDesk again from the Applications folder.") }
        }
        Section("Santa") {
            HStack {
                Toggle("Santa passes by every few minutes", isOn: $prefs.settings.general.santa)
                Button("Show Now") { app.callSanta() }
            }
        }
        Section("Spaces") {
            Toggle("Snow on all Spaces", isOn: $prefs.settings.general.allSpaces)
            Toggle("Snow over full-screen applications", isOn: $prefs.settings.general.fullScreenSupport)
        }
        Section {
            Button("Show Welcome Window") { app.showOnboarding() }
            Button("Restore Default Settings") { prefs.resetToDefaults() }
        }
    }
}

private struct SnowfallSettings: View {
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section("Weather") {
            Picker("Preset", selection: Binding(get: { prefs.settings.preset }, set: prefs.apply)) {
                ForEach(WeatherPreset.allCases) { Text($0.title).tag($0) }
            }
        }
        Section("Snowflakes") {
            ValueSlider(title: "Snow density", value: bind(\.snowfall.density), range: 0...4)
            ValueSlider(title: "Snowflake size", value: bind(\.snowfall.flakeSize), range: 0.5...2.5)
            ValueSlider(title: "Large flakes", value: bind(\.snowfall.largeFlakes), range: 0...4)
            ValueSlider(title: "Snow dust", value: bind(\.snowfall.dust), range: 0...4)
            ValueSlider(title: "Snowflake opacity", value: bind(\.snowfall.opacity), range: 0.2...1)
            ValueSlider(title: "Sparkle", value: bind(\.snowfall.sparkle))
            Picker("Snowflake style", selection: Binding(get: { prefs.settings.snowfall.style }, set: { v in prefs.customize { $0.snowfall.style = v } })) {
                ForEach(FlakeStyle.allCases) { Text($0.title).tag($0) }
            }
        }
        Section("Movement") {
            ValueSlider(title: "Falling speed", value: bind(\.snowfall.fallSpeed), range: 0.3...2.5)
            ValueSlider(title: "Gravity", value: bind(\.snowfall.gravity), range: 0.3...2)
            ValueSlider(title: "Turbulence", value: bind(\.snowfall.turbulence), range: 0...4)
            ValueSlider(title: "Rotation amount", value: bind(\.snowfall.rotation), range: 0...3)
            ValueSlider(title: "Depth effect", value: bind(\.snowfall.depth), range: 0...2)
        }
    }

    private func bind(_ k: WritableKeyPath<AppSettings, Float>) -> Binding<Float> {
        Binding(get: { prefs.settings[keyPath: k] }, set: { v in prefs.customize { $0[keyPath: k] = v } })
    }
}

private struct WindSettings: View {
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section("Wind") {
            ValueSlider(title: "Wind direction", value: bind(\.wind.direction), range: -1...1,
                        format: { abs($0) < 0.05 ? "Calm" : $0 < 0 ? "← \(Int(-$0 * 100))" : "\(Int($0 * 100)) →" })
            ValueSlider(title: "Wind strength", value: bind(\.wind.strength), range: 0...4)
            Toggle("Random wind changes", isOn: Binding(get: { prefs.settings.wind.randomChanges }, set: { v in prefs.customize { $0.wind.randomChanges = v } }))
        }
        Section("Gusts") {
            ValueSlider(title: "Gust frequency", value: bind(\.wind.gustFrequency), range: 0...2)
            ValueSlider(title: "Gust intensity", value: bind(\.wind.gustIntensity), range: 0...2)
        }
    }

    private func bind(_ k: WritableKeyPath<AppSettings, Float>) -> Binding<Float> {
        Binding(get: { prefs.settings[keyPath: k] }, set: { v in prefs.customize { $0[keyPath: k] = v } })
    }
}

private struct AccumulationSettings: View {
    @EnvironmentObject var prefs: PreferencesStore
    @EnvironmentObject var permissions: PermissionManager
    private let points: (Float) -> String = { "\(Int($0)) pt" }

    var body: some View {
        Section {
            Toggle("Enable snow accumulation", isOn: $prefs.settings.accumulation.enabled)
            Group {
                Toggle("Accumulate on windows", isOn: $prefs.settings.accumulation.onWindows)
                Toggle("Accumulate at the bottom of the screen", isOn: $prefs.settings.accumulation.atBottom)
                Toggle("Accumulate on the Dock", isOn: $prefs.settings.accumulation.aroundDock)
            }.disabled(!prefs.settings.accumulation.enabled)
        } header: { Text("Surfaces") } footer: {
            if !permissions.accessibility { Text("Snow on the Dock needs Accessibility access, because macOS offers no other way to find the Dock.") }
        }
        Section("Amount") {
            ValueSlider(title: "Accumulation speed", value: $prefs.settings.accumulation.speed, range: 0...20, format: times)
            ValueSlider(title: "Maximum height on windows", value: $prefs.settings.accumulation.maxWindowHeight, range: 5...120, format: points)
                .disabled(prefs.settings.accumulation.unlimited)
            ValueSlider(title: "Maximum height at the bottom", value: $prefs.settings.accumulation.maxFloorHeight, range: 10...300, format: points)
                .disabled(prefs.settings.accumulation.unlimited)
            Toggle("Practically unlimited height", isOn: $prefs.settings.accumulation.unlimited)
        }
        Section("Behaviour") {
            ValueSlider(title: "Snow density", value: $prefs.settings.accumulation.snowDensity, range: 0.5...3)
            ValueSlider(title: "Snow compaction", value: $prefs.settings.accumulation.compaction, range: 0...4)
            ValueSlider(title: "Avalanche sensitivity", value: $prefs.settings.accumulation.avalancheSensitivity, range: 0...4)
            ValueSlider(title: "Wind erosion", value: $prefs.settings.accumulation.windErosion, range: 0...3)
            ValueSlider(title: "Natural melting speed", value: $prefs.settings.accumulation.naturalMelting, range: 0...5,
                        format: { $0 < 0.05 ? "Off" : String(format: "%.1f", $0) })
        }
    }
}

private struct ToolSettings: View {
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section("Tool") {
            Picker("Default tool", selection: $prefs.settings.tools.defaultTool) { ForEach(ToolKind.allCases) { Text($0.title).tag($0) } }
            ValueSlider(title: "Default tool power", value: $prefs.settings.tools.defaultPower, range: 0.1...1)
            ValueSlider(title: "Tool size", value: $prefs.settings.tools.size, range: 0.6...1.6)
            ValueSlider(title: "Tool opacity", value: $prefs.settings.tools.opacity, range: 0.3...1)
            Picker("Cursor behaviour", selection: $prefs.settings.tools.cursor) { ForEach(CursorBehavior.allCases) { Text($0.title).tag($0) } }
            Toggle("Show interaction radius", isOn: $prefs.settings.tools.showRadius)
        }
        Section("Magic Clean") {
            Picker("Animation", selection: $prefs.settings.tools.magicStyle) { ForEach(MagicCleanStyle.allCases) { Text($0.title).tag($0) } }
            Picker("Clear Snow shortcut clears", selection: $prefs.settings.tools.magicScope) { ForEach(MagicCleanScope.allCases) { Text($0.title).tag($0) } }
        }
        Section("Tool palette") {
            Toggle("Hide the palette after choosing a tool", isOn: $prefs.settings.tools.autoHidePalette)
            ForEach(ToolKind.allCases) { k in
                Toggle(isOn: Binding(get: { prefs.settings.tools.paletteTools.contains(k) }, set: { on in
                    var t = prefs.settings.tools.paletteTools
                    if on { t.append(k) } else if t.count > 1 { t.removeAll { $0 == k } }
                    prefs.settings.tools.paletteTools = t
                })) {
                    HStack { Image(nsImage: ToolIconCache.image(k, 24)); Text(k.title); Spacer(); Text("\(k.number)").foregroundStyle(.secondary) }
                }
            }
        }
    }
}

private struct SoundSettings: View {
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section("Sound") {
            Toggle("Enable sound effects", isOn: $prefs.settings.sound.enabled)
            ValueSlider(title: "Master volume", value: $prefs.settings.sound.master)
            Toggle("Mute when no tool is in use", isOn: $prefs.settings.sound.muteWhenInactive)
        }
        Section("Ambience") {
            ValueSlider(title: "Wind", value: $prefs.settings.sound.wind)
            ValueSlider(title: "Snow landing, avalanches and melting", value: $prefs.settings.sound.effects)
        }
        Section("Tools") {
            ForEach(ToolKind.allCases.filter { $0 != .magicClean }) { k in
                ValueSlider(title: k.title, value: Binding(get: { prefs.settings.sound.volume(for: k) }, set: { prefs.settings.sound.toolVolumes[k.rawValue] = $0 }))
            }
        }
    }
}

private struct ShortcutSettings: View {
    @EnvironmentObject var prefs: PreferencesStore
    @EnvironmentObject var hotKeys: HotKeyManager

    var body: some View {
        Section {
            ForEach(ShortcutAction.allCases) { a in
                VStack(alignment: .leading, spacing: 3) {
                    LabeledContent(a.title) {
                        ShortcutRecorder(combo: Binding(get: { prefs.settings.shortcut(a) ?? .none }, set: { prefs.settings.shortcuts[a.rawValue] = $0 }))
                    }
                    if let c = hotKeys.conflicts[a] { Label(c, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange) }
                }
            }
            Button("Restore Default Shortcuts") { prefs.settings.shortcuts = AppSettings.defaultShortcuts }
        } header: { Text("Available everywhere") } footer: { Text("Click a shortcut and press the new keys. ⌫ removes it, Esc cancels.") }
        Section("While a tool is active") {
            ForEach(ToolKind.allCases) { LabeledContent($0.title, value: "\($0.number)") }
            LabeledContent("Exit tool mode", value: "Esc or right-click")
            LabeledContent("Extra power", value: "Hold ⇧")
            LabeledContent("Adjust power", value: "Scroll")
            LabeledContent("Aim, or sprayer spread", value: "⌥ Scroll")
            LabeledContent("Switch mode", value: "M")
            LabeledContent("Empty vacuum container", value: "E")
        }
    }
}

/// Records a key combination while focused.
private struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? combo.label : "Press keys…") { monitor == nil ? begin() : end() }
            .frame(minWidth: 110)
            .onDisappear(perform: end)
    }

    private func begin() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { end(); return nil }
            if e.keyCode == 51, e.modifierFlags.intersection([.command, .option, .control]).isEmpty { combo = .none; end(); return nil }
            if let k = KeyCombo(event: e) { combo = k; end() } else { NSSound.beep() }
            return nil
        }
    }

    private func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct PerformanceSettings: View {
    @EnvironmentObject var app: AppCoordinator
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section {
            Toggle("Automatic quality", isOn: $prefs.settings.performance.automaticQuality)
            Toggle("Low power mode", isOn: $prefs.settings.performance.lowPowerMode)
            Picker("Rendering quality", selection: $prefs.settings.performance.quality) { ForEach(RenderQuality.allCases) { Text($0.title).tag($0) } }
            Picker("Target frame rate", selection: $prefs.settings.performance.targetFPS) { ForEach([15, 30, 60, 120], id: \.self) { Text("\($0) fps").tag($0) } }
            ValueSlider(title: "Maximum particle count", value: Binding(get: { Float(prefs.settings.performance.maxParticles) },
                                                                         set: { prefs.settings.performance.maxParticles = Int($0 / 100) * 100 }),
                        range: 300...6500, format: { "\(Int($0))" })
        } header: { Text("Quality") } footer: { Text("Automatic quality lowers the load when the Mac gets warm or busy. Snow piles up equally fast at every quality.") }
        Section("Battery") {
            Toggle("Reduce effects on battery", isOn: $prefs.settings.performance.reduceOnBattery)
            Picker("Pause below", selection: $prefs.settings.performance.pauseBelowBattery) {
                Text("Never").tag(0)
                ForEach([10, 15, 20, 30, 50], id: \.self) { Text("\($0)% battery").tag($0) }
            }
        }
        Section("Right now") {
            LabeledContent("Rendering", value: "\(Int(app.stats.fps.rounded())) fps")
            LabeledContent("SnowDesk CPU use", value: String(format: "%.1f%% of one core", app.stats.cpu))
            LabeledContent("Memory", value: String(format: "%.0f MB", app.stats.memory))
            LabeledContent("Particles", value: "\(app.stats.flakes)")
        }
    }
}

private struct ExclusionSettings: View {
    @EnvironmentObject var app: AppCoordinator
    @EnvironmentObject var prefs: PreferencesStore

    var body: some View {
        Section { AppList(ids: $prefs.settings.exclusions.apps) } header: { Text("Applications") } footer: {
            Text("No snow while one of these applications is in front, and never on its windows.")
        }
        Section { AppList(ids: $prefs.settings.exclusions.fullScreenApps) } header: { Text("Full-screen applications") } footer: {
            Text(prefs.settings.general.fullScreenSupport ? "No snow while one of these applications is in full screen."
                 : "Snow is currently off for every full-screen application. You can change this under General.")
        }
        Section { Toggle("Disable during presentations", isOn: $prefs.settings.exclusions.duringPresentations) } footer: {
            Text("Recognises full-screen slide shows of Keynote, PowerPoint, LibreOffice and Prezi.")
        }
        Section("Displays") {
            ForEach(app.displays.displays) { d in
                Toggle(d.name, isOn: Binding(get: { !prefs.settings.exclusions.displays.contains(d.uuid) }, set: { on in
                    prefs.settings.exclusions.displays.removeAll { $0 == d.uuid }
                    if !on { prefs.settings.exclusions.displays.append(d.uuid) }
                }))
            }
        }
    }
}

private struct AppList: View {
    @Binding var ids: [String]

    var body: some View {
        ForEach(ids, id: \.self) { id in
            HStack {
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()).resizable().frame(width: 20, height: 20)
                Text(url?.deletingPathExtension().lastPathComponent ?? id)
                Spacer()
                Button { ids.removeAll { $0 == id } } label: { Image(systemName: "minus.circle.fill") }.buttonStyle(.borderless).help("Remove")
            }
        }
        Button("Add Application…") {
            let p = NSOpenPanel()
            p.allowedContentTypes = [.application]
            p.allowsMultipleSelection = true
            p.directoryURL = URL(fileURLWithPath: "/Applications")
            guard p.runModal() == .OK else { return }
            for id in p.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !ids.contains(id) { ids.append(id) }
        }
    }
}

private struct PrivacySettings: View {
    @EnvironmentObject var permissions: PermissionManager

    var body: some View {
        Section {
            LabeledContent("Accessibility (optional)") {
                if permissions.accessibility { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else { Button("Allow…") { permissions.requestAccessibility() } }
            }
            Button("Open Privacy & Security Settings") { permissions.openSettings() }
        } footer: {
            Text("Used to hear about window changes immediately and to find the Dock. Without it, SnowDesk checks window positions a few times per second instead.")
        }
        Section("What SnowDesk does with your data") {
            Label("Reads only the position and owner of windows, never titles or contents", systemImage: "macwindow")
            Label("Does not record the screen or the keyboard", systemImage: "eye.slash")
            Label("Makes no network connections", systemImage: "network.slash")
            Label("Keeps settings and snow on this Mac", systemImage: "internaldrive")
        }
    }
}
