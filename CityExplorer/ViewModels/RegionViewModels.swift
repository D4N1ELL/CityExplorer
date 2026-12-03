import CoreGraphics
import Foundation
import Observation

/// View 4: district name, explored share and dates for a tapped area (FR-20).
/// Screen 19 is its `.pending` state: the name is still being looked up offline.
@MainActor
@Observable
final class AreaDetailViewModel {
    struct Details: Equatable {
        var title: String
        var subtitle: String
        var fraction: Double?
        var exploredKm2: Double
        var tileCount: Int
        var firstDiscovered: Date?
        var lastVisit: Date?
        var cityName: String?
    }

    enum State: Equatable {
        case loading
        case loaded(Details)
        /// Name unknown yet (offline); local numbers still shown.
        case pending(tiles: Int, exploredKm2: Double, firstDiscovered: Date?)
    }

    @ObservationIgnored private let selection: AreaSelection
    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored private let geocoder: any ReverseGeocoding
    @ObservationIgnored private let grid: TriangleGrid

    private(set) var state: State = .loading

    init(selection: AreaSelection, regions: any RegionRepository, geocoder: any ReverseGeocoding, grid: TriangleGrid) {
        self.selection = selection
        self.regions = regions
        self.geocoder = geocoder
        self.grid = grid
    }

    func load() async {
        guard let hierarchy = try? await regions.regionHierarchy() else { return }
        let boundaries = (try? await regions.boundaries()) ?? []
        let c = selection.coordinate

        // Inside a known district: the full district view.
        if let city = boundaries.first(where: { $0.kind == .city && $0.shape.contains(c) }),
           let boundary = boundaries.first(where: { $0.kind == .district && $0.parentID == city.id && $0.shape.contains(c) }) {
            let district = hierarchy.city(named: city.name)?.districts.first { $0.name == boundary.name }
            let progress = district?.accept(ExploredPercentageVisitor())
                ?? RegionProgress(tileCount: 0, exploredKm2: 0, totalKm2: boundary.areaKm2)
            state = .loaded(Details(title: boundary.name, subtitle: String(localized: "\(city.name) · District"),
                                    fraction: progress.fraction ?? 0, exploredKm2: progress.exploredKm2, tileCount: progress.tileCount,
                                    firstDiscovered: progress.firstDiscoveredAt, lastVisit: progress.lastVisitedAt, cityName: city.name))
            return
        }

        // Elsewhere: the city the tapped tile belongs to, once its name is known.
        let tile = grid.tile(containing: c)
        if let city = hierarchy.countries.flatMap(\.cities).first(where: { $0.allTiles.contains { $0.id == tile } }) {
            let progress = city.accept(ExploredPercentageVisitor())
            state = .loaded(Details(title: city.name, subtitle: displayCountryName(code: hierarchy.countryCode(ofCity: city.name), fallback: city.countryName), fraction: progress.fraction,
                                    exploredKm2: progress.exploredKm2, tileCount: progress.tileCount,
                                    firstDiscovered: progress.firstDiscoveredAt, lastVisit: progress.lastVisitedAt, cityName: city.name))
            return
        }

        // Not resolved yet: show local numbers for tiles nearby and try to name it.
        let nearby = hierarchy.unresolvedTiles.filter { grid.centroidCoordinate(of: $0.id).distance(to: c) < 800 }
        let local = nearby.map { $0.accept(ExploredPercentageVisitor()) }.reduce(RegionProgress.empty) { $0.merged(with: $1) }
        state = .pending(tiles: local.tileCount, exploredKm2: local.exploredKm2, firstDiscovered: local.firstDiscoveredAt)
        if let place = try? await geocoder.place(at: c), let name = place.cityName {
            state = .loaded(Details(title: name, subtitle: place.countryName ?? "", fraction: nil,
                                    exploredKm2: local.exploredKm2, tileCount: local.tileCount,
                                    firstDiscovered: local.firstDiscoveredAt, lastVisit: nearby.map(\.lastVisitedAt).max(), cityName: name))
        }
    }
}

/// View 5: explored cities grouped by country (FR-22, FR-23). Screen 17 is
/// its empty state.
@MainActor
@Observable
final class CitiesViewModel {
    enum Sort: Hashable, CaseIterable {
        case mostRecent, mostExplored, alphabetical
    }

    struct Row: Identifiable, Equatable {
        var id: String { name }
        var name: String
        var lastVisit: Date
        var fraction: Double?
        var exploredKm2: Double
        /// Shape of the explored area, normalised to 0...1, for the thumbnail.
        var outline: [CGPoint]
    }

    struct Section: Identifiable, Equatable {
        var id: String { country }
        var country: String
        var rows: [Row]
    }

    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored private let grid: TriangleGrid
    @ObservationIgnored private var hierarchy: RegionHierarchy?

    var sort: Sort = .mostRecent { didSet { rebuild() } }
    private(set) var sections: [Section] = []
    private(set) var cityCount = 0
    private(set) var countryCount = 0
    private(set) var isLoaded = false

    init(regions: any RegionRepository, grid: TriangleGrid) {
        self.regions = regions
        self.grid = grid
    }

    var isEmpty: Bool { isLoaded && cityCount == 0 }

    func load() async {
        hierarchy = try? await regions.regionHierarchy()
        rebuild()
        isLoaded = true
    }

