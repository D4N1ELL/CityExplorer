import Foundation

// Protocols the domain depends on. The data layer implements them with iOS
// frameworks; tests implement them with in-memory fakes (NFR-15).

/// Persists discovered tiles (implemented by `SwiftDataTileRepository`).
protocol TileRepository: Sendable {
    /// Marks tiles as visited at `date`, widening each tile's first/last visit
    /// dates when needed. Returns the ones that were new.
    func recordVisit(to tiles: Set<TileID>, at date: Date) async throws -> Set<TileID>
    func allTiles() async throws -> [TileSnapshot]
    func tileCount() async throws -> Int
    /// Tiles whose region has not been resolved yet, oldest first.
    func tilesPendingRegion(limit: Int) async throws -> [TileID]
    func assign(_ region: RegionAssignment, to tiles: [TileID]) async throws
    /// Distinct regions already present, used to detect a first visit (FR-16).
    func knownRegions() async throws -> Set<RegionAssignment>
    /// Removes every stored tile (FR-32).
    func deleteAll() async throws
}

/// Persists walked routes (implemented by `SwiftDataRouteRepository`).
protocol RouteRepository: Sendable {
    func append(_ points: [RoutePoint]) async throws
    /// Every walk, oldest first.
    func segments() async throws -> [RouteSegment]
    func pointCount() async throws -> Int
    func deleteAll() async throws
}

/// Downloads a city outline when none is bundled (implemented by
/// `LazyBoundaryProxy` with an OpenStreetMap client, FR-25).
protocol CityOutlineLoading: Sendable {
    /// Makes sure an outline for the city is available if one can be found.
    /// Returns `true` if a new outline was added.
    func ensureOutline(forCity name: String, countryCode: String?) async -> Bool
}

/// A stream of location fixes (GPS or GPX replay), made by `LocationProviderFactory`.
protocol LocationProvider: Sendable {
    /// Starts delivering fixes. Each call returns a fresh stream and finishes
    /// the previous one.
    func start(with configuration: LocationConfiguration) async -> AsyncStream<LocationSample>
    /// Changes accuracy without restarting the stream.
    func update(_ configuration: LocationConfiguration) async
    /// Stops delivering fixes and finishes the current stream.
    func stop() async
}

/// Creates the location provider for a tracking mode (Factory Method, FR-08, FR-12).
protocol LocationProviderFactory: Sendable {
    func makeProvider(for mode: TrackingMode) -> any LocationProvider
}

/// Location permission status and requests (implemented by `LocationTracker`).
protocol LocationAuthorizing: Sendable {
    func currentAuthorization() async -> LocationAuthorization
    /// Emits the current value first, then every change.
    func authorizationUpdates() async -> AsyncStream<LocationAuthorization>
    func requestWhenInUse() async
    func requestAlways() async
}

/// Turns a coordinate into place names (implemented by `CachingGeocoderProxy`).
protocol ReverseGeocoding: Sendable {
    /// Returns `nil` when the place has no name. Throws `GeocodingError` when it
    /// cannot answer right now, so the caller retries later (NFR-08).
    func place(at coordinate: Coordinate) async throws -> Place?
}

enum GeocodingError: Error, Sendable, Equatable {
    case offline
    case rateLimited
    case failed(String)
}

/// City and district outlines (implemented by `LazyBoundaryProxy`, FR-25).
protocol BoundaryProviding: Sendable {
    func boundaries() async throws -> [Boundary]
}

/// Remembers what the tracker should do across launches (FR-06, FR-07).
protocol TrackingPreferencesStore: Sendable {
    func trackingMode() async -> TrackingMode
    func setTrackingMode(_ mode: TrackingMode) async
    func trackingIntent() async -> TrackingIntent
    func setTrackingIntent(_ intent: TrackingIntent) async
}

/// What the user last asked the tracker to do.
enum TrackingIntent: String, Sendable, Codable {
    /// Never started (before onboarding finishes).
    case notStarted
    case running
    case paused
}
