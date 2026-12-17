import Foundation

/// Axis-aligned box in degrees, used to skip polygons quickly.
struct GeoBoundingBox: Hashable, Sendable {
    var minLatitude: Double
    var minLongitude: Double
    var maxLatitude: Double
    var maxLongitude: Double

    func contains(_ c: Coordinate) -> Bool {
        c.latitude >= minLatitude && c.latitude <= maxLatitude
            && c.longitude >= minLongitude && c.longitude <= maxLongitude
    }

    static func enclosing(_ points: some Sequence<Coordinate>) -> GeoBoundingBox? {
        var iterator = points.makeIterator()
        guard let first = iterator.next() else { return nil }
        var box = GeoBoundingBox(minLatitude: first.latitude, minLongitude: first.longitude,
                                 maxLatitude: first.latitude, maxLongitude: first.longitude)
        while let p = iterator.next() {
            box.minLatitude = min(box.minLatitude, p.latitude)
            box.maxLatitude = max(box.maxLatitude, p.latitude)
            box.minLongitude = min(box.minLongitude, p.longitude)
            box.maxLongitude = max(box.maxLongitude, p.longitude)
        }
        return box
    }
}

/// One polygon: an outer ring and optional holes. Rings are closed or open;
/// containment treats them the same.
struct GeoPolygon: Hashable, Sendable {
    var exterior: [Coordinate]
    var holes: [[Coordinate]]

    init(exterior: [Coordinate], holes: [[Coordinate]] = []) {
        self.exterior = exterior
        self.holes = holes
    }

    func contains(_ c: Coordinate) -> Bool {
        Self.ringContains(exterior, c) && !holes.contains { Self.ringContains($0, c) }
    }

    /// Area in km² on a spherical Earth, minus holes.
    var areaKm2: Double {
        (Self.ringArea(exterior) - holes.reduce(0) { $0 + Self.ringArea($1) }) / 1_000_000
    }

    /// Spherical excess formula for a ring, in m².
    static func ringArea(_ ring: [Coordinate]) -> Double {
        guard ring.count >= 3 else { return 0 }
        let r = GeoConstants.earthMeanRadius
        var total = 0.0
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            total += (b.longitude - a.longitude) * .pi / 180
                * (2 + sin(a.latitude * .pi / 180) + sin(b.latitude * .pi / 180))
        }
        return abs(total * r * r / 2)
    }

    /// Even-odd ray casting in lon/lat space; exact enough at city scale.
    static func ringContains(_ ring: [Coordinate], _ c: Coordinate) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.latitude > c.latitude) != (b.latitude > c.latitude) {
                let crossLon = (b.longitude - a.longitude) * (c.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude
                if c.longitude < crossLon { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}

/// A region outline made of one or more polygons (GeoJSON Polygon or MultiPolygon).
struct GeoMultiPolygon: Hashable, Sendable {
    let polygons: [GeoPolygon]
    let boundingBox: GeoBoundingBox?

    init(_ polygons: [GeoPolygon]) {
        self.polygons = polygons
        self.boundingBox = .enclosing(polygons.lazy.flatMap(\.exterior))
    }

    var areaKm2: Double { polygons.reduce(0) { $0 + $1.areaKm2 } }

    func contains(_ c: Coordinate) -> Bool {
        guard let boundingBox, boundingBox.contains(c) else { return false }
        return polygons.contains { $0.contains(c) }
    }
}
