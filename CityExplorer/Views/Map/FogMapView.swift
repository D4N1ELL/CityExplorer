import MapKit
import SwiftUI

/// What the position marker shows, per tracker state (spec: marker table).
enum MarkerAppearance: Equatable {
    case moving
    case stationary
    case paused
    case hidden
}

/// A labelled district pill on the map, e.g. "Botanica · 4%".
struct MapDistrictLabel: Equatable, Identifiable {
    var id: String
    var text: String
    var coordinate: Coordinate
}

/// Lets SwiftUI buttons move the map camera.
@MainActor
final class FogMapController {
    fileprivate weak var mapView: MKMapView?
    fileprivate var hasPositionedCamera = false

    func zoom(by factor: Double) {
        guard let mapView else { return }
        var region = mapView.region
        region.span.latitudeDelta = min(max(region.span.latitudeDelta * factor, 0.002), 60)
        region.span.longitudeDelta = min(max(region.span.longitudeDelta * factor, 0.002), 60)
        mapView.setRegion(region, animated: true)
    }

    func center(on coordinate: Coordinate, spanMeters: Double? = nil) {
        guard let mapView else { return }
        let center = CLLocationAdapter.clCoordinate(from: coordinate)
        if let spanMeters {
            mapView.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: spanMeters, longitudinalMeters: spanMeters), animated: true)
        } else {
            mapView.setCenter(center, animated: true)
        }
        hasPositionedCamera = true
    }

    /// Positions the camera once, at launch.
    func positionInitially(on coordinate: Coordinate) {
        guard !hasPositionedCamera, let mapView else { return }
        hasPositionedCamera = true
        mapView.setRegion(MKCoordinateRegion(center: CLLocationAdapter.clCoordinate(from: coordinate),
                                             latitudinalMeters: 2_500, longitudinalMeters: 2_500), animated: false)
    }
}

