import CoreGraphics
import Foundation
import UIKit

/// A point in MapKit's projected "map point" space: the world is a square
/// 2²⁸ points wide, origin top-left, y pointing down (same as `MKMapPoint`).
struct WorldPoint: Hashable, Sendable {
    var x: Double
    var y: Double

    static let worldSize = 268_435_456.0
    private static let mercatorHalf = .pi * GeoConstants.mercatorRadius

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    init(_ p: MercatorPoint) {
        x = (p.x + Self.mercatorHalf) / (2 * Self.mercatorHalf) * Self.worldSize
        y = (Self.mercatorHalf - p.y) / (2 * Self.mercatorHalf) * Self.worldSize
    }

    var mercator: MercatorPoint {
        MercatorPoint(x: x / Self.worldSize * 2 * Self.mercatorHalf - Self.mercatorHalf,
                      y: Self.mercatorHalf - y / Self.worldSize * 2 * Self.mercatorHalf)
    }

    /// Mercator metres per map point.
    static let metersPerPoint = 2 * mercatorHalf / worldSize
}

struct WorldRect: Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var maxX: Double { x + width }
    var maxY: Double { y + height }

    func insetBy(_ d: Double) -> WorldRect {
        WorldRect(x: x + d, y: y + d, width: width - 2 * d, height: height - 2 * d)
    }

    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// Discovered tile centres bucketed by area, so a renderer drawing one map
/// tile only looks at nearby tiles (NFR-01).
struct TileIndex: Sendable {
    private static let bucketSize = 4_096.0
    private var buckets: [Int64: [WorldPoint]] = [:]
    private(set) var tiles = Set<TileID>()

    var count: Int { tiles.count }

    mutating func insert(_ tile: TileID, grid: TriangleGrid) -> Bool {
        guard tiles.insert(tile).inserted else { return false }
        let p = WorldPoint(grid.centroid(of: tile))
        buckets[Self.key(Int64(floor(p.x / Self.bucketSize)), Int64(floor(p.y / Self.bucketSize))), default: []].append(p)
        return true
    }

    func centres(in rect: WorldRect) -> [WorldPoint] {
        let minX = Int64(floor(rect.x / Self.bucketSize)), maxX = Int64(floor(rect.maxX / Self.bucketSize))
        let minY = Int64(floor(rect.y / Self.bucketSize)), maxY = Int64(floor(rect.maxY / Self.bucketSize))
        guard (maxX - minX + 1) * (maxY - minY + 1) <= 4_096 else { return allCentres(in: rect) }
        var result: [WorldPoint] = []
        for bx in minX...maxX {
            for by in minY...maxY {
                guard let bucket = buckets[Self.key(bx, by)] else { continue }
                result.append(contentsOf: bucket.lazy.filter { $0.x >= rect.x && $0.x <= rect.maxX && $0.y >= rect.y && $0.y <= rect.maxY })
            }
        }
        return result
    }

    private func allCentres(in rect: WorldRect) -> [WorldPoint] {
        buckets.values.flatMap { $0 }.filter { $0.x >= rect.x && $0.x <= rect.maxX && $0.y >= rect.y && $0.y <= rect.maxY }
    }

    private static func key(_ x: Int64, _ y: Int64) -> Int64 { (x << 32) ^ (y & 0xFFFF_FFFF) }
}

/// Everything a renderer needs to paint the fog at one moment. Immutable, so
/// MapKit's background drawing threads can read it safely.
struct FogSnapshot: Sendable {
    var index: TileIndex
    var style: FogStyle
    var grid: TriangleGrid
    var contours: ContourField
}

/// Draws a fog snapshot somewhere (the Bridge's implementor side).
protocol FogRendering: AnyObject {
    /// The fog changed inside `rect` (or everywhere when `nil`); redraw it.
    func fogDidChange(in rect: WorldRect?)
}

/// What the fog shows: which tiles are revealed and in what style (Bridge
/// abstraction, FR-17, NFR-15). How it is drawn is up to the attached
/// renderers: the MapKit overlay on the map, a Canvas for previews and the
/// share card. Either side can change without touching the other.
final class FogLayer: @unchecked Sendable {
    private let lock = NSLock()
    private var state: FogSnapshot
    private var renderers = NSHashTable<AnyObject>.weakObjects()

    init(grid: TriangleGrid, style: FogStyle, contours: ContourField = ContourField()) {
        state = FogSnapshot(index: TileIndex(), style: style, grid: grid, contours: contours)
    }

    var snapshot: FogSnapshot { lock.withLock { state } }
    var tileCount: Int { lock.withLock { state.index.count } }

    func attach(_ renderer: FogRendering) {
        lock.withLock { renderers.add(renderer) }
    }

    func detach(_ renderer: FogRendering) {
        lock.withLock { renderers.remove(renderer) }
    }

    func contains(_ tile: TileID) -> Bool {
        lock.withLock { state.index.tiles.contains(tile) }
    }

    /// Adds revealed tiles and redraws only around them.
    func reveal(_ tiles: some Collection<TileID>) {
        guard !tiles.isEmpty else { return }
        var changed: WorldRect?
        lock.withLock {
            for tile in tiles where state.index.insert(tile, grid: state.grid) {
                let p = WorldPoint(state.grid.centroid(of: tile))
                let margin = 2_000.0
                let r = WorldRect(x: p.x - margin, y: p.y - margin, width: 2 * margin, height: 2 * margin)
                changed = changed.map { union($0, r) } ?? r
            }
        }
        if let changed { notify(changed) }
    }

    /// Replaces every tile (initial load, import, delete).
    func replaceAll(_ tiles: some Collection<TileID>) {
        lock.withLock {
            var index = TileIndex()
            for tile in tiles { _ = index.insert(tile, grid: state.grid) }
            state.index = index
        }
        notify(nil)
    }

    func setStyle(_ style: FogStyle) {
        let changed = lock.withLock { () -> Bool in
            guard state.style != style else { return false }
            state.style = style
            return true
        }
        if changed { notify(nil) }
    }

    private func notify(_ rect: WorldRect?) {
        let targets = lock.withLock { renderers.allObjects.compactMap { $0 as? FogRendering } }
        targets.forEach { $0.fogDidChange(in: rect) }
    }

    private func union(_ a: WorldRect, _ b: WorldRect) -> WorldRect {
        let x = min(a.x, b.x), y = min(a.y, b.y)
        return WorldRect(x: x, y: y, width: max(a.maxX, b.maxX) - x, height: max(a.maxY, b.maxY) - y)
    }
}
