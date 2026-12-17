import SwiftUI

/// View 8 (FR-28): unlocked badges and the three closest to unlocking.
struct AchievementsView: View {
    @State var model: AchievementsViewModel
    @State private var showsAll = false

    var body: some View {
        ScreenScaffold {
            DetailHeader(title: String(localized: "Achievements"))
            summary
            if !model.unlocked.isEmpty {
                sectionHeader("Unlocked", trailing: model.unlocked.count > 6
                              ? (showsAll ? String(localized: "Show less") : String(localized: "See all \(model.unlocked.count)")) : nil) {
                    withAnimation { showsAll.toggle() }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(showsAll ? model.unlocked : Array(model.unlocked.prefix(6))) { definition in
                        VStack(spacing: 10) {
                            AchievementBadge(definition: definition)
                            Text(definition.title).outfit(13).foregroundStyle(Palette.oak).multilineTextAlignment(.center).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 110)
                        .padding(.vertical, 8)
                        .glass(.light, cornerRadius: 24)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !model.closest.isEmpty {
                sectionHeader("Closest to unlocking", trailing: String(localized: "\(model.lockedCount) left"), action: nil)
                ForEach(model.closest) { item in
                    HStack(spacing: 14) {
                        AchievementBadge(definition: item.definition, size: 46, locked: true)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.definition.title).outfit(17).foregroundStyle(Palette.oak)
                                Spacer()
                                Text(item.progress, format: .percent.precision(.fractionLength(0))).outfit(14, weight: 500).foregroundStyle(Palette.oak)
                            }
                            Text(item.detail).outfit(13).foregroundStyle(Palette.oakMuted)
                            TickBar(fraction: item.progress, ticks: 60, height: 10)
                        }
                    }
                    .padding(14)
                    .glass(.light, cornerRadius: 24)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task { await model.load() }
    }

    private var summary: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Unlocked").outfit(14).foregroundStyle(.white.opacity(0.8))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(model.unlocked.count)").outfit(44, weight: 200)
                    Text("of \(model.total)").outfit(16)
                }
                .foregroundStyle(.white)
            }
            Spacer()
            if let latest = model.latest {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Latest").outfit(13).foregroundStyle(.white.opacity(0.8))
                    Text("\(latest.title) · \(Format.lastVisit(latest.date).lowercased())").outfit(16).foregroundStyle(Palette.saffron)
                }
            }
        }
        .padding(20)
        .glass(.darkOak, cornerRadius: 28)
        .accessibilityElement(children: .combine)
    }

    private func sectionHeader(_ title: LocalizedStringKey, trailing: String?, action: (() -> Void)?) -> some View {
        HStack {
            Text(title).outfit(19).foregroundStyle(Palette.oak).accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing {
                if let action {
                    Button(trailing, action: action).outfit(13).foregroundStyle(Palette.oakMuted)
                } else {
                    Text(trailing).outfit(13).foregroundStyle(Palette.oakMuted)
                }
            }
        }
        .padding(.top, 6)
    }
}
