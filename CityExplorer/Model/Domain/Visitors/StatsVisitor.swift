import Foundation

/// Totals for the Statistics tab (FR-26).
struct StatsSummary: Hashable, Sendable {
    var tileCount = 0
    var exploredKm2 = 0.0
    var cityCount = 0
    var countryCount = 0
    /// First-discovery date of every tile, for the streak and weekly chart.
    var discoveryDates: [Date] = []

    func merged(with other: StatsSummary) -> StatsSummary {
        StatsSummary(
            tileCount: tileCount + other.tileCount,
            exploredKm2: exploredKm2 + other.exploredKm2,
            cityCount: cityCount + other.cityCount,
            countryCount: countryCount + other.countryCount,
            discoveryDates: discoveryDates + other.discoveryDates
        )
    }

    static func total(of countries: [Country]) -> StatsSummary {
        countries.map { $0.accept(StatsVisitor()) }.reduce(StatsSummary()) { $0.merged(with: $1) }
    }
}

/// Collects totals over the hierarchy (Visitor, FR-26, FR-27).
struct StatsVisitor: RegionVisitor {
    func visit(_ tile: Tile) -> StatsSummary {
        StatsSummary(tileCount: 1, exploredKm2: tile.areaKm2, discoveryDates: [tile.firstDiscoveredAt])
    }

    func visit(_ district: District) -> StatsSummary {
        sum(district.tiles)
    }

    func visit(_ city: City) -> StatsSummary {
        var summary = city.districts.map { $0.accept(self) }.reduce(sum(city.otherTiles)) { $0.merged(with: $1) }
        summary.cityCount = 1
        return summary
    }

    func visit(_ country: Country) -> StatsSummary {
        var summary = country.cities.map { $0.accept(self) }.reduce(sum(country.otherTiles)) { $0.merged(with: $1) }
        summary.countryCount = 1
        return summary
    }

    private func sum(_ tiles: [Tile]) -> StatsSummary {
        tiles.map { $0.accept(self) }.reduce(StatsSummary()) { $0.merged(with: $1) }
    }
}

/// Day- and week-based figures derived from discovery dates.
struct DiscoveryTimeline: Sendable {
    let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Consecutive days with at least one new tile, ending today. A streak
    /// still counts if today has nothing yet but yesterday did (FR-26).
    func currentStreak(dates: [Date], now: Date = .now) -> Int {
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day), days.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var streak = 0
        while days.contains(day) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    struct WeekCount: Hashable, Sendable {
        var weekStart: Date
        var tileCount: Int
    }

    /// New tiles per week for the last `weeks` weeks, oldest first, including
    /// empty weeks (FR-27).
    func tilesPerWeek(dates: [Date], weeks: Int = 8, now: Date = .now) -> [WeekCount] {
        guard weeks > 0, let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let starts = (0..<weeks).reversed().compactMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: currentWeek) }
        var counts = Dictionary(uniqueKeysWithValues: starts.map { ($0, 0) })
        for date in dates {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start, counts[start] != nil else { continue }
            counts[start, default: 0] += 1
        }
        return starts.map { WeekCount(weekStart: $0, tileCount: counts[$0] ?? 0) }
    }
}
