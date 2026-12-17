import Foundation

/// Imports walks recorded by other apps (FR-31). Points go through a fresh
/// validation chain, so a car ride in the file is filtered like a live one,
/// and each tile keeps the date it was walked.
actor HistoryImporter {
    struct Result: Equatable, Sendable {
        var points: Int
        var acceptedPoints: Int
        var newTiles: Int
    }

    private let repository: any TileRepository
    private let grid: TriangleGrid
    private let events: ExplorationEvents
    private let routes: (any RouteRepository)?

    init(repository: any TileRepository, grid: TriangleGrid, events: ExplorationEvents, routes: (any RouteRepository)? = nil) {
        self.repository = repository
        self.grid = grid
        self.events = events
        self.routes = routes
    }

    func importSamples(_ samples: [LocationSample]) async throws -> Result {
        let pipeline = LocationPipeline.standard(grid: grid)
        var segmenter = RouteSegmenter()
        var routePoints: [RoutePoint] = []
        var result = Result(points: samples.count, acceptedPoints: 0, newTiles: 0)
        var allNew = Set<TileID>()
        for sample in samples.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard case .accepted(let tiles) = pipeline.process(sample) else { continue }
            result.acceptedPoints += 1
            if let point = segmenter.point(for: sample) { routePoints.append(point) }
            allNew.formUnion(try await repository.recordVisit(to: tiles, at: sample.timestamp))
        }
        if let routes, !routePoints.isEmpty { try await routes.append(routePoints) }
        result.newTiles = allNew.count
        if !allNew.isEmpty {
            events.publish(TileDiscovery(tiles: allNew, date: .now))
        }
        events.publishHistoryChanged()
        return result
    }
}

/// A finished export file.
struct ExportDocument: Sendable, Equatable {
    enum Format: String, Sendable, CaseIterable {
        case gpx
        case geoJSON

        var fileExtension: String { self == .gpx ? "gpx" : "geojson" }
    }

    var format: Format
    var filename: String
    var data: Data
}

/// Turns each tile of the hierarchy into a GeoJSON feature (Visitor, FR-31):
/// a triangle polygon with its dates and region names.
struct GeoJSONExportVisitor: RegionVisitor {
    let grid: TriangleGrid
    var country: String?
    var city: String?
    var district: String?

    init(grid: TriangleGrid) {
        self.grid = grid
    }

    func visit(_ country: Country) -> [[String: Any]] {
        var child = self
        child.country = country.name
        return country.cities.flatMap { $0.accept(child) } + country.otherTiles.flatMap { $0.accept(child) }
    }

    func visit(_ city: City) -> [[String: Any]] {
        var child = self
        child.city = city.name
        return city.districts.flatMap { $0.accept(child) } + city.otherTiles.flatMap { $0.accept(child) }
    }

    func visit(_ district: District) -> [[String: Any]] {
        var child = self
        child.district = district.name
        return district.tiles.flatMap { $0.accept(child) }
    }

    func visit(_ tile: Tile) -> [[String: Any]] {
        var ring = grid.vertexCoordinates(of: tile.id).map { [round6($0.longitude), round6($0.latitude)] }
        ring.append(ring[0])
        var properties: [String: Any] = [
            "tile": tile.id.rawValue,
            "first_discovered": ISO8601DateFormatter.export.string(from: tile.firstDiscoveredAt),
            "last_visited": ISO8601DateFormatter.export.string(from: tile.lastVisitedAt),
        ]
        properties["country"] = country
        properties["city"] = city
        properties["district"] = district
        return [[
            "type": "Feature",
            "properties": properties,
            "geometry": ["type": "Polygon", "coordinates": [ring]],
        ]]
    }

    private func round6(_ value: Double) -> Double { (value * 1_000_000).rounded() / 1_000_000 }
}

/// Assembles an export file step by step (Builder, FR-31).
struct ExportDocumentBuilder {
    private let format: ExportDocument.Format
    private let grid: TriangleGrid
    private var name = "unfog export"
    private var createdAt = Date.now
    private var hierarchy: RegionHierarchy?
    private var routes: [RouteSegment] = []

    init(format: ExportDocument.Format, grid: TriangleGrid) {
        self.format = format
        self.grid = grid
    }

