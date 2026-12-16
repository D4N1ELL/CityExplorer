import Combine
import Foundation
import Observation

/// View 3: the fogged map, position, tracking state, banners and the
/// pause button (FR-04, FR-07, FR-17 to FR-19). Also drives the four map
/// state screens (13–16) through `trackerState`.
@MainActor
@Observable
final class MapViewModel {
    enum Banner: Equatable {
        case permissionDenied
        case paused
        case stationary
        case clearedInBackground(tiles: Int, district: String?)
        case reducedAccuracy
    }

    enum PrimaryAction {
        case pause, resume, openSettings
    }

    @ObservationIgnored private let events: ExplorationEvents
    @ObservationIgnored private let session: TrackingSession
    @ObservationIgnored private let repository: any TileRepository
    @ObservationIgnored private let routes: any RouteRepository
    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored let fogLayer: FogLayer
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let grid: TriangleGrid
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []
    @ObservationIgnored private let refreshes = PassthroughSubject<Void, Never>()
    @ObservationIgnored private var tilesLoaded = false
    @ObservationIgnored private var backgroundTiles = Set<TileID>()

    private(set) var trackerState: TrackerStateKind = .idle
    private(set) var authorization = LocationAuthorization.notDetermined
    private(set) var mode: TrackingMode = .balanced
    private(set) var position: Coordinate?
    /// The walk being recorded now, updated with every accepted fix.
    private(set) var route: [Coordinate] = []
    /// Earlier walks from storage, simplified for drawing.
    private(set) var savedRoutes: [[Coordinate]] = []
    /// Changes whenever `savedRoutes` is reloaded, so the map redraws them.
    private(set) var savedRoutesVersion = 0
    private(set) var cityName: String?
    private(set) var cityFraction: Double?
    private(set) var todayTiles = 0
    private(set) var districtLabels: [MapDistrictLabel] = []
    private(set) var clearedInBackground: (tiles: Int, district: String?)?
    private(set) var isLoaded = false

    /// Default camera: Chișinău centre, until a position or tile is known.
    static let fallbackCentre = Coordinate(latitude: 47.0245, longitude: 28.8323)

    init(events: ExplorationEvents, session: TrackingSession, repository: any TileRepository, routes: any RouteRepository,
         regions: any RegionRepository, fogLayer: FogLayer, settings: AppSettings, grid: TriangleGrid) {
        self.events = events
        self.session = session
        self.repository = repository
        self.routes = routes
        self.regions = regions
        self.fogLayer = fogLayer
        self.settings = settings
        self.grid = grid
    }

    // MARK: Lifecycle

    func onAppear() async {
        subscribe()
        if !tilesLoaded, let tiles = try? await repository.allTiles() {
            tilesLoaded = true
            fogLayer.replaceAll(tiles.map(\.id))
            await loadSavedRoutes()
        }
        mode = await session.currentMode
        await refreshStats()
        isLoaded = true
    }

    /// Where to put the camera first: last fix, else the most recent tile.
    func initialCentre() async -> Coordinate {
        if let position { return position }
        if let latest = try? await repository.allTiles().max(by: { $0.lastVisitedAt < $1.lastVisitedAt }) {
            return grid.centroidCoordinate(of: latest.id)
        }
        return Self.fallbackCentre
    }

