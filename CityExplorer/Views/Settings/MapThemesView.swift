import SwiftUI

/// View 11 (FR-21): each theme changes fog, marker and palette together.
struct MapThemesView: View {
    @State var model: MapThemesViewModel

    var body: some View {
        ScreenScaffold {
            DetailHeader(title: String(localized: "Map themes"))
            Text("Each theme changes the fog, your position marker and the map colours together.")
                .outfit(15).foregroundStyle(Palette.oakMuted)
            ForEach(model.themes, id: \.id) { theme in
                ThemeCard(theme: theme, isSelected: theme.id == model.selectedID) {
                    withAnimation(.snappy) { model.select(theme.id) }
                }
            }
        }
    }
}

private struct ThemeCard: View {
    let theme: any MapThemeFactory
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 12) {
                let preview = FogSnapshot.preview(style: theme.makeFogStyle())
                FogCanvasView(snapshot: preview.0, region: preview.1)
                    .frame(height: 130)
                    .overlay { marker }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.name).outfit(19).foregroundStyle(Palette.oak)
                        Text(theme.subtitle).outfit(13).foregroundStyle(Palette.oakMuted)
                    }
                    Spacer()
                    HStack(spacing: -6) {
                        ForEach(Array(theme.makePalette().swatches.enumerated()), id: \.offset) { _, color in
                            Circle().fill(color).frame(width: 24, height: 24).overlay(Circle().strokeBorder(Palette.paper, lineWidth: 1.5))
                        }
                    }
                    ZStack {
                        Circle().fill(isSelected ? Palette.oak : Palette.paper.opacity(0.7)).frame(width: 40, height: 40)
                        if isSelected { Image(systemName: "checkmark").foregroundStyle(Palette.onOak) }
                    }
                    .padding(.leading, 10)
                }
            }
            .padding(12)
            .glass(.light, cornerRadius: 28)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Palette.oak, lineWidth: 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var marker: some View {
        let style = theme.makeMarkerStyle()
        return ZStack {
            Circle().fill(Color(uiColor: style.halo)).frame(width: 30, height: 30)
            Circle().fill(Color(uiColor: style.dot)).frame(width: 13, height: 13)
                .overlay(Circle().strokeBorder(Color(uiColor: style.border), lineWidth: 2.5))
        }
        .offset(x: 50, y: -20)
    }
}
