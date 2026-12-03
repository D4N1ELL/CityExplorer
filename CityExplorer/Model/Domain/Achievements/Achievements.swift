import Foundation

/// What an achievement measures. The factory turns each rule into a concrete
/// achievement type that knows how to compute its own progress.
enum AchievementRule: Hashable, Sendable {
    case tiles(Int)
    case cities(Int)
    case countries(Int)
    case streak(days: Int)
    /// Explore at least this share of any one district (0...1).
    case districtShare(Double)
}

/// Badge artwork, chosen by the UI. The domain only names it.
enum AchievementIcon: String, Hashable, Sendable {
    case hexagon, trophy, pin, compass, check, flame, map
}

enum AchievementTint: String, Hashable, Sendable {
    case saffron, orange, blue
}

/// A static achievement description from the catalogue.
struct AchievementDefinition: Hashable, Sendable, Identifiable {
    let id: String
    let title: String
    let rule: AchievementRule
    let icon: AchievementIcon
    let tint: AchievementTint
}

/// Facts the achievements are measured against.
struct AchievementContext: Sendable, Hashable {
    struct DistrictShare: Sendable, Hashable {
        var district: String
        var city: String
        var fraction: Double
    }

    var tileCount: Int
    var cityCount: Int
    var countryCount: Int
    var currentStreak: Int
    var districts: [DistrictShare]

    static let empty = AchievementContext(tileCount: 0, cityCount: 0, countryCount: 0, currentStreak: 0, districts: [])

    init(tileCount: Int, cityCount: Int, countryCount: Int, currentStreak: Int, districts: [DistrictShare]) {
        self.tileCount = tileCount
        self.cityCount = cityCount
        self.countryCount = countryCount
        self.currentStreak = currentStreak
        self.districts = districts
    }

    /// Builds the context from the region hierarchy.
    init(hierarchy: RegionHierarchy, currentStreak: Int) {
        let stats = hierarchy.stats()
        let shares = hierarchy.countries.flatMap(\.cities).flatMap { city in
            city.districts.compactMap { district -> DistrictShare? in
                guard let fraction = district.accept(ExploredPercentageVisitor()).fraction else { return nil }
                return DistrictShare(district: district.name, city: city.name, fraction: fraction)
            }
        }
        self.init(tileCount: stats.tileCount, cityCount: stats.cityCount, countryCount: stats.countryCount,
                  currentStreak: currentStreak, districts: shares)
    }
}

/// One achievement with its progress (the Factory Method's product).
protocol Achievement: Sendable {
    var definition: AchievementDefinition { get }
    /// Current value towards `target`, in the rule's unit.
    var current: Double { get }
    var target: Double { get }
    /// Optional place the progress refers to, such as "Centru".
    var subject: String? { get }
}

extension Achievement {
    var progress: Double { target > 0 ? min(1, current / target) : 0 }
    var isUnlocked: Bool { current >= target }
}

struct CountAchievement: Achievement {
    let definition: AchievementDefinition
    let current: Double
    let target: Double
    var subject: String? { nil }
}

struct StreakAchievement: Achievement {
    let definition: AchievementDefinition
    let current: Double
    let target: Double
    var subject: String? { nil }
}

struct DistrictShareAchievement: Achievement {
    let definition: AchievementDefinition
    let current: Double
    let target: Double
    /// The district closest to the target.
    let subject: String?
}

/// Creates achievement objects from their definitions (Factory Method, FR-28).
/// A new kind of achievement is a new rule case and product type; the screens
/// and the unlock monitor only see `Achievement`.
protocol AchievementFactory: Sendable {
    func makeAchievement(for definition: AchievementDefinition, in context: AchievementContext) -> any Achievement
}

extension AchievementFactory {
    func makeAll(_ definitions: [AchievementDefinition] = AchievementCatalog.all, in context: AchievementContext) -> [any Achievement] {
        definitions.map { makeAchievement(for: $0, in: context) }
    }
}

