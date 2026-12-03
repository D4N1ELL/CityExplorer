import SwiftUI
import UIKit

/// View 9 (FR-29): preview of the generated image with save, copy and share.
struct ShareCardView: View {
    @State var model: ShareCardViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Share card").outfit(24, weight: 400).foregroundStyle(Palette.oak)
                Spacer()
                RoundIconButton(systemImage: "xmark", size: 44, accessibilityLabel: "Close") { dismiss() }
            }
            Group {
                if let card = model.card {
                    ShareCardImage(card: card)
                } else {
                    RoundedRectangle(cornerRadius: 28).fill(Palette.paper.opacity(0.5)).frame(height: 420).overlay(ProgressView())
                }
            }
            .frame(maxWidth: .infinity)

            PillPicker(options: ShareCard.Style.allCases, selection: $model.style) { style in
                switch style {
                case .withMap: .init(title: "With map")
                case .numbersOnly: .init(title: "Numbers only")
                case .night: .init(title: "Night")
                }
            }
            .frame(maxWidth: .infinity)

            HStack(alignment: .top) {
                action("Save image", systemImage: "photo") { save() }
                action("Copy", systemImage: "square.on.square") { copy() }
                if let image = rendered {
                    let photo = Image(uiImage: image)
                    ShareLink(item: photo, preview: SharePreview("unfog", image: photo)) {
                        actionLabel("Share…", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    ShareLink(item: photo, preview: SharePreview("unfog", image: photo)) {
                        actionLabel("More", systemImage: "ellipsis")
                    }
                    .buttonStyle(.plain)
                }
            }
            if let message = model.message {
                Text(message).outfit(14).foregroundStyle(Palette.oakMuted).frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background { ScreenBackground(showsContours: true) }
        .presentationDetents([.large])
        .task { await model.load() }
        .onChange(of: model.card) { render() }
    }

    private func action(_ title: LocalizedStringKey, systemImage: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { actionLabel(title, systemImage: systemImage) }
            .buttonStyle(.plain)
            .disabled(rendered == nil)
    }

    private func actionLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 20)).foregroundStyle(Palette.oak)
                .frame(width: 60, height: 60)
                .glass(.light, cornerRadius: 18)
            Text(title).outfit(13).foregroundStyle(Palette.oak)
        }
        .frame(maxWidth: .infinity)
    }

    @MainActor
    private func render() {
        guard let card = model.card else { return }
        let renderer = ImageRenderer(content: ShareCardImage(card: card).frame(width: 340).padding(10).environment(\.colorScheme, .light))
        renderer.scale = 3
        rendered = renderer.uiImage
    }

    private func save() {
        guard let rendered else { return }
        UIImageWriteToSavedPhotosAlbum(rendered, nil, nil, nil)
        model.message = String(localized: "Saved to Photos.")
    }

    private func copy() {
        guard let rendered else { return }
        UIPasteboard.general.image = rendered
        model.message = String(localized: "Copied.")
    }
}

/// The card itself; also rendered to an image for sharing.
struct ShareCardImage: View {
    let card: ShareCard

    private var isNight: Bool { card.style == .night }
    private var ink: Color { isNight ? .white : Palette.oak }
    private var muted: Color { isNight ? .white.opacity(0.7) : Palette.oakMuted }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let map = card.mapImage {
                Image(uiImage: map)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(alignment: .topLeading) { badge.padding(10) }
            } else {
                badge
            }
            Text(card.lead).outfit(14).foregroundStyle(muted)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    HeadlineNumber(text: card.headline, unit: card.headlineUnit, size: 60, color: ink)
                    Text(card.caption).outfit(14).foregroundStyle(muted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    ForEach(card.stats, id: \.self) { Text($0).outfit(14).foregroundStyle(ink) }
                    if let highlight = card.highlight {
                        Text(highlight).outfit(14, weight: 500).foregroundStyle(Palette.orange)
                    }
                }
            }
            Rectangle().fill(ink.opacity(0.1)).frame(height: 1)
            HStack {
                LogoMark(size: 18)
                Text(verbatim: "unfog").outfit(16, weight: 600).foregroundStyle(ink)
                Spacer()
                Text("Explore your city").outfit(12).foregroundStyle(muted)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(isNight ? Color(hex: 0x1E1813) : Color(hex: 0xF7F5F1)))
        .shadow(color: Palette.oakFixed.opacity(0.12), radius: 20, y: 10)
        // The card is an image with its own look; it doesn't follow Dark Mode.
        .environment(\.colorScheme, .light)
    }

    private var badge: some View {
        Text(card.badge).outfit(13).foregroundStyle(Palette.oak)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(.white.opacity(0.75)))
    }
}
