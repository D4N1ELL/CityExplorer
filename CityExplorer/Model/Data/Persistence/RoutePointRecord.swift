import Foundation
import SwiftData

/// One stored route point. About 40 bytes per point; a point is kept at most
/// every 8 m, so 1,000 km of walking is roughly 5 MB.
@Model
final class RoutePointRecord {
    #Index<RoutePointRecord>([\.timestamp], [\.segment])

    var latitude: Double
    var longitude: Double
    var timestamp: Date
    var segment: Int64

    init(_ point: RoutePoint) {
        latitude = point.coordinate.latitude
        longitude = point.coordinate.longitude
        timestamp = point.timestamp
        segment = point.segment
    }

    var point: RoutePoint {
        RoutePoint(coordinate: Coordinate(latitude: latitude, longitude: longitude), timestamp: timestamp, segment: segment)
    }
}

/// `RouteRepository` backed by SwiftData, on its own actor (NFR-07).
@ModelActor
actor SwiftDataRouteRepository: RouteRepository {
    func append(_ points: [RoutePoint]) async throws {
        guard !points.isEmpty else { return }
        for point in points { modelContext.insert(RoutePointRecord(point)) }
        try modelContext.save()
    }

    func segments() async throws -> [RouteSegment] {
        let records = try modelContext.fetch(FetchDescriptor<RoutePointRecord>(sortBy: [SortDescriptor(\.timestamp)]))
        var order: [Int64] = []
        var grouped: [Int64: [RoutePoint]] = [:]
        for record in records {
            if grouped[record.segment] == nil { order.append(record.segment) }
            grouped[record.segment, default: []].append(record.point)
        }
        return order.map { RouteSegment(id: $0, points: grouped[$0] ?? []) }
    }

    func pointCount() async throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<RoutePointRecord>())
    }

    func deleteAll() async throws {
        try modelContext.delete(model: RoutePointRecord.self)
        try modelContext.save()
    }
}
