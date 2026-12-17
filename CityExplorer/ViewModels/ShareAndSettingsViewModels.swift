import Combine
import Foundation
import Observation
import UIKit

/// The content of a share card, assembled by `ShareCardBuilder`.
struct ShareCard: Equatable {
    enum Style: Hashable, CaseIterable {
        case withMap, numbersOnly, night
    }

    var badge: String
    var lead: String
    var headline: String
    var headlineUnit: String?
    var caption: String
    var stats: [String]
    var highlight: String?
    var style: Style
    var mapImage: UIImage?
}

/// Assembles a share card step by step (Builder, FR-29). Each step is
/// optional, so the same builder makes city and overall cards.
struct ShareCardBuilder {
    private var card = ShareCard(badge: "", lead: String(localized: "I've uncovered"), headline: "", headlineUnit: nil,
                                 caption: "", stats: [], highlight: nil, style: .withMap, mapImage: nil)

    func badge(_ text: String) -> Self { var b = self; b.card.badge = text; return b }
    func lead(_ text: String) -> Self { var b = self; b.card.lead = text; return b }
    func headline(_ text: String, unit: String? = nil) -> Self { var b = self; b.card.headline = text; b.card.headlineUnit = unit; return b }
    func caption(_ text: String) -> Self { var b = self; b.card.caption = text; return b }
    func stat(_ text: String) -> Self { var b = self; b.card.stats.append(text); return b }
    func highlight(_ text: String?) -> Self { var b = self; b.card.highlight = text; return b }
    func style(_ style: ShareCard.Style) -> Self { var b = self; b.card.style = style; return b }
    func map(_ image: UIImage?) -> Self { var b = self; b.card.mapImage = image; return b }

    func build() -> ShareCard { card }
}

/// View 9: preview of the share image with save, copy and share (FR-29).
@MainActor
@Observable
final class ShareCardViewModel {
    @ObservationIgnored let subject: ShareSubject
    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored private let fogLayer: FogLayer
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let grid: TriangleGrid
    @ObservationIgnored private var hierarchy: RegionHierarchy?
    @ObservationIgnored private var mapImages: [ShareCard.Style: UIImage] = [:]

    var style: ShareCard.Style = .withMap { didSet { Task { await rebuild() } } }
    private(set) var card: ShareCard?
    var message: String?

    init(subject: ShareSubject, regions: any RegionRepository, fogLayer: FogLayer, settings: AppSettings, grid: TriangleGrid) {
        self.subject = subject
        self.regions = regions
        self.fogLayer = fogLayer
        self.settings = settings
        self.grid = grid
    }

    func load() async {
        hierarchy = try? await regions.regionHierarchy()
        await rebuild()
    }

    private func rebuild() async {
        guard let hierarchy else { return }
        let stats = hierarchy.stats()
        let streak = DiscoveryTimeline().currentStreak(dates: stats.discoveryDates)
        let month = Date.now.formatted(.dateTime.month(.abbreviated).year())
        var builder = ShareCardBuilder().style(style)
            .highlight(streak > 0 ? String(localized: "\(streak)-day streak") : nil)

        var tiles: [Tile] = []
        switch subject {
        case .city(let name):
            guard let city = hierarchy.city(named: name) else { return }
            let progress = city.accept(ExploredPercentageVisitor())
            tiles = city.allTiles
            builder = builder.badge("\(name) · \(month)")
            builder = if let fraction = progress.fraction {
                builder.headline(Format.percentNumber(fraction), unit: "%").caption(String(localized: "of \(name)"))
            } else {
                builder.headline(Format.area(progress.exploredKm2, unit: settings.distanceUnit).value,
                                 unit: Format.area(progress.exploredKm2, unit: settings.distanceUnit).unit)
                    .caption(String(localized: "of \(name)"))
            }
            builder = builder.stat(Format.areaText(progress.exploredKm2, unit: settings.distanceUnit))
                .stat(String(localized: "\(Format.count(progress.tileCount)) tiles"))
        case .overall:
            // The map shows the home city: framing every explored place (cities
            // far apart) would shrink the trails to nothing.
            tiles = hierarchy.homeCityName.flatMap { hierarchy.city(named: $0)?.allTiles }
                ?? hierarchy.countries.flatMap { $0.cities.flatMap(\.allTiles) + $0.otherTiles } + hierarchy.unresolvedTiles
            builder = builder.badge(String(localized: "All time · \(month)"))
                .headline(Format.count(stats.tileCount)).caption(String(localized: "tiles discovered"))
                .stat(Format.areaText(stats.exploredKm2, unit: settings.distanceUnit))
                .stat("\(Format.inflected("^[\(stats.cityCount) city](inflect: true)")) · \(Format.inflected("^[\(stats.countryCount) country](inflect: true)"))")
        }

        if style != .numbersOnly {
            builder = builder.map(await mapImage(for: tiles, style: style))
        }
        card = builder.build()
    }

