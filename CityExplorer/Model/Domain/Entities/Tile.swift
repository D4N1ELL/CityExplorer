import Foundation

/// Where a tile belongs. Filled in after discovery by `RegionResolver`; all
/// fields `nil` means "resolved, but outside any known city".
struct RegionAssignment: Hashable, Sendable, Codable {
    var countryCode: String?
    var countryName: String?
    var cityName: String?
    var districtName: String?

    init(countryCode: String? = nil, countryName: String? = nil, cityName: String? = nil, districtName: String? = nil) {
        self.countryCode = countryCode
        self.countryName = countryName
        self.cityName = cityName
        self.districtName = districtName
    }

    static let unknown = RegionAssignment()
}

/// A discovered tile as stored. Only extrinsic state lives here (ID and dates);
/// shape and style are shared through the grid and `TileStyleFactory` (Flyweight).
struct TileSnapshot: Hashable, Sendable {
    var id: TileID
    var firstDiscoveredAt: Date
    var lastVisitedAt: Date
    /// `nil` while the region is still pending (for example, offline geocoding).
    var region: RegionAssignment?

    init(id: TileID, firstDiscoveredAt: Date, lastVisitedAt: Date, region: RegionAssignment? = nil) {
        self.id = id
        self.firstDiscoveredAt = firstDiscoveredAt
        self.lastVisitedAt = lastVisitedAt
        self.region = region
    }
}

/// A place name from reverse geocoding.
struct Place: Hashable, Sendable, Codable {
    var countryCode: String?
    var countryName: String?
    var cityName: String?

    init(countryCode: String? = nil, countryName: String? = nil, cityName: String? = nil) {
        self.countryCode = countryCode
        self.countryName = countryName
        self.cityName = cityName
    }
}

/// A city or district outline with its official area, from bundled GeoJSON.
struct Boundary: Hashable, Sendable, Identifiable {
    enum Kind: String, Sendable, Codable {
        case city
        case municipality
        case district
    }

    let id: String
    let kind: Kind
    let name: String
    /// `id` of the containing city, for districts.
    let parentID: String?
    let countryCode: String?
    let areaKm2: Double
    let shape: GeoMultiPolygon

    init(id: String, kind: Kind, name: String, parentID: String? = nil, countryCode: String? = nil, areaKm2: Double, shape: GeoMultiPolygon) {
        self.id = id
        self.kind = kind
        self.name = name
        self.parentID = parentID
        self.countryCode = countryCode
        self.areaKm2 = areaKm2
        self.shape = shape
    }
}
