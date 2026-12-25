import SwiftUI

struct WallpaperGalleryView: View {
    enum Section: String, CaseIterable, Identifiable {
        case wallpapers, favorites, weather, tools, environment, performance, settings
        var id: String { rawValue }
        var title: String { self == .tools ? "Cleaning Tools" : rawValue.capitalized }
        var symbol: String {
            switch self {
            case .wallpapers: return "photo.on.rectangle.angled"
            case .favorites: return "heart"
            case .weather: return "cloud.snow"
            case .tools: return "wand.and.stars"
            case .environment: return "sun.horizon"
            case .performance: return "gauge.with.dots.needle.67percent"
            case .settings: return "gearshape"
            }
        }
    }

    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var wallpapers: WallpaperManager
    @State private var section: Section?
    /// Looked at, not necessarily applied.
    @State private var focused: String?

    init(section: Section = .wallpapers) { _section = State(initialValue: section) }

    private var focus: String { focused ?? prefs.settings.wallpaper.selected }

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $section) { s in Label(s.title, systemImage: s.symbol).tag(s) }
                .navigationSplitViewColumnWidth(190)
        } detail: {
            detail.navigationTitle((section ?? .wallpapers).title)
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    @ViewBuilder private var detail: some View {
        switch section ?? .wallpapers {
        case .wallpapers: gallery(PreviewCache.configurations)
        case .favorites:
            let list = PreviewCache.configurations.filter { prefs.settings.wallpaper.favorites.contains($0.id) }
            if list.isEmpty {
                ContentUnavailableView("No Favorites Yet", systemImage: "heart", description: Text("Click the heart on a wallpaper to keep it here."))
            } else { gallery(list) }
        case .weather: Form { WeatherSection(id: focus) }.formStyle(.grouped)
        case .tools: ToolsSection()
        case .environment: Form { EnvironmentSection(id: focus) }.formStyle(.grouped)
        case .performance: Form { WallpaperPerformanceSection() }.formStyle(.grouped)
        case .settings: Form { WallpaperSettingsSection() }.formStyle(.grouped)
        }
    }

    private func gallery(_ list: [SceneConfiguration]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let c = list.first(where: { $0.id == focus }) ?? list.first { FeaturedWallpaper(scene: c) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)], spacing: 16) {
                    ForEach(list, id: \.id) { c in
                        WallpaperCard(scene: c, isFocused: c.id == focus, isApplied: isShown(c.id), focus: { focused = c.id }, customize: { focused = c.id; section = .environment })
                    }
                }
            }
            .padding(20)
        }
    }

    private func isShown(_ id: String) -> Bool {
        let w = prefs.settings.wallpaper
        return w.mode.showsWallpaper && app.displays.displays.contains { w.wallpaper(on: $0.uuid) == id }
    }
}

/// Large picture with everything needed to put a wallpaper on the desktop.
private struct FeaturedWallpaper: View {
    var scene: SceneConfiguration
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var wallpapers: WallpaperManager

