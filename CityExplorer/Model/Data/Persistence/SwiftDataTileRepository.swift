import Foundation
import SwiftData

/// `TileRepository` backed by SwiftData. Runs on its own actor so saving
/// tiles never blocks the main thread; every write is saved immediately so a
/// crash or restart loses nothing (NFR-07).
@ModelActor
actor SwiftDataTileRepository: TileRepository {
    func recordVisit(to tiles: Set<TileID>, at date: Date) async throws -> Set<TileID> {
        guard !tiles.isEmpty else { return [] }
        let ids = tiles.map(\.rawValue)
        let existing = try modelContext.fetch(FetchDescriptor<TileRecord>(predicate: #Predicate { ids.contains($0.tileID) }))
        var known = Set<Int64>()
        for record in existing {
            known.insert(record.tileID)
            if date > record.lastVisitedAt { record.lastVisitedAt = date }
            // Imported history can be older than the first live visit.
            if date < record.firstDiscoveredAt { record.firstDiscoveredAt = date }
        }
        var new = Set<TileID>()
        for tile in tiles where !known.contains(tile.rawValue) {
            modelContext.insert(TileRecord(tileID: tile.rawValue, discoveredAt: date))
            new.insert(tile)
        }
        try modelContext.save()
        return new
    }

    func allTiles() async throws -> [TileSnapshot] {
        try modelContext.fetch(FetchDescriptor<TileRecord>()).map(\.snapshot)
    }

    func tileCount() async throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<TileRecord>())
    }

    func tilesPendingRegion(limit: Int) async throws -> [TileID] {
        var descriptor = FetchDescriptor<TileRecord>(
            predicate: #Predicate { !$0.regionResolved },
            sortBy: [SortDescriptor(\.firstDiscoveredAt)]
        )
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).map { TileID(rawValue: $0.tileID) }
    }

    func assign(_ region: RegionAssignment, to tiles: [TileID]) async throws {
        guard !tiles.isEmpty else { return }
        let ids = tiles.map(\.rawValue)
        for record in try modelContext.fetch(FetchDescriptor<TileRecord>(predicate: #Predicate { ids.contains($0.tileID) })) {
            record.assign(region)
        }
        try modelContext.save()
    }

    func knownRegions() async throws -> Set<RegionAssignment> {
        var descriptor = FetchDescriptor<TileRecord>(predicate: #Predicate { $0.regionResolved })
        descriptor.propertiesToFetch = [\.countryCode, \.countryName, \.cityName, \.districtName]
        return Set(try modelContext.fetch(descriptor).compactMap(\.region))
    }

    func deleteAll() async throws {
        try modelContext.delete(model: TileRecord.self)
        try modelContext.save()
    }
}
