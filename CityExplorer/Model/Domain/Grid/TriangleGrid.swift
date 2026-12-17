import Foundation

/// A global grid of equilateral triangles laid over the Web Mercator plane.
///
/// The lattice uses basis vectors e₁ = (s, 0) and e₂ = (s/2, s·√3/2). Every
/// rhombic cell (column, row) splits into an up-pointing triangle with corners
/// (c, r), (c+1, r), (c, r+1) and a down-pointing one with corners
/// (c+1, r), (c+1, r+1), (c, r+1), written in lattice coordinates.
///
/// The side is fixed in Mercator metres so tile IDs are the same everywhere and
/// never depend on where the user started. On the ground a side is
/// `sideMercator · cos(latitude)` long: about 41 m in Chișinău for the default 60.
struct TriangleGrid: Sendable, Hashable {
    /// Triangle side in Web Mercator metres.
    let sideMercator: Double

    static let standard = TriangleGrid(sideMercator: 60)

    init(sideMercator: Double) {
        precondition(sideMercator > 0, "Triangle side must be positive")
        self.sideMercator = sideMercator
    }

    private var rowHeight: Double { sideMercator * 3.0.squareRoot() / 2 }

    // MARK: Lookup

    /// The triangle that contains a coordinate (FR-13).
    func tile(containing coordinate: Coordinate) -> TileID {
        tile(containing: MercatorPoint(coordinate))
    }

    func tile(containing point: MercatorPoint) -> TileID {
        let (a, b) = latticeCoordinates(of: point)
        let column = Int(floor(a))
        let row = Int(floor(b))
        let pointsDown = (a - floor(a)) + (b - floor(b)) >= 1
        return TileID(column: column, row: row, pointsDown: pointsDown)
    }

    // MARK: Geometry

    /// The three corners, counter-clockwise, as Mercator points.
    func vertices(of tile: TileID) -> [MercatorPoint] {
        let c = Double(tile.column), r = Double(tile.row)
        let corners: [(Double, Double)] = tile.pointsDown
            ? [(c + 1, r), (c + 1, r + 1), (c, r + 1)]
            : [(c, r), (c + 1, r), (c, r + 1)]
        return corners.map(point(latticeA:latticeB:))
    }

    /// The three corners as coordinates, for drawing on a map.
    func vertexCoordinates(of tile: TileID) -> [Coordinate] {
        vertices(of: tile).map(\.coordinate)
    }

    func centroid(of tile: TileID) -> MercatorPoint {
        let c = Double(tile.column), r = Double(tile.row)
        let offset = tile.pointsDown ? 2.0 / 3.0 : 1.0 / 3.0
        return point(latticeA: c + offset, latticeB: r + offset)
    }

    func centroidCoordinate(of tile: TileID) -> Coordinate {
        centroid(of: tile).coordinate
    }

    /// Ground area of one triangle in square metres. Mercator inflates area by
    /// 1/cos²φ, so the true area shrinks towards the poles.
    func groundArea(of tile: TileID) -> Double {
        let scale = MercatorPoint.groundScale(atLatitude: centroidCoordinate(of: tile).latitude)
        return 3.0.squareRoot() / 4 * sideMercator * sideMercator * scale * scale
    }

    /// Ground length of a triangle side at a latitude, in metres.
    func groundSide(atLatitude latitude: Double) -> Double {
        sideMercator * MercatorPoint.groundScale(atLatitude: latitude)
    }

    // MARK: Neighbourhoods

    /// The 12 triangles that share at least one corner with `tile`.
    func neighbours(of tile: TileID) -> Set<TileID> {
        let c = tile.column, r = tile.row
        let corners: [(Int, Int)] = tile.pointsDown
            ? [(c + 1, r), (c + 1, r + 1), (c, r + 1)]
            : [(c, r), (c + 1, r), (c, r + 1)]
        var result = Set<TileID>()
        for (p, q) in corners {
            result.formUnion(trianglesAroundLatticeVertex(column: p, row: q))
        }
        result.remove(tile)
        return result
    }

    /// Every triangle whose centroid lies within `radius` ground metres of
    /// `coordinate`, plus the triangle under it (FR-15).
    func tiles(within radius: Double, of coordinate: Coordinate) -> Set<TileID> {
        let center = MercatorPoint(coordinate)
        let scale = MercatorPoint.groundScale(atLatitude: coordinate.latitude)
        let mercatorRadius = radius / max(scale, 1e-9)
        return tiles(withinMercatorRadius: mercatorRadius, of: center)
    }

    /// Triangles revealed when moving in a straight line from `start` to `end`:
    /// the path is sampled at a third of a side so no triangle it crosses is
    /// skipped, and each sample reveals `radius` around it (FR-14, FR-15).
    func tiles(alongSegmentFrom start: Coordinate, to end: Coordinate, radius: Double) -> Set<TileID> {
        let a = MercatorPoint(start), b = MercatorPoint(end)
        let scale = MercatorPoint.groundScale(atLatitude: (start.latitude + end.latitude) / 2)
        let mercatorRadius = radius / max(scale, 1e-9)
        let length = hypot(b.x - a.x, b.y - a.y)
        let steps = max(1, Int(ceil(length / (sideMercator / 3))))
        var result = Set<TileID>()
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let p = MercatorPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            result.formUnion(tiles(withinMercatorRadius: mercatorRadius, of: p))
        }
        return result
    }

    // MARK: Private

    private func latticeCoordinates(of p: MercatorPoint) -> (Double, Double) {
        let b = p.y / rowHeight
        let a = p.x / sideMercator - b / 2
        return (a, b)
    }

    private func point(latticeA a: Double, latticeB b: Double) -> MercatorPoint {
        MercatorPoint(x: (a + b / 2) * sideMercator, y: b * rowHeight)
    }

    private func trianglesAroundLatticeVertex(column p: Int, row q: Int) -> [TileID] {
        [
            TileID(column: p, row: q, pointsDown: false),
            TileID(column: p - 1, row: q, pointsDown: false),
            TileID(column: p, row: q - 1, pointsDown: false),
            TileID(column: p - 1, row: q, pointsDown: true),
            TileID(column: p - 1, row: q - 1, pointsDown: true),
            TileID(column: p, row: q - 1, pointsDown: true),
        ]
    }

    private func tiles(withinMercatorRadius radius: Double, of center: MercatorPoint) -> Set<TileID> {
        var result: Set<TileID> = [tile(containing: center)]
        guard radius > 0 else { return result }
        // Scan the lattice cells covering the circle's bounding box.
        let corners = [
            latticeCoordinates(of: MercatorPoint(x: center.x - radius, y: center.y - radius)),
            latticeCoordinates(of: MercatorPoint(x: center.x + radius, y: center.y - radius)),
            latticeCoordinates(of: MercatorPoint(x: center.x - radius, y: center.y + radius)),
            latticeCoordinates(of: MercatorPoint(x: center.x + radius, y: center.y + radius)),
        ]
        let minA = Int(floor(corners.map(\.0).min()!)) - 1, maxA = Int(ceil(corners.map(\.0).max()!)) + 1
        let minB = Int(floor(corners.map(\.1).min()!)) - 1, maxB = Int(ceil(corners.map(\.1).max()!)) + 1
        let r2 = radius * radius
        for column in minA...maxA {
            for row in minB...maxB {
                for down in [false, true] {
                    let id = TileID(column: column, row: row, pointsDown: down)
                    let c = centroid(of: id)
                    let dx = c.x - center.x, dy = c.y - center.y
                    if dx * dx + dy * dy <= r2 { result.insert(id) }
                }
            }
        }
        return result
    }
}
