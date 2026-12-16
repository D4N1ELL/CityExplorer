import Combine
import Foundation

/// New tiles revealed by one location fix (FR-13, NFR-02).
struct TileDiscovery: Hashable, Sendable {
    var tiles: Set<TileID>
    var date: Date
}

/// The user's first tile in a city or district (FR-16).
struct RegionEntry: Hashable, Sendable {
    enum Level: Hashable, Sendable {
        case city
        case district
    }

    var level: Level
    var name: String
    var cityName: String
    var date: Date
}

/// The app's event bus (Observer). The map, statistics, achievements and
/// notifications subscribe here without knowing about one another.
///
/// Producers (actors running off the main thread) call `publish`. Subscribers
/// always receive on the main queue: ViewModels are main-actor isolated, and a
/// main-actor closure called from a background thread traps at runtime.
/// Combine subjects are thread-safe for `send`, so sharing this object across
/// actors is sound even though Combine is not annotated `Sendable`.
final class ExplorationEvents: @unchecked Sendable {
    private let tileSubject = PassthroughSubject<TileDiscovery, Never>()
    private let regionSubject = PassthroughSubject<RegionEntry, Never>()
    private let stateSubject = CurrentValueSubject<TrackerStateKind, Never>(.idle)
    private let authorizationSubject = CurrentValueSubject<LocationAuthorization, Never>(.notDetermined)
    private let positionSubject = CurrentValueSubject<LocationSample?, Never>(nil)
    private let historySubject = PassthroughSubject<Void, Never>()

    init() {}

    // MARK: Subscribe (delivered on the main queue)

    var tileDiscovered: AnyPublisher<TileDiscovery, Never> { onMain(tileSubject) }
    var regionEntered: AnyPublisher<RegionEntry, Never> { onMain(regionSubject) }
    /// Emits the current state on subscription, then every change.
    var stateChanged: AnyPublisher<TrackerStateKind, Never> { onMain(stateSubject) }
    /// Emits the current permission on subscription, then every change.
    var authorizationChanged: AnyPublisher<LocationAuthorization, Never> { onMain(authorizationSubject) }

    /// Every raw location fix while tracking, for the position marker and route.
    var positionChanged: AnyPublisher<LocationSample?, Never> { onMain(positionSubject) }

    /// Stored history changed in bulk (import, delete all); reload everything.
    var historyChanged: AnyPublisher<Void, Never> { onMain(historySubject) }

    var currentState: TrackerStateKind { stateSubject.value }
    var currentPosition: LocationSample? { positionSubject.value }
    var currentAuthorization: LocationAuthorization { authorizationSubject.value }

    // MARK: Publish (any thread)

    func publish(_ discovery: TileDiscovery) { tileSubject.send(discovery) }
    func publish(_ entry: RegionEntry) { regionSubject.send(entry) }
    func publish(_ state: TrackerStateKind) { stateSubject.send(state) }
    func publish(_ authorization: LocationAuthorization) { authorizationSubject.send(authorization) }
    func publish(position: LocationSample) { positionSubject.send(position) }
    func publishHistoryChanged() { historySubject.send(()) }

    private func onMain<P: Publisher>(_ subject: P) -> AnyPublisher<P.Output, Never> where P.Failure == Never {
        subject.receive(on: DispatchQueue.main).eraseToAnyPublisher()
    }
}
