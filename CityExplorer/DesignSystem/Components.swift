import SwiftUI

// MARK: Buttons

/// Full-width pill button. Dark oak by default; orange for Resume (white text
/// never sits on orange, so orange buttons use dark oak text).
struct PillButtonStyle: ButtonStyle {
    enum Kind { case oak, orange, glass, outlineAlert }
    var kind: Kind = .oak
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .outfit(16, weight: 500, relativeTo: .headline)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(.horizontal, 20)
            .background { background }
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .oak: Palette.onOak
        case .orange: Palette.oakFixed
        case .glass: Palette.oak
        case .outlineAlert: Palette.alertRed
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .oak: Capsule().fill(Palette.oak)
        case .orange: Capsule().fill(Palette.orange)
        case .glass: Capsule().fill(Palette.paper.opacity(0.5)).overlay(Capsule().strokeBorder(Palette.glassBorder))
        case .outlineAlert: Capsule().strokeBorder(Palette.alertRed, lineWidth: 1.2)
        }
    }
}

/// 48 pt round icon button on strong glass, or filled.
struct RoundIconButton: View {
    enum Fill { case glass, oak, orange }
    let systemImage: String
    var fill: Fill = .glass
    var size: CGFloat = 48
    let accessibilityLabel: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .regular))
                .foregroundStyle(fill == .oak ? Palette.onOak : fill == .orange ? Palette.oakFixed : Palette.oak)
                .frame(width: size, height: size)
                .background {
                    switch fill {
                    case .glass: Circle().fill(.clear).glassCapsule(.strong)
                    case .oak: Circle().fill(Palette.oak)
                    case .orange: Circle().fill(Palette.orange)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: Segmented pills

/// Pills where the selected option is filled dark oak (sort, mode, units, styles).
struct PillPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> PillLabel

    struct PillLabel {
        var title: LocalizedStringKey
        var subtitle: LocalizedStringKey?
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                let text = label(option)
                Button {
                    withAnimation(.snappy) { selection = option }
                } label: {
                    VStack(spacing: 2) {
                        Text(text.title).outfit(15, weight: selected ? 500 : 400)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if let subtitle = text.subtitle {
                            Text(subtitle).outfit(11, weight: 400, relativeTo: .caption2).opacity(0.75)
                        }
                    }
                    .foregroundStyle(selected ? Palette.onOak : Palette.oak)
                    .padding(.horizontal, text.subtitle == nil ? 16 : 8)
                    .padding(.vertical, text.subtitle == nil ? 10 : 9)
                    .frame(maxWidth: text.subtitle == nil ? nil : .infinity)
                    .background { if selected { Capsule().fill(Palette.oak) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Palette.paper.opacity(0.45)))
    }
}

// MARK: Progress

/// Thin vertical tick bars, the spec's progress style.
struct TickBar: View {
    var fraction: Double
    var ticks = 40
    var color: Color = Palette.orange
    var height: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let filled = Int((min(max(fraction, 0), 1) * Double(ticks)).rounded(.up))
            HStack(spacing: max(1, (proxy.size.width - CGFloat(ticks) * 1.6) / CGFloat(ticks - 1))) {
                ForEach(0..<ticks, id: \.self) { index in
                    Capsule()
                        .fill(index < max(filled, fraction > 0 ? 1 : 0) ? color : Palette.oakMuted.opacity(0.22))
                        .frame(width: 1.6)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

// MARK: Numbers

/// A large, thin headline number with a small superscript unit, e.g. 12.4 %.
struct HeadlineNumber: View {
    let text: String
    var unit: String?
    var size: CGFloat = 64
    var color: Color = Palette.oak

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            Text(text)
                .outfit(size, weight: 200, relativeTo: .largeTitle)
                .monospacedDigit()
            if let unit {
                Text(unit)
                    .outfit(max(13, size * 0.24), weight: 400, relativeTo: .caption)
                    .padding(.top, size * 0.08)
            }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// A small glass card with a label and a value.
struct StatTile: View {
    let label: LocalizedStringKey
    let value: String
    var unit: String?
    var style: GlassStyle = .light
    var valueSize: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).outfit(13, relativeTo: .footnote).foregroundStyle(style.secondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).outfit(valueSize, weight: 300, relativeTo: .title2).monospacedDigit()
                if let unit { Text(unit).outfit(13, relativeTo: .footnote) }
            }
            .foregroundStyle(style.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(style, cornerRadius: 22)
        .accessibilityElement(children: .combine)
    }
}

/// Soft grey placeholder bar while content loads.
struct PlaceholderBar: View {
    var width: CGFloat? = nil
    var height: CGFloat = 14

    var body: some View {
        Capsule()
            .fill(Palette.oakMuted.opacity(0.14))
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .accessibilityHidden(true)
    }
}

// MARK: Headers

/// Screen title row: large title on the left, optional trailing button.
struct ScreenTitle<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: LocalizedStringKey, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            Text(title).outfit(34, weight: 300, relativeTo: .largeTitle).foregroundStyle(Palette.oak)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .padding(.top, 8)
    }
}

extension ScreenTitle where Trailing == EmptyView {
    init(_ title: LocalizedStringKey) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

/// Pushed-screen header: round back button, centred title, optional action.
struct DetailHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Text(title).outfit(21, weight: 400, relativeTo: .title3).foregroundStyle(Palette.oak)
                .accessibilityAddTraits(.isHeader)
            HStack {
                RoundIconButton(systemImage: "arrow.left", accessibilityLabel: "Back") { dismiss() }
                Spacer()
                trailing()
            }
        }
        .padding(.top, 4)
    }
}

extension DetailHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

/// A row inside a glass group: icon tile, title, subtitle, trailing content.
struct GlassRow<Trailing: View>: View {
    let systemImage: String
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .foregroundStyle(Palette.oak)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.paper.opacity(0.55)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).outfit(17, weight: 400, relativeTo: .body).foregroundStyle(Palette.oak)
                if let subtitle {
                    Text(subtitle).outfit(13, relativeTo: .footnote).foregroundStyle(Palette.oakMuted)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 10)
    }
}

/// Toggle with a dark oak track and saffron knob when on.
struct OakToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.snappy) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? Palette.oak : Palette.oakMuted.opacity(0.18))
                    .frame(width: 50, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? Palette.saffron : Palette.toggleKnobOff)
                            .padding(3)
                            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? Text("On") : Text("Off"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// A divider line inside glass groups.
struct GlassDivider: View {
    var body: some View {
        Rectangle().fill(Palette.oak.opacity(0.08)).frame(height: 1)
    }
}

/// Status dot used next to tracking status text.
struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

/// The app's logo mark: an orange hexagon with a dark outline.
struct LogoMark: View {
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            Image(systemName: "hexagon")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Palette.oak)
            Image(systemName: "hexagon.fill")
                .font(.system(size: size * 0.55))
                .foregroundStyle(Palette.orange)
        }
        .accessibilityHidden(true)
    }
}
