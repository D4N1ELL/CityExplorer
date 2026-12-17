import Combine
import Foundation
import Testing
@testable import Domain

/// Collects values a Combine publisher sends, safely across threads.
final class Recorder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Value] = []
    private var subscription: AnyCancellable?

    init<P: Publisher>(_ publisher: P) where P.Output == Value, P.Failure == Never {
        subscription = publisher.sink { [weak self] value in
            guard let self else { return }
            lock.withLock { storage.append(value) }
        }
    }

    var values: [Value] { lock.withLock { storage } }
}

@Suite("Discovery engine")
struct DiscoveryEngineTests {
    @Test("Accepted fixes store tiles and announce only the new ones (FR-13, NFR-02)")
    func discovery() async throws {
        let repository = InMemoryTileRepository()
        let events = ExplorationEvents()
        let recorder = Recorder(events.tileDiscovered)
        let engine = DiscoveryEngine(pipeline: .standard(grid: .standard), repository: repository, events: events)

        let first = try await engine.process(sample(chisinauCentre, at: 0))
        #expect(!first.isEmpty)
        #expect(try await repository.tileCount() == first.count)

        // Same place 60 s later: nothing new, but last visit is updated.
        let again = try await engine.process(sample(chisinauCentre, at: 60))
        #expect(again.isEmpty)
        #expect(await eventually { recorder.values.count == 1 })
        #expect(recorder.values.first?.tiles == first)

        let rejected = try await engine.process(sample(chisinauCentre, accuracy: 80, at: 70))
        #expect(rejected.isEmpty)
        let stats = await engine.statistics
        #expect(stats.accepted == 2)
        #expect(stats.inaccurate == 1)
    }
}

@Suite("Region resolver")
struct RegionResolverTests {
    let grid = TriangleGrid.standard

    func discover(_ coordinates: [Coordinate], in repository: InMemoryTileRepository) async throws {
        for (i, c) in coordinates.enumerated() {
            _ = try await repository.recordVisit(to: [grid.tile(containing: c)], at: referenceDate.addingTimeInterval(Double(i)))
        }
    }

    @Test("Boundaries name city and district offline; first visits are announced once (FR-16, FR-22)")
    func boundaries() async throws {
        let repository = InMemoryTileRepository()
        let events = ExplorationEvents()
        let entries = Recorder(events.regionEntered)
        let geocoder = FakeGeocoder(.failure(.offline))
        let resolver = RegionResolver(repository: repository, boundaryProvider: FixedBoundaries(all: squareCity(around: chisinauCentre)),
                                      geocoder: geocoder, events: events, grid: grid)
        try await discover([
            chisinauCentre.offset(meters: 300, bearing: 270),
            chisinauCentre.offset(meters: 400, bearing: 270),
            chisinauCentre.offset(meters: 300, bearing: 90),
        ], in: repository)

        let report = await resolver.resolvePending()
        #expect(report == RegionResolver.Report(resolved: 3, interruption: nil))
        #expect(await geocoder.calls == 0)
        let regions = Set(try await repository.allTiles().compactMap(\.region))
        #expect(regions.map(\.districtName).sorted { ($0 ?? "") < ($1 ?? "") } == ["East", "West"])
        #expect(regions.allSatisfy { $0.cityName == "Testville" && $0.countryName == "Moldova" && $0.countryCode == "MD" })
        #expect(await eventually { entries.values.count == 3 })
        #expect(entries.values.filter { $0.level == .city }.map(\.name) == ["Testville"])
        #expect(Set(entries.values.filter { $0.level == .district }.map(\.name)) == ["East", "West"])

        // A later tile in a known district announces nothing.
        try await discover([chisinauCentre.offset(meters: 600, bearing: 270)], in: repository)
        await resolver.resolvePending()
        try await Task.sleep(for: .milliseconds(100))
        #expect(entries.values.count == 3)
    }