    private func mapImage(for tiles: [Tile], style: ShareCard.Style) async -> UIImage? {
        if let cached = mapImages[style] { return cached }
        let points = tiles.map { WorldPoint(grid.centroid(of: $0.id)) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        let pad = 1_200.0
        let rect = WorldRect(x: minX - pad, y: minY - pad, width: maxX - minX + 2 * pad, height: maxY - minY + 2 * pad)
        var snapshot = fogLayer.snapshot
        snapshot.style = (style == .night ? NightThemeFactory() as any MapThemeFactory : settings.theme).makeFogStyle()
        let image = await FogSnapshotter.image(snapshot: snapshot, region: rect, size: CGSize(width: 600, height: 440))
        mapImages[style] = image
        return image
    }
}

/// View 10: tracking, mode, units, language and notifications (FR-08, FR-30).
@MainActor
@Observable
final class SettingsViewModel {
    @ObservationIgnored private let session: TrackingSession
    @ObservationIgnored private let events: ExplorationEvents
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored private let notifications: NotificationService
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []

    private(set) var trackerState: TrackerStateKind = .idle
    private(set) var authorization = LocationAuthorization.notDetermined
    var mode: TrackingMode = .balanced {
        didSet {
            guard mode != oldValue else { return }
            let newMode = mode
            Task { await session.setMode(newMode) }
        }
    }

    init(session: TrackingSession, events: ExplorationEvents, settings: AppSettings, notifications: NotificationService) {
        self.session = session
        self.events = events
        self.settings = settings
        self.notifications = notifications
    }

    func onAppear() async {
        if subscriptions.isEmpty {
            events.stateChanged.sink { [weak self] in self?.trackerState = $0 }.store(in: &subscriptions)
            events.authorizationChanged.sink { [weak self] in self?.authorization = $0 }.store(in: &subscriptions)
        }
        let current = await session.currentMode
        if mode != current { mode = current }
    }

    var isRecording: Bool {
        switch trackerState {
        case .active, .background, .stationary: true
        default: false
        }
    }

    var statusText: String {
        let permission = switch authorization.level {
        case .always: String(localized: "Always allowed")
        case .whenInUse: String(localized: "While using")
        case .notDetermined: String(localized: "Not asked yet")
        default: String(localized: "Location off")
        }
        let state = switch trackerState {
        case .active, .background: String(localized: "Active")
        case .stationary: String(localized: "Stationary")
        case .paused: String(localized: "Paused")
        case .permissionDenied: String(localized: "Not tracking")
        case .idle: String(localized: "Not started")
        }
        return "\(state) · \(permission)"
    }

    func togglePause() async {
        switch trackerState {
        case .paused: await session.resume()
        case .idle: await session.start()
        default: await session.pause()
        }
    }

    func setWeeklySummary(_ enabled: Bool) {
        settings.weeklySummary = enabled
        Task { await notifications.setWeeklySummary(enabled: enabled) }
    }

    /// Battery figures from the design; replace with measured values (open point).
    static func batteryEstimate(_ mode: TrackingMode) -> String {
        switch mode {
        case .batterySaver: "~2%/h"
        case .balanced: "~4%/h"
        case .precise: "~7%/h"
        }
    }
}

/// View 11: theme previews and selection (FR-21).
@MainActor
@Observable
final class MapThemesViewModel {
    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    var themes: [any MapThemeFactory] { MapThemes.all }
    var selectedID: String { settings.themeID }

