import Foundation

/// One stored point of a walked route.
struct RoutePoint: Hashable, Sendable {
    var coordinate: Coordinate
    var timestamp: Date
    /// Points with the same segment belong to one continuous walk.
    var segment: Int64

    init(coordinate: Coordinate, timestamp: Date, segment: Int64) {
        self.coordinate = coordinate
        self.timestamp = timestamp
        self.segment = segment
    }
}

/// A continuous walk: points in time order.
struct RouteSegment: Hashable, Sendable, Identifiable {
    var id: Int64
    var points: [RoutePoint]

    var coordinates: [Coordinate] { points.map(\.coordinate) }
}

/// Splits accepted fixes into walk segments and thins out points that add
/// nothing to the line (Observer of the validation chain's output).
///
/// A new segment starts after a pause (`reset`) or when the gap from the
/// previous point is too long in time or space to be the same walk; these are
/// the same limits `TileResolver` uses to decide whether to fill a gap.
struct RouteSegmenter: Sendable {
    let maximumGapDistance: Double
    let maximumGapDuration: TimeInterval
    /// Points closer than this to the last stored point are skipped.
    let minimumSpacing: Double

    private var segment: Int64?
    private var last: RoutePoint?

    init(maximumGapDistance: Double = 200, maximumGapDuration: TimeInterval = 180, minimumSpacing: Double = 8) {
        self.maximumGapDistance = maximumGapDistance
        self.maximumGapDuration = maximumGapDuration
        self.minimumSpacing = minimumSpacing
    }

    /// The point to store for an accepted fix, or `nil` to skip it.
    mutating func point(for sample: LocationSample) -> RoutePoint? {
        if let last, let segment {
            let gap = sample.timestamp.timeIntervalSince(last.timestamp)
            let distance = sample.coordinate.distance(to: last.coordinate)
            if gap >= 0, gap <= maximumGapDuration, distance <= maximumGapDistance {
                guard distance >= minimumSpacing else { return nil }
                let point = RoutePoint(coordinate: sample.coordinate, timestamp: sample.timestamp, segment: segment)
                self.last = point
                return point
            }
        }
        // Start a new walk; its id is the start time in milliseconds.
        let id = Int64((sample.timestamp.timeIntervalSince1970 * 1_000).rounded())
        let point = RoutePoint(coordinate: sample.coordinate, timestamp: sample.timestamp, segment: id)
        segment = id
        last = point
        return point
    }

    /// Ends the current walk, for example on pause.
    mutating func reset() {
        segment = nil
        last = nil
    }
}

/// Douglas–Peucker simplification in Mercator metres, so long histories stay
/// cheap to draw without changing how the line looks at street scale.
enum RouteSimplifier {
    static func simplify(_ points: [Coordinate], tolerance: Double = 4) -> [Coordinate] {
        guard points.count > 2 else { return points }
        let projected = points.map(MercatorPoint.init)
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end > start + 1 else { continue }
            let scale = MercatorPoint.groundScale(atLatitude: points[start].latitude)
            var farthest = start, maxDistance = 0.0
            for i in (start + 1)..<end {
                let d = distance(projected[i], toSegment: projected[start], projected[end]) * scale
                if d > maxDistance { maxDistance = d; farthest = i }
            }
            if maxDistance > tolerance {
                keep[farthest] = true
                stack.append((start, farthest))
                stack.append((farthest, end))
            }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    private static func distance(_ p: MercatorPoint, toSegment a: MercatorPoint, _ b: MercatorPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
