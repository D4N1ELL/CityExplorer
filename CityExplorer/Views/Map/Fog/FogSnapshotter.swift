import MapKit
import UIKit

/// Renders a still image of the fogged map: Apple's map under our fog. Used
/// for the share card's map snapshot (FR-29).
enum FogSnapshotter {
    @MainActor
    static func image(snapshot: FogSnapshot, region: WorldRect, size: CGSize) async -> UIImage? {
        // Match the region's aspect to the image so map and fog line up.
        let aspect = size.width / size.height
        var rect = region
        if rect.width / rect.height < aspect {
            let w = rect.height * aspect
            rect = WorldRect(x: rect.x - (w - rect.width) / 2, y: rect.y, width: w, height: rect.height)
        } else {
            let h = rect.width / aspect
            rect = WorldRect(x: rect.x, y: rect.y - (h - rect.height) / 2, width: rect.width, height: h)
        }

        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        options.size = size
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.traitCollection = UITraitCollection(userInterfaceStyle: snapshot.style.darkMap ? .dark : .light)

        let base = try? await MKMapSnapshotter(options: options).start().image
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            FogCanvasPainter.draw(snapshot: snapshot, region: rect, base: base, size: size, in: context.cgContext)
        }
    }
}
