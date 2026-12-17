import Foundation

/// Remembers when each achievement was first unlocked, so the screen can show
/// the latest one and a notification is sent only once.
final class AchievementUnlockStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "achievementUnlocks"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var unlocks: [String: Date] {
        (defaults.dictionary(forKey: key) as? [String: Date]) ?? [:]
    }

    /// Records ids not seen before and returns them.
    func recordUnlocked(_ ids: some Sequence<String>, at date: Date = .now) -> [String] {
        var current = unlocks
        let new = ids.filter { current[$0] == nil }
        guard !new.isEmpty else { return [] }
        for id in new { current[id] = date }
        defaults.set(current, forKey: key)
        return new
    }

    func reset() {
        defaults.removeObject(forKey: key)
    }
}
