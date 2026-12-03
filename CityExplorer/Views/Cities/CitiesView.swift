import SwiftUI

/// View 5 (FR-22, FR-23) and its empty state, screen 17.
struct CitiesView: View {
    @State var model: CitiesViewModel
    @Environment(TabRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var searching = false
    @State private var query = ""

    var body: some View {
        ScreenScaffold {
            ScreenTitle("Cities") {
                RoundIconButton(systemImage: "magnifyingglass", accessibilityLabel: "Search cities") {
                    withAnimation { searching.toggle() }
                }
            }
            if searching {
                TextField("Search cities", text: $query)
                    .outfit(16)
                    .padding(14)
                    .glass(.light, cornerRadius: 20)
            }
            HStack(spacing: 10) {
                SummaryTile(label: "Explored", value: Format.inflected("^[\(model.cityCount) city](inflect: true)"))
                SummaryTile(label: "Across", value: Format.inflected("^[\(model.countryCount) country](inflect: true)"))
            }
            if model.isEmpty {
                EmptyCitiesCard()
            } else {
                PillPicker(options: CitiesViewModel.Sort.allCases, selection: $model.sort) { sort in
                    switch sort {
                    case .mostRecent: .init(title: "Most recent")
                    case .mostExplored: .init(title: "Most explored")
                    case .alphabetical: .init(title: "A–Z")
                    }
                }
                ForEach(model.sections) { section in
                    let rows = section.rows.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
                    if !rows.isEmpty {
                        HStack {
                            Text(section.country).outfit(19, weight: 400).foregroundStyle(Palette.oak)
                            Spacer()
                            Text(Format.inflected("^[\(rows.count) city](inflect: true)"))
                                .outfit(13).foregroundStyle(Palette.oakMuted)
                        }
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)
                        ForEach(rows) { row in
                            NavigationLink(value: Route.city(row.name)) {
                                CityRowView(row: row, unit: settings.distanceUnit)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: router.selected) { _, tab in
            if tab == .cities { Task { await model.load() } }
        }
    }
}

private struct SummaryTile: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).outfit(13).foregroundStyle(Palette.oakMuted)
            Text(value).outfit(26, weight: 300).foregroundStyle(Palette.oak).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(.light, cornerRadius: 24)
        .accessibilityElement(children: .combine)
    }
}

private struct CityRowView: View {
    let row: CitiesViewModel.Row
    let unit: DistanceUnit

    var body: some View {
        HStack(spacing: 14) {
            CityThumbnail(outline: row.outline)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).outfit(18, weight: 400).foregroundStyle(Palette.oak)
                Text("Last visit · \(Format.lastVisit(row.lastVisit))").outfit(13).foregroundStyle(Palette.oakMuted)
            }
            Spacer()
            if let fraction = row.fraction {
                HeadlineNumber(text: Format.percentNumber(fraction), unit: "%", size: 34)
            } else {
                let area = Format.area(row.exploredKm2, unit: unit)
                HeadlineNumber(text: area.value, unit: area.unit, size: 30)
            }
        }
        .padding(12)
        .padding(.trailing, 6)
        .glass(.light, cornerRadius: 24)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows districts"))
    }
}

/// The city's explored shape inside faint contour rings.
struct CityThumbnail: View {
    let outline: [CGPoint]

    var body: some View {
        Canvas { context, size in
            let inset = size.width * 0.18
            for r in stride(from: 0.2, through: 0.5, by: 0.15) {
                let rect = CGRect(x: size.width * (0.5 - r), y: size.height * (0.5 - r), width: size.width * r * 2, height: size.height * r * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(Palette.oak.opacity(0.18)), lineWidth: 0.8)
            }
            guard outline.count >= 3 else {
                let dot = CGRect(x: size.width / 2 - 6, y: size.height / 2 - 6, width: 12, height: 12)
                context.fill(Path(ellipseIn: dot), with: .color(Palette.orange.opacity(0.7)))
                return
            }
            var path = Path()
            let points = outline.map { CGPoint(x: inset + $0.x * (size.width - 2 * inset), y: inset + $0.y * (size.height - 2 * inset)) }
            path.addLines(points)
            path.closeSubpath()
            context.fill(path, with: .color(Palette.orange.opacity(0.55)))
            context.stroke(path, with: .color(Palette.orange), lineWidth: 1.2)
        }
        .frame(width: 52, height: 52)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.paper.opacity(0.6)))
        .accessibilityHidden(true)
    }
}

private struct EmptyCitiesCard: View {
    @Environment(TabRouter.self) private var router

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                ForEach([0.35, 0.6, 0.85, 1.1], id: \.self) { scale in
                    Circle().stroke(Palette.oak.opacity(0.18), lineWidth: 1).frame(width: 130 * scale, height: 130 * scale)
                }
                Circle().fill(Palette.orange.opacity(0.25)).frame(width: 30)
                Circle().fill(Palette.orange).frame(width: 12)
            }
            .frame(height: 170)
            Text("No cities yet").outfit(24, weight: 400).foregroundStyle(Palette.oak)
            Text("Take a short walk. Your first city appears here as soon as its name is found, grouped by country.")
                .outfit(15).foregroundStyle(Palette.oakMuted).multilineTextAlignment(.center)
            Button("Open the map") { router.selected = .map }
                .buttonStyle(PillButtonStyle(kind: .oak))
            Button { router.show(.dataPrivacy, in: .settings) } label: {
                Label("Import past walks (GPX)", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(PillButtonStyle(kind: .glass, height: 48))
        }
        .padding(24)
        .glass(.light, cornerRadius: 32)
    }
}
