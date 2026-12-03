import SwiftUI
import UIKit

/// Colour tokens from the design spec ("Visual language"), with Dark Mode
/// variants (NFR-13). The dark palette keeps the warm, low-colour look:
/// near-black oak grounds, cream text, the same orange and saffron accents.
enum Palette {
    /// Screen background and undiscovered map. Dark: the Night theme's ground.
    static let stone = Color(light: 0xECE8E1, dark: 0x1E1813)
    static let discoveredGround = Color(light: 0xF3F1EC, dark: 0x2A231D)
    /// Primary text, active tab and primary buttons. Dark: cream.
    static let oak = Color(light: 0x3A2A1F, dark: 0xEFE6DC)
    static let oakMuted = Color(light: 0x6B5646, dark: 0xB8A898)
    /// Text and icons on an `oak` fill (white on dark oak; dark on cream).
    static let onOak = Color(light: 0xFFFFFF, dark: 0x1E1813)
    /// Dark oak in both modes: text on orange or saffron (the spec never puts
    /// white on orange) and the dark emphasis surface.
    static let oakFixed = Color(hex: 0x3A2A1F)
    /// Light veil for pills, icon tiles and glass tints.
    static let paper = Color(light: 0xFFFFFF, dark: 0x4A3D33)
    static let glassBorder = Color(light: UIColor(white: 1, alpha: 0.7), dark: UIColor(white: 1, alpha: 0.09))
    static let toggleKnobOff = Color(light: 0xFFFFFF, dark: 0xCFC3B6)
    static let pausedGrey = Color(hex: 0x9A8B7E)
    static let orange = Color(hex: 0xF28A2E)
    static let saffron = Color(hex: 0xF4C542)
    static let faintBlue = Color(light: 0xB9CCDB, dark: 0x34414E)
    static let mutedBlue = Color(hex: 0x7F9AB0)
    static let alertRed = Color(light: 0xA33A1A, dark: 0xE2775B)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// A colour that follows Light and Dark Mode.
    init(light: UInt32, dark: UInt32) {
        self.init(light: UIColor(hex: light), dark: UIColor(hex: dark))
    }

    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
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
