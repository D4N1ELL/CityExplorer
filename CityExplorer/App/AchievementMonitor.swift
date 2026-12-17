import Combine
import Foundation

/// Watches discoveries, notices newly unlocked achievements, stores when they
/// unlocked and notifies the user (Observer + Factory Method, FR-16, FR-28).
@MainActor
final class AchievementMonitor {
    private let events: ExplorationEvents
    private let factory: any AchievementFactory
    private let store: AchievementUnlockStore
    private let notifications: NotificationService
    private let settings: AppSettings
    private let loadHierarchy: @MainActor () async throws -> RegionHierarchy
    private var subscriptions: Set<AnyCancellable> = []

    init(events: ExplorationEvents, factory: any AchievementFactory, store: AchievementUnlockStore,
         notifications: NotificationService, settings: AppSettings,
         loadHierarchy: @escaping @MainActor () async throws -> RegionHierarchy) {
        self.events = events
        self.factory = factory
        self.store = store
        self.notifications = notifications
        self.settings = settings
        self.loadHierarchy = loadHierarchy
    }

    func start() {
        guard subscriptions.isEmpty else { return }
        events.tileDiscovered
            .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in Task { await self?.evaluate() } }
            .store(in: &subscriptions)
        events.regionEntered
            .sink { [weak self] entry in
                guard let self, settings.notifyNewRegions else { return }
                Task { await self.notifications.notifyRegionEntered(entry) }
            }
            .store(in: &subscriptions)
        // Catch up on unlocks earned before the monitor existed, silently.
        Task { await evaluate(notify: false) }
    }

    func evaluate(notify: Bool = true) async {
        guard let hierarchy = try? await loadHierarchy() else { return }
        let streak = DiscoveryTimeline().currentStreak(dates: hierarchy.stats().discoveryDates)
        let context = AchievementContext(hierarchy: hierarchy, currentStreak: streak)
        let unlocked = factory.makeAll(in: context).filter(\.isUnlocked)
        let new = store.recordUnlocked(unlocked.map(\.definition.id))
        guard notify, settings.notifyAchievements else { return }
        for id in new {
            if let title = AchievementCatalog.all.first(where: { $0.id == id })?.title {
                await notifications.notifyAchievementUnlocked(title: title)
            }
        }
    }
}
