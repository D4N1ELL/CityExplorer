import Foundation

/// Finds a city's administrative outline on OpenStreetMap (Nominatim).
///
/// Privacy: the request contains only the city name and country code, never
/// coordinates or location history (NFR-10). The result is cached forever by
/// `LazyBoundaryProxy`, as Nominatim's usage policy asks.
struct OpenStreetMapOutlineClient: Sendable {
    enum ClientError: Error {
        case badResponse(Int)
    }

    /// A downloaded outline as a GeoJSON feature in the app's boundary format.
    struct Outline: Sendable {
        /// The GeoJSON feature, serialised.
        let featureJSON: Data
        let boundary: Boundary
    }

    var session: URLSession = .shared
    /// Generic client name; Nominatim requires one, and it identifies no user.
    var userAgent = "unfog-ios/1.0 (city outlines)"
    /// Outlines larger than this are a region or country matched by mistake.
    var maximumAreaKm2 = 3_000.0

    func outline(forCity name: String, countryCode: String?) async throws -> Outline? {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        var query = [
            URLQueryItem(name: "q", value: name),
            URLQueryItem(name: "featureType", value: "settlement"),
            URLQueryItem(name: "format", value: "geojson"),
            URLQueryItem(name: "polygon_geojson", value: "1"),
            URLQueryItem(name: "polygon_threshold", value: "0.0003"),
            URLQueryItem(name: "limit", value: "3"),
        ]
        if let countryCode { query.append(URLQueryItem(name: "countrycodes", value: countryCode.lowercased())) }
        components.queryItems = query
        var request = URLRequest(url: components.url!, timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ClientError.badResponse(status) }
        return try Self.parse(data, cityName: name, countryCode: countryCode, maximumAreaKm2: maximumAreaKm2)
    }

    /// Picks the first polygon result and converts it to the bundled format
    /// (properties id, kind, name, country, area_km2).
    static func parse(_ data: Data, cityName: String, countryCode: String?, maximumAreaKm2: Double) throws -> Outline? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else { return nil }
        for feature in features {
            guard let geometry = feature["geometry"] as? [String: Any],
                  let type = geometry["type"] as? String, type == "Polygon" || type == "MultiPolygon",
                  let properties = feature["properties"] as? [String: Any] else { continue }
            let osmID = (properties["osm_id"] as? NSNumber)?.int64Value ?? 0
            var candidate: [String: Any] = [
                "type": "Feature",
                "properties": ["id": "osm-\(osmID)", "kind": "city", "name": cityName, "country": countryCode ?? "", "area_km2": 0],
                "geometry": geometry,
            ]
            // Reuse the bundled-file loader so both sources parse identically.
            let collection = try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": [candidate]])
            guard let parsed = try GeoJSONBoundaryLoader.load(from: collection).first else { continue }
            let area = parsed.shape.areaKm2
            guard area > 0.5, area <= maximumAreaKm2 else { continue }
            candidate["properties"] = ["id": "osm-\(osmID)", "kind": "city", "name": cityName, "country": countryCode ?? "",
                                       "area_km2": (area * 100).rounded() / 100]
            let boundary = Boundary(id: parsed.id, kind: .city, name: cityName, countryCode: countryCode,
                                    areaKm2: (area * 100).rounded() / 100, shape: parsed.shape)
            return Outline(featureJSON: try JSONSerialization.data(withJSONObject: candidate), boundary: boundary)
        }
        return nil
    }
}
