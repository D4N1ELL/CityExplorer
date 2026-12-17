import Charts
import SwiftUI

/// View 7 (FR-26, FR-27) and its empty state, screen 18.
struct StatisticsView: View {
    @State var model: StatisticsViewModel
    let container: AppContainer
    @Environment(TabRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var shareSubject: ShareSubject?

    var body: some View {
        ScreenScaffold {
            ScreenTitle("Statistics") {
                if !model.isEmpty {
                    RoundIconButton(systemImage: "square.and.arrow.up", accessibilityLabel: "Share") { shareSubject = .overall }
                }
            }
            HStack(spacing: 10) {
                tilesCard
                streakCard
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                let area = Format.area(model.exploredKm2, unit: settings.distanceUnit)
                StatTile(label: "Explored", value: area.value, unit: area.unit)
                StatTile(label: "Cities", value: "\(model.cityCount)")
                StatTile(label: "Countries", value: "\(model.countryCount)")
            }
            weeklyChart
            achievementsRow
        }
        .task {
            await model.load()
            #if DEBUG
            if DebugSupport.arguments.contains("-startShare") { shareSubject = .overall }
            #endif
        }
        .refreshable { await model.load() }
        .onChange(of: router.selected) { _, tab in
            if tab == .stats { Task { await model.load() } }
        }
        .sheet(item: $shareSubject) { subject in
            ShareCardView(model: container.makeShareCardViewModel(subject))
        }
    }

    private var tilesCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Tiles discovered").outfit(14).foregroundStyle(Palette.oakMuted)
            HeadlineNumber(text: Format.count(model.tileCount), size: 56)
            Text(model.isEmpty ? "your first walk counts" : "all time").outfit(13).foregroundStyle(Palette.oakMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(18)
        .glass(.light, cornerRadius: 28)
        .accessibilityElement(children: .combine)
    }

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Daily streak").outfit(14).foregroundStyle(.white.opacity(0.8))
            HStack(alignment: .top, spacing: 4) {
                Text("\(model.streak)").outfit(52, weight: 200).monospacedDigit()
                Text("days").outfit(13).padding(.top, 8)
            }
            .foregroundStyle(.white)
            HStack(spacing: 4) {
                ForEach(Array(model.lastSevenDays.enumerated()), id: \.offset) { _, active in
                    Capsule().fill(active ? Palette.saffron : .white.opacity(0.25)).frame(height: 7)
                }
            }
        }
        .frame(width: 140, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
        .glass(.darkOak, cornerRadius: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Daily streak: \(model.streak) days"))
    }

    private var weeklyChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tiles per week").outfit(17, weight: 500).foregroundStyle(Palette.oak)
                Spacer()
                Text("Last 8 weeks").outfit(13).foregroundStyle(Palette.oakMuted)
            }
            if model.isEmpty {
                emptyChart
            } else {
                Chart(model.weeks) { week in
                    BarMark(x: .value("Week", week.label), y: .value("Tiles", week.count), width: .ratio(0.62))
                        .foregroundStyle(week.isCurrent ? Palette.orange : week.isBest ? Palette.oak.opacity(0.8) : Palette.oakMuted.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .annotation(position: .top, spacing: 4) {
                            if week.isCurrent || week.isBest {
                                Text(Format.count(week.count)).outfit(12).foregroundStyle(Palette.oakMuted)
                            }
                        }
                    RuleMark(y: .value("Baseline", 0))
                        .foregroundStyle(Palette.mutedBlue.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().font(Font(Outfit.uiFont(size: 12, weight: 400))).foregroundStyle(Palette.oakMuted)
                    }
                }
                .frame(height: 170)
                HStack(spacing: 16) {
                    legend(color: Palette.orange, text: String(localized: "This week · \(Format.count(model.thisWeek)) so far"))
                    legend(color: Palette.oak, text: String(localized: "Best week · \(Format.count(model.bestWeek))"))
                }
            }
        }
        .padding(18)
        .glass(.light, cornerRadius: 28)
    }

    private var emptyChart: some View {
        ZStack {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(model.weeks.enumerated()), id: \.offset) { index, week in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Palette.oakMuted.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .frame(height: CGFloat([60, 72, 50, 80, 62, 88, 70, 20][index % 8]))
                        Text(week.label).outfit(12).foregroundStyle(Palette.oakMuted)
                    }
                }
            }
            .frame(height: 150, alignment: .bottom)
            Text("Your weekly progress shows here after your first walk.")
                .outfit(15).foregroundStyle(Palette.oak).multilineTextAlignment(.center)
                .padding(14)
                .glass(.light, cornerRadius: 18)
                .padding(.horizontal, 24)
        }
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            StatusDot(color: color)
            Text(text).outfit(13).foregroundStyle(Palette.oakMuted)
        }
    }

    private var achievementsRow: some View {
        NavigationLink(value: Route.achievements) {
            HStack(spacing: 14) {
                if model.unlockedAchievements.isEmpty {
                    Image(systemName: "trophy").font(.system(size: 16)).foregroundStyle(Palette.oakMuted)
                        .frame(width: 44, height: 44).background(Circle().fill(Palette.oakMuted.opacity(0.12)))
                } else {
                    HStack(spacing: -10) {
                        ForEach(model.unlockedAchievements.suffix(3)) { definition in
                            AchievementBadge(definition: definition, size: 44, circular: true)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Achievements").outfit(18).foregroundStyle(Palette.oak)
                    Text(model.unlockedAchievements.isEmpty
                         ? String(localized: "0 of \(model.achievementTotal) · first one at 1 tile")
                         : String(localized: "\(model.unlockedAchievements.count) of \(model.achievementTotal) unlocked"))
                        .outfit(13).foregroundStyle(Palette.oakMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15)).foregroundStyle(Palette.oak)
                    .frame(width: 44, height: 44).glassCapsule(.strong)
            }
            .padding(14)
            .glass(.light, cornerRadius: 28)
        }
        .buttonStyle(.plain)
    }
}

/// An achievement icon on its tint.
struct AchievementBadge: View {
    let definition: AchievementDefinition
    var size: CGFloat = 52
    var circular = false
    var locked = false

    var body: some View {
        Image(systemName: locked ? "lock" : symbol)
            .font(.system(size: size * 0.4))
            .foregroundStyle(Palette.oak)
            .frame(width: size, height: size)
            .background {
                if circular {
                    Circle().fill(locked ? Palette.oakMuted.opacity(0.12) : tint).overlay(Circle().strokeBorder(Palette.paper, lineWidth: 2))
                } else {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(locked ? Palette.oakMuted.opacity(0.12) : tint)
                }
            }
            .accessibilityHidden(true)
    }

    private var tint: Color {
        switch definition.tint {
        case .saffron: Palette.saffron
        case .orange: Palette.orange
        case .blue: Palette.faintBlue
        }
    }

    private var symbol: String {
        switch definition.icon {
        case .hexagon: "hexagon"
        case .trophy: "trophy"
        case .pin: "mappin.and.ellipse"
        case .compass: "location.north"
        case .check: "checkmark"
        case .flame: "flame"
        case .map: "map"
        }
    }
}