struct StandardAchievementFactory: AchievementFactory {
    func makeAchievement(for definition: AchievementDefinition, in context: AchievementContext) -> any Achievement {
        switch definition.rule {
        case .tiles(let n):
            return CountAchievement(definition: definition, current: Double(context.tileCount), target: Double(n))
        case .cities(let n):
            return CountAchievement(definition: definition, current: Double(context.cityCount), target: Double(n))
        case .countries(let n):
            return CountAchievement(definition: definition, current: Double(context.countryCount), target: Double(n))
        case .streak(let days):
            return StreakAchievement(definition: definition, current: Double(context.currentStreak), target: Double(days))
        case .districtShare(let share):
            let best = context.districts.max { $0.fraction < $1.fraction }
            return DistrictShareAchievement(definition: definition, current: best?.fraction ?? 0, target: share, subject: best?.district)
        }
    }
}

/// The 24 achievements.
enum AchievementCatalog {
    static let all: [AchievementDefinition] = [
        .init(id: "tiles.1", title: String(localized: "First steps"), rule: .tiles(1), icon: .hexagon, tint: .saffron),
        .init(id: "tiles.100", title: String(localized: "100 tiles"), rule: .tiles(100), icon: .hexagon, tint: .orange),
        .init(id: "tiles.1000", title: String(localized: "1,000 tiles"), rule: .tiles(1_000), icon: .hexagon, tint: .orange),
        .init(id: "tiles.5000", title: String(localized: "5,000 tiles"), rule: .tiles(5_000), icon: .hexagon, tint: .orange),
        .init(id: "tiles.10000", title: String(localized: "10,000 tiles"), rule: .tiles(10_000), icon: .hexagon, tint: .orange),
        .init(id: "tiles.25000", title: String(localized: "25,000 tiles"), rule: .tiles(25_000), icon: .hexagon, tint: .orange),
        .init(id: "tiles.50000", title: String(localized: "50,000 tiles"), rule: .tiles(50_000), icon: .trophy, tint: .orange),
        .init(id: "tiles.100000", title: String(localized: "100,000 tiles"), rule: .tiles(100_000), icon: .trophy, tint: .saffron),
        .init(id: "cities.3", title: String(localized: "3 cities"), rule: .cities(3), icon: .pin, tint: .blue),
        .init(id: "cities.5", title: String(localized: "5 cities"), rule: .cities(5), icon: .pin, tint: .blue),
        .init(id: "cities.10", title: String(localized: "10 cities"), rule: .cities(10), icon: .pin, tint: .blue),
        .init(id: "cities.25", title: String(localized: "25 cities"), rule: .cities(25), icon: .map, tint: .blue),
        .init(id: "countries.2", title: String(localized: "New country"), rule: .countries(2), icon: .compass, tint: .saffron),
        .init(id: "countries.3", title: String(localized: "3 countries"), rule: .countries(3), icon: .compass, tint: .saffron),
        .init(id: "countries.5", title: String(localized: "5 countries"), rule: .countries(5), icon: .compass, tint: .saffron),
        .init(id: "streak.3", title: String(localized: "3-day streak"), rule: .streak(days: 3), icon: .flame, tint: .orange),
        .init(id: "streak.7", title: String(localized: "7-day streak"), rule: .streak(days: 7), icon: .check, tint: .orange),
        .init(id: "streak.14", title: String(localized: "14-day streak"), rule: .streak(days: 14), icon: .check, tint: .orange),
        .init(id: "streak.30", title: String(localized: "30-day streak"), rule: .streak(days: 30), icon: .flame, tint: .saffron),
        .init(id: "streak.100", title: String(localized: "100-day streak"), rule: .streak(days: 100), icon: .trophy, tint: .saffron),
        .init(id: "district.10", title: String(localized: "A tenth of a district"), rule: .districtShare(0.1), icon: .map, tint: .blue),
        .init(id: "district.25", title: String(localized: "Quarter of a district"), rule: .districtShare(0.25), icon: .map, tint: .blue),
        .init(id: "district.50", title: String(localized: "Half a district"), rule: .districtShare(0.5), icon: .map, tint: .orange),
        .init(id: "district.90", title: String(localized: "Whole district"), rule: .districtShare(0.9), icon: .trophy, tint: .orange),
    ]
}
