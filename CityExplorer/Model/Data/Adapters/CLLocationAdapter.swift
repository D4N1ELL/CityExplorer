import CoreLocation
import Foundation

/// Converts CoreLocation types into the domain's own types (Adapter, FR-13, NFR-15).
enum CLLocationAdapter {
    static func sample(from location: CLLocation) -> LocationSample {
        LocationSample(
            coordinate: coordinate(from: location.coordinate),
            horizontalAccuracy: location.horizontalAccuracy,
            speed: location.speedAccuracy >= 0 ? location.speed : -1,
            timestamp: location.timestamp
        )
    }

    static func coordinate(from c: CLLocationCoordinate2D) -> Coordinate {
        Coordinate(latitude: c.latitude, longitude: c.longitude)
    }

    static func clCoordinate(from c: Coordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude)
    }

    static func clLocation(from c: Coordinate) -> CLLocation {
        CLLocation(latitude: c.latitude, longitude: c.longitude)
    }

    /// When Location Services are off system-wide, CoreLocation reports `.denied`.
    static func authorization(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization) -> LocationAuthorization {
        let level: LocationAuthorization.Level = switch status {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        case .authorizedAlways: .always
        case .authorizedWhenInUse: .whenInUse
        @unknown default: .denied
        }
        return LocationAuthorization(level: level, isReducedAccuracy: accuracy == .reducedAccuracy)
    }

    static func desiredAccuracy(for level: LocationAccuracyLevel) -> CLLocationAccuracy {
        switch level {
        case .best: kCLLocationAccuracyBest
        case .nearestTenMeters: kCLLocationAccuracyNearestTenMeters
        case .hundredMeters: kCLLocationAccuracyHundredMeters
        case .kilometer: kCLLocationAccuracyKilometer
        }
    }
}
