import Foundation

/// Stands in front of the real geocoder (Proxy, FR-20, FR-22, NFR-08).
///
/// - Caches answers per ~1 km cell, on disk, so a neighbourhood is looked up
///   once, ever. Every tile in that cell gets the same city.
/// - Spaces out real requests and backs off after throttling, because Apple
///   limits how often an app may geocode.
/// - Passes `GeocodingError` through, so `RegionResolver` retries later.
actor CachingGeocoderProxy: ReverseGeocoding {
    private struct CacheEntry: Codable {
        /// `nil` when the place has no name (open country, water).
        var place: Place?
    }

    private let upstream: any ReverseGeocoding
    private let cacheURL: URL?
    private let cellSize: Double
    private let minimumInterval: Duration
    private let backoff: Duration
    private let clock = ContinuousClock()

    private var cache: [String: CacheEntry]
    private var lastRequest: ContinuousClock.Instant?
    private var blockedUntil: ContinuousClock.Instant?

    /// - Parameters:
    ///   - cellSize: cache cell in degrees; 0.01° is about 1.1 km × 0.76 km in Chișinău.
    ///   - cacheURL: where to keep the cache between launches; `nil` keeps it in memory.
    init(upstream: any ReverseGeocoding, cacheURL: URL? = CachingGeocoderProxy.defaultCacheURL, cellSize: Double = 0.01,
         minimumInterval: Duration = .milliseconds(1200), backoff: Duration = .seconds(60)) {
        self.upstream = upstream
        self.cacheURL = cacheURL
        self.cellSize = cellSize
        self.minimumInterval = minimumInterval
        self.backoff = backoff
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let saved = try? JSONDecoder().decode([String: CacheEntry].self, from: data) {
            cache = saved
        } else {
            cache = [:]
        }
    }

    static var defaultCacheURL: URL {
        URL.cachesDirectory.appending(path: "geocoder-cache.json")
    }

    func place(at coordinate: Coordinate) async throws -> Place? {
        let key = cellKey(for: coordinate)
        if let hit = cache[key] { return hit.place }

        if let blockedUntil, clock.now < blockedUntil { throw GeocodingError.rateLimited }
        if let lastRequest {
            let wait = lastRequest.advanced(by: minimumInterval) - clock.now
            if wait > .zero { try await Task.sleep(for: wait) }
        }
        // Another caller may have filled this cell while we waited.
        if let hit = cache[key] { return hit.place }

        lastRequest = clock.now
        do {
            let place = try await upstream.place(at: cellCentre(for: coordinate))
            cache[key] = CacheEntry(place: place)
            persist()
            return place
        } catch GeocodingError.rateLimited {
            blockedUntil = clock.now.advanced(by: backoff)
            throw GeocodingError.rateLimited
        }
    }

    /// Empties the cache, for example after "Delete all data".
    func clear() {
        cache.removeAll()
        if let cacheURL { try? FileManager.default.removeItem(at: cacheURL) }
    }

    var cachedCellCount: Int { cache.count }

    private func cellKey(for c: Coordinate) -> String {
        "\(Int(floor(c.latitude / cellSize))):\(Int(floor(c.longitude / cellSize)))"
    }

    private func cellCentre(for c: Coordinate) -> Coordinate {
        Coordinate(latitude: (floor(c.latitude / cellSize) + 0.5) * cellSize,
                   longitude: (floor(c.longitude / cellSize) + 0.5) * cellSize)
    }

    private func persist() {
        guard let cacheURL, let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: cacheURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
