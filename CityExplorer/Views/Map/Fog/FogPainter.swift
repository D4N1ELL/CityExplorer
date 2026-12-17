import CoreGraphics
import Foundation
import UIKit

/// Paints fog into a Core Graphics context whose user space is world map
/// points (MapKit overlay renderers already are). Shared by every renderer so
/// the map, theme previews and share card look identical.
///
/// Layers, per the spec's "Map and discovery":
/// 1. stone ground with contour lines (every fifth line bolder);
/// 2. a soft, feathered hole wherever tiles are revealed: drawn as overlapping
///    circles so no triangle grid is visible;
/// 3. two thin rings following each revealed area's edge.
enum FogPainter {
    /// Shared per-zoom drawing parameters (Flyweight's shared state: every
    /// revealed tile is drawn with the same radius, feather and line widths).
    struct TileStyle {
        let revealRadius: Double
        let featherPixels: CGFloat
        let pixel: CGFloat

        init(grid: TriangleGrid, zoomScale: CGFloat) {
            pixel = 1 / max(zoomScale, 1e-9)
            let side = grid.sideMercator / WorldPoint.metersPerPoint
            revealRadius = max(side * 0.8, Double(pixel) * 1.5)
            featherPixels = min(14, max(3, CGFloat(revealRadius) * zoomScale * 0.6))
        }
    }

