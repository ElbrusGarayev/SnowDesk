import Combine
import Foundation

/// Observable owner of `AppSettings`; persists it as JSON in UserDefaults.
final class PreferencesStore: ObservableObject {
    static let key = "settings.v1"

    @Published var settings: AppSettings {
        didSet { if settings != oldValue { scheduleSave() } }
    }

    private let defaults: UserDefaults
    private var pendingSave: DispatchWorkItem?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = Self.load(from: defaults)
    }

    /// Stored values are merged over the defaults, so adding a setting in a later version
    /// (or a hand-edited, partial file) never discards the user's other preferences.
    static func load(from defaults: UserDefaults) -> AppSettings {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let baseData = try? JSONEncoder().encode(AppSettings()),
              let base = try? JSONSerialization.jsonObject(with: baseData) as? [String: Any],
              let merged = try? JSONSerialization.data(withJSONObject: merge(base, stored)),
              var result = try? JSONDecoder().decode(AppSettings.self, from: merged)
        else { return AppSettings() }
        // Up to revision 1 snow stayed out of full-screen applications by default.
        if stored["revision"] == nil { result.general.fullScreenSupport = true }
        return result
    }

    private static func merge(_ base: [String: Any], _ over: [String: Any]) -> [String: Any] {
        base.merging(over) { old, new in
            if let o = old as? [String: Any], let n = new as? [String: Any] { return merge(o, n) }
            return new
        }
    }

    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    func apply(_ preset: WeatherPreset) {
        var s = settings
        preset.apply(to: &s)
        settings = s
    }

    /// Edits weather by hand, which turns the active preset into "Custom".
    func customize(_ change: (inout AppSettings) -> Void) {
        var s = settings
        change(&s)
        if s.snowfall != settings.snowfall || s.wind != settings.wind { s.preset = .custom }
        settings = s
    }

    func resetToDefaults() {
        var s = AppSettings()
        s.general.onboardingDone = settings.general.onboardingDone
        settings = s
    }
}
