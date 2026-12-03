import SwiftUI

/// The four glass surfaces from the spec.
enum GlassStyle {
    /// 34% white, 22 px blur, 1 px white border, soft oak shadow: cards, sheets, tab bar.
    case light
    /// 50% white, 16 px blur: small round buttons and pills on the map.
    case strong
    /// 62% oak, white text: at most one emphasis surface per screen.
    case darkOak
    /// 34% saffron: notices that need attention.
    case saffron
}

private struct GlassBackground<S: InsettableShape>: ViewModifier {
    let style: GlassStyle
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(tint)
                }
                .compositingGroup()
                .shadow(color: Palette.oak.opacity(style == .darkOak ? 0.18 : 0.08), radius: 18, y: 8)
            }
            .overlay {
                shape.strokeBorder(borderColor, lineWidth: 1)
            }
            .environment(\.colorScheme, style == .darkOak ? .dark : .light)
    }

    private var tint: Color {
        switch style {
        case .light: .white.opacity(0.34)
        case .strong: .white.opacity(0.5)
        case .darkOak: Palette.oak.opacity(0.62)
        case .saffron: Palette.saffron.opacity(0.34)
        }
    }

    private var borderColor: Color {
        switch style {
        case .darkOak: .white.opacity(0.12)
        case .saffron: .white.opacity(0.45)
        default: .white.opacity(0.7)
        }
    }
}

extension View {
    /// Frosted glass behind the view, clipped to a rounded rectangle.
    func glass(_ style: GlassStyle = .light, cornerRadius: CGFloat = 28) -> some View {
        modifier(GlassBackground(style: style, shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }

    /// Frosted glass behind the view, as a full pill or circle.
    func glassCapsule(_ style: GlassStyle = .strong) -> some View {
        modifier(GlassBackground(style: style, shape: Capsule(style: .continuous)))
    }
}

/// Foreground colour for text on a glass style.
extension GlassStyle {
    var primaryText: Color { self == .darkOak ? .white : Palette.oak }
    var secondaryText: Color { self == .darkOak ? .white.opacity(0.75) : Palette.oakMuted }
}
