import CoreGraphics
import Foundation

/// Invented topography for the fog: a smooth noise field whose iso-lines are
/// drawn as contour lines. Coordinates are Web Mercator metres, so the
/// pattern is fixed to the ground and never shifts when the map moves.
struct ContourField: Sendable {
    /// Size of the largest hills, in Mercator metres.
    var wavelength: Double = 1_900
    var seed: UInt32 = 0x5EED

    /// Height at a point, roughly in -1...1.
    func value(x: Double, y: Double) -> Double {
        var total = 0.0, amplitude = 1.0, frequency = 1 / wavelength, norm = 0.0
        for octave in 0..<3 {
            total += amplitude * noise(x * frequency, y * frequency, octave: UInt32(octave))
            norm += amplitude
            amplitude *= 0.45
            frequency *= 2.1
        }
        return total / norm
    }

    struct Segment {
        var a: CGPoint
        var b: CGPoint
        /// Every fifth level is drawn bolder.
        var isMajor: Bool
    }

    /// Contour segments over a rectangle, sampled on a grid aligned to
    /// multiples of `step` so neighbouring rectangles join seamlessly.
    ///
    /// - Parameters:
    ///   - minX...maxY: area in field units (Mercator metres).
    ///   - step: grid spacing in field units.
    ///   - levelSpacing: height difference between adjacent lines.
    func segments(minX: Double, minY: Double, maxX: Double, maxY: Double, step: Double, levelSpacing: Double) -> [Segment] {
        guard step > 0, levelSpacing > 0 else { return [] }
        let x0 = floor(minX / step) * step, y0 = floor(minY / step) * step
        let columns = Int(ceil((maxX - x0) / step)) + 1
        let rows = Int(ceil((maxY - y0) / step)) + 1
        guard columns > 1, rows > 1, columns * rows < 40_000 else { return [] }

        var grid = [Double](repeating: 0, count: columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                grid[r * columns + c] = value(x: x0 + Double(c) * step, y: y0 + Double(r) * step)
            }
        }

        var result: [Segment] = []
        for r in 0..<(rows - 1) {
            for c in 0..<(columns - 1) {
                let v = [grid[r * columns + c], grid[r * columns + c + 1], grid[(r + 1) * columns + c + 1], grid[(r + 1) * columns + c]]
                let p = [
                    CGPoint(x: x0 + Double(c) * step, y: y0 + Double(r) * step),
                    CGPoint(x: x0 + Double(c + 1) * step, y: y0 + Double(r) * step),
                    CGPoint(x: x0 + Double(c + 1) * step, y: y0 + Double(r + 1) * step),
                    CGPoint(x: x0 + Double(c) * step, y: y0 + Double(r + 1) * step),
                ]
                let low = Int(floor(v.min()! / levelSpacing)), high = Int(floor(v.max()! / levelSpacing))
                guard high > low else { continue }
                for level in (low + 1)...high {
                    let h = Double(level) * levelSpacing
                    var crossings: [CGPoint] = []
                    for edge in 0..<4 {
                        let a = v[edge], b = v[(edge + 1) % 4]
                        if (a < h) != (b < h) {
                            let t = (h - a) / (b - a)
                            let pa = p[edge], pb = p[(edge + 1) % 4]
                            crossings.append(CGPoint(x: pa.x + (pb.x - pa.x) * t, y: pa.y + (pb.y - pa.y) * t))
                        }
                    }
                    let major = level % 5 == 0
                    if crossings.count >= 2 { result.append(Segment(a: crossings[0], b: crossings[1], isMajor: major)) }
                    if crossings.count == 4 { result.append(Segment(a: crossings[2], b: crossings[3], isMajor: major)) }
                }
            }
        }
        return result
    }

    // MARK: Value noise

    private func noise(_ x: Double, _ y: Double, octave: UInt32) -> Double {
        let xi = floor(x), yi = floor(y)
        let tx = fade(x - xi), ty = fade(y - yi)
        let ix = Int64(xi), iy = Int64(yi)
        let a = lattice(ix, iy, octave), b = lattice(ix + 1, iy, octave)
        let c = lattice(ix, iy + 1, octave), d = lattice(ix + 1, iy + 1, octave)
        return lerp(lerp(a, b, tx), lerp(c, d, tx), ty)
    }

    private func lattice(_ x: Int64, _ y: Int64, _ octave: UInt32) -> Double {
        var h = UInt64(bitPattern: x &* 374_761_393) ^ UInt64(bitPattern: y &* 668_265_263) ^ UInt64(seed &+ octave &* 1_013)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h & 0xFFFF) / 32_767.5 - 1
    }

    private func fade(_ t: Double) -> Double { t * t * t * (t * (t * 6 - 15) + 10) }
    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
}
