import Foundation
import MapKit

/// Converts a MapKit geocoding result into the domain's `Place` (Adapter, FR-22).
enum PlacemarkAdapter {
    /// Geocoding is requested in English so stored names never change with the
    /// interface language; the UI localises country names from the code.
    static let geocodingLocale = Locale(identifier: "en_US")

    static func place(from item: MKMapItem) -> Place? {
        guard let representations = item.addressRepresentations else { return nil }
        let countryName = representations.regionName
        let place = Place(countryCode: countryName.flatMap(countryCode(forEnglishName:)),
                          countryName: countryName,
                          cityName: representations.cityName)
        return place.countryName == nil && place.cityName == nil ? nil : place
    }

    /// ISO code for an English country name, such as "Moldova" → "MD".
    static func countryCode(forEnglishName name: String) -> String? {
        let target = RegionResolver.fold(name)
        return Locale.Region.isoRegions.first { region in
            geocodingLocale.localizedString(forRegionCode: region.identifier).map(RegionResolver.fold) == target
        }?.identifier
    }
}
