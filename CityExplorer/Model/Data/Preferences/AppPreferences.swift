import Foundation

enum DistanceUnit: String, CaseIterable, Sendable {
    case metric
    case imperial
}

/// User settings stored in `UserDefaults` (FR-30).
///
/// `UserDefaults` is thread-safe, so this wrapper can be shared freely.
final class AppPreferences: TrackingPreferencesStore, @unchecked Sendable {
    private enum Key {
        static let onboardingCompleted = "onboardingCompleted"
        static let trackingMode = "trackingMode"
        static let trackingIntent = "trackingIntent"
        static let distanceUnit = "distanceUnit"
        static let mapThemeID = "mapThemeID"
        static let notifyNewRegions = "notifyNewRegions"
        static let notifyAchievements = "notifyAchievements"
        static let weeklySummary = "weeklySummary"
        static let downloadCityOutlines = "downloadCityOutlines"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.trackingMode: TrackingMode.balanced.rawValue,
            Key.trackingIntent: TrackingIntent.notStarted.rawValue,
            Key.distanceUnit: Locale.current.measurementSystem == .us ? DistanceUnit.imperial.rawValue : DistanceUnit.metric.rawValue,
            Key.mapThemeID: "stone",
            Key.notifyNewRegions: true,
            Key.notifyAchievements: true,
            Key.weeklySummary: false,
            Key.downloadCityOutlines: true,
        ])
    }

    var onboardingCompleted: Bool {
        get { defaults.bool(forKey: Key.onboardingCompleted) }
        set { defaults.set(newValue, forKey: Key.onboardingCompleted) }
    }

    var distanceUnit: DistanceUnit {
        get { DistanceUnit(rawValue: defaults.string(forKey: Key.distanceUnit) ?? "") ?? .metric }
        set { defaults.set(newValue.rawValue, forKey: Key.distanceUnit) }
    }

    var mapThemeID: String {
        get { defaults.string(forKey: Key.mapThemeID) ?? "stone" }
        set { defaults.set(newValue, forKey: Key.mapThemeID) }
    }

    var notifyNewRegions: Bool {
        get { defaults.bool(forKey: Key.notifyNewRegions) }
        set { defaults.set(newValue, forKey: Key.notifyNewRegions) }
    }

    var notifyAchievements: Bool {
        get { defaults.bool(forKey: Key.notifyAchievements) }
        set { defaults.set(newValue, forKey: Key.notifyAchievements) }
    }

    var weeklySummary: Bool {
        get { defaults.bool(forKey: Key.weeklySummary) }
        set { defaults.set(newValue, forKey: Key.weeklySummary) }
    }

    /// Fetch outlines of newly visited cities from OpenStreetMap (city name only).
    var downloadCityOutlines: Bool {
        get { defaults.bool(forKey: Key.downloadCityOutlines) }
        set { defaults.set(newValue, forKey: Key.downloadCityOutlines) }
    }

    // MARK: TrackingPreferencesStore

    func trackingMode() async -> TrackingMode {
        TrackingMode(rawValue: defaults.string(forKey: Key.trackingMode) ?? "") ?? .balanced
    }

    func setTrackingMode(_ mode: TrackingMode) async {
        defaults.set(mode.rawValue, forKey: Key.trackingMode)
    }

    func trackingIntent() async -> TrackingIntent {
        TrackingIntent(rawValue: defaults.string(forKey: Key.trackingIntent) ?? "") ?? .notStarted
    }

    func setTrackingIntent(_ intent: TrackingIntent) async {
        defaults.set(intent.rawValue, forKey: Key.trackingIntent)
    }
}
