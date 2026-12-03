import SwiftUI

/// First launch shows onboarding and permissions; afterwards, the tabs.
struct RootView: View {
    let container: AppContainer
    @State private var showsPermissions = false

    var body: some View {
        Group {
            if container.settings.onboardingCompleted {
                MainTabView(container: container)
                    .transition(.opacity)
            } else if showsPermissions {
                PermissionsView(model: container.makePermissionsViewModel())
                    .transition(.move(edge: .trailing))
            } else {
                OnboardingView(model: container.makeOnboardingViewModel()) {
                    withAnimation(.smooth) { showsPermissions = true }
                }
            }
        }
        .animation(.smooth, value: container.settings.onboardingCompleted)
        #if DEBUG
        .task {
            if DebugSupport.arguments.contains("-startPermissions") { showsPermissions = true }
            await DebugSupport.prepare(container)
        }
        #endif
        .preferredColorScheme(.light)
        .tint(Palette.oak)
    }
}

/// The hub: four tabs in a frosted pill (NFR-12).
struct MainTabView: View {
    let container: AppContainer
    @State private var router = TabRouter()
    @State private var mapModel: MapViewModel
    @State private var citiesModel: CitiesViewModel
    @State private var statsModel: StatisticsViewModel
    @State private var settingsModel: SettingsViewModel

    init(container: AppContainer) {
        self.container = container
        _mapModel = State(initialValue: container.makeMapViewModel())
        _citiesModel = State(initialValue: container.makeCitiesViewModel())
        _statsModel = State(initialValue: container.makeStatisticsViewModel())
        _settingsModel = State(initialValue: container.makeSettingsViewModel())
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // All tabs stay alive so each keeps its scroll position and state.
            tab(.map) {
                MapScreen(model: mapModel, container: container)
            }
            tab(.cities) {
                NavigationStack(path: $router.citiesPath) {
                    CitiesView(model: citiesModel)
                        .navigationDestination(for: Route.self, destination: destination)
                }
            }
            tab(.stats) {
                NavigationStack(path: $router.statsPath) {
                    StatisticsView(model: statsModel, container: container)
                        .navigationDestination(for: Route.self, destination: destination)
                }
            }
            tab(.settings) {
                NavigationStack(path: $router.settingsPath) {
                    SettingsView(model: settingsModel)
                        .navigationDestination(for: Route.self, destination: destination)
                }
            }
            FloatingTabBar(selection: $router.selected)
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
        }
        .environment(router)
        .environment(container.settings)
        .onChange(of: container.settings.themeID) { mapModel.applyTheme() }
        .task {
            container.achievementMonitor.start()
            #if DEBUG
            if let tab = DebugSupport.startTab { router.selected = tab }
            if let (route, tab) = DebugSupport.startRoute { router.show(route, in: tab) }
            #endif
        }
    }

    private func tab<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        content()
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: tab == .map ? 64 : 72) }
            .opacity(router.selected == tab ? 1 : 0)
            .allowsHitTesting(router.selected == tab)
            .accessibilityHidden(router.selected != tab)
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .city(let name): CityDetailView(model: container.makeCityDetailViewModel(name), container: container)
        case .achievements: AchievementsView(model: container.makeAchievementsViewModel())
        case .mapThemes: MapThemesView(model: container.makeMapThemesViewModel())
        case .dataPrivacy: DataPrivacyView(model: container.makeDataPrivacyViewModel())
        }
    }
}

/// Frosted pill with text labels; the active tab is filled dark oak.
struct FloatingTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.snappy) { selection = tab }
                } label: {
                    Text(title(tab))
                        .outfit(16, weight: selection == tab ? 500 : 400, relativeTo: .body)
                        .foregroundStyle(selection == tab ? .white : Palette.oak)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background {
                            if selection == tab { Capsule().fill(Palette.oak) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(5)
        .glassCapsule(.light)
    }

    private func title(_ tab: AppTab) -> LocalizedStringKey {
        switch tab {
        case .map: "Map"
        case .cities: "Cities"
        case .stats: "Stats"
        case .settings: "Settings"
        }
    }
}
