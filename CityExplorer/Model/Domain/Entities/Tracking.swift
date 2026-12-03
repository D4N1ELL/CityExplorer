import Foundation

/// The three tracking modes the user can pick (FR-08).
enum TrackingMode: String, CaseIterable, Sendable, Codable {
    case batterySaver
    case balanced
    case precise

    /// Location settings while the user is moving. Even Battery saver asks for
    /// ~10 m fixes, because anything worse than 50 m is discarded (FR-09);
    /// it saves power by asking for fewer updates instead.
    var movingConfiguration: LocationConfiguration {
        switch self {
        case .batterySaver: LocationConfiguration(accuracy: .nearestTenMeters, distanceFilter: 30)
        case .balanced: LocationConfiguration(accuracy: .nearestTenMeters, distanceFilter: 12)
        case .precise: LocationConfiguration(accuracy: .best, distanceFilter: 5)
        }
    }
}

/// Requested location accuracy, mirroring CoreLocation's levels without importing it.
enum LocationAccuracyLevel: Sendable, Hashable {
    case best
    case nearestTenMeters
    case hundredMeters
    case kilometer
}

/// What a location provider should deliver. Translated to `CLLocationManager`
/// settings by the data layer.
struct LocationConfiguration: Sendable, Hashable {
    var accuracy: LocationAccuracyLevel
    /// Minimum movement in metres before a new fix is delivered.
    var distanceFilter: Double

    /// Used while stationary: coarse, rare fixes that are enough to notice the
    /// user moving again (NFR-05).
    static let stationary = LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 50)
}

/// Location permission as the domain sees it (FR-02, FR-04).
struct LocationAuthorization: Sendable, Hashable {
    enum Level: Sendable, Hashable {
        case notDetermined
        case denied
        case restricted
        case servicesDisabled
        case whenInUse
        case always
    }

    var level: Level
    /// The user turned off Precise Location; fixes may be kilometres off.
    var isReducedAccuracy: Bool

    init(level: Level, isReducedAccuracy: Bool = false) {
        self.level = level
        self.isReducedAccuracy = isReducedAccuracy
    }

    var allowsTracking: Bool { level == .whenInUse || level == .always }
    var isBlocked: Bool { level == .denied || level == .restricted || level == .servicesDisabled }

    static let notDetermined = LocationAuthorization(level: .notDetermined)
}
