import SwiftUI

/// View 3 and state screens 13–16 (FR-04, FR-07, FR-17 to FR-19).
struct MapScreen: View {
    @State var model: MapViewModel
    let container: AppContainer
    @Environment(TabRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @State private var controller = FogMapController()
    @State private var areaSelection: AreaSelection?
    @State private var showsThemes = false
    @State private var showsSearch = false
    /// Covers the map until the fog has drawn once, so undiscovered streets
    /// never flash on screen at launch.
    @State private var fogReady = false

    var body: some View {
        ZStack {
            FogMapView(fogLayer: model.fogLayer, darkMap: theme.makeFogStyle().darkMap, marker: model.marker,
                       markerStyle: theme.makeMarkerStyle(), position: model.position, route: model.route,
                       savedRoutes: model.savedRoutes, savedRoutesVersion: model.savedRoutesVersion,
                       labels: model.districtLabels, controller: controller,
                       onTap: { coordinate in areaSelection = model.selection(at: coordinate) },
                       onLabelTap: { name in Task { areaSelection = await model.selection(forDistrict: name) } },
                       onFogReady: {
                           Task {
                               try? await Task.sleep(for: .milliseconds(350))
                               withAnimation(.easeOut(duration: 0.4)) { fogReady = true }
                           }
                       })
                .ignoresSafeArea()

            if !fogReady {
                ZStack {
                    Palette.stone
                    ContourCanvas(lineOpacity: 0.2, wavelength: 420)
                }
                .ignoresSafeArea()
                .transition(.opacity)
                .accessibilityHidden(true)
            }

            if model.isDimmed {
                Palette.stone.opacity(0.35).ignoresSafeArea().allowsHitTesting(false)
            }

            VStack(spacing: 10) {
                topBar
                if let banner = model.banner {
                    BannerView(banner: banner, onAction: { handleBannerAction(banner) })
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                HStack {
                    Spacer()
                    mapControls
                }
                statusCard
            }
            .padding(.horizontal, 16)
            .animation(.smooth, value: model.banner)
        }
        .onChange(of: settings.themeID) { model.applyTheme(theme) }
        .onChange(of: colorScheme) { model.applyTheme(theme) }
        .task {
            model.applyTheme(theme)
            await model.onAppear()
            controller.positionInitially(on: await model.initialCentre())
            #if DEBUG
            if let raw = DebugSupport.value(after: "-startArea") {
                let parts = raw.split(separator: ",").compactMap { Double($0) }
                if parts.count == 2 { areaSelection = AreaSelection(coordinate: Coordinate(latitude: parts[0], longitude: parts[1])) }
            }
            #endif
        }
        .onChange(of: model.position) { _, position in
            if let position { controller.positionInitially(on: position) }
        }
        .sheet(item: $areaSelection) { selection in
            AreaDetailSheet(model: container.makeAreaDetailViewModel(selection), container: container) { city in
                areaSelection = nil
                router.show(.city(city), in: .cities)
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(.clear)
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showsThemes) {
            NavigationStack { MapThemesView(model: container.makeMapThemesViewModel()) }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showsSearch) {
            PlaceSearchSheet(regions: container) { coordinate in
                showsSearch = false
                controller.center(on: coordinate, spanMeters: 2_500)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var theme: any MapThemeFactory { settings.mapTheme(isDark: colorScheme == .dark) }

    // MARK: Parts

    private var topBar: some View {
        HStack {
            HStack(spacing: 10) {
                LogoMark()
                Text(verbatim: "unfog").outfit(19, weight: 600)
                if let city = model.cityName {
                    Rectangle().fill(Palette.oak.opacity(0.2)).frame(width: 1, height: 20)
                    Text(city).outfit(17, weight: 400)
                }
            }
            .foregroundStyle(Palette.oak)
            .padding(.horizontal, 18)
            .frame(height: 52)
            .glass(.light, cornerRadius: 26)
            .accessibilityElement(children: .combine)
            Spacer()
            RoundIconButton(systemImage: "magnifyingglass", accessibilityLabel: "Search places") { showsSearch = true }
        }
        .padding(.top, 4)
    }

    private var mapControls: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                zoomButton("plus", label: "Zoom in") { controller.zoom(by: 0.5) }
                zoomButton("minus", label: "Zoom out") { controller.zoom(by: 2) }
            }
            .glassCapsule(.strong)
            RoundIconButton(systemImage: "location", accessibilityLabel: "Centre on my position") {
                if let position = model.position { controller.center(on: position) }
            }
            .disabled(model.position == nil)
            RoundIconButton(systemImage: "square.3.layers.3d", accessibilityLabel: "Map themes") { showsThemes = true }
        }
        .padding(.bottom, 8)
    }

    private func zoomButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(Palette.oak)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 8) {
                    StatusDot(color: toneColor)
                    Text(model.statusText).outfit(13, weight: 500)
                }
                Spacer()
                Text(model.statusDetail).outfit(13)
            }
            .foregroundStyle(model.statusTone == .alert ? Palette.alertRed : Palette.oak)
            .accessibilityElement(children: .combine)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("City revealed").outfit(13).foregroundStyle(Palette.oakMuted)
                    HeadlineNumber(text: Format.percentNumber(model.cityFraction), unit: "%", size: 58)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Today").outfit(13).foregroundStyle(Palette.oakMuted)
                    Text(model.todayText).outfit(24, weight: 300).foregroundStyle(Palette.oak)
                }
                .accessibilityElement(children: .combine)
            }

            HStack(spacing: 10) {
                primaryButton
                RoundIconButton(systemImage: "chevron.right", fill: .orange, size: 54, accessibilityLabel: "Open city") {
                    if let city = model.cityName { router.show(.city(city), in: .cities) } else { router.selected = .cities }
                }
            }
        }
        .padding(18)
        .glass(.light, cornerRadius: 30)
        .padding(.bottom, 6)
    }

    @ViewBuilder private var primaryButton: some View {
        switch model.primaryAction {
        case .pause:
            Button { Task { await model.performPrimaryAction() } } label: {
                Label("Pause tracking", systemImage: "pause")
            }
            .buttonStyle(PillButtonStyle(kind: .oak))
        case .resume:
            Button { Task { await model.performPrimaryAction() } } label: {
                Label("Resume tracking", systemImage: "play")
            }
            .buttonStyle(PillButtonStyle(kind: .orange))
        case .openSettings:
            Button { openSystemSettings() } label: {
                Label("Open iOS Settings", systemImage: "gearshape")
            }
            .buttonStyle(PillButtonStyle(kind: .oak))
        }
    }

    private var toneColor: Color {
        switch model.statusTone {
        case .active: Palette.orange
        case .stationary: Palette.saffron
        case .paused: Palette.pausedGrey
        case .alert: Palette.alertRed
        }
    }

    private func handleBannerAction(_ banner: MapViewModel.Banner) {
        switch banner {
        case .permissionDenied, .reducedAccuracy: openSystemSettings()
        case .clearedInBackground:
            if let position = model.position { areaSelection = model.selection(at: position) }
            model.dismissBackgroundBanner()
        default: break
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// The banner under the top bar, one per state (spec screens 3, 13–16).
struct BannerView: View {
    let banner: MapViewModel.Banner
    let onAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(style.primaryText)
            text
                .outfit(14)
                .foregroundStyle(style.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let action = actionTitle {
                Button(action: onAction) {
                    Text(action).outfit(14, weight: 500)
                        .foregroundStyle(style == .darkOak ? Palette.oakFixed : Palette.oak)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Capsule().fill(style == .darkOak ? Palette.saffron : Palette.paper.opacity(0.7)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .glass(style, cornerRadius: 22)
        .accessibilityElement(children: .combine)
    }

    private var style: GlassStyle {
        switch banner {
        case .permissionDenied: .darkOak
        case .reducedAccuracy, .clearedInBackground: .saffron
        default: .light
        }
    }

    private var symbol: String {
        switch banner {
        case .permissionDenied: "lock"
        case .paused: "pause"
        case .stationary: "battery.25"
        case .clearedInBackground: "figure.walk"
        case .reducedAccuracy: "exclamationmark.triangle"
        }
    }

    private var text: Text {
        switch banner {
        case .permissionDenied:
            Text("unfog can't see your location. Turn on location access to clear new streets.")
        case .paused:
            Text("**Tracking is paused.** Your map is kept; new streets won't clear until you resume.")
        case .stationary:
            Text("**You haven't moved for 5 min.** Accuracy is lowered until you start walking.")
        case .clearedInBackground(let tiles, let district):
            if let district {
                Text("**While the app was closed** you cleared \(tiles) tiles in \(district).")
            } else {
                Text("**While the app was closed** you cleared \(tiles) tiles.")
            }
        case .reducedAccuracy:
            Text("**Precise location is off.** Some streets may not clear.")
        }
    }

    private var actionTitle: LocalizedStringKey? {
        switch banner {
        case .permissionDenied: "Open Settings"
        case .reducedAccuracy: "Settings"
        case .clearedInBackground: "See area"
        default: nil
        }
    }
}

/// Search among discovered cities and districts, to jump the map there.
struct PlaceSearchSheet: View {
    let regions: any RegionRepository
    let onSelect: (Coordinate) -> Void
    @State private var query = ""
    @State private var places: [(name: String, detail: String, coordinate: Coordinate)] = []

    var body: some View {
        NavigationStack {
            List(filtered, id: \.name) { place in
                Button { onSelect(place.coordinate) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).outfit(17).foregroundStyle(Palette.oak)
                        Text(place.detail).outfit(13).foregroundStyle(Palette.oakMuted)
                    }
                }
            }
            .overlay {
                if places.isEmpty { ContentUnavailableView("No places yet", systemImage: "map", description: Text("Walk somewhere new and it will show here.")) }
            }
            .searchable(text: $query, prompt: "Cities and districts you've explored")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await load() }
    }

    private var filtered: [(name: String, detail: String, coordinate: Coordinate)] {
        query.isEmpty ? places : places.filter { $0.name.localizedStandardContains(query) || $0.detail.localizedStandardContains(query) }
    }

    private func load() async {
        guard let hierarchy = try? await regions.regionHierarchy() else { return }
        let grid = TriangleGrid.standard
        func centre(_ tiles: [Tile]) -> Coordinate? {
            guard let latest = tiles.max(by: { $0.lastVisitedAt < $1.lastVisitedAt }) else { return nil }
            return grid.centroidCoordinate(of: latest.id)
        }
        var result: [(String, String, Coordinate)] = []
        for city in hierarchy.countries.flatMap(\.cities) {
            if let c = centre(city.allTiles) { result.append((city.name, city.countryName, c)) }
            for district in city.districts {
                if let c = centre(district.tiles) { result.append((district.name, city.name, c)) }
            }
        }
        places = result.map { (name: $0.0, detail: $0.1, coordinate: $0.2) }
    }
}
