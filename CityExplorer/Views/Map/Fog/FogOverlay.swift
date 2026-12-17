import MapKit

/// One overlay covering the whole world; the renderer paints fog everywhere
/// except revealed areas.
final class FogOverlay: NSObject, MKOverlay {
    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    let boundingMapRect = MKMapRect.world
    func canReplaceMapContent() -> Bool { false }
}

/// MapKit implementation of `FogRendering` (Bridge implementor). MapKit calls
/// `draw` on background threads, one map tile at a time; it reads an
/// immutable `FogSnapshot`, so no locking is needed while drawing.
final class FogOverlayRenderer: MKOverlayRenderer, FogRendering, @unchecked Sendable {
    private let layer: FogLayer
    private let firstDrawLock = NSLock()
    private var hasDrawn = false
    /// Called once, on the main queue, after the first map tile of fog is drawn.
    var onFirstDraw: (@MainActor @Sendable () -> Void)?

    init(overlay: FogOverlay, layer: FogLayer) {
        self.layer = layer
        super.init(overlay: overlay)
        layer.attach(self)
    }

    deinit {
        layer.detach(self)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let rect = WorldRect(x: mapRect.origin.x, y: mapRect.origin.y, width: mapRect.size.width, height: mapRect.size.height)
        FogPainter.paint(layer.snapshot, rect: rect, zoomScale: zoomScale, in: context)
        let isFirst = firstDrawLock.withLock { () -> Bool in
            defer { hasDrawn = true }
            return !hasDrawn
        }
        if isFirst, let onFirstDraw {
            DispatchQueue.main.async { onFirstDraw() }
        }
    }

    func fogDidChange(in rect: WorldRect?) {
        DispatchQueue.main.async { [self] in
            if let rect {
                setNeedsDisplay(MKMapRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height))
            } else {
                setNeedsDisplay()
            }
        }
    }
}
