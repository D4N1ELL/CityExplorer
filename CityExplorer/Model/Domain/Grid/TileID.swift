import Foundation

/// Identifies one triangle of the grid, packed into 63 bits of an `Int64`
/// so a stored tile costs 8 bytes plus its dates (Flyweight, NFR-18).
///
/// Layout: `column` (31 bits, offset) | `row` (31 bits, offset) | `pointsDown` (1 bit).
struct TileID: Hashable, Sendable, Comparable, Codable, CustomStringConvertible {
    let rawValue: Int64

    private static let axisBits: Int64 = 31
    private static let axisOffset: Int64 = 1 << 30
    private static let axisMask: Int64 = (1 << 31) - 1

    init(rawValue: Int64) {
        self.rawValue = rawValue
    }

    /// - Parameters:
    ///   - column: lattice coordinate along the horizontal basis vector.
    ///   - row: lattice coordinate along the 60° basis vector.
    ///   - pointsDown: each rhombic lattice cell splits into an up- and a down-pointing triangle.
    init(column: Int, row: Int, pointsDown: Bool) {
        let c = (Int64(column) + Self.axisOffset) & Self.axisMask
        let r = (Int64(row) + Self.axisOffset) & Self.axisMask
        rawValue = (c << (Self.axisBits + 1)) | (r << 1) | (pointsDown ? 1 : 0)
    }

    var column: Int { Int((rawValue >> (Self.axisBits + 1)) & Self.axisMask - Self.axisOffset) }
    var row: Int { Int((rawValue >> 1) & Self.axisMask - Self.axisOffset) }
    var pointsDown: Bool { rawValue & 1 == 1 }

    static func < (lhs: TileID, rhs: TileID) -> Bool { lhs.rawValue < rhs.rawValue }

    var description: String { "TileID(\(column), \(row), \(pointsDown ? "▽" : "△"))" }
}