    static func paint(_ snapshot: FogSnapshot, rect: WorldRect, zoomScale: CGFloat, in ctx: CGContext, drawRings: Bool = true) {
        let style = snapshot.style
        let tileStyle = TileStyle(grid: snapshot.grid, zoomScale: zoomScale)

        // 1. Ground.
        ctx.setFillColor(style.ground.cgColor)
        ctx.fill(rect.cgRect)

        // Contours.
        drawContours(snapshot, rect: rect, zoomScale: zoomScale, pixel: tileStyle.pixel, in: ctx)

        // 2. Reveal.
        let margin = tileStyle.revealRadius + Double(tileStyle.featherPixels * 2 + 12) * Double(tileStyle.pixel)
        let centres = merged(snapshot.index.centres(in: rect.insetBy(-margin)), cell: max(tileStyle.revealRadius * 0.5, 2 * Double(tileStyle.pixel)))
        guard !centres.isEmpty else { return }
        let circles = CGMutablePath()
        let r = tileStyle.revealRadius
        for c in centres {
            circles.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        ctx.setShadow(offset: .zero, blur: tileStyle.featherPixels, color: CGColor(gray: 0, alpha: 1))
        ctx.addPath(circles)
        ctx.fillPath()
        ctx.restoreGState()

        if let tint = style.revealTint {
            ctx.saveGState()
            ctx.addPath(circles)
            ctx.setFillColor(tint.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // 3. Edge rings: a thin band just outside the revealed shape and a
        // fainter one ~9 px further out. Each band is "circles grown by the
        // line width" minus "circles". Drawn in an offscreen bitmap because
        // MapKit's tile contexts ignore destination-out inside transparency
        // layers; no path union is needed, so it stays cheap.
        guard drawRings else { return }
        paintRings(centres, rect: rect, radius: r, pixel: Double(tileStyle.pixel), color: style.ring, in: ctx)
    }

    private static func paintRings(_ centres: [WorldPoint], rect: WorldRect, radius r: Double, pixel px: Double, color: UIColor, in ctx: CGContext) {
        let device = abs(ctx.userSpaceToDeviceSpaceTransform.a)
        let scale = min(max(device, 1e-9), 1_024 / rect.width)
        let width = Int(ceil(rect.width * scale)), height = Int(ceil(rect.height * scale))
        guard width > 0, height > 0,
              let off = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        // No flip: world y maps to bitmap y-up, which `draw(_:in:)` undoes in
        // the y-down contexts used by MapKit and UIKit.
        off.scaleBy(x: scale, y: scale)
        off.translateBy(x: -rect.x, y: -rect.y)

        func fill(_ radius: Double, _ fillColor: CGColor?, clear: Bool = false) {
            let path = CGMutablePath()
            for c in centres { path.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius)) }
            off.setBlendMode(clear ? .destinationOut : .normal)
            off.setFillColor(fillColor ?? CGColor(gray: 0, alpha: 1))
            off.addPath(path)
            off.fillPath()
        }
        let outer = r + 9 * px
        fill(outer + px, color.withAlphaComponent(0.14).cgColor)
        fill(outer, nil, clear: true)
        fill(r + px, color.withAlphaComponent(0.32).cgColor)
        fill(r, nil, clear: true)

        guard let image = off.makeImage() else { return }
        ctx.draw(image, in: rect.cgRect)
    }

    /// Keeps one centre per grid cell. Zoomed out, many tiles fall within a
    /// pixel or two; drawing each would cost time without changing the image.
    /// This bounds the work per map tile by its pixel size, not by how many
    /// tiles were discovered (NFR-01).
    private static func merged(_ centres: [WorldPoint], cell: Double) -> [WorldPoint] {
        guard centres.count > 64 else { return centres }
        var seen = Set<Int64>()
        seen.reserveCapacity(centres.count)
        return centres.filter { c in
            let key = (Int64(floor(c.x / cell)) << 32) ^ (Int64(floor(c.y / cell)) & 0xFFFF_FFFF)
            return seen.insert(key).inserted
        }
    }

    private static func drawRing(_ centres: [WorldPoint], radius: Double, width: Double, color: UIColor, in ctx: CGContext) {
        func circles(_ r: Double) -> CGPath {
            let path = CGMutablePath()
            for c in centres { path.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
            return path
        }
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(color.cgColor)
        ctx.addPath(circles(radius + width))
        ctx.fillPath()
        ctx.setBlendMode(.destinationOut)
        ctx.addPath(circles(radius))
        ctx.fillPath()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private static func drawContours(_ snapshot: FogSnapshot, rect: WorldRect, zoomScale: CGFloat, pixel: CGFloat, in ctx: CGContext) {
        let metersPerPixel = WorldPoint.metersPerPoint / Double(zoomScale)
        // Keep lines at least a few pixels apart when zoomed out.
        let density = max(1, pow(2, ceil(log2(max(metersPerPixel, 1e-6) / 3))))
        let spacing = 0.045 * density
        guard spacing < 1.5 else { return }

        let m = WorldPoint.metersPerPoint
        // Field y grows north; world y grows south. Sample in Mercator metres.
        let topLeft = WorldPoint(x: rect.x, y: rect.y).mercator
        let bottomRight = WorldPoint(x: rect.maxX, y: rect.maxY).mercator
        let step = Double(pixel) * 8 * m
        let segments = snapshot.contours.segments(minX: topLeft.x, minY: bottomRight.y, maxX: bottomRight.x, maxY: topLeft.y,
                                                  step: step, levelSpacing: spacing)
        guard !segments.isEmpty else { return }
        let minor = CGMutablePath(), major = CGMutablePath()
        for s in segments {
            let a = WorldPoint(MercatorPoint(x: s.a.x, y: s.a.y)), b = WorldPoint(MercatorPoint(x: s.b.x, y: s.b.y))
            let path = s.isMajor ? major : minor
            path.move(to: CGPoint(x: a.x, y: a.y))
            path.addLine(to: CGPoint(x: b.x, y: b.y))
        }
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setStrokeColor(snapshot.style.contour.withAlphaComponent(snapshot.style.minorAlpha).cgColor)
        ctx.setLineWidth(pixel)
        ctx.addPath(minor)
        ctx.strokePath()
        ctx.setStrokeColor(snapshot.style.contour.withAlphaComponent(snapshot.style.majorAlpha).cgColor)
        ctx.setLineWidth(pixel * 1.6)
        ctx.addPath(major)
        ctx.strokePath()
        ctx.restoreGState()
    }
}
