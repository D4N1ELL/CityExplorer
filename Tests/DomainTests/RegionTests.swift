import Foundation
import Testing
@testable import Domain

@Suite("Region hierarchy and visitors")
struct RegionTests {
    let grid = TriangleGrid.standard
    let builder = RegionHierarchyBuilder(grid: .standard)

    func snapshot(_ coordinate: Coordinate, region: RegionAssignment?, day: Int = 0) -> TileSnapshot {
        let date = referenceDate.addingTimeInterval(Double(day) * 86_400)
        return TileSnapshot(id: grid.tile(containing: coordinate), firstDiscoveredAt: date, lastVisitedAt: date, region: region)
    }

    @Test("Tiles are grouped into country, city and district, with official areas")
    func grouping() {
        let boundaries = squareCity(around: chisinauCentre)
        let west = RegionAssignment(countryCode: "MD", countryName: "Moldova", cityName: "Testville", districtName: "West")
        let east = RegionAssignment(countryCode: "MD", countryName: "Moldova", cityName: "Testville", districtName: "East")
        let other = RegionAssignment(countryCode: "MD", countryName: "Moldova", cityName: "Bălți")
        let tiles = [
            snapshot(chisinauCentre.offset(meters: 300, bearing: 270), region: west),
            snapshot(chisinauCentre.offset(meters: 500, bearing: 270), region: west),
            snapshot(chisinauCentre.offset(meters: 300, bearing: 90), region: east),
            snapshot(Coordinate(latitude: 47.76, longitude: 27.93), region: other, day: 3),
            snapshot(chisinauCentre.offset(meters: 900, bearing: 0), region: nil),
        ]
        let hierarchy = builder.build(tiles: tiles, boundaries: boundaries)

        #expect(hierarchy.countries.count == 1)
        #expect(hierarchy.unresolvedTiles.count == 1)
        // Most recently visited city first (FR-23).
        #expect(hierarchy.allCities.map(\.name) == ["Bălți", "Testville"])
        let city = try! #require(hierarchy.city(named: "Testville"))
        #expect(city.totalAreaKm2 == 10)
        #expect(city.districts.map(\.name) == ["East", "West"])
        #expect(city.districts.first { $0.name == "West" }?.tiles.count == 2)
        #expect(city.districts.first { $0.name == "West" }?.totalAreaKm2 == 5)
        #expect(hierarchy.city(named: "Bălți")?.totalAreaKm2 == nil)
    }

    @Test("Explored percentage = explored km² / official km² (FR-20, FR-24)")
    func percentage() {
        let tiles = (0..<10).map { i in
            Tile(id: TileID(column: i, row: 0, pointsDown: false), firstDiscoveredAt: referenceDate.addingTimeInterval(Double(i)),
                 lastVisitedAt: referenceDate.addingTimeInterval(Double(i) * 10), areaKm2: 0.001)
        }
        let district = District(name: "West", cityName: "Testville", totalAreaKm2: 0.1, tiles: tiles)
        let progress = district.accept(ExploredPercentageVisitor())
        #expect(progress.tileCount == 10)
        #expect(abs(progress.exploredKm2 - 0.01) < 1e-12)
        #expect(abs(progress.fraction! - 0.1) < 1e-9)
        #expect(progress.firstDiscoveredAt == referenceDate)
        #expect(progress.lastVisitedAt == referenceDate.addingTimeInterval(90))

        let city = City(name: "Testville", countryName: "Moldova", totalAreaKm2: 1, districts: [district], otherTiles: [tiles[0]])
        let cityProgress = city.accept(ExploredPercentageVisitor())
        #expect(cityProgress.tileCount == 11)
        #expect(abs(cityProgress.fraction! - 0.011) < 1e-9)
        let unknownArea = District(name: "X", cityName: "Testville", totalAreaKm2: nil, tiles: tiles)
        #expect(unknownArea.accept(ExploredPercentageVisitor()).fraction == nil)
    }

    @Test("Stats count tiles, km², cities and countries, including pending tiles (FR-26)")
    func stats() {
        let md = RegionAssignment(countryCode: "MD", countryName: "Moldova", cityName: "Testville", districtName: "West")
        let ro = RegionAssignment(countryCode: "RO", countryName: "Romania", cityName: "Iași")
        let roRural = RegionAssignment(countryCode: "RO", countryName: "Romania")
        let tiles = [
            snapshot(chisinauCentre, region: md),
            snapshot(Coordinate(latitude: 47.16, longitude: 27.58), region: ro),
            snapshot(Coordinate(latitude: 47.0, longitude: 27.0), region: roRural),
            snapshot(chisinauCentre.offset(meters: 900, bearing: 0), region: nil),
        ]
        let stats = builder.build(tiles: tiles, boundaries: []).stats()
        #expect(stats.tileCount == 4)
        #expect(stats.cityCount == 2)
        #expect(stats.countryCount == 2)
        #expect(stats.discoveryDates.count == 4)
        #expect(stats.exploredKm2 > 0.002 && stats.exploredKm2 < 0.004)
    }

    @Test("Streak counts consecutive days ending today or yesterday")
    func streak() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Chisinau")!
        let timeline = DiscoveryTimeline(calendar: calendar)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 18))!
        func day(_ offset: Int, hour: Int = 12) -> Date {
            calendar.date(byAdding: .day, value: offset, to: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now)!)!
        }
        #expect(timeline.currentStreak(dates: [], now: now) == 0)
        #expect(timeline.currentStreak(dates: [day(0), day(-1), day(-2), day(-4)], now: now) == 3)
        #expect(timeline.currentStreak(dates: [day(-1, hour: 23), day(-2, hour: 1)], now: now) == 2)
        #expect(timeline.currentStreak(dates: [day(-2), day(-3)], now: now) == 0)
    }

    @Test("Tiles per week covers the last 8 weeks including empty ones (FR-27)")
    func weekly() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        let timeline = DiscoveryTimeline(calendar: calendar)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!
        let lastWeek = calendar.date(byAdding: .day, value: -7, to: now)!
        let longAgo = calendar.date(byAdding: .weekOfYear, value: -20, to: now)!
        let weeks = timeline.tilesPerWeek(dates: [now, now, lastWeek, longAgo], weeks: 8, now: now)
        #expect(weeks.count == 8)
        #expect(weeks.last?.tileCount == 2)
        #expect(weeks[6].tileCount == 1)
        #expect(weeks.dropLast(2).allSatisfy { $0.tileCount == 0 })
        #expect(weeks == weeks.sorted { $0.weekStart < $1.weekStart })
    }
}
