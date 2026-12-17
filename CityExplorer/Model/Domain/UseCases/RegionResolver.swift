import Foundation

/// Assigns discovered tiles to country, city and district, and announces the
/// first tile in a new city or district (FR-16, FR-22).
///
/// Bundled boundaries are tried first: they work offline and are the only
/// source of districts. Outside them, the reverse geocoder names the city.
/// If the geocoder cannot answer (offline, rate-limited), the remaining tiles
/// stay pending and the next run retries them (NFR-08).
actor RegionResolver {
    struct Report: Equatable, Sendable {
        var resolved = 0
        /// Set when the run stopped early; pending tiles will be retried.
        var interruption: GeocodingError?
    }

    private let repository: any TileRepository
    private let boundaryProvider: any BoundaryProviding
    private let geocoder: any ReverseGeocoding
    private let outlineLoader: (any CityOutlineLoading)?
    private let events: ExplorationEvents
    private let grid: TriangleGrid
    private let batchSize: Int
    private let now: @Sendable () -> Date

    private var isRunning = false
    private var rerunRequested = false
    private var knownRegions: Set<RegionAssignment>?
    private var cachedBoundaries: [Boundary]?

    init(repository: any TileRepository, boundaryProvider: any BoundaryProviding, geocoder: any ReverseGeocoding,
         outlineLoader: (any CityOutlineLoading)? = nil,
         events: ExplorationEvents, grid: TriangleGrid, batchSize: Int = 200, now: @escaping @Sendable () -> Date = { .now }) {
        self.repository = repository
        self.boundaryProvider = boundaryProvider
        self.geocoder = geocoder
        self.outlineLoader = outlineLoader
        self.events = events
        self.grid = grid
        self.batchSize = batchSize
        self.now = now
    }

    /// Resolves every pending tile. A call made while a run is in progress
    /// makes that run go round once more instead of starting a second one.
    @discardableResult
    func resolvePending() async -> Report {
        guard !isRunning else {
            rerunRequested = true
            return Report()
        }
        isRunning = true
        defer { isRunning = false }

        var report = Report()
        repeat {
            rerunRequested = false
            let pass = await resolveAllPendingOnce()
            report.resolved += pass.resolved
            report.interruption = pass.interruption
        } while rerunRequested && report.interruption == nil
        await loadMissingOutlines()
        return report
    }

    /// Cities named by the geocoder have no bundled outline, so their explored
    /// percentage is unknown. Ask for one (FR-25); the loader caches results
    /// and failures, so this is cheap after the first time.
    private func loadMissingOutlines() async {
        guard let outlineLoader, let known = knownRegions else { return }
        let outlines = Set(((try? await loadBoundaries()) ?? []).filter { $0.kind == .city }.map { Self.fold($0.name) })
        var cities: [String: String?] = [:]
        for region in known {
            guard let city = region.cityName, !outlines.contains(Self.fold(city)) else { continue }
            cities[city] = region.countryCode
        }
        var added = false
        for (city, code) in cities.sorted(by: { $0.key < $1.key }) {
            if await outlineLoader.ensureOutline(forCity: city, countryCode: code) { added = true }
        }
        // New outlines let later tiles in those cities match by boundary.
        if added { cachedBoundaries = nil }
    }

    /// Forgets cached regions, for example after all data was deleted.
    func reset() {
        knownRegions = nil
    }

    // MARK: Private

    private func resolveAllPendingOnce() async -> Report {
        var report = Report()
        do {
            if knownRegions == nil { knownRegions = try await repository.knownRegions() }
            while true {
                let pending = try await repository.tilesPendingRegion(limit: batchSize)
                guard !pending.isEmpty else { break }
                var groups: [RegionAssignment: [TileID]] = [:]
                var interruption: GeocodingError?
                for tile in pending {
                    do {
                        let region = try await assignment(for: grid.centroidCoordinate(of: tile))
                        groups[region, default: []].append(tile)
                    } catch let error as GeocodingError {
                        interruption = error
                        break
                    }
                }
                for (region, tiles) in groups {
                    try await repository.assign(region, to: tiles)
                    announceIfNew(region)
                    report.resolved += tiles.count
                }
                if let interruption {
                    report.interruption = interruption
                    break
                }
            }
        } catch let error as GeocodingError {
            report.interruption = error
        } catch {
            report.interruption = .failed(String(describing: error))
        }
        return report
    }

    private func assignment(for coordinate: Coordinate) async throws -> RegionAssignment {
        let boundaries = try await loadBoundaries()
        if let city = boundaries.first(where: { $0.kind == .city && $0.shape.contains(coordinate) }) {
            let district = boundaries.first { $0.kind == .district && $0.parentID == city.id && $0.shape.contains(coordinate) }
            return RegionAssignment(countryCode: city.countryCode, countryName: Self.countryName(forCode: city.countryCode),
                                    cityName: city.name, districtName: district?.name)
        }
        guard let place = try await geocoder.place(at: coordinate) else { return .unknown }
        // Reuse the boundary's spelling when the geocoder names the same city
        // differently (for example "Chisinau" vs "Chișinău").
        let cityName = place.cityName.map { name in
            boundaries.first { $0.kind == .city && Self.fold($0.name) == Self.fold(name) }?.name ?? name
        }
        return RegionAssignment(countryCode: place.countryCode,
                                countryName: place.countryName ?? Self.countryName(forCode: place.countryCode),
                                cityName: cityName, districtName: nil)
    }

    private func loadBoundaries() async throws -> [Boundary] {
        if let cachedBoundaries { return cachedBoundaries }
        let loaded = try await boundaryProvider.boundaries()
        cachedBoundaries = loaded
        return loaded
    }

    private func announceIfNew(_ region: RegionAssignment) {
        guard var known = knownRegions, let cityName = region.cityName else { return }
        let date = now()
        if !known.contains(where: { $0.cityName == cityName && $0.countryCode == region.countryCode }) {
            events.publish(RegionEntry(level: .city, name: cityName, cityName: cityName, date: date))
        }
        if let district = region.districtName, !known.contains(region) {
            events.publish(RegionEntry(level: .district, name: district, cityName: cityName, date: date))
        }
        known.insert(region)
        knownRegions = known
    }

    /// Country names are stored in English so grouping never changes with the
    /// interface language; the UI localises them from the code.
    static func countryName(forCode code: String?) -> String? {
        guard let code else { return nil }
        return Locale(identifier: "en_US").localizedString(forRegionCode: code)
    }

    static func fold(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
    }
}
