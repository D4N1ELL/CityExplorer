import Foundation

/// Builds the object graph once and hands dependencies to ViewModels as
/// protocols (composition root). Nothing else creates services.
@MainActor
final class AppContainer: RegionRepository {
    static let shared = AppContainer(store: .shared)

    let grid = TriangleGrid.standard
    let events = ExplorationEvents()
    let preferences: AppPreferences
    let settings: AppSettings
    let store: ExplorationStore
    let locationTracker: LocationTracker
    let providerFactory: SwitchableProviderFactory
    let boundaryProxy: LazyBoundaryProxy
    let geocoder: CachingGeocoderProxy
    let discoveryEngine: DiscoveryEngine
    let regionResolver: RegionResolver
    let trackingSession: TrackingSession
    let hierarchyBuilder: RegionHierarchyBuilder
    let historyImporter: HistoryImporter
    let achievementFactory: any AchievementFactory = StandardAchievementFactory()
    let unlockStore: AchievementUnlockStore
    let notifications = NotificationService()
    /// The fog shown on the map, shared by every screen that draws it.
    let fogLayer: FogLayer
    private(set) var achievementMonitor: AchievementMonitor!

    /// App lifecycle changes, in order. Each scene-phase change used to start
    /// its own Task, and unstructured Tasks may run out of order: "background"
    /// at launch could arrive after "active" and leave the tracker in the
    /// Background state while the app was on screen. One consumer keeps order.
    private let lifecycle = AsyncStream.makeStream(of: Bool.self)
    private var lifecycleTask: Task<Void, Never>?

    var tileRepository: any TileRepository { store.tileRepository }
    var routeRepository: any RouteRepository { store.routeRepository }

    init(store: ExplorationStore, preferences: AppPreferences = AppPreferences(), tracker: LocationTracker = .shared,
         geocoderCacheURL: URL? = CachingGeocoderProxy.defaultCacheURL) {
        self.store = store
        self.preferences = preferences
        self.settings = AppSettings(preferences: preferences)
        self.locationTracker = tracker
        unlockStore = AchievementUnlockStore()
        providerFactory = SwitchableProviderFactory(device: DeviceLocationProviderFactory(tracker: tracker))
        boundaryProxy = LazyBoundaryProxy(client: OpenStreetMapOutlineClient(),
                                          isDownloadEnabled: { [preferences] in preferences.downloadCityOutlines })
        geocoder = CachingGeocoderProxy(upstream: MapKitGeocoder(), cacheURL: geocoderCacheURL)
        hierarchyBuilder = RegionHierarchyBuilder(grid: grid)
        discoveryEngine = DiscoveryEngine(pipeline: .standard(grid: grid), repository: store.tileRepository, events: events,
                                          routes: store.routeRepository)
        regionResolver = RegionResolver(repository: store.tileRepository, boundaryProvider: boundaryProxy,
                                        geocoder: geocoder, outlineLoader: boundaryProxy, events: events, grid: grid)
        trackingSession = TrackingSession(providerFactory: providerFactory, authorizer: tracker, engine: discoveryEngine,
                                          resolver: regionResolver, preferences: preferences, events: events,
                                          startsInBackground: true)
        historyImporter = HistoryImporter(repository: store.tileRepository, grid: grid, events: events, routes: store.routeRepository)
        fogLayer = FogLayer(grid: grid, style: MapThemes.factory(id: preferences.mapThemeID).makeFogStyle())
        achievementMonitor = AchievementMonitor(events: events, factory: achievementFactory, store: unlockStore,
                                                notifications: notifications, settings: settings,
                                                loadHierarchy: { [unowned self] in try await regionHierarchy() })
    }

    // MARK: Lifecycle

    /// Starts tracking (restoring the last intent) and then applies lifecycle
    /// changes strictly in the order they happened. Safe to call twice.
    func startLifecycle() {
        guard lifecycleTask == nil else { return }
        let session = trackingSession
        let events = lifecycle.stream
        lifecycleTask = Task {
            await session.activate()
            for await isInBackground in events {
                if isInBackground {
                    await session.appDidEnterBackground()
                } else {
                    await session.appWillEnterForeground()
                }
            }
        }
    }

    /// Called by the scene on every phase change.
    func sceneChanged(isInBackground: Bool) {
        lifecycle.continuation.yield(isInBackground)
    }

    // MARK: RegionRepository

    /// All discovered tiles as Country → City → District, with official areas.
    func regionHierarchy() async throws -> RegionHierarchy {
        async let tiles = tileRepository.allTiles()
        async let outlines = boundaryProxy.boundaries()
        return try await hierarchyBuilder.build(tiles: tiles, boundaries: outlines)
    }

    func boundaries() async throws -> [Boundary] {
        try await boundaryProxy.boundaries()
    }

    // MARK: Actions

    /// Deletes every stored location trace after the user confirmed (FR-32).
    func deleteAllData() async throws {
        await trackingSession.pause()
        try await store.deleteAllData()
        await regionResolver.reset()
        await geocoder.clear()
        await boundaryProxy.clearDownloaded()
        unlockStore.reset()
        events.publishHistoryChanged()
    }

    func reloadFog() async {
        let tiles = (try? await tileRepository.allTiles()) ?? []
        fogLayer.replaceAll(tiles.map(\.id))
    }

    // MARK: ViewModel factories

    func makeOnboardingViewModel() -> OnboardingViewModel { OnboardingViewModel() }

    func makePermissionsViewModel() -> PermissionsViewModel {
        PermissionsViewModel(authorizer: locationTracker, notifications: notifications, session: trackingSession, settings: settings)
    }

    func makeMapViewModel() -> MapViewModel {
        MapViewModel(events: events, session: trackingSession, repository: tileRepository, routes: routeRepository, regions: self,
                     fogLayer: fogLayer, settings: settings, grid: grid)
    }

    func makeAreaDetailViewModel(_ selection: AreaSelection) -> AreaDetailViewModel {
        AreaDetailViewModel(selection: selection, regions: self, geocoder: geocoder, grid: grid)
    }

    func makeCitiesViewModel() -> CitiesViewModel { CitiesViewModel(regions: self, grid: grid) }

    func makeCityDetailViewModel(_ city: String) -> CityDetailViewModel {
        CityDetailViewModel(cityName: city, regions: self, fogLayer: fogLayer, grid: grid)
    }

    func makeStatisticsViewModel() -> StatisticsViewModel { StatisticsViewModel(regions: self, factory: achievementFactory) }

    func makeAchievementsViewModel() -> AchievementsViewModel {
        AchievementsViewModel(regions: self, factory: achievementFactory, store: unlockStore)
    }

    func makeShareCardViewModel(_ subject: ShareSubject) -> ShareCardViewModel {
        ShareCardViewModel(subject: subject, regions: self, fogLayer: fogLayer, settings: settings, grid: grid)
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(session: trackingSession, events: events, settings: settings, notifications: notifications)
    }

    func makeMapThemesViewModel() -> MapThemesViewModel { MapThemesViewModel(settings: settings) }

    func makeDataPrivacyViewModel() -> DataPrivacyViewModel {
        DataPrivacyViewModel(repository: tileRepository, routes: routeRepository, store: store, regions: self, importer: historyImporter,
                             providerFactory: providerFactory, session: trackingSession, grid: grid,
                             deleteAll: { [unowned self] in try await deleteAllData() },
                             reloadFog: { [unowned self] in await reloadFog() })
    }
}
