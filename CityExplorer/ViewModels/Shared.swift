import Foundation
import Observation

/// Supplies the region hierarchy to ViewModels ("RegionRepository" in the
/// requirements). `AppContainer` implements it; previews and tests can fake it.
@MainActor
protocol RegionRepository: AnyObject {
    func regionHierarchy() async throws -> RegionHierarchy
    func boundaries() async throws -> [Boundary]
}

/// What a share card is about.
enum ShareSubject: Hashable, Identifiable {
    case city(String)
    case overall

    var id: String {
        switch self {
        case .city(let name): "city:\(name)"
        case .overall: "overall"
        }
    }
}

/// A place the user tapped on the map, for Area detail.
struct AreaSelection: Hashable, Identifiable {
    var coordinate: Coordinate
    var id: String { "\(coordinate.latitude),\(coordinate.longitude)" }
}

/// Pushed destinations inside a tab.
enum Route: Hashable {
    case city(String)
    case achievements
    case mapThemes
    case dataPrivacy
}

enum AppTab: Hashable, CaseIterable {
    case map, cities, stats, settings
}

/// Tab selection and per-tab navigation, shared through the environment so
/// any screen can switch tabs or push (NFR-12: everything ≤ 1 step from a tab).
@MainActor
@Observable
final class TabRouter {
    var selected: AppTab = .map
    var citiesPath: [Route] = []
    var statsPath: [Route] = []
    var settingsPath: [Route] = []

    func show(_ route: Route, in tab: AppTab) {
        selected = tab
        switch tab {
        case .cities: citiesPath = [route]
        case .stats: statsPath = [route]
        case .settings: settingsPath = [route]
        case .map: break
        }
    }
}

/// Country names are stored in English (stable grouping); show them in the
/// interface language when the ISO code is known (NFR-14).
func displayCountryName(code: String?, fallback: String) -> String {
    code.flatMap { Locale.current.localizedString(forRegionCode: $0) } ?? fallback
}

extension RegionHierarchy {
    func countryCode(ofCity name: String) -> String? {
        countries.first { $0.cities.contains { $0.name == name } }?.code
    }

    /// The city with the most tiles: the user's home city.
    var homeCityName: String? {
        countries.flatMap(\.cities).max { $0.allTiles.count < $1.allTiles.count }?.name
    }

    func tilesDiscovered(on day: Date, calendar: Calendar = .current) -> Int {
        let all = countries.flatMap { $0.cities.flatMap(\.allTiles) + $0.otherTiles } + unresolvedTiles
        return all.filter { calendar.isDate($0.firstDiscoveredAt, inSameDayAs: day) }.count
    }
}
