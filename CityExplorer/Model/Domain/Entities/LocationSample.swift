import Foundation

/// One location fix, independent of its source (GPS or GPX replay).
struct LocationSample: Hashable, Sendable {
    var coordinate: Coordinate
    /// Radius of uncertainty in metres; negative means invalid.
    var horizontalAccuracy: Double
    /// Instantaneous speed in m/s; negative means unknown.
    var speed: Double
    var timestamp: Date

    init(coordinate: Coordinate, horizontalAccuracy: Double, speed: Double = -1, timestamp: Date) {
        self.coordinate = coordinate
        self.horizontalAccuracy = horizontalAccuracy
        self.speed = speed
        self.timestamp = timestamp
    }

    var hasValidAccuracy: Bool { horizontalAccuracy >= 0 }
    var hasValidSpeed: Bool { speed >= 0 }
}
