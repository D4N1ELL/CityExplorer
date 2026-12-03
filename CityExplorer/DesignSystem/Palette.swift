import SwiftUI
import UIKit

/// Colour tokens from the design spec ("Visual language").
enum Palette {
    static let stone = Color(hex: 0xECE8E1)
    static let discoveredGround = Color(hex: 0xF3F1EC)
    static let oak = Color(hex: 0x3A2A1F)
    static let oakMuted = Color(hex: 0x6B5646)
    static let pausedGrey = Color(hex: 0x9A8B7E)
    static let orange = Color(hex: 0xF28A2E)
    static let saffron = Color(hex: 0xF4C542)
    static let faintBlue = Color(hex: 0xB9CCDB)
    static let mutedBlue = Color(hex: 0x7F9AB0)
    static let alertRed = Color(hex: 0xA33A1A)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}