/// The fogged map (FR-17, FR-18): Apple's muted street map with the fog
/// overlay above everything, including street labels, so undiscovered streets
/// stay hidden.
struct FogMapView: UIViewRepresentable {
    let fogLayer: FogLayer
    let darkMap: Bool
    let marker: MarkerAppearance
    let markerStyle: MarkerStyle
    let position: Coordinate?
    let route: [Coordinate]
    var savedRoutes: [[Coordinate]] = []
    var savedRoutesVersion = 0
    let labels: [MapDistrictLabel]
    let controller: FogMapController
    var onTap: (Coordinate) -> Void = { _ in }
    var onLabelTap: (String) -> Void = { _ in }
    /// The fog has drawn for the first time; the map is safe to show.
    var onFogReady: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(fogLayer: fogLayer) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration
        map.showsCompass = false
        map.showsScale = false
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.delegate = context.coordinator
        // Start at city scale: rendering the whole world first would make
        // MapKit queue city tiles behind a costly world-zoom fog tile.
        map.setRegion(MKCoordinateRegion(center: CLLocationAdapter.clCoordinate(from: MapViewModel.fallbackCentre),
                                         latitudinalMeters: 2_500, longitudinalMeters: 2_500), animated: false)
        map.addOverlay(context.coordinator.fogOverlay, level: .aboveLabels)
        map.accessibilityLabel = String(localized: "Map with fog over undiscovered areas")

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)

        controller.mapView = map
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        controller.mapView = map
        map.overrideUserInterfaceStyle = darkMap ? .dark : .light
        coordinator.updateSavedRoutes(savedRoutes, version: savedRoutesVersion, on: map)
        coordinator.updateRoute(route, on: map)
        coordinator.updateMarker(position: position, appearance: marker, style: markerStyle, on: map)
        coordinator.updateLabels(labels, on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        let fogOverlay = FogOverlay()
        let fogLayer: FogLayer
        var parent: FogMapView?
        private var routeOverlay: MKPolyline?
        private var routeCount = -1
        private var savedOverlay: MKMultiPolyline?
        private var savedVersion = -1
        private let positionAnnotation = PositionAnnotation()
        private var labelAnnotations: [String: DistrictLabelAnnotation] = [:]

        init(fogLayer: FogLayer) {
            self.fogLayer = fogLayer
        }

        /// All stored walks as one overlay, so thousands of walks stay one draw.
        func updateSavedRoutes(_ routes: [[Coordinate]], version: Int, on map: MKMapView) {
            guard version != savedVersion else { return }
            savedVersion = version
            if let savedOverlay { map.removeOverlay(savedOverlay) }
            let lines = routes.map { MKPolyline(coordinates: $0.map(CLLocationAdapter.clCoordinate(from:)), count: $0.count) }
            guard !lines.isEmpty else {
                savedOverlay = nil
                return
            }
            let multi = MKMultiPolyline(lines)
            savedOverlay = multi
            map.addOverlay(multi, level: .aboveLabels)
        }

        func updateRoute(_ route: [Coordinate], on map: MKMapView) {
            guard route.count != routeCount else { return }
            routeCount = route.count
            if let routeOverlay { map.removeOverlay(routeOverlay) }
            guard route.count > 1 else {
                routeOverlay = nil
                return
            }
            let polyline = MKPolyline(coordinates: route.map(CLLocationAdapter.clCoordinate(from:)), count: route.count)
            routeOverlay = polyline
            map.addOverlay(polyline, level: .aboveLabels)
        }

        func updateMarker(position: Coordinate?, appearance: MarkerAppearance, style: MarkerStyle, on map: MKMapView) {
            let isShown = map.annotations.contains { $0 === positionAnnotation }
            guard let position, appearance != .hidden else {
                if isShown { map.removeAnnotation(positionAnnotation) }
                return
            }
            positionAnnotation.coordinate = CLLocationAdapter.clCoordinate(from: position)
            positionAnnotation.appearance = appearance
            positionAnnotation.style = style
            if isShown {
                (map.view(for: positionAnnotation) as? PositionMarkerView)?.configure(appearance: appearance, style: style)
            } else {
                map.addAnnotation(positionAnnotation)
            }
        }

        func updateLabels(_ labels: [MapDistrictLabel], on map: MKMapView) {
            let wanted = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0) })
            for (id, annotation) in labelAnnotations where wanted[id] == nil {
                map.removeAnnotation(annotation)
                labelAnnotations[id] = nil
            }
            for label in labels {
                if let existing = labelAnnotations[label.id] {
                    if existing.text != label.text {
                        existing.text = label.text
                        (map.view(for: existing) as? DistrictLabelView)?.configure(text: label.text)
                    }
                } else {
                    let annotation = DistrictLabelAnnotation(id: label.id, text: label.text,
                                                             coordinate: CLLocationAdapter.clCoordinate(from: label.coordinate))
                    labelAnnotations[label.id] = annotation
                    map.addAnnotation(annotation)
                }
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: map)
            parent?.onTap(CLLocationAdapter.coordinate(from: map.convert(point, toCoordinateFrom: map)))
        }

        // Taps on annotations go to the annotation, not the map.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            !(touch.view is MKAnnotationView || touch.view?.superview is MKAnnotationView)
        }

        // MARK: MKMapViewDelegate

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let fog = overlay as? FogOverlay {
                let renderer = FogOverlayRenderer(overlay: fog, layer: fogLayer)
                renderer.onFirstDraw = { [weak self] in self?.parent?.onFogReady() }
                return renderer
            }
            if let line = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: line)
                Self.styleRoute(renderer)
                return renderer
            }
            if let lines = overlay as? MKMultiPolyline {
                let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
                Self.styleRoute(renderer)
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        /// The spec's route: a dotted orange line.
        private static func styleRoute(_ renderer: MKOverlayPathRenderer) {
            renderer.strokeColor = UIColor(hex: 0xF28A2E)
            renderer.lineWidth = 3
            renderer.lineCap = .round
            renderer.lineDashPattern = [0.1, 7]
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let position = annotation as? PositionAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: PositionMarkerView.reuseID) as? PositionMarkerView
                    ?? PositionMarkerView(annotation: position, reuseIdentifier: PositionMarkerView.reuseID)
                view.annotation = position
                view.configure(appearance: position.appearance, style: position.style)
                return view
            }
            if let label = annotation as? DistrictLabelAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: DistrictLabelView.reuseID) as? DistrictLabelView
                    ?? DistrictLabelView(annotation: label, reuseIdentifier: DistrictLabelView.reuseID)
                view.annotation = label
                view.configure(text: label.text)
                return view
            }
            return nil
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: any MKAnnotation) {
            if let label = annotation as? DistrictLabelAnnotation {
                parent?.onLabelTap(label.id)
            }
            mapView.deselectAnnotation(annotation, animated: false)
        }
    }
}

