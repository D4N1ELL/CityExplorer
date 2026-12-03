import SwiftUI
import UIKit

/// How the fog is painted.
struct FogStyle: Sendable, Equatable {
    var ground: UIColor
    var contour: UIColor
    var minorAlpha: CGFloat = 0.20
    var majorAlpha: CGFloat = 0.30
    var ring: UIColor
    /// Optional wash over revealed streets, so they match the theme.
    var revealTint: UIColor?
    /// Use the dark Apple map under the fog (Night).
    var darkMap = false
}

/// How the position marker looks.
struct MarkerStyle: Sendable, Equatable {
    var dot: UIColor
    var border: UIColor
    var halo: UIColor
    var paused: UIColor
}

/// Swatches shown on the theme card.
struct ThemePalette: Sendable {
    var swatches: [Color]
}

/// Produces a matching family of fog, marker and palette (Abstract Factory,
/// FR-21, NFR-16). A new theme is one new factory type.
protocol MapThemeFactory: Sendable {
    var id: String { get }
    var name: LocalizedStringKey { get }
    var subtitle: LocalizedStringKey { get }
    func makeFogStyle() -> FogStyle
    func makeMarkerStyle() -> MarkerStyle
    func makePalette() -> ThemePalette
}

struct StoneThemeFactory: MapThemeFactory {
    let id = "stone"
    var name: LocalizedStringKey { "Stone" }
    var subtitle: LocalizedStringKey { "Default · Night in Dark Mode" }

    func makeFogStyle() -> FogStyle {
        FogStyle(ground: UIColor(hex: 0xECE8E1), contour: UIColor(hex: 0x3A2A1F), ring: UIColor(hex: 0x3A2A1F))
    }

    func makeMarkerStyle() -> MarkerStyle {
        MarkerStyle(dot: UIColor(hex: 0xF28A2E), border: .white, halo: UIColor(hex: 0xF28A2E, alpha: 0.22), paused: UIColor(hex: 0x9A8B7E))
    }

    func makePalette() -> ThemePalette {
        ThemePalette(swatches: [Palette.stone, Palette.oak, Palette.orange, Palette.saffron, Palette.faintBlue])
    }
}

struct ParchmentThemeFactory: MapThemeFactory {
    let id = "parchment"
    var name: LocalizedStringKey { "Parchment" }
    var subtitle: LocalizedStringKey { "Old-map paper, ink fog" }

    func makeFogStyle() -> FogStyle {
        FogStyle(ground: UIColor(hex: 0xDCC59A), contour: UIColor(hex: 0x5A3A22), minorAlpha: 0.28, majorAlpha: 0.4,
                 ring: UIColor(hex: 0x5A3A22), revealTint: UIColor(hex: 0xF2E3C2, alpha: 0.35))
    }

    func makeMarkerStyle() -> MarkerStyle {
        MarkerStyle(dot: UIColor(hex: 0x8E3B12), border: UIColor(hex: 0xF4E9D2), halo: UIColor(hex: 0x8E3B12, alpha: 0.2), paused: UIColor(hex: 0x9A8B7E))
    }

    func makePalette() -> ThemePalette {
        ThemePalette(swatches: [Color(hex: 0xEFE3C8), Color(hex: 0x5A3A22), Color(hex: 0x8E3B12), Color(hex: 0xC9A15A), Color(hex: 0xC8C4A6)])
    }
}

struct NightThemeFactory: MapThemeFactory {
    let id = "night"
    var name: LocalizedStringKey { "Night" }
    var subtitle: LocalizedStringKey { "Dark mode · glowing paths" }

    func makeFogStyle() -> FogStyle {
        FogStyle(ground: UIColor(hex: 0x1E1813), contour: UIColor(hex: 0xC9A15A), minorAlpha: 0.22, majorAlpha: 0.34,
                 ring: UIColor(hex: 0xF4C542), revealTint: UIColor(hex: 0xF4C542, alpha: 0.10), darkMap: true)
    }

    func makeMarkerStyle() -> MarkerStyle {
        MarkerStyle(dot: UIColor(hex: 0xF4C542), border: UIColor(hex: 0x1E1813), halo: UIColor(hex: 0xF4C542, alpha: 0.25), paused: UIColor(hex: 0x6B5646))
    }

    func makePalette() -> ThemePalette {
        ThemePalette(swatches: [Color(hex: 0x1E1813), Color(hex: 0x4A3A2E), Palette.saffron, Palette.orange, Color(hex: 0x3D4A5A)])
    }
}

enum MapThemes {
    static let all: [any MapThemeFactory] = [StoneThemeFactory(), ParchmentThemeFactory(), NightThemeFactory()]

    static func factory(id: String) -> any MapThemeFactory {
        all.first { $0.id == id } ?? StoneThemeFactory()
    }
}
