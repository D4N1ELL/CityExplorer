import Foundation
@testable import Domain

// In-memory stand-ins for the data layer, so the domain is tested alone.

let chisinauCentre = Coordinate(latitude: 47.0245, longitude: 28.8323)
let referenceDate = Date(timeIntervalSince1970: 1_780_000_000)

func sample(_ coordinate: Coordinate, accuracy: Double = 5, speed: Double = -1, at seconds: TimeInterval = 0) -> LocationSample {
    LocationSample(coordinate: coordinate, horizontalAccuracy: accuracy, speed: speed, timestamp: referenceDate.addingTimeInterval(seconds))
}

extension Coordinate {
    /// A point `meters` away along a bearing (0 = north, 90 = east); flat-earth, fine at city scale.
    func offset(meters: Double, bearing: Double) -> Coordinate {
        let rad = bearing * .pi / 180
        let dLat = meters * cos(rad) / 111_320
        let dLon = meters * sin(rad) / (111_320 * cos(latitude * .pi / 180))
        return Coordinate(latitude: latitude + dLat, longitude: longitude + dLon)
    }
}

actor InMemoryTileRepository: TileRepository {
    private(set) var tiles: [TileID: TileSnapshot] = [:]
    var failNextWrite = false

    func recordVisit(to ids: Set<TileID>, at date: Date) async throws -> Set<TileID> {
        if failNextWrite {
            failNextWrite = false
            throw CocoaError(.fileWriteUnknown)
        }
        var new = Set<TileID>()
        for id in ids {
            if var existing = tiles[id] {
                existing.lastVisitedAt = max(existing.lastVisitedAt, date)
                existing.firstDiscoveredAt = min(existing.firstDiscoveredAt, date)
                tiles[id] = existing
            } else {
                tiles[id] = TileSnapshot(id: id, firstDiscoveredAt: date, lastVisitedAt: date)
                new.insert(id)
            }
        }
        return new
    }

    func allTiles() async throws -> [TileSnapshot] { Array(tiles.values) }
    func tileCount() async throws -> Int { tiles.count }

    func tilesPendingRegion(limit: Int) async throws -> [TileID] {
        Array(tiles.values.filter { $0.region == nil }.sorted { $0.firstDiscoveredAt < $1.firstDiscoveredAt }.prefix(limit).map(\.id))
    }

    func assign(_ region: RegionAssignment, to ids: [TileID]) async throws {
        for id in ids { tiles[id]?.region = region }
    }

    func knownRegions() async throws -> Set<RegionAssignment> {
        Set(tiles.values.compactMap(\.region))
    }

    func deleteAll() async throws { tiles.removeAll() }

    func setFailNextWrite() { failNextWrite = true }
}

/// A provider whose fixes the test pushes by hand.
actor ManualLocationProvider: LocationProvider {
    private var continuation: AsyncStream<LocationSample>.Continuation?
    private(set) var configurations: [LocationConfiguration] = []
    private(set) var isRunning = false

    func start(with configuration: LocationConfiguration) async -> AsyncStream<LocationSample> {
        continuation?.finish()
        configurations.append(configuration)
        isRunning = true
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self)
        self.continuation = continuation
        return stream
    }

    func update(_ configuration: LocationConfiguration) async { configurations.append(configuration) }

    func stop() async {
        isRunning = false
        continuation?.finish()
        continuation = nil
    }

    func push(_ sample: LocationSample) { continuation?.yield(sample) }
}

struct SingleProviderFactory: LocationProviderFactory {
    let provider: ManualLocationProvider
    func makeProvider(for mode: TrackingMode) -> any LocationProvider { provider }
}

actor FakeAuthorizer: LocationAuthorizing {
    private var authorization: LocationAuthorization
    private var continuations: [AsyncStream<LocationAuthorization>.Continuation] = []

    init(_ authorization: LocationAuthorization) { self.authorization = authorization }

    func currentAuthorization() async -> LocationAuthorization { authorization }

    func authorizationUpdates() async -> AsyncStream<LocationAuthorization> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationAuthorization.self)
        continuation.yield(authorization)
        continuations.append(continuation)
        return stream
    }

    func requestWhenInUse() async { set(LocationAuthorization(level: .whenInUse)) }
    func requestAlways() async { set(LocationAuthorization(level: .always)) }

    func set(_ new: LocationAuthorization) {
        authorization = new
        continuations.forEach { $0.yield(new) }
    }
}

actor InMemoryPreferences: TrackingPreferencesStore {
    var mode: TrackingMode = .balanced
    var intent: TrackingIntent

    init(intent: TrackingIntent = .notStarted) { self.intent = intent }

    func trackingMode() async -> TrackingMode { mode }
    func setTrackingMode(_ mode: TrackingMode) async { self.mode = mode }
    func trackingIntent() async -> TrackingIntent { intent }
    func setTrackingIntent(_ intent: TrackingIntent) async { self.intent = intent }
}

actor FakeGeocoder: ReverseGeocoding {
    var result: Result<Place?, GeocodingError>
    private(set) var calls = 0

    init(_ result: Result<Place?, GeocodingError>) { self.result = result }

    func place(at coordinate: Coordinate) async throws -> Place? {
        calls += 1
        return try result.get()
    }

    func setResult(_ result: Result<Place?, GeocodingError>) { self.result = result }
}

struct FixedBoundaries: BoundaryProviding {
    let all: [Boundary]
    func boundaries() async throws -> [Boundary] { all }
}

/// A square city split into a west and an east district, centred on `centre`.
func squareCity(around centre: Coordinate, halfSize: Double = 0.02) -> [Boundary] {
    let s = centre.latitude - halfSize, n = centre.latitude + halfSize
    let w = centre.longitude - halfSize, e = centre.longitude + halfSize, m = centre.longitude
    func box(_ west: Double, _ east: Double) -> GeoMultiPolygon {
        GeoMultiPolygon([GeoPolygon(exterior: [
            Coordinate(latitude: s, longitude: west), Coordinate(latitude: s, longitude: east),
            Coordinate(latitude: n, longitude: east), Coordinate(latitude: n, longitude: west),
        ])])
    }
    return [
        Boundary(id: "testcity", kind: .city, name: "Testville", countryCode: "MD", areaKm2: 10, shape: box(w, e)),
        Boundary(id: "west", kind: .district, name: "West", parentID: "testcity", countryCode: "MD", areaKm2: 5, shape: box(w, m)),
        Boundary(id: "east", kind: .district, name: "East", parentID: "testcity", countryCode: "MD", areaKm2: 5, shape: box(m, e)),
    ]
}

/// Polls an async condition, for effects that happen in detached tasks.
func eventually(timeout: Duration = .seconds(2), _ condition: @Sendable () async -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

actor InMemoryRouteRepository: RouteRepository {
    private(set) var points: [RoutePoint] = []

    func append(_ new: [RoutePoint]) async throws { points.append(contentsOf: new) }

    func segments() async throws -> [RouteSegment] {
        Dictionary(grouping: points.sorted { $0.timestamp < $1.timestamp }, by: \.segment)
            .map { RouteSegment(id: $0.key, points: $0.value) }
            .sorted { $0.points[0].timestamp < $1.points[0].timestamp }
    }

    func pointCount() async throws -> Int { points.count }
    func deleteAll() async throws { points.removeAll() }
}

actor RecordingOutlineLoader: CityOutlineLoading {
    private(set) var requests: [String] = []
    func ensureOutline(forCity name: String, countryCode: String?) async -> Bool {
        requests.append("\(name)|\(countryCode ?? "-")")
        return true
    }
}
