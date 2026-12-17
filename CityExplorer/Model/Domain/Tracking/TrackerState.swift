import Foundation

/// What the map indicator shows (FR-19). One case per state type.
enum TrackerStateKind: Hashable, Sendable {
    case idle
    case active
    case background
    case stationary
    case paused(since: Date)
    case permissionDenied
}

/// Inputs that can change the tracker state.
enum TrackerEvent: Hashable, Sendable {
    case startRequested
    case pauseRequested(at: Date)
    case resumeRequested
    case enteredBackground
    case enteredForeground
    case movementStopped
    case movementResumed
    case authorizationChanged(LocationAuthorization)
}

/// Facts a state needs to choose its next state.
struct TrackerContext: Sendable, Hashable {
    var isInBackground: Bool
    var authorization: LocationAuthorization
}

/// One tracker state (State pattern, FR-02, FR-04, FR-06, FR-07, FR-19,
/// NFR-04, NFR-05). Each state decides which location settings it needs and
/// how it reacts to events, so the session has no switch over states.
protocol TrackerState: Sendable {
    var kind: TrackerStateKind { get }
    /// Settings for the location provider, or `nil` to stop location updates.
    func configuration(for mode: TrackingMode) -> LocationConfiguration?
    /// The next state, or `nil` to stay in this one.
    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)?
}

extension TrackerState {
    /// Losing permission moves any state to `PermissionDeniedState`.
    func handleCommon(_ event: TrackerEvent) -> (any TrackerState)? {
        if case .authorizationChanged(let authorization) = event, authorization.isBlocked {
            return PermissionDeniedState()
        }
        return nil
    }

    /// Where tracking goes when it (re)starts: foreground or background.
    static func recording(_ context: TrackerContext) -> any TrackerState {
        context.isInBackground ? BackgroundState() : ActiveState()
    }
}

/// Not tracking yet: before onboarding or before the first start.
struct IdleState: TrackerState {
    var kind: TrackerStateKind { .idle }

    func configuration(for mode: TrackingMode) -> LocationConfiguration? { nil }

    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)? {
        if let common = handleCommon(event) { return common }
        switch event {
        case .startRequested where context.authorization.allowsTracking:
            return Self.recording(context)
        case .startRequested where context.authorization.isBlocked:
            return PermissionDeniedState()
        default:
            return nil
        }
    }
}

/// Tracking with the app on screen.
struct ActiveState: TrackerState {
    var kind: TrackerStateKind { .active }

    func configuration(for mode: TrackingMode) -> LocationConfiguration? { mode.movingConfiguration }

    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)? {
        if let common = handleCommon(event) { return common }
        switch event {
        case .enteredBackground: return BackgroundState()
        case .movementStopped: return StationaryState()
        case .pauseRequested(let date): return PausedState(since: date)
        default: return nil
        }
    }
}

/// Tracking while the app is in the background (FR-06).
struct BackgroundState: TrackerState {
    var kind: TrackerStateKind { .background }

    func configuration(for mode: TrackingMode) -> LocationConfiguration? { mode.movingConfiguration }

    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)? {
        if let common = handleCommon(event) { return common }
        switch event {
        case .enteredForeground: return ActiveState()
        case .movementStopped: return StationaryState()
        case .pauseRequested(let date): return PausedState(since: date)
        default: return nil
        }
    }
}

/// No movement for a while: coarse, rare fixes to save battery until the user
/// moves again (NFR-05). Works in the foreground and background alike.
struct StationaryState: TrackerState {
    var kind: TrackerStateKind { .stationary }

    func configuration(for mode: TrackingMode) -> LocationConfiguration? { .stationary }

    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)? {
        if let common = handleCommon(event) { return common }
        switch event {
        case .movementResumed: return Self.recording(context)
        case .pauseRequested(let date): return PausedState(since: date)
        default: return nil
        }
    }
}

/// The user paused tracking (FR-07). The map is kept; nothing new is recorded.
struct PausedState: TrackerState {
    let since: Date

    var kind: TrackerStateKind { .paused(since: since) }

    func configuration(for mode: TrackingMode) -> LocationConfiguration? { nil }

    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)? {
        if let common = handleCommon(event) { return common }
        if case .resumeRequested = event, context.authorization.allowsTracking {
            return Self.recording(context)
        }
        return nil
    }
}

/// Location permission is denied, restricted or switched off (FR-04).
struct PermissionDeniedState: TrackerState {
    var kind: TrackerStateKind { .permissionDenied }

    func configuration(for mode: TrackingMode) -> LocationConfiguration? { nil }

    func handle(_ event: TrackerEvent, context: TrackerContext) -> (any TrackerState)? {
        if case .authorizationChanged(let authorization) = event, authorization.allowsTracking {
            return Self.recording(context)
        }
        return nil
    }
}