    private func subscribe() {
        guard subscriptions.isEmpty else { return }
        events.stateChanged.sink { [weak self] state in self?.stateChanged(state) }.store(in: &subscriptions)
        events.authorizationChanged.sink { [weak self] value in self?.authorization = value }.store(in: &subscriptions)
        events.positionChanged.compactMap { $0 }.sink { [weak self] sample in self?.positionChanged(sample) }.store(in: &subscriptions)
        events.tileDiscovered.sink { [weak self] discovery in self?.discovered(discovery) }.store(in: &subscriptions)
        events.historyChanged.sink { [weak self] in Task { await self?.historyChanged() } }.store(in: &subscriptions)
        refreshes.debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] in Task { await self?.refreshStats() } }
            .store(in: &subscriptions)
    }

    /// Loads every stored walk. The live walk is drawn from `route`, which
    /// starts empty each launch, so nothing is drawn twice.
    private func loadSavedRoutes() async {
        guard let segments = try? await routes.segments() else { return }
        savedRoutes = segments.filter { $0.points.count > 1 }.map { RouteSimplifier.simplify($0.coordinates) }
        savedRoutesVersion += 1
    }

    private func historyChanged() async {
        route = []
        if let tiles = try? await repository.allTiles() { fogLayer.replaceAll(tiles.map(\.id)) }
        await loadSavedRoutes()
        await refreshStats()
    }

    private func stateChanged(_ state: TrackerStateKind) {
        let wasBackground = trackerState == .background
        trackerState = state
        if wasBackground, state != .background, !backgroundTiles.isEmpty {
            let tiles = backgroundTiles
            backgroundTiles = []
            Task { await announceBackgroundTiles(tiles) }
        }
        Task { mode = await session.currentMode }
    }

    private func positionChanged(_ sample: LocationSample) {
        position = sample.coordinate
        // The dotted route follows accepted-quality fixes while recording.
        guard sample.hasValidAccuracy, sample.horizontalAccuracy <= 50,
              trackerState == .active || trackerState == .background else { return }
        if let last = route.last, last.distance(to: sample.coordinate) < 5 { return }
        route.append(sample.coordinate)
        if route.count > 5_000 { route.removeFirst(route.count - 5_000) }
    }

    private func discovered(_ discovery: TileDiscovery) {
        fogLayer.reveal(discovery.tiles)
        if trackerState == .background { backgroundTiles.formUnion(discovery.tiles) }
        refreshes.send()
    }

    private func announceBackgroundTiles(_ tiles: Set<TileID>) async {
        let boundaries = (try? await regions.boundaries()) ?? []
        var counts: [String: Int] = [:]
        for tile in tiles {
            let c = grid.centroidCoordinate(of: tile)
            if let district = boundaries.first(where: { $0.kind == .district && $0.shape.contains(c) }) {
                counts[district.name, default: 0] += 1
            }
        }
        clearedInBackground = (tiles.count, counts.max { $0.value < $1.value }?.key)
    }

    func refreshStats() async {
        guard let hierarchy = try? await regions.regionHierarchy() else { return }
        todayTiles = hierarchy.tilesDiscovered(on: .now)
        let boundaries = (try? await regions.boundaries()) ?? []
        let here = position ?? hierarchy.allCities.first.flatMap { city in
            city.allTiles.max { $0.lastVisitedAt < $1.lastVisitedAt }.map { grid.centroidCoordinate(of: $0.id) }
        }
        let current = here.flatMap { coordinate in
            boundaries.first { $0.kind == .city && $0.shape.contains(coordinate) }?.name
        } ?? hierarchy.homeCityName
        cityName = current
        cityFraction = current.flatMap { hierarchy.city(named: $0) }?.accept(ExploredPercentageVisitor()).fraction

        districtLabels = hierarchy.countries.flatMap(\.cities).flatMap { city in
            city.districts.compactMap { district -> MapDistrictLabel? in
                guard let boundary = boundaries.first(where: { $0.kind == .district && $0.name == district.name }),
                      let box = boundary.shape.boundingBox else { return nil }
                let percent = Format.percentNumber(district.accept(ExploredPercentageVisitor()).fraction, decimals: 0)
                // Label at the centre of the district's explored tiles, so it sits on the trail.
                let points = district.tiles.map { grid.centroidCoordinate(of: $0.id) }
                let centre = points.isEmpty
                    ? Coordinate(latitude: (box.minLatitude + box.maxLatitude) / 2, longitude: (box.minLongitude + box.maxLongitude) / 2)
                    : Coordinate(latitude: points.map(\.latitude).reduce(0, +) / Double(points.count),
                                 longitude: points.map(\.longitude).reduce(0, +) / Double(points.count))
                return MapDistrictLabel(id: district.name, text: "\(district.name) · \(percent)%", coordinate: centre)
            }
        }
    }

    // MARK: Presentation

    var banner: Banner? {
        switch trackerState {
        case .permissionDenied: return .permissionDenied
        case .paused: return .paused
        case .stationary: return .stationary
        default: break
        }
        if let cleared = clearedInBackground { return .clearedInBackground(tiles: cleared.tiles, district: cleared.district) }
        if authorization.isReducedAccuracy { return .reducedAccuracy }
        return nil
    }

    var marker: MarkerAppearance {
        switch trackerState {
        case .active, .background: .moving
        case .stationary: .stationary
        case .paused: .paused
        case .idle: position == nil ? .hidden : .paused
        case .permissionDenied: .hidden
        }
    }

    var isDimmed: Bool {
        switch trackerState {
        case .paused, .permissionDenied: true
        default: false
        }
    }

    var statusText: String {
        switch trackerState {
        case .active: String(localized: "Tracking · also in background")
        case .background: String(localized: "Tracking · in background")
        case .stationary: String(localized: "Stationary · saving battery")
        case .paused: String(localized: "Paused · fog won't clear")
        case .permissionDenied: String(localized: "Location access off")
        case .idle: String(localized: "Not tracking yet")
        }
    }

    var statusDetail: String {
        switch trackerState {
        case .paused(let since): String(localized: "Since \(Format.time(since))")
        case .stationary: String(localized: "Low accuracy")
        case .permissionDenied, .idle: String(localized: "Not tracking")
        default: Self.modeName(mode)
        }
    }

    enum StatusTone { case active, stationary, paused, alert }

    var statusTone: StatusTone {
        switch trackerState {
        case .active, .background: .active
        case .stationary: .stationary
        case .paused, .idle: .paused
        case .permissionDenied: .alert
        }
    }

    var todayText: String {
        trackerState == .permissionDenied ? "—" : String(localized: "+\(Format.count(todayTiles)) tiles")
    }

    var primaryAction: PrimaryAction {
        switch trackerState {
        case .paused, .idle: .resume
        case .permissionDenied: .openSettings
        default: .pause
        }
    }

    static func modeName(_ mode: TrackingMode) -> String {
        switch mode {
        case .batterySaver: String(localized: "Battery saver")
        case .balanced: String(localized: "Balanced mode")
        case .precise: String(localized: "Precise mode")
        }
    }

    // MARK: Actions

    func performPrimaryAction() async {
        switch primaryAction {
        case .pause: await session.pause()
        case .resume:
            if trackerState == .idle { await session.start() } else { await session.resume() }
        case .openSettings: break
        }
    }

    func dismissBackgroundBanner() {
        clearedInBackground = nil
    }

    /// Area detail opens only for discovered places (FR-20).
    func selection(at coordinate: Coordinate) -> AreaSelection? {
        let tile = grid.tile(containing: coordinate)
        let nearby = grid.tiles(within: 30, of: coordinate)
        guard fogLayer.contains(tile) || nearby.contains(where: fogLayer.contains) else { return nil }
        return AreaSelection(coordinate: coordinate)
    }

    func selection(forDistrict name: String) async -> AreaSelection? {
        guard let hierarchy = try? await regions.regionHierarchy(),
              let district = hierarchy.countries.flatMap(\.cities).flatMap(\.districts).first(where: { $0.name == name }),
              let tile = district.tiles.max(by: { $0.lastVisitedAt < $1.lastVisitedAt }) else { return nil }
        return AreaSelection(coordinate: grid.centroidCoordinate(of: tile.id))
    }

    /// Applies the theme in use (it changes in Settings and with Dark Mode).
    func applyTheme(_ theme: any MapThemeFactory) {
        fogLayer.setStyle(theme.makeFogStyle())
    }
}
