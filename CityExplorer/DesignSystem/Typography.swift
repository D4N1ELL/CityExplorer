import SwiftUI
import UIKit

/// Outfit, the app's only typeface (design spec: "Outfit throughout").
///
/// The bundled file is a variable font (`Outfit-Variable.ttf`, weight axis 100–900),
/// so any weight from the spec — 200 for headline numbers, 300–400 for titles —
/// is set exactly through the `wght` axis instead of snapping to a named style.
enum Outfit {
    /// PostScript name of the variable font's default instance.
    static let postScriptName = "Outfit-Thin"

    /// OpenType tag 'wght' as the integer Core Text expects for a variation axis.
    private static let weightAxis = 0x7767_6874

    /// A UIFont at an exact Outfit weight (100–900). Falls back to the system font
    /// if the font failed to register, so text never disappears.
    static func uiFont(size: CGFloat, weight: CGFloat) -> UIFont {
        let clamped = min(max(weight, 100), 900)
        let descriptor = UIFontDescriptor(name: postScriptName, size: size)
            .addingAttributes([
                UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [weightAxis: clamped]
            ])
        let font = UIFont(descriptor: descriptor, size: size)
        guard font.fontName.hasPrefix("Outfit") else {
            return .systemFont(ofSize: size, weight: systemWeight(for: clamped))
        }
        return font
    }

    private static func systemWeight(for weight: CGFloat) -> UIFont.Weight {
        switch weight {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }
}

/// Applies Outfit at a design-spec size and weight, scaled with Dynamic Type (NFR-13).
private struct OutfitFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: CGFloat

    init(size: CGFloat, weight: CGFloat, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(Font(Outfit.uiFont(size: size, weight: weight)))
    }
}

extension View {
    /// Sets Outfit at `size` points (design px) and `weight` (100–900).
    /// `relativeTo` picks which Dynamic Type curve the size follows.
    func outfit(_ size: CGFloat, weight: CGFloat = 400, relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(OutfitFont(size: size, weight: weight, relativeTo: style))
    }
}

#Preview("Outfit scale") {
    VStack(alignment: .leading, spacing: 12) {
        Text("12.4%").outfit(76, weight: 200, relativeTo: .largeTitle)
        Text("Your city is hidden in fog").outfit(34, weight: 300, relativeTo: .title)
        Text("Two permissions to clear the fog").outfit(22, weight: 400, relativeTo: .title2)
        Text("Walk or cycle through a street and the fog lifts there for good.").outfit(15)
        Text("Tracking · also in background").outfit(13, weight: 500, relativeTo: .footnote)
    }
    .padding()
}
