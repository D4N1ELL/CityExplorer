import Foundation

/// Reads GPX files into location fixes (Adapter, FR-12, FR-31).
///
/// Accepts track, route and waypoint points. Points without a `<time>` are
/// spaced at walking pace so a replay still passes the speed check.
enum GPXAdapter {
    enum ParseError: Error, Equatable {
        case invalidXML(String)
        case noPoints
    }

    /// Accuracy assigned to imported points, which carry none.
    static let importedAccuracy = 5.0
    static let walkingSpeed = 1.4

    static func samples(from data: Data) throws -> [LocationSample] {
        let delegate = ParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw ParseError.invalidXML(parser.parserError?.localizedDescription ?? "Unreadable GPX")
        }
        guard !delegate.points.isEmpty else { throw ParseError.noPoints }
        return assignMissingTimes(delegate.points)
    }

    static func samples(contentsOf url: URL) throws -> [LocationSample] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return try samples(from: Data(contentsOf: url))
    }

    private static func assignMissingTimes(_ points: [(Coordinate, Date?)]) -> [LocationSample] {
        var result: [LocationSample] = []
        var clock = points.first { $0.1 != nil }?.1 ?? Date(timeIntervalSince1970: 0)
        var previous: Coordinate?
        for (coordinate, time) in points {
            if let time {
                clock = time
            } else if let previous {
                clock = clock.addingTimeInterval(max(1, previous.distance(to: coordinate) / walkingSpeed))
            }
            result.append(LocationSample(coordinate: coordinate, horizontalAccuracy: importedAccuracy, timestamp: clock))
            previous = coordinate
        }
        return result
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var points: [(Coordinate, Date?)] = []
        private var current: Coordinate?
        private var currentTime: Date?
        private var text = ""
        private var inTime = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            switch name {
            case "trkpt", "rtept", "wpt":
                if let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init),
                   (-90...90).contains(lat), (-180...180).contains(lon) {
                    current = Coordinate(latitude: lat, longitude: lon)
                    currentTime = nil
                }
            case "time" where current != nil:
                inTime = true
                text = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inTime { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "time" where inTime:
                inTime = false
                currentTime = GPXAdapter.parseDate(text.trimmingCharacters(in: .whitespacesAndNewlines))
            case "trkpt", "rtept", "wpt":
                if let current { points.append((current, currentTime)) }
                current = nil
            default:
                break
            }
        }
    }

    static func parseDate(_ string: String) -> Date? {
        if let date = try? Date(string, strategy: .iso8601) { return date }
        return try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}
