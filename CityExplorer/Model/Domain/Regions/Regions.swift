import Foundation

/// An element of the region hierarchy that a `RegionVisitor` can visit.
protocol RegionNode: Sendable {
    func accept<V: RegionVisitor>(_ visitor: V) -> V.Result
}

/// A calculation over Country → City → District → Tile (Visitor).
/// New calculations are new visitors; the region types never change (NFR-16).
protocol RegionVisitor {
    associatedtype Result
    func visit(_ country: Country) -> Result
    func visit(_ city: City) -> Result
    func visit(_ district: District) -> Result
    func visit(_ tile: Tile) -> Result
}

/// A discovered tile inside the hierarchy.
struct Tile: RegionNode, Hashable {
    let id: TileID
    let firstDiscoveredAt: Date
    let lastVisitedAt: Date
    /// Ground area in km², computed once from the grid.
    let areaKm2: Double

    func accept<V: RegionVisitor>(_ visitor: V) -> V.Result { visitor.visit(self) }
}

struct District: RegionNode, Hashable, Identifiable {
    var id: String { "\(cityName)/\(name)" }
    let name: String
    let cityName: String
    /// Official area from the boundary file, when known.
    let totalAreaKm2: Double?
    let tiles: [Tile]

    func accept<V: RegionVisitor>(_ visitor: V) -> V.Result { visitor.visit(self) }
}

struct City: RegionNode, Hashable, Identifiable {
    var id: String { "\(countryName)/\(name)" }
    let name: String
    let countryName: String
    let totalAreaKm2: Double?
    let districts: [District]
    /// Tiles in the city but outside every known district.
    let otherTiles: [Tile]

    func accept<V: RegionVisitor>(_ visitor: V) -> V.Result { visitor.visit(self) }

    var allTiles: [Tile] { districts.flatMap(\.tiles) + otherTiles }
}

struct Country: RegionNode, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let code: String?
    let cities: [City]
    /// Tiles in the country but outside every named city.
    let otherTiles: [Tile]

    func accept<V: RegionVisitor>(_ visitor: V) -> V.Result { visitor.visit(self) }
}
