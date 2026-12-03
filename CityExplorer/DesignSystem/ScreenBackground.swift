import SwiftUI

/// Background for non-map screens: stone, faint contour lines and soft orange,
/// blue and saffron blurs behind the glass (spec: "Components").
struct ScreenBackground: View {
    var showsContours = true

    var body: some View {
        ZStack {
            Palette.stone
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                ZStack {
                    Circle().fill(Palette.orange.opacity(0.22)).frame(width: w * 0.9).position(x: w * 0.95, y: h * 0.02)
                    Circle().fill(Palette.faintBlue.opacity(0.45)).frame(width: w * 0.9).position(x: w * 0.0, y: h * 0.55)
                    Circle().fill(Palette.saffron.opacity(0.16)).frame(width: w * 0.8).position(x: w * 0.9, y: h * 0.95)
                }
                .blur(radius: 70)
            }
            if showsContours {
                ContourCanvas(lineOpacity: 0.09, wavelength: 900)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Static contour lines drawn in screen space (used behind screens and in previews).
struct ContourCanvas: View {
    var lineOpacity: Double = 0.2
    var wavelength: Double = 600
    var color: Color = Palette.oak
    var seed: UInt32 = 0x5EED

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let field = ContourField(wavelength: wavelength, seed: seed)
            let segments = field.segments(minX: 0, minY: 0, maxX: size.width, maxY: size.height, step: 8, levelSpacing: 0.09)
            var minor = Path(), major = Path()
            for s in segments {
                if s.isMajor {
                    major.move(to: s.a); major.addLine(to: s.b)
                } else {
                    minor.move(to: s.a); minor.addLine(to: s.b)
                }
            }
            context.stroke(minor, with: .color(color.opacity(lineOpacity)), lineWidth: 1)
            context.stroke(major, with: .color(color.opacity(lineOpacity * 1.5)), lineWidth: 1.6)
        }
        .allowsHitTesting(false)
    }
}

/// Standard screen scaffold: background, scrolling content with side margins,
/// and room for the floating tab bar.
struct ScreenScaffold<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background { ScreenBackground() }
        .toolbar(.hidden, for: .navigationBar)
    }
}
