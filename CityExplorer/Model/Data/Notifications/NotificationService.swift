import Foundation
import UserNotifications

/// Local notifications: a new district or city (FR-16), an unlocked
/// achievement (FR-28) and the optional weekly summary. Nothing is sent to a
/// server; these are scheduled on the device.
struct NotificationService: Sendable {
    private var center: UNUserNotificationCenter { .current() }
    private static let weeklyID = "weekly-summary"

    /// FR-03.
    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func isAuthorized() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    func notifyRegionEntered(_ entry: RegionEntry) async {
        let content = UNMutableNotificationContent()
        switch entry.level {
        case .city:
            content.title = String(localized: "New city: \(entry.name)")
            content.body = String(localized: "Your first streets in \(entry.name) are on the map.")
        case .district:
            content.title = String(localized: "New district: \(entry.name)")
            content.body = String(localized: "You just walked into \(entry.name), \(entry.cityName).")
        }
        await post(id: "region-\(entry.cityName)-\(entry.name)", content: content)
    }

    func notifyAchievementUnlocked(title: String) async {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Achievement unlocked")
        content.body = title
        await post(id: "achievement-\(title)", content: content)
    }

    /// Sunday at 19:00, repeating.
    func setWeeklySummary(enabled: Bool) async {
        center.removePendingNotificationRequests(withIdentifiers: [Self.weeklyID])
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your week in the fog")
        content.body = String(localized: "See how much of your city you uncovered this week.")
        var components = DateComponents()
        components.weekday = 1
        components.hour = 19
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: Self.weeklyID, content: content, trigger: trigger))
    }

    private func post(id: String, content: UNMutableNotificationContent) async {
        guard await isAuthorized() else { return }
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
