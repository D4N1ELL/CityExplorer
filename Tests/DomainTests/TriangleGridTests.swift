import Foundation
import Testing
@testable import Domain

@Suite("Triangle grid")
struct TriangleGridTests {
    let grid = TriangleGrid.standard

    @Test("TileID packs and unpacks negative and positive lattice coordinates", arguments: [
        (0, 0, false), (-1, -1, true), (123_456, -654_321, false), (-1_000_000, 1_000_000, true),
    ])
    func tileIDRoundTrip(column: Int, row: Int, down: Bool) {
        let id = TileID(column: column, row: row, pointsDown: down)
        #expect(id.column == column)
        #expect(id.row == row)
        #expect(id.pointsDown == down)
        #expect(id.rawValue >= 0)
    }

    @Test("Mercator projection round-trips a coordinate")
    func mercatorRoundTrip() {
        let back = MercatorPoint(chisinauCentre).coordinate
        #expect(abs(back.latitude - chisinauCentre.latitude) < 1e-9)
        #expect(abs(back.longitude - chisinauCentre.longitude) < 1e-9)
    }

    @Test("A coordinate lies inside the triangle the grid assigns it")
    func containment() {
        for i in 0..<200 {
            let point = chisinauCentre.offset(meters: Double(i) * 7.3, bearing: Double(i) * 37)
            let tile = grid.tile(containing: point)
            let corners = grid.vertices(of: tile)
            #expect(Self.triangle(corners, contains: MercatorPoint(point)), "\(point) not in \(tile)")
        }
    }

    @Test("The centroid maps back to its own triangle")
    func centroidRoundTrip() {
        for i in -20...20 {
            for down in [false, true] {
                let tile = TileID(column: 160_000 + i, row: 96_000 - i, pointsDown: down)
                #expect(grid.tile(containing: grid.centroid(of: tile)) == tile)
            }
        }
    }

    @Test("Triangles are equilateral with the configured side")
    func equilateral() {
        let corners = grid.vertices(of: grid.tile(containing: chisinauCentre))
        for (a, b) in [(0, 1), (1, 2), (2, 0)] {
            let side = hypot(corners[a].x - corners[b].x, corners[a].y - corners[b].y)
            #expect(abs(side - grid.sideMercator) < 1e-6)
        }
    }

    @Test("Ground area shrinks with cos² of latitude; about 730 m² in Chișinău")
    func groundArea() {
        let area = grid.groundArea(of: grid.tile(containing: chisinauCentre))
        #expect((700...760).contains(area))
        let equator = grid.groundArea(of: grid.tile(containing: Coordinate(latitude: 0.01, longitude: 0)))
        #expect(abs(equator - 3.0.squareRoot() / 4 * 3600) < 1)
    }

    @Test("Every triangle has 12 corner-sharing neighbours, and neighbourhood is symmetric")
    func neighbours() {
        for down in [false, true] {
            let tile = TileID(column: 10, row: 20, pointsDown: down)
            let around = grid.neighbours(of: tile)
            #expect(around.count == 12)
            #expect(!around.contains(tile))
            for other in around {
                #expect(grid.neighbours(of: other).contains(tile))
            }
        }
    }

    @Test("A reveal radius returns the tile underneath plus a ring around it")
    func revealRing() {
        #expect(grid.tiles(within: 0, of: chisinauCentre) == [grid.tile(containing: chisinauCentre)])
        let ring = grid.tiles(within: 25, of: chisinauCentre)
        #expect(ring.contains(grid.tile(containing: chisinauCentre)))
        // Circle of 25 m ≈ 1963 m² over ~730 m² triangles: a handful of tiles.
        #expect((2...8).contains(ring.count))
        for tile in ring {
            #expect(grid.centroidCoordinate(of: tile).distance(to: chisinauCentre) <= 25.5 || tile == grid.tile(containing: chisinauCentre))
        }
    }

    @Test("A walked segment leaves no gap between its end tiles")
    func segmentHasNoGaps() {
        let end = chisinauCentre.offset(meters: 300, bearing: 60)
        let tiles = grid.tiles(alongSegmentFrom: chisinauCentre, to: end, radius: 0)
        #expect(tiles.contains(grid.tile(containing: chisinauCentre)))
        #expect(tiles.contains(grid.tile(containing: end)))
        // Every tile on the path is reachable from the start through edge or corner neighbours.
        var reached: Set<TileID> = [grid.tile(containing: chisinauCentre)]
        var frontier = Array(reached)
        while let next = frontier.popLast() {
            for n in grid.neighbours(of: next) where tiles.contains(n) && !reached.contains(n) {
                reached.insert(n)
                frontier.append(n)
            }
        }
        #expect(reached == tiles)
    }

    static func triangle(_ v: [MercatorPoint], contains p: MercatorPoint) -> Bool {
        func cross(_ a: MercatorPoint, _ b: MercatorPoint, _ c: MercatorPoint) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let d1 = cross(v[0], v[1], p), d2 = cross(v[1], v[2], p), d3 = cross(v[2], v[0], p)
        let tolerance = 1e-6
        return (d1 >= -tolerance && d2 >= -tolerance && d3 >= -tolerance) || (d1 <= tolerance && d2 <= tolerance && d3 <= tolerance)
    }
}

@Suite("Polygons")
struct PolygonTests {
    @Test("Point in polygon respects holes and multipolygons")
    func containment() {
        let outer = [Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 0, longitude: 10),
                     Coordinate(latitude: 10, longitude: 10), Coordinate(latitude: 10, longitude: 0)]
        let hole = [Coordinate(latitude: 4, longitude: 4), Coordinate(latitude: 4, longitude: 6),
                    Coordinate(latitude: 6, longitude: 6), Coordinate(latitude: 6, longitude: 4)]
        let island = [Coordinate(latitude: 20, longitude: 20), Coordinate(latitude: 20, longitude: 21),
                      Coordinate(latitude: 21, longitude: 21)]
        let shape = GeoMultiPolygon([GeoPolygon(exterior: outer, holes: [hole]), GeoPolygon(exterior: island)])
        #expect(shape.contains(Coordinate(latitude: 1, longitude: 1)))
        #expect(!shape.contains(Coordinate(latitude: 5, longitude: 5)))
        #expect(!shape.contains(Coordinate(latitude: 15, longitude: 15)))
        #expect(shape.contains(Coordinate(latitude: 20.3, longitude: 20.7)))
        #expect(!shape.contains(Coordinate(latitude: 20.8, longitude: 20.5)))
    }
}
