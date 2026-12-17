import SwiftUI
import UIKit

/// SwiftUI Canvas implementation of the fog (the Bridge's second
/// implementor): theme previews and the share card draw the same fog as the
/// map, without MapKit.
struct FogCanvasView: View {
    let snapshot: FogSnapshot
    /// Area of the world to show, in map points.
    let region: WorldRect
    /// What shows through revealed areas; drawn streets when `nil`.
    var base: UIImage?

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                FogCanvasPainter.draw(snapshot: snapshot, region: region, base: base, size: size, in: cg)
            }
        }
        .accessibilityHidden(true)
    }
}

enum FogCanvasPainter {
    /// Draws base + fog for `region` scaled to fill `size` (aspect-fill).
    static func draw(snapshot: FogSnapshot, region: WorldRect, base: UIImage?, size: CGSize, in cg: CGContext) {
        let scale = max(size.width / region.width, size.height / region.height)
        let visible = WorldRect(x: region.x + (region.width - size.width / scale) / 2,
                                y: region.y + (region.height - size.height / scale) / 2,
                                width: size.width / scale, height: size.height / scale)

        // Base: snapshot image, or the discovered-ground colour with drawn streets.
        if let base {
            UIGraphicsPushContext(cg)
            base.draw(in: CGRect(origin: .zero, size: size))
            UIGraphicsPopContext()
        } else {
            let darkBase = snapshot.style.darkMap
            cg.setFillColor((darkBase ? UIColor(hex: 0x2A231D) : UIColor(hex: 0xF3F1EC)).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            drawStreets(in: cg, size: size, color: darkBase ? UIColor(hex: 0x6B5646) : .white)
        }

        // Fog in its own layer so clearing it reveals the base.
        cg.saveGState()
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: -visible.x, y: -visible.y)
        FogPainter.paint(snapshot, rect: visible, zoomScale: scale, in: cg)
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// A loose street grid for previews where no real map is available.
    private static func drawStreets(in cg: CGContext, size: CGSize, color: UIColor) {
        var generator = SplitMix(seed: 7)
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineCap(.round)
        for i in 0..<22 {
            let horizontal = i % 2 == 0
            let t = generator.next() * (horizontal ? size.height : size.width)
            let tilt = (generator.next() - 0.5) * 0.6 * (horizontal ? size.height : size.width)
            cg.setLineWidth(i % 5 == 0 ? 7 : 3.5)
            if horizontal {
                cg.move(to: CGPoint(x: 0, y: t))
                cg.addLine(to: CGPoint(x: size.width, y: t + tilt))
            } else {
                cg.move(to: CGPoint(x: t, y: 0))
                cg.addLine(to: CGPoint(x: t + tilt, y: size.height))
            }
            cg.strokePath()
        }
        cg.restoreGState()
    }

    private struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> CGFloat {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return CGFloat((z ^ (z >> 31)) % 10_000) / 10_000
        }
    }
}

extension FogSnapshot {
    /// A sample snapshot with a winding trail revealed, for theme previews.
    static func preview(style: FogStyle, grid: TriangleGrid = .standard) -> (FogSnapshot, WorldRect) {
        let centre = Coordinate(latitude: 47.0245, longitude: 28.8323)
        var index = TileIndex()
        let steps = 70
        for i in 0..<steps {
            let t = Double(i) / Double(steps)
            let lat = centre.latitude + 0.004 * sin(t * .pi * 1.4) - 0.001
            let lon = centre.longitude - 0.006 + 0.012 * t
            for tile in grid.tiles(within: 45, of: Coordinate(latitude: lat, longitude: lon)) {
                _ = index.insert(tile, grid: grid)
            }
        }
        let c = WorldPoint(MercatorPoint(centre))
        let snapshot = FogSnapshot(index: index, style: style, grid: grid, contours: ContourField())
        return (snapshot, WorldRect(x: c.x - 6_500, y: c.y - 3_200, width: 13_000, height: 6_400))
    }
}