    private var environment: Binding<SceneEnvironment> { prefs.environment(scene.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                if let i = PreviewCache.image(scene.id, width: 1600) { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill) } else { Rectangle().fill(.quaternary) }
            }
            .frame(maxWidth: .infinity).frame(height: 330).clipped()
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(scene.title).font(.largeTitle.weight(.semibold))
                    Text(scene.summary).font(.callout).frame(maxWidth: 560, alignment: .leading)
                }
                .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 5, y: 1)
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
            }
            .overlay(alignment: .topTrailing) {
                if wallpapers.loading.values.contains(scene.id) {
                    HStack(spacing: 7) { ProgressView().controlSize(.small); Text("Preparing…") }.padding(9).background(.regularMaterial, in: Capsule()).padding(12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)

            HStack(spacing: 14) {
                Picker("Weather", selection: environment.weather) { ForEach(EnvironmentWeather.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                Picker("Time", selection: environment.time) { ForEach(TimeOfDayMode.allCases) { Text($0.title).tag($0) } }
                Picker("Mode", selection: $prefs.settings.wallpaper.mode) { ForEach(WallpaperMode.allCases) { Text($0.title).tag($0) } }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                applyButton
                Button { app.toggleInteraction() } label: { Label(wallpapers.isInteracting ? "Exit Interactive Mode" : "Enter Interactive Mode", systemImage: "hand.point.up.left") }
                    .disabled(!prefs.settings.wallpaper.mode.showsWallpaper)
                    .help("⌃⌥W by default")
                Button("Hide Windows & Interact") { app.toggleInteraction(hideWindows: true) }
                    .disabled(!prefs.settings.wallpaper.mode.showsWallpaper || wallpapers.isInteracting)
                    .help("Hides other applications, as “Hide Others” does, and shows them again afterwards")
                Spacer()
                if prefs.settings.wallpaper.mode.showsWallpaper { Button("Restore Original Wallpaper") { app.restoreOriginalWallpaper() } }
            }
            .controlSize(.large)
            if let e = wallpapers.error { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout) }
        }
    }

    @ViewBuilder private var applyButton: some View {
        if app.displays.displays.count > 1 {
            Menu("Apply Wallpaper") {
                Button("All Displays") { app.applyWallpaper(scene.id) }
                Divider()
                ForEach(app.displays.displays) { d in Button(d.name) { app.applyWallpaper(scene.id, display: d.uuid) } }
            } primaryAction: { app.applyWallpaper(scene.id) }
            .fixedSize()
        } else {
            Button("Apply Wallpaper") { app.applyWallpaper(scene.id) }.buttonStyle(.borderedProminent)
        }
    }
}

