import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 12) {
                weather
                wallpaper
                Divider()
                VStack(spacing: 8) {
                    ValueSlider(title: "Intensity", value: weatherBinding(\.snowfall.density), range: 0...4, symbol: "snowflake")
                    ValueSlider(title: "Wind", value: weatherBinding(\.wind.strength), range: 0...4, symbol: "wind")
                    ValueSlider(title: "Accumulation", value: $prefs.settings.accumulation.speed, range: 0...8, symbol: "square.3.layers.3d.down.right",
                                format: { String(format: "%.1f×", $0) })
                    HStack(spacing: 10) {
                        Image(systemName: "dock.rectangle").frame(width: 18).foregroundStyle(.secondary)
                        Text("Pile up at the bottom of the screen")
                        Spacer()
                        Toggle("Pile up at the bottom of the screen", isOn: $prefs.settings.accumulation.atBottom)
                            .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }
                    .disabled(!prefs.settings.accumulation.enabled)
                }
                Divider()
                actions
                if prefs.settings.general.showStatistics { statistics }
                Divider()
                footer
            }
            .padding(14)
        }
        .frame(width: 330)
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            SnowPreview(density: prefs.settings.snowfall.density, wind: prefs.settings.wind.strength * (prefs.settings.wind.direction < 0 ? -1 : 1),
                        active: app.isSnowing && !app.isPaused)
                .frame(height: 104)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("SnowDesk").font(.title2.weight(.semibold))
                    Text(app.statusText).font(.callout)
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                Spacer()
                Toggle("Enable Snow", isOn: Binding(get: { app.isSnowing }, set: app.setSnowing))
                    .toggleStyle(.switch).labelsHidden()
                    .help("Enable Snow")
            }
            .padding(.horizontal, 14).padding(.bottom, 34)
        }
    }

    private var weather: some View {
        HStack {
            Label("Weather", systemImage: prefs.settings.preset.symbol)
            Spacer()
            Picker("Weather", selection: Binding(get: { prefs.settings.preset }, set: prefs.apply)) {
                ForEach(WeatherPreset.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .labelsHidden().fixedSize()
        }
    }

    private var wallpaper: some View {
        VStack(spacing: 8) {
            HStack {
                Label("Wallpaper", systemImage: "photo")
                Spacer()
                Picker("Mode", selection: $prefs.settings.wallpaper.mode) {
                    ForEach(WallpaperMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            HStack(spacing: 8) {
                Button { app.showGallery() } label: { Label("Gallery", systemImage: "square.grid.2x2").frame(maxWidth: .infinity) }
                Button { app.toggleInteraction() } label: { Label("Interact", systemImage: "hand.point.up.left").frame(maxWidth: .infinity) }
                    .disabled(!prefs.settings.wallpaper.mode.showsWallpaper)
                    .help("Interact with the wallpaper (\(prefs.settings.shortcut(.interact)?.label ?? ""))")
            }
            .controlSize(.large)
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button { app.setPaused(!app.isPaused) } label: {
                    Label(app.isPaused ? "Resume Snow" : "Pause Snow", systemImage: app.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                }
                Button { app.togglePalette() } label: {
                    Label("Cleaning Tools", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 8) {
                Button { app.clear(scope: .everything) } label: {
                    Label("Clear All Snow", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                Menu {
                    ForEach(MagicCleanScope.allCases) { s in
                        if s != .selectedWindow { Button(s.title) { app.clear(scope: s) } }
                    }
                    Menu("Selected window") {
                        let list = app.snowyWindows
                        if list.isEmpty { Text("No snow on any window") }
                        ForEach(list, id: \.id) { w in Button(w.name) { app.clear(scope: .selectedWindow, window: w.id) } }
                    }
                    Divider()
                    Picker("Animation", selection: $prefs.settings.tools.magicStyle) {
                        ForEach(MagicCleanStyle.allCases) { Text($0.title).tag($0) }
                    }
                } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).fixedSize()
                .help("Choose what to clear and how")
            }
        }
        .controlSize(.large)
    }

    private var statistics: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            row("Snowflakes", "\(app.stats.flakes)", "Rendering", "\(Int(app.stats.fps.rounded())) fps")
            row("Settled snow", String(format: "%.1f k pt²", app.stats.mass / 1000), "CPU / memory", String(format: "%.1f%% / %.0f MB", app.stats.cpu, app.stats.memory))
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func row(_ a: String, _ b: String, _ c: String, _ d: String) -> some View {
        GridRow { Text(a); Text(b).foregroundStyle(.primary); Text(c); Text(d).foregroundStyle(.primary) }
    }

    private var footer: some View {
        HStack {
            Toggle(isOn: $prefs.settings.sound.enabled) { Label("Sound Effects", systemImage: prefs.settings.sound.enabled ? "speaker.wave.2" : "speaker.slash") }
                .toggleStyle(.button).buttonStyle(.borderless)
            Spacer()
            Button { app.showSettings() } label: { Label("Settings", systemImage: "gearshape") }.buttonStyle(.borderless)
            Button { app.quit() } label: { Label("Quit SnowDesk", systemImage: "power") }
                .buttonStyle(.borderless).labelStyle(.iconOnly).help("Quit SnowDesk")
        }
    }

    private func weatherBinding(_ k: WritableKeyPath<AppSettings, Float>) -> Binding<Float> {
        Binding(get: { prefs.settings[keyPath: k] }, set: { v in prefs.customize { $0[keyPath: k] = v } })
    }
}