    @Test("Outside boundaries the geocoder names the city, matching the boundary spelling")
    func geocoder() async throws {
        let repository = InMemoryTileRepository()
        let events = ExplorationEvents()
        let geocoder = FakeGeocoder(.success(Place(countryCode: "MD", countryName: "Moldova", cityName: "TESTVILLE")))
        let resolver = RegionResolver(repository: repository, boundaryProvider: FixedBoundaries(all: squareCity(around: chisinauCentre)),
                                      geocoder: geocoder, events: events, grid: grid)
        try await discover([Coordinate(latitude: 47.3, longitude: 28.5)], in: repository)
        await resolver.resolvePending()
        let region = try await repository.allTiles().first?.region
        #expect(region == RegionAssignment(countryCode: "MD", countryName: "Moldova", cityName: "Testville", districtName: nil))
    }

    @Test("Offline geocoding leaves tiles pending and a later run resolves them (NFR-08)")
    func offlineRetry() async throws {
        let repository = InMemoryTileRepository()
        let geocoder = FakeGeocoder(.failure(.offline))
        let resolver = RegionResolver(repository: repository, boundaryProvider: FixedBoundaries(all: []),
                                      geocoder: geocoder, events: ExplorationEvents(), grid: grid)
        try await discover([Coordinate(latitude: 46.0, longitude: 28.0), Coordinate(latitude: 46.1, longitude: 28.1)], in: repository)

        let offline = await resolver.resolvePending()
        #expect(offline.interruption == .offline)
        #expect(try await repository.tilesPendingRegion(limit: 10).count == 2)

        await geocoder.setResult(.success(nil))
        let online = await resolver.resolvePending()
        #expect(online == RegionResolver.Report(resolved: 2, interruption: nil))
        #expect(try await repository.allTiles().allSatisfy { $0.region == .unknown })
    }
}

@Suite("Tracking session")
struct TrackingSessionTests {
    struct Harness {
        let provider = ManualLocationProvider()
        let repository = InMemoryTileRepository()
        let events = ExplorationEvents()
        let authorizer: FakeAuthorizer
        let preferences: InMemoryPreferences
        let session: TrackingSession

        init(authorization: LocationAuthorization = LocationAuthorization(level: .always), intent: TrackingIntent = .notStarted) {
            authorizer = FakeAuthorizer(authorization)
            preferences = InMemoryPreferences(intent: intent)
            let engine = DiscoveryEngine(pipeline: .standard(grid: .standard), repository: repository, events: events)
            session = TrackingSession(providerFactory: SingleProviderFactory(provider: provider), authorizer: authorizer,
                                      engine: engine, resolver: nil, preferences: preferences, events: events,
                                      tickInterval: .seconds(3600), now: { referenceDate })
        }
    }

    @Test("Starting records fixes; pausing stops the provider and keeps the map (FR-05, FR-07)")
    func startPause() async throws {
        let h = Harness()
        await h.session.activate()
        #expect(await h.session.currentState == .idle)
        await h.session.start()
        #expect(await h.session.currentState == .active)
        #expect(await h.provider.isRunning)
        #expect(await h.provider.configurations == [TrackingMode.balanced.movingConfiguration])
        #expect(await h.preferences.intent == .running)

        await h.provider.push(sample(chisinauCentre, at: 0))
        #expect(await eventually { (try? await h.repository.tileCount()) ?? 0 > 0 })

        await h.session.pause()
        #expect(await h.session.currentState == .paused(since: referenceDate))
        #expect(await !h.provider.isRunning)
        #expect(await h.preferences.intent == .paused)
        #expect(try await h.repository.tileCount() > 0)

        await h.session.resume()
        #expect(await h.session.currentState == .active)
        #expect(await h.provider.isRunning)
    }

    @Test("A relaunch resumes tracking when it was running (FR-06)")
    func relaunch() async {
        let h = Harness(intent: .running)
        await h.session.activate()
        #expect(await h.session.currentState == .active)
        await h.session.appDidEnterBackground()
        #expect(await h.session.currentState == .background)
        #expect(await h.provider.isRunning)
    }

