import Foundation

/// Decides when the user has stopped moving and when they move again (NFR-05).
///
/// Every fix is compared with an anchor. Staying within `stationaryRadius` of
/// the anchor for `stationaryDuration` means stopped. While stopped, fixes are
/// coarse, so moving again requires leaving a wider radius that also accounts
/// for the fix's own inaccuracy.
struct StationaryDetector: Sendable {
    enum Change: Equatable, Sendable {
        case stopped
        case resumed
    }

    let stationaryRadius: Double
    let stationaryDuration: TimeInterval
    let resumeRadius: Double

    private(set) var isStationary = false
    private var anchor: (coordinate: Coordinate, since: Date)?

    init(stationaryRadius: Double = 30, stationaryDuration: TimeInterval = 5 * 60, resumeRadius: Double = 80) {
        self.stationaryRadius = stationaryRadius
        self.stationaryDuration = stationaryDuration
        self.resumeRadius = resumeRadius
    }

    /// Feed every raw fix, before validation, because stationary fixes are
    /// deliberately too coarse to pass the accuracy filter.
    mutating func process(_ sample: LocationSample) -> Change? {
        guard let anchor else {
            self.anchor = (sample.coordinate, sample.timestamp)
            return nil
        }
        let distance = sample.coordinate.distance(to: anchor.coordinate)
        if isStationary {
            let threshold = max(resumeRadius, sample.hasValidAccuracy ? sample.horizontalAccuracy * 1.5 : resumeRadius)
            guard distance > threshold else { return nil }
            isStationary = false
            self.anchor = (sample.coordinate, sample.timestamp)
            return .resumed
        }
        if distance > stationaryRadius {
            self.anchor = (sample.coordinate, sample.timestamp)
            return nil
        }
        return tick(now: sample.timestamp)
    }

    /// Call periodically: with a distance filter, a standing user gets no fixes.
    mutating func tick(now: Date) -> Change? {
        guard !isStationary, let anchor, now.timeIntervalSince(anchor.since) >= stationaryDuration else { return nil }
        isStationary = true
        return .stopped
    }

    mutating func reset() {
        isStationary = false
        anchor = nil
    }
}
