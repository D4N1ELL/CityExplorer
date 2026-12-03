import Foundation
import Testing
@testable import Domain

@Suite("Tracker states")
struct TrackerStateTests {
    let allowed = TrackerContext(isInBackground: false, authorization: LocationAuthorization(level: .always))
    let denied = LocationAuthorization(level: .denied)

    @Test("Idle starts tracking only when permission allows it")
    func idleStart() {
        #expect(IdleState().handle(.startRequested, context: allowed)?.kind == .active)
        var background = allowed
        background.isInBackground = true
        #expect(IdleState().handle(.startRequested, context: background)?.kind == .background)
        let undecided = TrackerContext(isInBackground: false, authorization: .notDetermined)
        #expect(IdleState().handle(.startRequested, context: undecided) == nil)
        let blocked = TrackerContext(isInBackground: false, authorization: denied)
        #expect(IdleState().handle(.startRequested, context: blocked)?.kind == .permissionDenied)
    }

    @Test("Active and Background swap with the app lifecycle (FR-06)")
    func lifecycle() {
        #expect(ActiveState().handle(.enteredBackground, context: allowed)?.kind == .background)
        #expect(BackgroundState().handle(.enteredForeground, context: allowed)?.kind == .active)
    }

    @Test("Stopping lowers accuracy; moving restores the right recording state (NFR-05)")
    func stationary() {
        let stationary = ActiveState().handle(.movementStopped, context: allowed)
        #expect(stationary?.kind == .stationary)
        #expect(stationary?.configuration(for: .precise) == .stationary)
        var background = allowed
        background.isInBackground = true
        #expect(StationaryState().handle(.movementResumed, context: background)?.kind == .background)
        #expect(StationaryState().handle(.movementResumed, context: allowed)?.kind == .active)
    }

    @Test("Pause and resume (FR-07)")
    func pauseResume() {
        let date = referenceDate
        for state in [ActiveState() as any TrackerState, BackgroundState(), StationaryState()] {
            #expect(state.handle(.pauseRequested(at: date), context: allowed)?.kind == .paused(since: date))
        }
        let paused = PausedState(since: date)
        #expect(paused.configuration(for: .balanced) == nil)
        #expect(paused.handle(.enteredBackground, context: allowed) == nil)
        #expect(paused.handle(.resumeRequested, context: allowed)?.kind == .active)
    }

    @Test("Losing permission moves every state to PermissionDenied; regaining it resumes (FR-04)")
    func permission() {
        let states: [any TrackerState] = [IdleState(), ActiveState(), BackgroundState(), StationaryState(), PausedState(since: referenceDate)]
        for state in states {
            #expect(state.handle(.authorizationChanged(denied), context: allowed)?.kind == .permissionDenied)
        }
        let granted = LocationAuthorization(level: .whenInUse)
        #expect(PermissionDeniedState().handle(.authorizationChanged(granted), context: allowed)?.kind == .active)
        #expect(PermissionDeniedState().handle(.authorizationChanged(.notDetermined), context: allowed) == nil)
    }

    @Test("Only moving states request location updates, with the mode's settings (FR-08)")
    func configurations() {
        #expect(IdleState().configuration(for: .balanced) == nil)
        #expect(PermissionDeniedState().configuration(for: .balanced) == nil)
        for mode in TrackingMode.allCases {
            #expect(ActiveState().configuration(for: mode) == mode.movingConfiguration)
            #expect(BackgroundState().configuration(for: mode) == mode.movingConfiguration)
        }
        #expect(TrackingMode.precise.movingConfiguration.distanceFilter < TrackingMode.batterySaver.movingConfiguration.distanceFilter)
    }
}

@Suite("Stationary detection")
struct StationaryDetectorTests {
    @Test("Five minutes within 30 m means stopped; leaving the wider radius means moving again")
    func detection() {
        var detector = StationaryDetector()
        #expect(detector.process(sample(chisinauCentre, at: 0)) == nil)
        #expect(detector.process(sample(chisinauCentre.offset(meters: 10, bearing: 0), at: 120)) == nil)
        #expect(detector.process(sample(chisinauCentre.offset(meters: 15, bearing: 90), at: 301)) == .stopped)
        #expect(detector.isStationary)
        // Coarse stationary fix 60 m away with 100 m accuracy: noise, not movement.
        #expect(detector.process(sample(chisinauCentre.offset(meters: 60, bearing: 0), accuracy: 100, at: 400)) == nil)
        #expect(detector.process(sample(chisinauCentre.offset(meters: 200, bearing: 0), accuracy: 100, at: 500)) == .resumed)
        #expect(!detector.isStationary)
    }

    @Test("Moving resets the clock, and tick() detects a stop without new fixes")
    func tick() {
        var detector = StationaryDetector()
        _ = detector.process(sample(chisinauCentre, at: 0))
        _ = detector.process(sample(chisinauCentre.offset(meters: 100, bearing: 0), at: 200))
        #expect(detector.tick(now: referenceDate.addingTimeInterval(400)) == nil)
        #expect(detector.tick(now: referenceDate.addingTimeInterval(501)) == .stopped)
        #expect(detector.tick(now: referenceDate.addingTimeInterval(600)) == nil)
    }
}
