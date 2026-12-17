import Foundation

/// Progress of one region: what Area detail, Cities and City detail show
/// (FR-20, FR-23, FR-24).
struct RegionProgress: Hashable, Sendable {
    var tileCount: Int
    var exploredKm2: Double
    /// Official area, when a boundary is known.
    var totalKm2: Double?
    var firstDiscoveredAt: Date?
    var lastVisitedAt: Date?

    /// Explored share from 0 to 1, or `nil` without a known area.
    var fraction: Double? {
        guard let totalKm2, totalKm2 > 0 else { return nil }
        return min(1, exploredKm2 / totalKm2)
    }

    static let empty = RegionProgress(tileCount: 0, exploredKm2: 0)

    func merged(with other: RegionProgress) -> RegionProgress {
        RegionProgress(
            tileCount: tileCount + other.tileCount,
            exploredKm2: exploredKm2 + other.exploredKm2,
            totalKm2: totalKm2,
            firstDiscoveredAt: [firstDiscoveredAt, other.firstDiscoveredAt].compactMap(\.self).min(),
            lastVisitedAt: [lastVisitedAt, other.lastVisitedAt].compactMap(\.self).max()
        )
    }
}

/// Explored area and percentage of any region (Visitor).
struct ExploredPercentageVisitor: RegionVisitor {
    func visit(_ tile: Tile) -> RegionProgress {
        RegionProgress(tileCount: 1, exploredKm2: tile.areaKm2, totalKm2: tile.areaKm2,
                       firstDiscoveredAt: tile.firstDiscoveredAt, lastVisitedAt: tile.lastVisitedAt)
    }

    func visit(_ district: District) -> RegionProgress {
        var progress = sum(district.tiles)
        progress.totalKm2 = district.totalAreaKm2
        return progress
    }

    func visit(_ city: City) -> RegionProgress {
        var progress = city.districts.map { $0.accept(self) }.reduce(sum(city.otherTiles)) { $0.merged(with: $1) }
        progress.totalKm2 = city.totalAreaKm2
        return progress
    }

    func visit(_ country: Country) -> RegionProgress {
        var progress = country.cities.map { $0.accept(self) }.reduce(sum(country.otherTiles)) { $0.merged(with: $1) }
        progress.totalKm2 = nil
        return progress
    }

    private func sum(_ tiles: [Tile]) -> RegionProgress {
        tiles.map { $0.accept(self) }.reduce(RegionProgress.empty) { $0.merged(with: $1) }
    }
}
