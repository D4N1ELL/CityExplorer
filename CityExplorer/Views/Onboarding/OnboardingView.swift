import SwiftUI

/// View 1 (FR-01): page 1 of 3 over a partly discovered map.
struct OnboardingView: View {
    @State var model: OnboardingViewModel
    let onFinish: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .bottom) {
            // A sample revealed trail behind the card.
            GeometryReader { proxy in
                let theme: any MapThemeFactory = colorScheme == .dark ? NightThemeFactory() : StoneThemeFactory()
                let preview = FogSnapshot.preview(style: theme.makeFogStyle())
                FogCanvasView(snapshot: preview.0, region: rotatedRegion(preview.1, size: proxy.size))
            }
            .ignoresSafeArea()

            VStack {
                HStack {
                    HStack(spacing: 8) {
                        LogoMark()
                        Text(verbatim: "unfog").outfit(20, weight: 600).foregroundStyle(Palette.oak)
                    }
                    Spacer()
                    Button("Skip", action: onFinish)
                        .outfit(15, weight: 500)
                        .foregroundStyle(Palette.oak)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .glassCapsule(.strong)
                }
                .padding(.horizontal, 20)
                Spacer()
            }

            card
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageDots(count: model.pages.count, current: model.currentPage)
            TabView(selection: $model.currentPage) {
                ForEach(model.pages) { page in
                    VStack(alignment: .leading, spacing: 14) {
                        Text(page.title).outfit(36, weight: 300, relativeTo: .largeTitle).foregroundStyle(Palette.oak)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(page.body).outfit(16, relativeTo: .body).foregroundStyle(Palette.oakMuted)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(page.chips, id: \.text) { chip in
                                HStack(spacing: 8) {
                                    StatusDot(color: chip.isAccent ? Palette.orange : Palette.saffron)
                                    Text(chip.text).outfit(13, weight: 500)
                                }
                                .foregroundStyle(Palette.oak)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(Palette.paper.opacity(0.55)))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .tag(page.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 290)

            HStack(spacing: 10) {
                Button("Continue") { advance() }
                    .buttonStyle(PillButtonStyle(kind: .orange))
                RoundIconButton(systemImage: "chevron.right", fill: .oak, size: 54, accessibilityLabel: "Next page") { advance() }
            }
        }
        .padding(22)
        .glass(.light, cornerRadius: 34)
    }

    private func advance() {
        withAnimation(.smooth) {
            if model.advance() { onFinish() }
        }
    }

    /// Fit the sample trail diagonally like the design.
    private func rotatedRegion(_ region: WorldRect, size: CGSize) -> WorldRect {
        let aspect = size.width / max(size.height, 1)
        let height = region.width / aspect
        return WorldRect(x: region.x, y: region.y + region.height / 2 - height * 0.36, width: region.width, height: height)
    }
}

struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Palette.oak : Palette.oakMuted.opacity(0.3))
                    .frame(width: index == current ? 22 : 6, height: 6)
            }
        }
        .animation(.snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel(Text("Page \(current + 1) of \(count)"))
    }
}
