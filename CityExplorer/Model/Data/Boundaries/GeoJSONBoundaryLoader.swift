import Foundation

/// Reads city and district outlines from GeoJSON files (Adapter).
///
/// Expected feature properties: `id`, `kind` (city, municipality, district),
/// `name`, `parent`, `country`, `area_km2`. See Resources/Boundaries.
enum GeoJSONBoundaryLoader {
    enum LoadError: Error {
        case unsupportedGeometry(String)
    }

    /// Every `.geojson` file bundled with the app.
    static func loadBundled(from bundle: Bundle = .main) throws -> [Boundary] {
        let urls = bundle.urls(forResourcesWithExtension: "geojson", subdirectory: nil) ?? []
        return try urls.flatMap { try load(from: Data(contentsOf: $0)) }
    }

    static func load(from data: Data) throws -> [Boundary] {
        let collection = try JSONDecoder().decode(FeatureCollection.self, from: data)
        return try collection.features.map { feature in
            let p = feature.properties
            return Boundary(
                id: p.id,
                kind: Boundary.Kind(rawValue: p.kind) ?? .district,
                name: p.name,
                parentID: p.parent,
                countryCode: p.country,
                areaKm2: p.areaKm2,
                shape: try feature.geometry.shape()
            )
        }
    }

    // MARK: GeoJSON structure

    private struct FeatureCollection: Decodable {
        let features: [Feature]
    }

    private struct Feature: Decodable {
        let properties: Properties
        let geometry: Geometry
    }

    private struct Properties: Decodable {
        let id: String
        let kind: String
        let name: String
        let parent: String?
        let country: String?
        let areaKm2: Double

        enum CodingKeys: String, CodingKey {
            case id, kind, name, parent, country
            case areaKm2 = "area_km2"
        }
    }

    private struct Geometry: Decodable {
        let type: String
        let polygon: [[[Double]]]?
        let multiPolygon: [[[[Double]]]]?

        enum CodingKeys: String, CodingKey {
            case type, coordinates
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(String.self, forKey: .type)
            switch type {
            case "Polygon":
                polygon = try container.decode([[[Double]]].self, forKey: .coordinates)
                multiPolygon = nil
            case "MultiPolygon":
                multiPolygon = try container.decode([[[[Double]]]].self, forKey: .coordinates)
                polygon = nil
            default:
                polygon = nil
                multiPolygon = nil
            }
        }

        func shape() throws -> GeoMultiPolygon {
            if let polygon { return GeoMultiPolygon([Self.makePolygon(polygon)]) }
            if let multiPolygon { return GeoMultiPolygon(multiPolygon.map(Self.makePolygon)) }
            throw LoadError.unsupportedGeometry(type)
        }

        /// GeoJSON positions are [longitude, latitude].
        private static func makePolygon(_ rings: [[[Double]]]) -> GeoPolygon {
            let converted = rings.map { ring in
                ring.compactMap { $0.count >= 2 ? Coordinate(latitude: $0[1], longitude: $0[0]) : nil }
            }
            return GeoPolygon(exterior: converted.first ?? [], holes: Array(converted.dropFirst()))
        }
    }
}
