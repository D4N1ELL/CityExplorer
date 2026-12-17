import Foundation
import MapKit

/// Reverse geocoding with MapKit's `MKReverseGeocodingRequest`. Not used
/// directly: `CachingGeocoderProxy` wraps it, because Apple rate-limits it.
struct MapKitGeocoder: ReverseGeocoding {
    func place(at coordinate: Coordinate) async throws -> Place? {
        guard let request = MKReverseGeocodingRequest(location: CLLocationAdapter.clLocation(from: coordinate)) else {
            return nil
        }
        request.preferredLocale = PlacemarkAdapter.geocodingLocale
        do {
            return try await request.mapItems.first.flatMap(PlacemarkAdapter.place(from:))
        } catch {
            throw Self.translate(error)
        }
    }

    static func translate(_ error: any Error) -> GeocodingError {
        if let mapError = error as? MKError {
            switch mapError.code {
            case .loadingThrottled: return .rateLimited
            case .serverFailure: return .offline
            default: return .failed(mapError.localizedDescription)
            }
        }
        if let urlError = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .dataNotAllowed].contains(urlError.code) {
            return .offline
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return .offline }
        return .failed(error.localizedDescription)
    }
}