private struct WallpaperCard: View {
    var scene: SceneConfiguration
    var isFocused: Bool
    var isApplied: Bool
    var focus: () -> Void
    var customize: () -> Void
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFavorite: Bool { prefs.settings.wallpaper.favorites.contains(scene.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            picture
                .aspectRatio(1.6, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isFocused ? Color.accentColor : .primary.opacity(0.1), lineWidth: isFocused ? 3 : 1))
                .overlay(alignment: .topLeading) {
                    if isApplied { Label("On Desktop", systemImage: "checkmark.circle.fill").font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 4).background(.regularMaterial, in: Capsule()).padding(8) }
                }
                .overlay(alignment: .topTrailing) {
                    Button { toggleFavorite() } label: { Image(systemName: isFavorite ? "heart.fill" : "heart").foregroundStyle(isFavorite ? .red : .primary).padding(6).background(.regularMaterial, in: Circle()) }
                        .buttonStyle(.plain).padding(8)
                        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
                }
                .onTapGesture(perform: focus)
                .onHover { isHovered = $0 }
                .accessibilityAddTraits(.isButton).accessibilityLabel(scene.title)
            Text(scene.title).font(.headline)
            Text(scene.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            HStack {
                Button("Apply") { focus(); app.applyWallpaper(scene.id) }.disabled(isApplied)
                Button("Customize", action: customize)
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder private var picture: some View {
        if isHovered, !reduceMotion {
            // A short clip, decoded only for the card under the pointer.
            TimelineView(.periodic(from: .now, by: 1 / 12)) { t in
                if let f = PreviewCache.frame(scene.id, Self.index(t.date)) { Image(decorative: f, scale: 2).resizable() } else { still }
            }
        } else { still }
    }
    @ViewBuilder private var still: some View {
        if let i = PreviewCache.image(scene.id, width: 640) { Image(nsImage: i).resizable() } else { Rectangle().fill(.quaternary) }
    }
    /// Forwards and backwards, so the clip has no visible seam.
    static func index(_ d: Date) -> Int {
        let n = PreviewCache.columns * PreviewCache.rows, k = Int(d.timeIntervalSinceReferenceDate * 12) % (2 * n - 2)
        return k < n ? k : 2 * n - 2 - k
    }

    private func toggleFavorite() {
        if isFavorite { prefs.settings.wallpaper.favorites.removeAll { $0 == scene.id } } else { prefs.settings.wallpaper.favorites.append(scene.id) }
    }
}

extension PreferencesStore {
    func environment(_ id: String) -> Binding<SceneEnvironment> {
        Binding(get: { self.settings.wallpaper.environment(id) }, set: { self.settings.wallpaper.environments[id] = $0 })
    }
}

@MainActor private func title(_ id: String) -> String { PreviewCache.configurations.first { $0.id == id }?.title ?? id }

private struct WeatherSection: View {
    var id: String
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var wallpapers: WallpaperManager

    var body: some View {
        Section {
            Picker("Condition", selection: prefs.environment(id).weather) { ForEach(EnvironmentWeather.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            LabeledContent("Right now", value: wallpapers.currentWeather.title)
            if prefs.settings.wallpaper.environment(id).weather == .automatic {
                ValueSlider(title: "Length of each stage", value: $prefs.settings.wallpaper.weatherStageMinutes, range: 2...60, format: { "\(Int($0)) min" })
            }
            Button("Restore Default Weather") { prefs.environment(id).wrappedValue.weather = .followDesktop }
        } header: { Text(title(id)) } footer: {
            Text("The wallpaper and the desktop snow share one weather. “Follow Desktop Snow” uses the snowfall and wind from the menu bar; any other condition sets both. Changing it never removes snow that has already settled.")
        }
    }
}

private struct EnvironmentSection: View {
    var id: String
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var wallpapers: WallpaperManager
    @State private var confirmsReset = false

    var body: some View {
        let e = prefs.environment(id)
        Section("Time of Day · \(title(id))") {
            Picker("Time", selection: e.time) { ForEach(TimeOfDayMode.allCases) { Text($0.title).tag($0) } }
            if e.wrappedValue.time == .fixed {
                ValueSlider(title: "Hour", value: e.fixedHour, range: 0...24, format: { String(format: "%d:%02d", Int($0) % 24, Int($0 * 60) % 60) })
            }
            if e.wrappedValue.time == .cycle {
                Picker("One day lasts", selection: e.cycleMinutes) {
                    Text("10 minutes").tag(Float(10)); Text("30 minutes").tag(Float(30)); Text("1 hour").tag(Float(60)); Text("6 hours").tag(Float(360)); Text("24 hours").tag(Float(1440))
                }
            }
        }
        Section {
            Toggle("Remember snow, lamps and melted places", isOn: $prefs.settings.wallpaper.saveState)
            Toggle("Let snow gather while SnowDesk is closed", isOn: $prefs.settings.wallpaper.offlineAccumulation).disabled(!prefs.settings.wallpaper.saveState)
        } header: { Text("Memory") } footer: { Text("Kept on this Mac only. At most twelve hours of absence are added, in a single calculation.") }
        Section("Reset") {
            Button("Reset Snow") { wallpapers.resetSnow() }.disabled(!wallpapers.isActive)
            Button("Reset Current Environment") { wallpapers.resetEnvironment() }.disabled(!wallpapers.isActive)
            Button("Restore All Environments…", role: .destructive) { confirmsReset = true }
                .confirmationDialog("Restore all wallpapers to their original state?", isPresented: $confirmsReset) {
                    Button("Restore All", role: .destructive) { wallpapers.resetAll(); prefs.settings.wallpaper.environments = [:] }
                } message: { Text("Saved snow, lamps, weather and time of every wallpaper are deleted.") }
        }
    }
}

private struct ToolsSection: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var tools: ToolManager

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                ForEach(ToolKind.allCases) { k in
                    Button { app.activate(k) } label: {
                        VStack(spacing: 8) {
                            Image(nsImage: ToolIconCache.image(k, 64)).resizable().frame(width: 64, height: 64)
                            Text(k.title).font(.headline)
                            Text(k.instructions).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3, reservesSpace: true)
                        }
                        .padding(14).frame(maxWidth: .infinity)
                        .background(.quaternary.opacity(tools.active == k ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            Text("Tools work on the desktop snow and on the wallpaper. They never reach through an open window.").font(.callout).foregroundStyle(.secondary).padding(.bottom, 20)
        }
    }
}

private struct WallpaperPerformanceSection: View {
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var wallpapers: WallpaperManager

    var body: some View {
        Section {
            Picker("Quality", selection: $prefs.settings.wallpaper.quality) {
                Text("Automatic").tag(WallpaperQuality.automatic); Text("Eco · 15 fps").tag(WallpaperQuality.eco)
                Text("Balanced · 30 fps").tag(WallpaperQuality.balanced); Text("Ultra · up to 60 fps").tag(WallpaperQuality.ultra)
            }
            Toggle("Still picture on battery", isOn: $prefs.settings.wallpaper.staticOnBattery)
        } footer: { Text("Automatic draws fewer frames when windows hide most of the wallpaper, on battery and when the Mac is warm. A completely covered wallpaper is not drawn at all; its snow keeps falling.") }
        Section("Right Now") {
            LabeledContent("Wallpaper", value: wallpapers.statistics.state)
            LabeledContent("Frame rate", value: "\(Int(wallpapers.statistics.fps)) fps")
            LabeledContent("Time per frame", value: String(format: "%.1f ms CPU · %.1f ms GPU", wallpapers.statistics.cpu, wallpapers.statistics.gpu))
            LabeledContent("Texture memory", value: "\(Int(wallpapers.statistics.memory)) MB")
            LabeledContent("Hidden by windows", value: "\(Int(wallpapers.statistics.coverage * 100))%")
        }
        .monospacedDigit()
    }
}

private struct WallpaperSettingsSection: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore

    var body: some View {
        let w = $prefs.settings.wallpaper
        Section {
            Picker("Mode", selection: w.mode) { ForEach(WallpaperMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
        } footer: { Text(w.wrappedValue.mode.summary) }
        Section("Displays") {
            ForEach(app.displays.displays) { d in
                Picker(d.name, selection: Binding(get: { w.wrappedValue.perDisplay[d.uuid] ?? "same" }, set: { w.wrappedValue.perDisplay[d.uuid] = $0 == "same" ? nil : $0 })) {
                    Text("Same as Selected").tag("same")
                    Text("Original Wallpaper").tag("")
                    Divider()
                    ForEach(PreviewCache.configurations, id: \.id) { Text($0.title).tag($0.id) }
                }
            }
        }
        Section("Change Automatically") {
            Picker("Rotation", selection: w.rotation) { ForEach(WallpaperRotation.allCases) { Text($0.title).tag($0) } }
            Toggle("Random order", isOn: w.rotateRandomly).disabled(w.wrappedValue.rotation == .off)
            Toggle("Favorites only", isOn: w.rotateFavoritesOnly).disabled(w.wrappedValue.rotation == .off)
            Button("Random Wallpaper Now") { if let n = w.wrappedValue.next(after: w.wrappedValue.selected, random: { Int.random(in: 0..<$0) }) { app.applyWallpaper(n) } }
        }
        Section {
            Toggle("Follow a schedule", isOn: w.scheduleEnabled)
            if w.wrappedValue.scheduleEnabled {
                ForEach(w.schedule) { $e in
                    HStack {
                        Picker("From", selection: $e.hour) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }.fixedSize()
                        Picker("Wallpaper", selection: $e.wallpaper) { ForEach(PreviewCache.configurations, id: \.id) { Text($0.title).tag($0.id) } }.labelsHidden()
                        Button { w.wrappedValue.schedule.removeAll { $0.id == e.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).accessibilityLabel("Remove")
                    }
                }
                Button("Add Time") {
                    let used = Set(w.wrappedValue.schedule.map(\.hour))
                    w.wrappedValue.schedule.append(WallpaperScheduleEntry(hour: [8, 18, 22, 12].first { !used.contains($0) } ?? (0..<24).first { !used.contains($0) } ?? 0, wallpaper: w.wrappedValue.selected))
                }
                .disabled(w.wrappedValue.schedule.count >= 24)
            }
        } header: { Text("Schedule") } footer: { Text("A schedule takes precedence over the rotation.") }
        Section {
            Picker("Leave interaction mode after", selection: w.inactivityExit) {
                Text("30 seconds").tag(30); Text("1 minute").tag(60); Text("5 minutes").tag(300); Text("Never").tag(0)
            }
        } header: { Text("Interaction") } footer: { Text("Outside interaction mode the wallpaper takes no clicks, and desktop icons work as usual. While it is on, clicks on the desktop go to the picture instead of the icons. Esc always leaves it.") }
    }
}
