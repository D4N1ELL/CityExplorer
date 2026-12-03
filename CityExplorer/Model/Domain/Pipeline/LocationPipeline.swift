import Foundation

/// Why a location fix was dropped. Counted for the accuracy evaluation (NFR-06).
enum RejectionReason: Hashable, Sendable {
    case inaccurate(meters: Double)
    case tooFast(kilometresPerHour: Double)
    case duplicate
}

enum PipelineOutcome: Hashable, Sendable {
    case rejected(RejectionReason)
    /// The fix was accepted and reveals these tiles (some may already be discovered).
    case accepted(tiles: Set<TileID>)
}

/// One link of the validation chain (Chain of Responsibility).
///
/// A handler either rejects the fix or passes it to `next`. The last link is
/// `TileResolver`, which turns an accepted fix into tiles. Handlers keep state
/// (the previous fix), so a chain belongs to one owner: `DiscoveryEngine`.
/// A new rule is one new subclass inserted into the chain (NFR-16).
class LocationHandler {
    fileprivate(set) var next: LocationHandler?

    func handle(_ sample: LocationSample) -> PipelineOutcome {
        forward(sample)
    }

    /// Passes the fix on. A chain must end in a terminal handler.
    final func forward(_ sample: LocationSample) -> PipelineOutcome {
        guard let next else {
            preconditionFailure("\(type(of: self)) has no next handler; end the chain with TileResolver")
        }
        return next.handle(sample)
    }

    /// Forgets remembered fixes, for example after a pause.
    func reset() {}
}

/// Drops fixes with accuracy worse than the limit, or no accuracy at all (FR-09).
final class AccuracyHandler: LocationHandler {
    let maximumAccuracy: Double

    init(maximumAccuracy: Double = 50) {
        self.maximumAccuracy = maximumAccuracy
    }

    override func handle(_ sample: LocationSample) -> PipelineOutcome {
        guard sample.hasValidAccuracy, sample.horizontalAccuracy <= maximumAccuracy else {
            return .rejected(.inaccurate(meters: sample.horizontalAccuracy))
        }
        return forward(sample)
    }
}

/// Drops fixes faster than walking or cycling (FR-10). Uses the reported speed
/// when there is one, otherwise the speed since the previous accepted fix.
final class SpeedHandler: LocationHandler {
    let maximumSpeed: Double
    private var previous: LocationSample?

    /// - Parameter maximumSpeed: metres per second; the default is 25 km/h.
    init(maximumSpeed: Double = 25 / 3.6) {
        self.maximumSpeed = maximumSpeed
    }

    override func handle(_ sample: LocationSample) -> PipelineOutcome {
        let speed = measuredSpeed(of: sample)
        if let speed, speed > maximumSpeed {
            // Keep `previous` so a long car ride is measured from where it started.
            return .rejected(.tooFast(kilometresPerHour: speed * 3.6))
        }
        previous = sample
        return forward(sample)
    }

    private func measuredSpeed(of sample: LocationSample) -> Double? {
        if sample.hasValidSpeed { return sample.speed }
        guard let previous else { return nil }
        let seconds = sample.timestamp.timeIntervalSince(previous.timestamp)
        guard seconds > 0 else { return nil }
        return sample.coordinate.distance(to: previous.coordinate) / seconds
    }

    override func reset() { previous = nil }
}

/// Drops a fix in the same tile as the previous one within a time window (FR-11).
final class DuplicateHandler: LocationHandler {
    let grid: TriangleGrid
    let window: TimeInterval
    private var last: (tile: TileID, time: Date)?

    init(grid: TriangleGrid, window: TimeInterval = 30) {
        self.grid = grid
        self.window = window
    }

    override func handle(_ sample: LocationSample) -> PipelineOutcome {
        let tile = grid.tile(containing: sample.coordinate)
        if let last, last.tile == tile, sample.timestamp.timeIntervalSince(last.time) < window {
            return .rejected(.duplicate)
        }
        last = (tile, sample.timestamp)
        return forward(sample)
    }

    override func reset() { last = nil }
}

/// Terminal handler: turns an accepted fix into tiles. Reveals a ring around
/// the fix (FR-15) and fills the gap from the previous fix when it is close
/// enough in space and time to be the same walk (FR-14).
final class TileResolver: LocationHandler {
    let grid: TriangleGrid
    let revealRadius: Double
    let maximumGapDistance: Double
    let maximumGapDuration: TimeInterval
    private var previous: LocationSample?

    init(grid: TriangleGrid, revealRadius: Double = 25, maximumGapDistance: Double = 200, maximumGapDuration: TimeInterval = 180) {
        self.grid = grid
        self.revealRadius = revealRadius
        self.maximumGapDistance = maximumGapDistance
        self.maximumGapDuration = maximumGapDuration
    }

    override func handle(_ sample: LocationSample) -> PipelineOutcome {
        defer { previous = sample }
        if let previous,
           sample.timestamp.timeIntervalSince(previous.timestamp) <= maximumGapDuration,
           previous.coordinate.distance(to: sample.coordinate) <= maximumGapDistance {
            return .accepted(tiles: grid.tiles(alongSegmentFrom: previous.coordinate, to: sample.coordinate, radius: revealRadius))
        }
        return .accepted(tiles: grid.tiles(within: revealRadius, of: sample.coordinate))
    }

    override func reset() { previous = nil }
}

/// Links handlers into a chain and runs fixes through it.
final class LocationPipeline {
    private let handlers: [LocationHandler]

    /// - Parameter handlers: validators in order, ending with a terminal handler.
    init(_ handlers: [LocationHandler]) {
        precondition(!handlers.isEmpty, "A pipeline needs at least one handler")
        for (handler, next) in zip(handlers, handlers.dropFirst()) {
            handler.next = next
        }
        self.handlers = handlers
    }

    /// The chain from the requirements: accuracy → speed → duplicate → tiles.
    static func standard(grid: TriangleGrid) -> LocationPipeline {
        LocationPipeline([
            AccuracyHandler(),
            SpeedHandler(),
            DuplicateHandler(grid: grid),
            TileResolver(grid: grid),
        ])
    }

    func process(_ sample: LocationSample) -> PipelineOutcome {
        handlers[0].handle(sample)
    }

    func reset() {
        handlers.forEach { $0.reset() }
    }
}
