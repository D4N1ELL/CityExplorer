import Foundation

/// Counts of accepted and rejected fixes, for the accuracy chapter (NFR-06).
struct PipelineStatistics: Hashable, Sendable {
    var accepted = 0
    var inaccurate = 0
    var tooFast = 0
    var duplicate = 0
}

/// Turns validated location fixes into stored, newly discovered tiles (FR-13).
/// Owns the validation chain, so fixes are handled one at a time, in order.
actor DiscoveryEngine {
    private let pipeline: LocationPipeline
    private let repository: any TileRepository
    private let events: ExplorationEvents
    private let routes: (any RouteRepository)?
    private var segmenter = RouteSegmenter()
    private(set) var statistics = PipelineStatistics()

    init(pipeline: LocationPipeline, repository: any TileRepository, events: ExplorationEvents, routes: (any RouteRepository)? = nil) {
        self.pipeline = pipeline
        self.repository = repository
        self.events = events
        self.routes = routes
    }

    /// Validates a fix, records the tiles it reveals and announces the new ones.
    /// - Returns: tiles discovered for the first time.
    @discardableResult
    func process(_ sample: LocationSample) async throws -> Set<TileID> {
        switch pipeline.process(sample) {
        case .rejected(let reason):
            switch reason {
            case .inaccurate: statistics.inaccurate += 1
            case .tooFast: statistics.tooFast += 1
            case .duplicate: statistics.duplicate += 1
            }
            return []
        case .accepted(let tiles):
            statistics.accepted += 1
            if let routes, let point = segmenter.point(for: sample) {
                // A lost route point must not lose the tiles, so failures are ignored here.
                try? await routes.append([point])
            }
            let new = try await repository.recordVisit(to: tiles, at: sample.timestamp)
            if !new.isEmpty {
                events.publish(TileDiscovery(tiles: new, date: sample.timestamp))
            }
            return new
        }
    }

    /// Forgets the previous fix so the next one does not fill a gap across a
    /// pause or a restart.
    func resetContinuity() {
        pipeline.reset()
        segmenter.reset()
    }
}
