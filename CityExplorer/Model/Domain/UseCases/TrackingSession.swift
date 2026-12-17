import Foundation

/// Runs tracking: holds the current `TrackerState`, starts and reconfigures the
/// location provider to match it, and feeds fixes to `DiscoveryEngine`.
///
/// ViewModels and the app delegate talk to this actor; the states decide what
/// each event means (FR-05 to FR-08, FR-19, NFR-04, NFR-05).
actor TrackingSession {
    private let providerFactory: any LocationProviderFactory
    private let authorizer: any LocationAuthorizing
    private let engine: DiscoveryEngine
    private let resolver: RegionResolver?
    private let preferences: any TrackingPreferencesStore
    private let events: ExplorationEvents
    private let now: @Sendable () -> Date
    private let tickInterval: Duration

    private var state: any TrackerState = IdleState()
    private var context = TrackerContext(isInBackground: false, authorization: .notDetermined)
    private var mode: TrackingMode = .balanced
    private var detector: StationaryDetector

    private var provider: (any LocationProvider)?
    private var appliedConfiguration: LocationConfiguration?
    private var sampleTask: Task<Void, Never>?
    private var authorizationTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var resolveTask: Task<Void, Never>?
    private var isActivated = false

    init(providerFactory: any LocationProviderFactory, authorizer: any LocationAuthorizing, engine: DiscoveryEngine,
         resolver: RegionResolver?, preferences: any TrackingPreferencesStore, events: ExplorationEvents,
         detector: StationaryDetector = StationaryDetector(), tickInterval: Duration = .seconds(60),
         startsInBackground: Bool = false, now: @escaping @Sendable () -> Date = { .now }) {
        self.providerFactory = providerFactory
        self.authorizer = authorizer
        self.engine = engine
        self.resolver = resolver
        self.preferences = preferences
        self.events = events
        self.detector = detector
        self.tickInterval = tickInterval
        self.now = now
        self.context.isInBackground = startsInBackground
    }

    var currentState: TrackerStateKind { state.kind }
    var currentMode: TrackingMode { mode }

    // MARK: Lifecycle

    /// Call once at launch, including a background relaunch. Restores the last
    /// intent: tracking resumes if it was running (FR-06).
    func activate() async {
        guard !isActivated else { return }
        isActivated = true
        mode = await preferences.trackingMode()
        context.authorization = await authorizer.currentAuthorization()
        events.publish(context.authorization)

        switch await preferences.trackingIntent() {
        case .running: await send(.startRequested)
        case .paused: await transition(to: PausedState(since: now()))
        case .notStarted: break
        }

        let updates = await authorizer.authorizationUpdates()
        authorizationTask = Task { [weak self] in
            for await authorization in updates {
                await self?.authorizationDidChange(authorization)
            }
        }
        resolveRegionsInBackground()
    }

    /// The user finished onboarding or pressed Start.
    func start() async {
        await preferences.setTrackingIntent(.running)
        await send(.startRequested)
    }

    func pause() async {
        await preferences.setTrackingIntent(.paused)
        await send(.pauseRequested(at: now()))
    }

    func resume() async {
        await preferences.setTrackingIntent(.running)
        await send(.resumeRequested)
    }

    /// Switches mode; the provider is rebuilt by the factory for the new mode.
    func setMode(_ newMode: TrackingMode) async {
        guard newMode != mode else { return }
        mode = newMode
        await preferences.setTrackingMode(newMode)
        await stopProvider()
        await applyConfiguration()
    }

    func appDidEnterBackground() async {
        context.isInBackground = true
        await send(.enteredBackground)
    }

    func appWillEnterForeground() async {
        context.isInBackground = false
        await send(.enteredForeground)
        resolveRegionsInBackground()
    }

    /// Retries region names, for example when the network comes back (NFR-08).
    func resolveRegionsInBackground() {
        guard let resolver, resolveTask == nil else { return }
        resolveTask = Task { [weak self] in
            await resolver.resolvePending()
            await self?.resolveFinished()
        }
    }

    // MARK: State machine

    private func send(_ event: TrackerEvent) async {
        guard let next = state.handle(event, context: context) else { return }
        await transition(to: next)
    }

    private func transition(to next: any TrackerState) async {
        let wasRecording = isRecording
        state = next
        if !isRecording && wasRecording || next.kind == .idle {
            detector.reset()
            await engine.resetContinuity()
        }
        events.publish(next.kind)
        await applyConfiguration()
    }

    private var isRecording: Bool {
        switch state.kind {
        case .active, .background: true
        default: false
        }
    }

    private func authorizationDidChange(_ authorization: LocationAuthorization) async {
        context.authorization = authorization
        events.publish(authorization)
        await send(.authorizationChanged(authorization))
        // Permission granted after onboarding asked to start.
        if case .idle = state.kind, authorization.allowsTracking, await preferences.trackingIntent() == .running {
            await send(.startRequested)
        }
    }

    // MARK: Provider

    private func applyConfiguration() async {
        guard let desired = state.configuration(for: mode) else {
            await stopProvider()
            return
        }
        if let provider {
            if desired != appliedConfiguration {
                await provider.update(desired)
                appliedConfiguration = desired
            }
            return
        }
        let newProvider = providerFactory.makeProvider(for: mode)
        provider = newProvider
        appliedConfiguration = desired
        let stream = await newProvider.start(with: desired)
        sampleTask = Task { [weak self] in
            for await sample in stream {
                await self?.handle(sample)
            }
        }
        startTicking()
    }

    private func stopProvider() async {
        sampleTask?.cancel()
        sampleTask = nil
        tickTask?.cancel()
        tickTask = nil
        if let provider { await provider.stop() }
        provider = nil
        appliedConfiguration = nil
    }

    private func startTicking() {
        tickTask?.cancel()
        let interval = tickInterval
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                await self?.tick()
            }
        }
    }

    private func tick() async {
        guard isRecording, detector.tick(now: now()) == .stopped else { return }
        await send(.movementStopped)
    }

    private func handle(_ sample: LocationSample) async {
        events.publish(position: sample)
        switch detector.process(sample) {
        case .stopped: await send(.movementStopped)
        case .resumed: await send(.movementResumed)
        case nil: break
        }
        // Stationary fixes are deliberately coarse; only record while moving.
        guard isRecording else { return }
        do {
            let new = try await engine.process(sample)
            if !new.isEmpty { resolveRegionsInBackground() }
        } catch {
            // A failed save drops this fix's tiles only; tracking carries on
            // and later fixes are stored normally.
        }
    }

    private func resolveFinished() {
        resolveTask = nil
    }
}
