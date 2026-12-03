import CoreLocation
import Foundation

/// The single wrapper around `CLLocationManager` (Singleton, FR-05, FR-06).
///
/// `CLLocationManager` is used instead of `CLLocationUpdate.liveUpdates()`
/// because only the manager can set accuracy and a distance filter, which the
/// tracking modes (FR-08) and the stationary state (NFR-05) need.
/// Other objects reach it through `LocationAuthorizing` and
/// `GPSLocationProvider`, so tests can replace it.
@MainActor
final class LocationTracker: NSObject, LocationAuthorizing {
    static let shared = LocationTracker()

    private let manager = CLLocationManager()
    private var sampleContinuation: AsyncStream<LocationSample>.Continuation?
    private var authorizationContinuations: [UUID: AsyncStream<LocationAuthorization>.Continuation] = [:]
    private var backgroundSession: CLBackgroundActivitySession?

    private override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        // The app decides when to save power (StationaryState); iOS pausing
        // updates on its own would stop background tracking for good.
        manager.pausesLocationUpdatesAutomatically = false
    }

    var authorization: LocationAuthorization {
        CLLocationAdapter.authorization(status: manager.authorizationStatus, accuracy: manager.accuracyAuthorization)
    }

    // MARK: LocationAuthorizing
    // Explicitly main-actor: the protocol's async requirements would otherwise
    // run these on the caller's executor, away from CLLocationManager.

    @MainActor
    func currentAuthorization() async -> LocationAuthorization { authorization }

    @MainActor
    func authorizationUpdates() async -> AsyncStream<LocationAuthorization> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: LocationAuthorization.self)
        continuation.yield(authorization)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.authorizationContinuations[id] = nil }
        }
        authorizationContinuations[id] = continuation
        return stream
    }

    /// Step 1 of FR-02.
    @MainActor
    func requestWhenInUse() async {
        manager.requestWhenInUseAuthorization()
    }

    /// Step 2 of FR-02. iOS only shows this prompt after "When In Use" was granted.
    @MainActor
    func requestAlways() async {
        manager.requestAlwaysAuthorization()
    }

    // MARK: Updates

    /// Starts updates and returns a new stream; any previous stream is finished.
    func startUpdates(with configuration: LocationConfiguration) -> AsyncStream<LocationSample> {
        sampleContinuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self, bufferingPolicy: .bufferingNewest(100))
        sampleContinuation = continuation
        apply(configuration)

        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        // Keeps updates flowing in the background with "When In Use" permission.
        if backgroundSession == nil { backgroundSession = CLBackgroundActivitySession() }
        // With "Always", lets iOS relaunch the app after it was terminated (FR-06).
        if manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringSignificantLocationChanges()
        }
        return stream
    }

    func apply(_ configuration: LocationConfiguration) {
        manager.desiredAccuracy = CLLocationAdapter.desiredAccuracy(for: configuration.accuracy)
        manager.distanceFilter = configuration.distanceFilter
    }

    func stopUpdates() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.allowsBackgroundLocationUpdates = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        sampleContinuation?.finish()
        sampleContinuation = nil
    }

    fileprivate func deliver(_ locations: [CLLocation]) {
        for location in locations {
            sampleContinuation?.yield(CLLocationAdapter.sample(from: location))
        }
    }

    fileprivate func authorizationDidChange() {
        let current = authorization
        for continuation in authorizationContinuations.values {
            continuation.yield(current)
        }
        // "Always" granted after tracking started: enable relaunch now.
        if sampleContinuation != nil, manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringSignificantLocationChanges()
        }
    }
}

// CLLocationManager calls its delegate on the thread that created it, which is
// the main thread here, so the conformance is main-actor isolated.
extension LocationTracker: @MainActor CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        deliver(locations)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationDidChange()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // `.locationUnknown` is temporary and CoreLocation keeps trying.
        // A denial arrives through locationManagerDidChangeAuthorization.
    }
}