    func select(_ id: String) {
        settings.themeID = id
    }
}

/// View 12: export, GPX import, replay (debug) and delete all data
/// (FR-12, FR-31, FR-32).
@MainActor
@Observable
final class DataPrivacyViewModel {
    @ObservationIgnored private let repository: any TileRepository
    @ObservationIgnored private let routes: any RouteRepository
    @ObservationIgnored private let store: ExplorationStore
    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored private let importer: HistoryImporter
    @ObservationIgnored private let providerFactory: SwitchableProviderFactory
    @ObservationIgnored private let session: TrackingSession
    @ObservationIgnored private let grid: TriangleGrid
    @ObservationIgnored private let deleteAll: @MainActor () async throws -> Void
    @ObservationIgnored private let reloadFog: @MainActor () async -> Void

    private(set) var tileCount = 0
    private(set) var walkCount = 0
    private(set) var storeSize: Int64 = 0
    private(set) var isReplaying = false
    var message: String?
    var exportedFile: URL?

    init(repository: any TileRepository, routes: any RouteRepository, store: ExplorationStore, regions: any RegionRepository, importer: HistoryImporter,
         providerFactory: SwitchableProviderFactory, session: TrackingSession, grid: TriangleGrid,
         deleteAll: @escaping @MainActor () async throws -> Void, reloadFog: @escaping @MainActor () async -> Void) {
        self.repository = repository
        self.routes = routes
        self.store = store
        self.regions = regions
        self.importer = importer
        self.providerFactory = providerFactory
        self.session = session
        self.grid = grid
        self.deleteAll = deleteAll
        self.reloadFog = reloadFog
    }

    func load() async {
        tileCount = (try? await repository.tileCount()) ?? 0
        walkCount = (try? await routes.segments().count) ?? 0
        storeSize = store.storeSizeInBytes()
        isReplaying = providerFactory.isReplaying
    }

    func export(_ format: ExportDocument.Format) async {
        do {
            let hierarchy = try await regions.regionHierarchy()
            let walks = try await routes.segments()
            let document = try ExportDocumentBuilder(format: format, grid: grid).named("unfog")
                .including(hierarchy).including(routes: walks).build()
            let url = URL.temporaryDirectory.appending(path: document.filename)
            try document.data.write(to: url, options: .atomic)
            exportedFile = url
        } catch {
            message = String(localized: "Export failed: \(error.localizedDescription)")
        }
    }

    func importGPX(from url: URL) async {
        do {
            let samples = try GPXAdapter.samples(contentsOf: url)
            let result = try await importer.importSamples(samples)
            message = String(localized: "Imported \(Format.count(result.newTiles)) new tiles from \(Format.count(result.acceptedPoints)) points.")
            await reloadFog()
            await load()
        } catch {
            message = String(localized: "That GPX file couldn't be read.")
        }
    }

    /// Debug builds only: replace GPS with a recorded route (FR-12).
    func startReplay(from url: URL, speed: Double = 10) async {
        do {
            let route = try GPXAdapter.samples(contentsOf: url)
            providerFactory.useReplay(GPXReplayProviderFactory(route: route, speedMultiplier: speed))
            await restartTracking()
            isReplaying = true
            message = String(localized: "Replaying \(route.count) points at \(Int(speed))× speed.")
        } catch {
            message = String(localized: "That GPX file couldn't be read.")
        }
    }

    func stopReplay() async {
        providerFactory.useDevice()
        await restartTracking()
        isReplaying = false
    }

    private func restartTracking() async {
        await session.pause()
        await session.resume()
    }

    func confirmDeleteAll() async {
        do {
            try await deleteAll()
            await reloadFog()
            await load()
            message = String(localized: "All location data was deleted. Tracking is paused.")
        } catch {
            message = String(localized: "Deleting failed: \(error.localizedDescription)")
        }
    }
}
