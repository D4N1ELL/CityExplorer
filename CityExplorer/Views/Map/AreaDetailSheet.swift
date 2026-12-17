import SwiftUI

/// View 4 (FR-20) and state screen 19 (name still loading offline, NFR-08).
struct AreaDetailSheet: View {
    @State var model: AreaDetailViewModel
    let container: AppContainer
    let onShowDistricts: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var shareSubject: ShareSubject?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule().fill(Palette.oakMuted.opacity(0.3)).frame(width: 40, height: 5).frame(maxWidth: .infinity)
            switch model.state {
            case .loading:
                header(title: nil, subtitle: nil)
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            case .loaded(let details):
                loaded(details)
            case .pending(let tiles, let km2, let first):
                pending(tiles: tiles, km2: km2, first: first)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .glass(.light, cornerRadius: 34)
        .padding(.horizontal, 4)
        .task { await model.load() }
        .sheet(item: $shareSubject) { subject in
            ShareCardView(model: container.makeShareCardViewModel(subject))
        }
    }

    private func header(title: String?, subtitle: String?) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                if let subtitle { Text(subtitle).outfit(14).foregroundStyle(Palette.oakMuted) } else { PlaceholderBar(width: 120) }
                if let title {
                    Text(title).outfit(30, weight: 400, relativeTo: .title).foregroundStyle(Palette.oak)
                } else {
                    PlaceholderBar(width: 180, height: 26)
                }
            }
            Spacer()
            RoundIconButton(systemImage: "xmark", size: 44, accessibilityLabel: "Close") { dismiss() }
        }
    }

    private func loaded(_ d: AreaDetailViewModel.Details) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header(title: d.title, subtitle: d.subtitle)
            HStack(alignment: .center, spacing: 20) {
                if let fraction = d.fraction {
                    HeadlineNumber(text: Format.percentNumber(fraction, decimals: fraction < 0.1 ? 1 : 0), unit: "%", size: 76)
                    VStack(alignment: .trailing, spacing: 6) {
                        TickBar(fraction: fraction, ticks: 44)
                        Text("explored").outfit(13).foregroundStyle(Palette.oakMuted)
                    }
                } else {
                    HeadlineNumber(text: Format.count(d.tileCount), unit: String(localized: "tiles"), size: 64)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                let area = Format.area(d.exploredKm2, unit: settings.distanceUnit)
                StatTile(label: "Explored area", value: area.value, unit: area.unit)
                StatTile(label: "Tiles discovered", value: Format.count(d.tileCount))
                StatTile(label: "First discovered", value: d.firstDiscovered.map(Format.day) ?? "—", valueSize: 22)
                StatTile(label: "Last visit", value: d.lastVisit.map { Format.relativeDay($0) } ?? "—", style: .saffron, valueSize: 22)
            }
            HStack(spacing: 10) {
                if let city = d.cityName {
                    Button("All \(city) districts") { onShowDistricts(city) }
                        .buttonStyle(PillButtonStyle(kind: .oak))
                    RoundIconButton(systemImage: "square.and.arrow.up", fill: .orange, size: 54, accessibilityLabel: "Share") {
                        shareSubject = .city(city)
                    }
                }
            }
        }
    }

    private func pending(tiles: Int, km2: Double, first: Date?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header(title: nil, subtitle: nil)
            HStack(spacing: 12) {
                ProgressView()
                Text("**Finding the place name…** You're offline; it will appear when you reconnect.")
                    .outfit(14).foregroundStyle(Palette.oak)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.faintBlue.opacity(0.55)))
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Explored here").outfit(13).foregroundStyle(Palette.oakMuted)
                    HeadlineNumber(text: Format.count(tiles), unit: String(localized: "tiles"), size: 60)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text("District share").outfit(13).foregroundStyle(Palette.oakMuted)
                    PlaceholderBar(width: 84, height: 16)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                StatTile(label: "Explored area", value: Format.area(km2, unit: settings.distanceUnit).value,
                         unit: Format.area(km2, unit: settings.distanceUnit).unit)
                VStack(alignment: .leading, spacing: 8) {
                    Text("City").outfit(13).foregroundStyle(Palette.oakMuted)
                    PlaceholderBar(height: 20)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(.light, cornerRadius: 22)
                StatTile(label: "First discovered", value: first.map { Format.relativeDay($0) } ?? "—", valueSize: 22)
                StatTile(label: "Saved", value: String(localized: "On this iPhone"), style: .saffron, valueSize: 22)
            }
            Button("District list after the name loads") {}
                .buttonStyle(PillButtonStyle(kind: .glass))
                .disabled(true)
                .opacity(0.6)
        }
    }
}
