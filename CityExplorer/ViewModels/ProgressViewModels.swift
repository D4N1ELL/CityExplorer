import Foundation
import Observation

/// View 7: totals, streak and tiles per week (FR-26, FR-27). Screen 18 is its
/// empty state.
@MainActor
@Observable
final class StatisticsViewModel {
    struct WeekBar: Identifiable, Equatable {
        var id: Date { start }
        var start: Date
        var label: String
        var count: Int
        var isCurrent: Bool
        var isBest: Bool
    }

    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored private let factory: any AchievementFactory
    @ObservationIgnored private let timeline: DiscoveryTimeline

    private(set) var tileCount = 0
    private(set) var exploredKm2 = 0.0
    private(set) var cityCount = 0
    private(set) var countryCount = 0
    private(set) var streak = 0
    /// The last 7 days, oldest first: whether each had a new tile.
    private(set) var lastSevenDays: [Bool] = Array(repeating: false, count: 7)
    private(set) var weeks: [WeekBar] = []
    private(set) var unlockedAchievements: [AchievementDefinition] = []
    private(set) var isLoaded = false

    init(regions: any RegionRepository, factory: any AchievementFactory, calendar: Calendar = .current) {
        self.regions = regions
        self.factory = factory
        self.timeline = DiscoveryTimeline(calendar: calendar)
    }

    var isEmpty: Bool { isLoaded && tileCount == 0 }
    var achievementTotal: Int { AchievementCatalog.all.count }
    var thisWeek: Int { weeks.last?.count ?? 0 }
    var bestWeek: Int { weeks.map(\.count).max() ?? 0 }

    func load() async {
        guard let hierarchy = try? await regions.regionHierarchy() else { return }
        let stats = hierarchy.stats()
        tileCount = stats.tileCount
        exploredKm2 = stats.exploredKm2
        cityCount = stats.cityCount
        countryCount = stats.countryCount
        streak = timeline.currentStreak(dates: stats.discoveryDates)

        let calendar = timeline.calendar
        let days = Set(stats.discoveryDates.map { calendar.startOfDay(for: $0) })
        let today = calendar.startOfDay(for: .now)
        lastSevenDays = (0..<7).reversed().map { offset in
            calendar.date(byAdding: .day, value: -offset, to: today).map(days.contains) ?? false
        }

        let counts = timeline.tilesPerWeek(dates: stats.discoveryDates, weeks: 8)
        let best = counts.map(\.tileCount).max() ?? 0
        weeks = counts.enumerated().map { index, week in
            WeekBar(start: week.weekStart, label: String(localized: "W\(calendar.component(.weekOfYear, from: week.weekStart))", comment: "Short week-number label on the chart"), count: week.tileCount,
                    isCurrent: index == counts.count - 1, isBest: best > 0 && week.tileCount == best && index != counts.count - 1)
        }

        let context = AchievementContext(hierarchy: hierarchy, currentStreak: streak)
        unlockedAchievements = factory.makeAll(in: context).filter(\.isUnlocked).map(\.definition)
        isLoaded = true
    }
}

/// View 8: unlocked and locked achievements with progress (FR-28).
@MainActor
@Observable
final class AchievementsViewModel {
    struct Locked: Identifiable {
        var id: String { definition.id }
        var definition: AchievementDefinition
        var progress: Double
        var detail: String
    }

    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored private let factory: any AchievementFactory
    @ObservationIgnored private let store: AchievementUnlockStore

    private(set) var unlocked: [AchievementDefinition] = []
    private(set) var closest: [Locked] = []
    private(set) var latest: (title: String, date: Date)?
    private(set) var lockedCount = 0

    init(regions: any RegionRepository, factory: any AchievementFactory, store: AchievementUnlockStore) {
        self.regions = regions
        self.factory = factory
        self.store = store
    }

    var total: Int { AchievementCatalog.all.count }

    func load() async {
        let hierarchy = (try? await regions.regionHierarchy()) ?? RegionHierarchy(countries: [], unresolvedTiles: [])
        let streak = DiscoveryTimeline().currentStreak(dates: hierarchy.stats().discoveryDates)
        let all = factory.makeAll(in: AchievementContext(hierarchy: hierarchy, currentStreak: streak))
        _ = store.recordUnlocked(all.filter(\.isUnlocked).map(\.definition.id))
        let dates = store.unlocks

        // Once unlocked, an achievement stays unlocked (a streak can end).
        let isUnlocked = { (a: any Achievement) in a.isUnlocked || dates[a.definition.id] != nil }
        unlocked = all.filter(isUnlocked).map(\.definition)
            .sorted { (dates[$0.id] ?? .distantPast, $1.id) > (dates[$1.id] ?? .distantPast, $0.id) }
        let locked = all.filter { !isUnlocked($0) }
        lockedCount = locked.count
        closest = locked.sorted { $0.progress > $1.progress }.prefix(3).map { a in
            Locked(definition: a.definition, progress: a.progress, detail: Self.detail(for: a))
        }
        latest = unlocked.first.flatMap { definition in dates[definition.id].map { (definition.title, $0) } }
    }

    private static func detail(for achievement: any Achievement) -> String {
        switch achievement.definition.rule {
        case .districtShare(let target):
            let place = achievement.subject ?? String(localized: "Any district")
            return String(localized: "\(place) · \(Format.percentNumber(achievement.current, decimals: 0)) of \(Format.percentNumber(target, decimals: 0))%")
        case .streak:
            return String(localized: "\(Int(achievement.current)) of \(Int(achievement.target)) days")
        default:
            return String(localized: "\(Format.count(Int(achievement.current))) of \(Format.count(Int(achievement.target)))")
        }
    }
}
