import Foundation
import SwiftData

/// A discovered tile on disk. Stores only the packed triangle ID, dates and
/// region names; geometry comes from the grid (Flyweight, NFR-18).
@Model
final class TileRecord {
    #Unique<TileRecord>([\.tileID])
    #Index<TileRecord>([\.regionResolved], [\.cityName])

    var tileID: Int64
    var firstDiscoveredAt: Date
    var lastVisitedAt: Date
    /// `false` until `RegionResolver` has named the region.
    var regionResolved: Bool
    var countryCode: String?
    var countryName: String?
    var cityName: String?
    var districtName: String?

    init(tileID: Int64, discoveredAt: Date) {
        self.tileID = tileID
        self.firstDiscoveredAt = discoveredAt
        self.lastVisitedAt = discoveredAt
        self.regionResolved = false
    }

    var region: RegionAssignment? {
        guard regionResolved else { return nil }
        return RegionAssignment(countryCode: countryCode, countryName: countryName, cityName: cityName, districtName: districtName)
    }

    func assign(_ region: RegionAssignment) {
        countryCode = region.countryCode
        countryName = region.countryName
        cityName = region.cityName
        districtName = region.districtName
        regionResolved = true
    }

    var snapshot: TileSnapshot {
        TileSnapshot(id: TileID(rawValue: tileID), firstDiscoveredAt: firstDiscoveredAt, lastVisitedAt: lastVisitedAt, region: region)
    }
}
