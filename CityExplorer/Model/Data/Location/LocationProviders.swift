import Foundation

/// Live GPS fixes from `LocationTracker`.
struct GPSLocationProvider: LocationProvider {
    let tracker: LocationTracker
    let mode: TrackingMode

    func start(with configuration: LocationConfiguration) async -> AsyncStream<LocationSample> {
        await tracker.startUpdates(with: configuration)
    }

    func update(_ configuration: LocationConfiguration) async {
        await tracker.apply(configuration)
    }

    func stop() async {
        await tracker.stopUpdates()
    }
}

/// Replays a recorded route as if walked now, for testing without leaving the
/// desk (FR-12). Timestamps keep their real spacing so speed checks behave as
/// on the walk; `speedMultiplier` only shortens the waiting between fixes.
actor GPXReplayProvider: LocationProvider {
    private let route: [LocationSample]
    private let speedMultiplier: Double
    private var task: Task<Void, Never>?
    private var continuation: AsyncStream<LocationSample>.Continuation?

    init(route: [LocationSample], speedMultiplier: Double = 1) {
        self.route = route.sorted { $0.timestamp < $1.timestamp }
        self.speedMultiplier = max(speedMultiplier, 0.01)
    }

    func start(with configuration: LocationConfiguration) async -> AsyncStream<LocationSample> {
        await stop()
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self)
        self.continuation = continuation
        let route = route, multiplier = speedMultiplier
        task = Task {
            guard let first = route.first else {
                continuation.finish()
                return
            }
            let startedAt = Date.now
            var previous = first.timestamp
            for point in route {
                let wait = point.timestamp.timeIntervalSince(previous) / multiplier
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { break }
                previous = point.timestamp
                var replayed = point
                replayed.timestamp = startedAt.addingTimeInterval(point.timestamp.timeIntervalSince(first.timestamp))
                continuation.yield(replayed)
            }
            continuation.finish()
        }
        return stream
    }

    func update(_ configuration: LocationConfiguration) async {}

    func stop() async {
        task?.cancel()
        task = nil
        continuation?.finish()
        continuation = nil
    }
}

/// Makes a GPS provider for the chosen tracking mode (Factory Method, FR-08).
struct DeviceLocationProviderFactory: LocationProviderFactory {
    let tracker: LocationTracker

    func makeProvider(for mode: TrackingMode) -> any LocationProvider {
        GPSLocationProvider(tracker: tracker, mode: mode)
    }
}

/// Makes a provider that replays a GPX route (Factory Method, FR-12).
struct GPXReplayProviderFactory: LocationProviderFactory {
    let route: [LocationSample]
    let speedMultiplier: Double

    func makeProvider(for mode: TrackingMode) -> any LocationProvider {
        GPXReplayProvider(route: route, speedMultiplier: speedMultiplier)
    }
}

/// Chooses which factory `TrackingSession` uses. Debug builds switch to GPX
/// replay from Data and privacy; the session picks it up the next time it
/// creates a provider (after a pause/resume or a mode change).
final class SwitchableProviderFactory: LocationProviderFactory, @unchecked Sendable {
    private let lock = NSLock()
    private var current: any LocationProviderFactory
    private let device: any LocationProviderFactory

    init(device: any LocationProviderFactory) {
        self.device = device
        self.current = device
    }

    func makeProvider(for mode: TrackingMode) -> any LocationProvider {
        lock.withLock { current }.makeProvider(for: mode)
    }

    func useReplay(_ factory: GPXReplayProviderFactory) {
        lock.withLock { current = factory }
    }

    func useDevice() {
        lock.withLock { current = device }
    }

    var isReplaying: Bool {
        lock.withLock { current is GPXReplayProviderFactory }
    }
}
