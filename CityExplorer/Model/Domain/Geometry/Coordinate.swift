import Foundation

/// A WGS-84 position in degrees. The domain's own type, so the domain never
/// depends on CoreLocation (NFR-15); `CLLocationAdapter` converts at the edge.
struct Coordinate: Hashable, Sendable, Codable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Great-circle distance in metres (haversine).
    func distance(to other: Coordinate) -> Double {
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (other.longitude - longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * GeoConstants.earthMeanRadius * asin(min(1, sqrt(h)))
    }
}

enum GeoConstants {
    /// Mean Earth radius in metres, used for ground distances and areas.
    static let earthMeanRadius = 6_371_008.8
    /// WGS-84 equatorial radius in metres, used by the Web Mercator projection.
    static let mercatorRadius = 6_378_137.0
    /// Web Mercator is undefined at the poles; clamp to the usual map limit.
    static let maxMercatorLatitude = 85.051_128_78
}

/// A point in Web Mercator metres (EPSG:3857), the same projection MapKit draws in.
/// Mercator keeps shapes (it is conformal), so equilateral triangles stay
/// equilateral on screen everywhere.
struct MercatorPoint: Hashable, Sendable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    init(_ coordinate: Coordinate) {
        let lat = min(max(coordinate.latitude, -GeoConstants.maxMercatorLatitude), GeoConstants.maxMercatorLatitude)
        let r = GeoConstants.mercatorRadius
        x = r * coordinate.longitude * .pi / 180
        y = r * log(tan(.pi / 4 + lat * .pi / 360))
    }

    var coordinate: Coordinate {
        let r = GeoConstants.mercatorRadius
        let lon = x / r * 180 / .pi
        let lat = (2 * atan(exp(y / r)) - .pi / 2) * 180 / .pi
        return Coordinate(latitude: lat, longitude: lon)
    }

    /// Ground metres per Mercator metre at a latitude (Mercator stretches by 1/cos φ).
    static func groundScale(atLatitude latitude: Double) -> Double {
        cos(latitude * .pi / 180)
    }
}
