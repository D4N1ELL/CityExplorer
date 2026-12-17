import Foundation

/// Stands in for every city and district outline (Proxy, FR-25).
///
/// - Bundled outlines load the first time something asks, off the main thread.
/// - Outlines for other cities are downloaded once, when the city is first
///   named, and kept on disk forever; a failed lookup is not retried for a week.
/// - Downloading can be switched off in Data and privacy.
actor LazyBoundaryProxy: BoundaryProviding, CityOutlineLoading {
    private let loadBundled: @Sendable () throws -> [Boundary]
    private let client: OpenStreetMapOutlineClient?
    private let cacheURL: URL?
    private let isDownloadEnabled: @Sendable () -> Bool
    private let defaults: UserDefaults
    private let failureKey = "outlineLookupFailures"
    private let retryInterval: TimeInterval = 7 * 24 * 3600
    private let clock = ContinuousClock()

    private var loaded: [Boundary]?
    /// Downloaded GeoJSON features, serialised.
    private var downloadedFeatures: [Data] = []
    private var lastRequest: ContinuousClock.Instant?

    init(loadBundled: @escaping @Sendable () throws -> [Boundary] = { try GeoJSONBoundaryLoader.loadBundled() },
         client: OpenStreetMapOutlineClient? = nil,
         cacheURL: URL? = LazyBoundaryProxy.defaultCacheURL,
         defaults: UserDefaults = .standard,
         isDownloadEnabled: @escaping @Sendable () -> Bool = { true }) {
        self.loadBundled = loadBundled
        self.client = client
        self.cacheURL = cacheURL
        self.defaults = defaults
        self.isDownloadEnabled = isDownloadEnabled
    }

    static var defaultCacheURL: URL {
        URL.applicationSupportDirectory.appending(path: "Boundaries/downloaded.geojson")
    }

    func boundaries() async throws -> [Boundary] {
        if let loaded { return loaded }
        var result = try loadBundled()
        if let cacheURL, let data = try? Data(contentsOf: cacheURL) {
            result += (try? GeoJSONBoundaryLoader.load(from: data)) ?? []
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let features = root["features"] as? [[String: Any]] {
                downloadedFeatures = features.compactMap { try? JSONSerialization.data(withJSONObject: $0) }
            }
        }
        loaded = result
        return result
    }

    var isLoaded: Bool { loaded != nil }

    // MARK: CityOutlineLoading

    func ensureOutline(forCity name: String, countryCode: String?) async -> Bool {
        guard let client, isDownloadEnabled() else { return false }
        let all = (try? await boundaries()) ?? []
        let key = Self.fold(name) + "|" + (countryCode ?? "")
        if all.contains(where: { $0.kind == .city && Self.fold($0.name) == Self.fold(name) }) { return false }
        if let failed = failures[key], Date.now.timeIntervalSince(failed) < retryInterval { return false }

        // Nominatim allows at most one request per second.
        if let lastRequest {
            let wait = lastRequest.advanced(by: .milliseconds(1_100)) - clock.now
            if wait > .zero { try? await Task.sleep(for: wait) }
        }
        lastRequest = clock.now
        do {
            guard let outline = try await client.outline(forCity: name, countryCode: countryCode) else {
                recordFailure(key)
                return false
            }
            loaded = all + [outline.boundary]
            downloadedFeatures.append(outline.featureJSON)
            persist()
            return true
        } catch {
            // Offline or server trouble: try again next time, not in a week.
            return false
        }
    }

    /// Removes downloaded outlines (they reveal which cities were visited).
    func clearDownloaded() {
        downloadedFeatures = []
        loaded = nil
        defaults.removeObject(forKey: failureKey)
        if let cacheURL { try? FileManager.default.removeItem(at: cacheURL) }
    }

    var downloadedCount: Int { downloadedFeatures.count }

    // MARK: Private

    private var failures: [String: Date] {
        (defaults.dictionary(forKey: failureKey) as? [String: Date]) ?? [:]
    }

    private func recordFailure(_ key: String) {
        var current = failures
        current[key] = .now
        defaults.set(current, forKey: failureKey)
    }

    private func persist() {
        guard let cacheURL else { return }
        let collection: [String: Any] = [
            "type": "FeatureCollection",
            "attribution": "© OpenStreetMap contributors, ODbL 1.0",
            "features": downloadedFeatures.compactMap { try? JSONSerialization.jsonObject(with: $0) },
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: collection) else { return }
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
    }
}