    private func rebuild() {
        guard let hierarchy else { return }
        let stats = hierarchy.stats()
        cityCount = stats.cityCount
        countryCount = stats.countryCount
        var built = hierarchy.countries.compactMap { country -> Section? in
            let rows = country.cities.map { city -> Row in
                let progress = city.accept(ExploredPercentageVisitor())
                return Row(name: city.name, lastVisit: progress.lastVisitedAt ?? .distantPast, fraction: progress.fraction,
                           exploredKm2: progress.exploredKm2, outline: outline(of: city.allTiles))
            }
            return rows.isEmpty ? nil : Section(country: displayCountryName(code: country.code, fallback: country.name), rows: sorted(rows))
        }
        built.sort { a, b in
            switch sort {
            case .alphabetical: a.country.localizedStandardCompare(b.country) == .orderedAscending
            case .mostExplored: (a.rows.first?.fraction ?? 0) > (b.rows.first?.fraction ?? 0)
            case .mostRecent: (a.rows.first?.lastVisit ?? .distantPast) > (b.rows.first?.lastVisit ?? .distantPast)
            }
        }
        sections = built
    }

    private func sorted(_ rows: [Row]) -> [Row] {
        switch sort {
        case .mostRecent: rows.sorted { $0.lastVisit > $1.lastVisit }
        case .mostExplored: rows.sorted { ($0.fraction ?? $0.exploredKm2 / 1_000) > ($1.fraction ?? $1.exploredKm2 / 1_000) }
        case .alphabetical: rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Convex hull of the city's tile centres, normalised for drawing.
    private func outline(of tiles: [Tile]) -> [CGPoint] {
        let points = tiles.prefix(2_000).map { tile -> CGPoint in
            let m = MercatorPoint(grid.centroidCoordinate(of: tile.id))
            return CGPoint(x: m.x, y: -m.y)
        }
        let hull = ConvexHull.of(points)
        guard let minX = hull.map(\.x).min(), let maxX = hull.map(\.x).max(),
              let minY = hull.map(\.y).min(), let maxY = hull.map(\.y).max() else { return [] }
        let size = max(maxX - minX, maxY - minY, 1)
        return hull.map { CGPoint(x: 0.5 + ($0.x - (minX + maxX) / 2) / size, y: 0.5 + ($0.y - (minY + maxY) / 2) / size) }
    }
}

enum ConvexHull {
    /// Andrew's monotone chain.
    static func of(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = Set(points.map { [$0.x, $0.y] }).map { CGPoint(x: $0[0], y: $0[1]) }.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard sorted.count > 2 else { return sorted }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [CGPoint] = [], upper: [CGPoint] = []
        for p in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}

/// View 6: one city's districts with explored share and area (FR-24, FR-25).
@MainActor
@Observable
final class CityDetailViewModel {
    struct DistrictRow: Identifiable, Equatable {
        var id: String { name }
        var name: String
        var exploredKm2: Double
        var fraction: Double?
    }

    @ObservationIgnored let cityName: String
    @ObservationIgnored private let regions: any RegionRepository
    @ObservationIgnored let fogLayer: FogLayer
    @ObservationIgnored private let grid: TriangleGrid

    private(set) var countryName = ""
    private(set) var isHomeCity = false
    private(set) var fraction: Double?
    private(set) var todayFraction: Double?
    private(set) var exploredKm2 = 0.0
    private(set) var tileCount = 0
    private(set) var districts: [DistrictRow] = []
    private(set) var otherKm2 = 0.0
    /// Area of the world to show behind the header.
    private(set) var focus: WorldRect?

    init(cityName: String, regions: any RegionRepository, fogLayer: FogLayer, grid: TriangleGrid) {
        self.cityName = cityName
        self.regions = regions
        self.fogLayer = fogLayer
        self.grid = grid
    }

    func load() async {
        guard let hierarchy = try? await regions.regionHierarchy(), let city = hierarchy.city(named: cityName) else { return }
        let progress = city.accept(ExploredPercentageVisitor())
        countryName = displayCountryName(code: hierarchy.countryCode(ofCity: cityName), fallback: city.countryName)
        isHomeCity = hierarchy.homeCityName == cityName
        fraction = progress.fraction
        exploredKm2 = progress.exploredKm2
        tileCount = progress.tileCount
        let today = city.allTiles.filter { Calendar.current.isDateInToday($0.firstDiscoveredAt) }
        let todayKm2 = today.reduce(0) { $0 + $1.areaKm2 }
        todayFraction = city.totalAreaKm2.map { todayKm2 / $0 }.flatMap { $0 > 0 ? $0 : nil }
        districts = city.districts.map { district in
            let p = district.accept(ExploredPercentageVisitor())
            return DistrictRow(name: district.name, exploredKm2: p.exploredKm2, fraction: p.fraction)
        }
        .sorted { ($0.fraction ?? 0) > ($1.fraction ?? 0) }
        otherKm2 = city.otherTiles.reduce(0) { $0 + $1.areaKm2 }

        let points = city.allTiles.map { WorldPoint(grid.centroid(of: $0.id)) }
        if let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
           let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() {
            let pad = 1_500.0
            focus = WorldRect(x: minX - pad, y: minY - pad, width: maxX - minX + 2 * pad, height: maxY - minY + 2 * pad)
        }
    }

    /// Bars are scaled to the most explored district so small shares stay visible.
    func barFraction(for row: DistrictRow) -> Double {
        let top = districts.compactMap(\.fraction).max() ?? 0
        guard top > 0, let f = row.fraction else { return 0 }
        return min(1, f / max(top, 0.5))
    }
}