    @Test("Revoking permission shows PermissionDenied; granting it again resumes (FR-04)")
    func permissionChanges() async {
        let h = Harness(intent: .running)
        await h.session.activate()
        await h.authorizer.set(LocationAuthorization(level: .denied))
        #expect(await eventually { await h.session.currentState == .permissionDenied })
        #expect(await !h.provider.isRunning)
        await h.authorizer.set(LocationAuthorization(level: .whenInUse))
        #expect(await eventually { await h.session.currentState == .active })
    }

    @Test("Granting permission after onboarding asked to start begins tracking")
    func grantAfterStart() async {
        let h = Harness(authorization: .notDetermined)
        await h.session.activate()
        await h.session.start()
        #expect(await h.session.currentState == .idle)
        await h.authorizer.requestAlways()
        #expect(await eventually { await h.session.currentState == .active })
    }

    @Test("Changing mode rebuilds the provider with the new settings (FR-08)")
    func modeChange() async {
        let h = Harness(intent: .running)
        await h.session.activate()
        await h.session.setMode(.precise)
        #expect(await h.provider.configurations.last == TrackingMode.precise.movingConfiguration)
        #expect(await h.preferences.mode == .precise)
        #expect(await h.provider.isRunning)
    }

    @Test("State changes are published for the map indicator (FR-19)")
    func publishesState() async {
        let h = Harness()
        let states = Recorder(h.events.stateChanged)
        await h.session.activate()
        await h.session.start()
        await h.session.pause()
        #expect(await eventually { states.values == [.idle, .active, .paused(since: referenceDate)] })
    }
}

@Suite("Event bus")
struct ExplorationEventsTests {
    @MainActor
    final class MainActorCounter {
        var count = 0
    }

    @Test("Main-actor subscribers receive events published off the main thread, on the main thread")
    @MainActor
    func mainThreadDelivery() async {
        let events = ExplorationEvents()
        let counter = MainActorCounter()
        // This closure is main-actor isolated, like a ViewModel's subscription.
        // Before delivery moved to the main queue, calling it from a background
        // actor trapped at runtime.
        let subscription = events.tileDiscovered.sink { _ in
            MainActor.assertIsolated()
            counter.count += 1
        }
        await Task.detached {
            events.publish(TileDiscovery(tiles: [TileID(column: 1, row: 2, pointsDown: false)], date: referenceDate))
        }.value
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while counter.count == 0, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(counter.count == 1)
        subscription.cancel()
    }

    @Test("State and permission subjects replay their current value to new subscribers")
    func currentValues() async {
        let events = ExplorationEvents()
        events.publish(TrackerStateKind.active)
        events.publish(LocationAuthorization(level: .whenInUse))
        #expect(events.currentState == .active)
        #expect(events.currentAuthorization.level == .whenInUse)
        let states = Recorder(events.stateChanged)
        #expect(await eventually { states.values == [.active] })
    }
}

@Suite("Launch in background")
struct BackgroundLaunchTests {
    @Test("A session that starts in the background records in Background until the scene becomes active (FR-06)")
    func backgroundLaunch() async {
        let provider = ManualLocationProvider()
        let events = ExplorationEvents()
        let engine = DiscoveryEngine(pipeline: .standard(grid: .standard), repository: InMemoryTileRepository(), events: events)
        let session = TrackingSession(providerFactory: SingleProviderFactory(provider: provider),
                                      authorizer: FakeAuthorizer(LocationAuthorization(level: .always)), engine: engine, resolver: nil,
                                      preferences: InMemoryPreferences(intent: .running), events: events,
                                      startsInBackground: true, now: { referenceDate })
        await session.activate()
        #expect(await session.currentState == .background)
        await session.appWillEnterForeground()
        #expect(await session.currentState == .active)
    }
}