    func named(_ name: String) -> Self {
        var copy = self
        copy.name = name
        return copy
    }

    func created(at date: Date) -> Self {
        var copy = self
        copy.createdAt = date
        return copy
    }

    func including(_ hierarchy: RegionHierarchy) -> Self {
        var copy = self
        copy.hierarchy = hierarchy
        return copy
    }

    func including(routes: [RouteSegment]) -> Self {
        var copy = self
        copy.routes = routes
        return copy
    }

    func build() throws -> ExportDocument {
        let hierarchy = hierarchy ?? RegionHierarchy(countries: [], unresolvedTiles: [])
        let stamp = createdAt.formatted(.iso8601.year().month().day())
        let filename = "unfog-\(stamp).\(format.fileExtension)"
        let data: Data = switch format {
        case .geoJSON: try geoJSON(hierarchy)
        case .gpx: gpx(hierarchy)
        }
        return ExportDocument(format: format, filename: filename, data: data)
    }

    private func geoJSON(_ hierarchy: RegionHierarchy) throws -> Data {
        let visitor = GeoJSONExportVisitor(grid: grid)
        let tileFeatures = hierarchy.countries.flatMap { $0.accept(visitor) } + hierarchy.unresolvedTiles.flatMap { $0.accept(visitor) }
        let routeFeatures: [[String: Any]] = routes.filter { $0.points.count > 1 }.map { segment in
            [
                "type": "Feature",
                "properties": [
                    "kind": "route",
                    "start": ISO8601DateFormatter.export.string(from: segment.points.first!.timestamp),
                    "end": ISO8601DateFormatter.export.string(from: segment.points.last!.timestamp),
                ],
                "geometry": ["type": "LineString", "coordinates": segment.points.map { [round6($0.coordinate.longitude), round6($0.coordinate.latitude)] }],
            ]
        }
        let features = tileFeatures + routeFeatures
        let collection: [String: Any] = [
            "type": "FeatureCollection",
            "name": name,
            "created": ISO8601DateFormatter.export.string(from: createdAt),
            "features": features,
        ]
        return try JSONSerialization.data(withJSONObject: collection, options: [.sortedKeys])
    }

    private func round6(_ value: Double) -> Double { (value * 1_000_000).rounded() / 1_000_000 }

    /// Walked routes as GPX tracks, one segment per walk. GPX has no polygons,
    /// so history recorded before routes were stored is added as waypoints at
    /// tile centres (GPX 1.1 puts waypoints before tracks).
    private func gpx(_ hierarchy: RegionHierarchy) -> Data {
        let tiles = (hierarchy.countries.flatMap { country in
            country.cities.flatMap(\.allTiles) + country.otherTiles
        } + hierarchy.unresolvedTiles).sorted { $0.firstDiscoveredAt < $1.firstDiscoveredAt }
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="unfog" xmlns="http://www.topografix.com/GPX/1/1">
        <metadata><name>\(escape(name))</name><time>\(ISO8601DateFormatter.export.string(from: createdAt))</time></metadata>

        """
        let firstRouteDate = routes.first?.points.first?.timestamp ?? .distantFuture
        for tile in tiles where tile.firstDiscoveredAt < firstRouteDate {
            let c = grid.centroidCoordinate(of: tile.id)
            xml += String(format: "<wpt lat=\"%.6f\" lon=\"%.6f\">", c.latitude, c.longitude)
            xml += "<time>\(ISO8601DateFormatter.export.string(from: tile.firstDiscoveredAt))</time></wpt>\n"
        }
        if !routes.isEmpty {
            xml += "<trk><name>\(escape(name))</name>\n"
            for segment in routes {
                xml += "<trkseg>\n"
                for point in segment.points {
                    xml += String(format: "<trkpt lat=\"%.6f\" lon=\"%.6f\">", point.coordinate.latitude, point.coordinate.longitude)
                    xml += "<time>\(ISO8601DateFormatter.export.string(from: point.timestamp))</time></trkpt>\n"
                }
                xml += "</trkseg>\n"
            }
            xml += "</trk>\n"
        }
        xml += "</gpx>\n"
        return Data(xml.utf8)
    }

    private func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let export: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
