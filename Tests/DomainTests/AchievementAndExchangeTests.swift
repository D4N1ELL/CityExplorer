import Foundation
import Testing
@testable import Domain

@Suite("Achievements")
struct AchievementTests {
    let factory = StandardAchievementFactory()

    @Test("The catalogue has 24 unique achievements")
    func catalogue() {
        #expect(AchievementCatalog.all.count == 24)
        #expect(Set(AchievementCatalog.all.map(\.id)).count == 24)
    }

    @Test("The factory makes the right product with progress for each rule (FR-28)")
    func progress() {
        let context = AchievementContext(tileCount: 18_240, cityCount: 5, countryCount: 3, currentStreak: 9, districts: [
            .init(district: "Centru", city: "Chișinău", fraction: 0.38),
            .init(district: "Botanica", city: "Chișinău", fraction: 0.04),
        ])
        let all = factory.makeAll(in: context)
        func find(_ id: String) -> any Achievement { all.first { $0.definition.id == id }! }

        #expect(find("tiles.1000").isUnlocked)
        let twentyFive = find("tiles.25000")
        #expect(!twentyFive.isUnlocked)
        #expect(abs(twentyFive.progress - 0.7296) < 0.001)
        #expect(twentyFive is CountAchievement)
        #expect(find("streak.7").isUnlocked && find("streak.7") is StreakAchievement)
        let half = find("district.50")
        #expect(half is DistrictShareAchievement)
        #expect(half.subject == "Centru")
        #expect(abs(half.progress - 0.76) < 0.001)
        #expect(find("countries.3").isUnlocked)
        #expect(!find("cities.10").isUnlocked)
        #expect(factory.makeAll(in: .empty).allSatisfy { !$0.isUnlocked })
    }
}

@Suite("History import and export")
struct HistoryExchangeTests {
    let grid = TriangleGrid.standard

    @Test("Import keeps walked dates, filters car segments, and widens first-discovery dates (FR-31)")
    func importHistory() async throws {
        let repository = InMemoryTileRepository()
        let importer = HistoryImporter(repository: repository, grid: grid, events: ExplorationEvents())
        // A 300 m walk at 1.25 m/s, then a 2 km jump in 60 s (a car).
        var points = (0...10).map { i in sample(chisinauCentre.offset(meters: Double(i) * 30, bearing: 90), at: Double(i) * 24) }
        points.append(sample(chisinauCentre.offset(meters: 2_300, bearing: 90), at: 300))
        let result = try await importer.importSamples(points.shuffled())
        #expect(result.points == 12)
        #expect(result.acceptedPoints == 11)
        #expect(result.newTiles == (try await repository.tileCount()))
        let tiles = try await repository.allTiles()
        #expect(tiles.allSatisfy { $0.firstDiscoveredAt >= referenceDate && $0.firstDiscoveredAt <= referenceDate.addingTimeInterval(240) })

        // Re-importing an older walk over the same streets moves first discovery earlier.
        let older = points.prefix(11).map { var p = $0; p.timestamp = p.timestamp.addingTimeInterval(-86_400); return p }
        let again = try await importer.importSamples(Array(older))
        #expect(again.newTiles == 0)
        #expect(try await repository.allTiles().allSatisfy { $0.firstDiscoveredAt < referenceDate })
    }

    @Test("GeoJSON export contains one closed triangle per tile with region names")
    func geoJSON() throws {
        let tile = Tile(id: grid.tile(containing: chisinauCentre), firstDiscoveredAt: referenceDate, lastVisitedAt: referenceDate, areaKm2: 0.0007)
        let hierarchy = RegionHierarchy(countries: [
            Country(name: "Moldova", code: "MD", cities: [
                City(name: "Chișinău", countryName: "Moldova", totalAreaKm2: 121.8,
                     districts: [District(name: "Centru", cityName: "Chișinău", totalAreaKm2: 18.7, tiles: [tile])], otherTiles: []),
            ], otherTiles: []),
        ], unresolvedTiles: [])
        let document = try ExportDocumentBuilder(format: .geoJSON, grid: grid).named("Test").created(at: referenceDate).including(hierarchy).build()
        #expect(document.filename.hasSuffix(".geojson"))
        let json = try #require(JSONSerialization.jsonObject(with: document.data) as? [String: Any])
        let features = try #require(json["features"] as? [[String: Any]])
        #expect(features.count == 1)
        let properties = try #require(features[0]["properties"] as? [String: Any])
        #expect(properties["district"] as? String == "Centru")
        #expect(properties["city"] as? String == "Chișinău")
        let geometry = try #require(features[0]["geometry"] as? [String: Any])
        let ring = try #require((geometry["coordinates"] as? [[[Double]]])?.first)
        #expect(ring.count == 4)
        #expect(ring.first == ring.last)
    }

    @Test("GPX export writes a waypoint per tile that the GPX reader would accept")
    func gpx() throws {
        let tiles = (0..<3).map { i in
            Tile(id: TileID(column: 160_000 + i, row: 96_000, pointsDown: false), firstDiscoveredAt: referenceDate.addingTimeInterval(Double(3 - i)),
                 lastVisitedAt: referenceDate, areaKm2: 0.0007)
        }
        let document = try ExportDocumentBuilder(format: .gpx, grid: grid)
            .including(RegionHierarchy(countries: [], unresolvedTiles: tiles)).build()
        let xml = String(decoding: document.data, as: UTF8.self)
        #expect(xml.components(separatedBy: "<wpt ").count - 1 == 3)
        #expect(xml.hasPrefix("<?xml"))
    }
}