// MARK: Annotations

final class PositionAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    var appearance: MarkerAppearance = .moving
    var style = StoneThemeFactory().makeMarkerStyle()
}

final class DistrictLabelAnnotation: NSObject, MKAnnotation {
    let id: String
    var text: String
    let coordinate: CLLocationCoordinate2D

    init(id: String, text: String, coordinate: CLLocationCoordinate2D) {
        self.id = id
        self.text = text
        self.coordinate = coordinate
    }
}

/// Orange dot with white border and halo; dashed ring when stationary; grey
/// when paused (spec: position marker table).
final class PositionMarkerView: MKAnnotationView {
    static let reuseID = "position"
    private let halo = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let dot = CAShapeLayer()

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        let center = CGPoint(x: 32, y: 32)
        halo.path = UIBezierPath(arcCenter: center, radius: 17, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        ring.path = UIBezierPath(arcCenter: center, radius: 30, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        ring.fillColor = UIColor(hex: 0xF28A2E, alpha: 0.12).cgColor
        ring.lineWidth = 1.2
        ring.lineDashPattern = [3, 3]
        dot.path = UIBezierPath(arcCenter: center, radius: 7, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        dot.lineWidth = 2.5
        [ring, halo, dot].forEach(layer.addSublayer)
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Your position")
        displayPriority = .required
        zPriority = .max
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(appearance: MarkerAppearance, style: MarkerStyle) {
        let paused = appearance == .paused
        dot.fillColor = (paused ? style.paused : style.dot).cgColor
        dot.strokeColor = style.border.cgColor
        halo.fillColor = (paused ? style.paused.withAlphaComponent(0.15) : style.halo).cgColor
        ring.isHidden = appearance != .stationary
        ring.strokeColor = style.dot.cgColor
    }
}

/// A light glass pill with a district name and percentage.
final class DistrictLabelView: MKAnnotationView {
    static let reuseID = "district"
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let label = UILabel()

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        blur.clipsToBounds = true
        blur.layer.borderWidth = 1
        blur.contentView.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x4A3D33, alpha: 0.35) : UIColor(white: 1, alpha: 0.35) }
        label.font = Outfit.uiFont(size: 13, weight: 500)
        label.textColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xEFE6DC) : UIColor(hex: 0x3A2A1F) }
        addSubview(blur)
        blur.contentView.addSubview(label)
        displayPriority = .defaultHigh
        collisionMode = .rectangle
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(text: String) {
        label.text = text
        blur.layer.borderColor = (traitCollection.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 1, alpha: 0.7)).cgColor
        accessibilityLabel = text
        isAccessibilityElement = true
        accessibilityTraits = .button
        label.sizeToFit()
        let size = CGSize(width: label.bounds.width + 24, height: 28)
        frame.size = size
        blur.frame = CGRect(origin: .zero, size: size)
        blur.layer.cornerRadius = size.height / 2
        label.frame = CGRect(x: 12, y: (size.height - label.bounds.height) / 2, width: label.bounds.width, height: label.bounds.height)
    }
}
