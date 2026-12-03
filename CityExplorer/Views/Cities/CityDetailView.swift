import SwiftUI

/// View 6 (FR-24, FR-25): one city's districts with explored share and area.
struct CityDetailView: View {
    @State var model: CityDetailViewModel
    let container: AppContainer
    @Environment(AppSettings.self) private var settings
    @State private var shareSubject: ShareSubject?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                DetailHeader(title: model.cityName) {
                    RoundIconButton(systemImage: "square.and.arrow.up", accessibilityLabel: "Share") { shareSubject = .city(model.cityName) }
                }
                Spacer(minLength: 110)
                headerCard
                districtsCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background { background }
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.load() }
        .sheet(item: $shareSubject) { subject in
            ShareCardView(model: container.makeShareCardViewModel(subject))
        }
    }

    /// The city's own fog and trail behind the cards.
    @ViewBuilder private var background: some View {
        if let focus = model.focus {
            FogCanvasView(snapshot: model.fogLayer.snapshot, region: focus)
                .overlay(Palette.stone.opacity(0.15))
                .ignoresSafeArea()
        } else {
            ScreenBackground()
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.isHomeCity ? String(localized: "\(model.countryName) · Home city") : model.countryName)
                    .outfit(13).foregroundStyle(Palette.oakMuted)
                Spacer()
                if let today = model.todayFraction {
                    Text("+\(Format.percentNumber(today))% today")
                        .outfit(13, weight: 500).foregroundStyle(Palette.oakFixed)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Palette.saffron.opacity(0.55)))
                }
            }
            HStack(alignment: .bottom) {
                if let fraction = model.fraction {
                    HeadlineNumber(text: Format.percentNumber(fraction), unit: "%", size: 72)
                } else {
                    HeadlineNumber(text: Format.count(model.tileCount), unit: String(localized: "tiles"), size: 64)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Format.areaText(model.exploredKm2, unit: settings.distanceUnit)).outfit(22, weight: 300).foregroundStyle(Palette.oak)
                    Text("\(Format.count(model.tileCount)) tiles").outfit(13).foregroundStyle(Palette.oakMuted)
                }
            }
        }
        .padding(20)
        .glass(.light, cornerRadius: 28)
        .accessibilityElement(children: .combine)
    }

    private var districtsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Districts").outfit(17, weight: 500).foregroundStyle(Palette.oak)
                Spacer()
                Text("Explored · area").outfit(13).foregroundStyle(Palette.oakMuted)
            }
            .padding(.bottom, 10)
            if model.districts.isEmpty {
                Text("District outlines aren't available for this city yet, so only the total is shown.")
                    .outfit(14).foregroundStyle(Palette.oakMuted).padding(.vertical, 8)
            }
            ForEach(Array(model.districts.enumerated()), id: \.element.id) { index, row in
                if index > 0 { GlassDivider() }
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).outfit(17).foregroundStyle(Palette.oak)
                        Text(Format.areaText(row.exploredKm2, unit: settings.distanceUnit)).outfit(12).foregroundStyle(Palette.oakMuted)
                    }
                    .frame(width: 92, alignment: .leading)
                    TickBar(fraction: model.barFraction(for: row), ticks: 34, color: index == 0 ? Palette.orange : Palette.oak)
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(Format.percentNumber(row.fraction, decimals: 0)).outfit(24, weight: 300)
                        Text("%").outfit(12)
                    }
                    .foregroundStyle(Palette.oak)
                    .frame(width: 56, alignment: .trailing)
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(20)
        .glass(.light, cornerRadius: 28)
    }
}
