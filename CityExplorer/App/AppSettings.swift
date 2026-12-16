import Observation
import SwiftUI

/// Settings that several screens react to at once (theme, units,
/// notifications). Backed by `AppPreferences`.
@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let preferences: AppPreferences

    var themeID: String { didSet { preferences.mapThemeID = themeID } }
    var distanceUnit: DistanceUnit { didSet { preferences.distanceUnit = distanceUnit } }
    var notifyNewRegions: Bool { didSet { preferences.notifyNewRegions = notifyNewRegions } }
    var notifyAchievements: Bool { didSet { preferences.notifyAchievements = notifyAchievements } }
    var weeklySummary: Bool { didSet { preferences.weeklySummary = weeklySummary } }
    var onboardingCompleted: Bool { didSet { preferences.onboardingCompleted = onboardingCompleted } }
    var downloadCityOutlines: Bool { didSet { preferences.downloadCityOutlines = downloadCityOutlines } }

    init(preferences: AppPreferences) {
        self.preferences = preferences
        themeID = preferences.mapThemeID
        distanceUnit = preferences.distanceUnit
        notifyNewRegions = preferences.notifyNewRegions
        notifyAchievements = preferences.notifyAchievements
        weeklySummary = preferences.weeklySummary
        onboardingCompleted = preferences.onboardingCompleted
        downloadCityOutlines = preferences.downloadCityOutlines
    }

    var theme: any MapThemeFactory { MapThemes.factory(id: themeID) }

    /// The theme the map actually uses: the default Stone theme follows Dark
    /// Mode by switching to Night; Parchment and Night are kept as chosen.
    func mapTheme(isDark: Bool) -> any MapThemeFactory {
        isDark && themeID == StoneThemeFactory().id ? NightThemeFactory() : theme
    }
}
