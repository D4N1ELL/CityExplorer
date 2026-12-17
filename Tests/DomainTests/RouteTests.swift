import Foundation
import Testing
@testable import Domain

@Suite("Routes")
struct RouteTests {
    let grid = TriangleGrid.standard

    @Test("Segmenter keeps one walk together, skips near-duplicates and splits on long gaps")
    func segmenting() {
        var segmenter = RouteSegmenter()
        let a = segmenter.point(for: sample(chisinauCentre, at: 0))!
        #expect(segmenter.point(for: sample(chisinauCentre.offset(meters: 3, bearing: 0), at: 5)) == nil)
        let b = segmenter.point(for: sample(chisinauCentre.offset(meters: 20, bearing: 0), at: 15))!
        #expect(a.segment == b.segment)
        // Four minutes later: a new walk.
        let c = segmenter.point(for: sample(chisinauCentre.offset(meters: 40, bearing: 0), at: 255))!
        #expect(c.segment != b.segment)
        // Far jump: a new walk.
        let d = segmenter.point(for: sample(chisinauCentre.offset(meters: 900, bearing: 0), at: 265))!
        #expect(d.segment != c.segment)
        segmenter.reset()
        let e = segmenter.point(for: sample(chisinauCentre.offset(meters: 910, bearing: 0), at: 270))!
        #expect(e.segment != d.segment)
    }

    @Test("Simplification keeps corners and drops points on straight lines")
    func simplify() {
        let straight = (0...20).map { chisinauCentre.offset(meters: Double($0) * 10, bearing: 90) }
        #expect(RouteSimplifier.simplify(straight).count == 2)
        let corner = straight + (1...10).map { straight.last!.offset(meters: Double($0) * 10, bearing: 0) }
        let simplified = RouteSimplifier.simplify(corner)
        #expect(simplified.count == 3)
        #expect(simplified[1] == straight.last)
    }

    @Test("Polygon area matches a known square")
    func area() {
        // ~1.113 km × 0.758 km cell at 47°N: 0.01° × 0.01°.
        let ring = [Coordinate(latitude: 47, longitude: 28), Coordinate(latitude: 47, longitude: 28.01),
                    Coordinate(latitude: 47.01, longitude: 28.01), Coordinate(latitude: 47.01, longitude: 28)]
        let area = GeoMultiPolygon([GeoPolygon(exterior: ring)]).areaKm2
        #expect(abs(area - 0.8445) < 0.01)
    }

    @Test("The engine stores a route per walk and starts a new one after a pause")
    func engineStoresRoutes() async throws {
        let routes = InMemoryRouteRepository()
        let engine = DiscoveryEngine(pipeline: .standard(grid: grid), repository: InMemoryTileRepository(), events: ExplorationEvents(), routes: routes)
        // 50 m every 40 s: walking pace, each fix in a new triangle.
        for i in 0..<5 { try await engine.process(sample(chisinauCentre.offset(meters: Double(i) * 50, bearing: 90), at: Double(i) * 40)) }
        await engine.resetContinuity()
        for i in 5..<8 { try await engine.process(sample(chisinauCentre.offset(meters: Double(i) * 50, bearing: 90), at: Double(i) * 40)) }
        let segments = try await routes.segments()
        #expect(segments.map(\.points.count) == [5, 3])
        // Rejected fixes never become route points.
        try await engine.process(sample(chisinauCentre, accuracy: 90, at: 400))
        #expect(try await routes.pointCount() == 8)
    }

    @Test("Imported walks are stored as routes")
    func importerStoresRoutes() async throws {
        let routes = InMemoryRouteRepository()
        let importer = HistoryImporter(repository: InMemoryTileRepository(), grid: grid, events: ExplorationEvents(), routes: routes)
        let walk = (0..<10).map { sample(chisinauCentre.offset(meters: Double($0) * 50, bearing: 45), at: Double($0) * 40) }
        _ = try await importer.importSamples(walk)
        #expect(try await routes.segments().count == 1)
        #expect(try await routes.pointCount() == 10)
    }

    @Test("GPX export writes tracks with times; GeoJSON adds route lines")
    func exportRoutes() throws {
        let points = (0..<4).map { RoutePoint(coordinate: chisinauCentre.offset(meters: Double($0) * 20, bearing: 0),
                                              timestamp: referenceDate.addingTimeInterval(Double($0) * 15), segment: 1) }
        let routes = [RouteSegment(id: 1, points: points)]
        let empty = RegionHierarchy(countries: [], unresolvedTiles: [])
        let gpx = String(decoding: try ExportDocumentBuilder(format: .gpx, grid: grid).including(empty).including(routes: routes).build().data, as: UTF8.self)
        #expect(gpx.components(separatedBy: "<trkpt ").count - 1 == 4)
        #expect(gpx.contains("<trkseg>"))
        #expect(gpx.components(separatedBy: "<time>").count - 1 >= 5)

        let geo = try ExportDocumentBuilder(format: .geoJSON, grid: grid).including(empty).including(routes: routes).build().data
        let json = try #require(JSONSerialization.jsonObject(with: geo) as? [String: Any])
        let features = try #require(json["features"] as? [[String: Any]])
        let line = try #require(features.first { ($0["geometry"] as? [String: Any])?["type"] as? String == "LineString" })
        #expect(((line["geometry"] as? [String: Any])?["coordinates"] as? [[Double]])?.count == 4)
    }

    @Test("Cities named by the geocoder get an outline requested once per city")
    func requestsOutlines() async throws {
        let repository = InMemoryTileRepository()
        let loader = RecordingOutlineLoader()
        let geocoder = FakeGeocoder(.success(Place(countryCode: "MD", countryName: "Moldova", cityName: "Bălți")))
        let resolver = RegionResolver(repository: repository, boundaryProvider: FixedBoundaries(all: squareCity(around: chisinauCentre)),
                                      geocoder: geocoder, outlineLoader: loader, events: ExplorationEvents(), grid: grid)
        for i in 0..<3 {
            _ = try await repository.recordVisit(to: [grid.tile(containing: Coordinate(latitude: 47.76 + Double(i) * 0.001, longitude: 27.93))],
                                                 at: referenceDate)
        }
        _ = try await repository.recordVisit(to: [grid.tile(containing: chisinauCentre)], at: referenceDate)
        await resolver.resolvePending()
        // Testville already has a bundled outline; only Bălți is requested.
        #expect(await loader.requests == ["Bălți|MD"])
    }
}
