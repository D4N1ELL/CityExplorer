import SwiftUI

/// View 10 (FR-08, FR-30).
struct SettingsView: View {
    @State var model: SettingsViewModel
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var settings = settings
        ScreenScaffold {
            ScreenTitle("Settings")
            trackingCard
            VStack(spacing: 0) {
                HStack {
                    Text("Distance units").outfit(17).foregroundStyle(Palette.oak)
                    Spacer()
                    PillPicker(options: DistanceUnit.allCases, selection: $settings.distanceUnit) { unit in
                        .init(title: unit == .metric ? "km" : "mi")
                    }
                }
                .padding(.vertical, 8)
                GlassDivider()
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    HStack {
                        Text("Language").outfit(17).foregroundStyle(Palette.oak)
                        Spacer()
                        Text(verbatim: "English · Română").outfit(15).foregroundStyle(Palette.oakMuted)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Opens iOS Settings to change the app language"))
            }
            .padding(.horizontal, 18).padding(.vertical, 6)
            .glass(.light, cornerRadius: 28)

            VStack(alignment: .leading, spacing: 0) {
                Text("Notifications").outfit(13).foregroundStyle(Palette.oakMuted).padding(.top, 10)
                toggleRow("New district or city", detail: "When you first walk into one", isOn: $settings.notifyNewRegions)
                GlassDivider()
                toggleRow("Achievements", detail: "When one unlocks", isOn: $settings.notifyAchievements)
                GlassDivider()
                toggleRow("Weekly summary", detail: "Sunday evening",
                          isOn: Binding(get: { settings.weeklySummary }, set: { model.setWeeklySummary($0) }))
            }
            .padding(.horizontal, 18).padding(.bottom, 6)
            .glass(.light, cornerRadius: 28)

            VStack(spacing: 0) {
                NavigationLink(value: Route.mapThemes) {
                    GlassRow(systemImage: "square.3.layers.3d", title: "Map themes") {
                        Text(settings.theme.name).outfit(15).foregroundStyle(Palette.oakMuted)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.oakMuted)
                    }
                }
                GlassDivider()
                NavigationLink(value: Route.dataPrivacy) {
                    GlassRow(systemImage: "lock", title: "Data and privacy") {
                        Text("On device").outfit(15).foregroundStyle(Palette.oakMuted)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.oakMuted)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18).padding(.vertical, 4)
            .glass(.light, cornerRadius: 28)
        }
        .task { await model.onAppear() }
    }

    private var trackingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tracking").outfit(19).foregroundStyle(Palette.oak)
                    HStack(spacing: 6) {
                        StatusDot(color: model.isRecording ? Palette.orange : Palette.pausedGrey)
                        Text(model.statusText).outfit(13).foregroundStyle(Palette.oakMuted)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer()
                Button { Task { await model.togglePause() } } label: {
                    Label(model.isRecording ? "Pause" : "Resume", systemImage: model.isRecording ? "pause" : "play")
                        .outfit(15, weight: 500)
                        .foregroundStyle(model.isRecording ? Palette.onOak : Palette.oakFixed)
                        .padding(.horizontal, 18).frame(height: 46)
                        .background(Capsule().fill(model.isRecording ? Palette.oak : Palette.orange))
                }
                .buttonStyle(.plain)
            }
            Text("Tracking mode").outfit(13).foregroundStyle(Palette.oakMuted)
            PillPicker(options: TrackingMode.allCases, selection: $model.mode) { mode in
                let title: LocalizedStringKey = switch mode {
                case .batterySaver: "Battery saver"
                case .balanced: "Balanced"
                case .precise: "Precise"
                }
                return .init(title: title, subtitle: LocalizedStringKey(SettingsViewModel.batteryEstimate(mode)))
            }
        }
        .padding(18)
        .glass(.light, cornerRadius: 28)
    }

    private func toggleRow(_ title: LocalizedStringKey, detail: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).outfit(17).foregroundStyle(Palette.oak)
                Text(detail).outfit(13).foregroundStyle(Palette.oakMuted)
            }
        }
        .toggleStyle(OakToggleStyle())
        .padding(.vertical, 10)
    }
}
