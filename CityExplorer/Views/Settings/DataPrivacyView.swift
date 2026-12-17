import SwiftUI
import UniformTypeIdentifiers

/// View 12 (FR-12, FR-31, FR-32, NFR-10).
struct DataPrivacyView: View {
    @State var model: DataPrivacyViewModel
    @Environment(AppSettings.self) private var settings
    @State private var importing = false
    @State private var replaying = false
    @State private var confirmingDelete = false

    private static let gpxTypes: [UTType] = [UTType(filenameExtension: "gpx") ?? .xml, .xml]

    var body: some View {
        ScreenScaffold {
            DetailHeader(title: String(localized: "Data and privacy"))
            privacyCard
            VStack(spacing: 0) {
                GlassRow(systemImage: "arrow.up.to.line", title: "Export history", subtitle: "All discovered tiles and routes") {
                    HStack(spacing: 6) {
                        exportButton("GPX", format: .gpx)
                        exportButton("GeoJSON", format: .geoJSON)
                    }
                }
                GlassDivider()
                Button { importing = true } label: {
                    GlassRow(systemImage: "arrow.down.to.line", title: "Import GPX", subtitle: "Bring walks from another app") {
                        Image(systemName: "chevron.right").foregroundStyle(Palette.oakMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fileImporter(isPresented: $importing, allowedContentTypes: Self.gpxTypes) { result in
                    if case .success(let url) = result { Task { await model.importGPX(from: url) } }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 4)
            .glass(.light, cornerRadius: 28)

            outlinesCard

            #if DEBUG
            replayCard
            #endif

            deleteCard

            if let message = model.message {
                Text(message).outfit(14).foregroundStyle(Palette.oak)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .glass(.saffron, cornerRadius: 20)
            }
        }
        .task { await model.load() }
        .alert("Delete all location data?", isPresented: $confirmingDelete) {
            Button("Delete all data", role: .destructive) { Task { await model.confirmDeleteAll() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every discovered tile, city and achievement will be removed from this iPhone. This can't be undone.")
        }
        .sheet(item: Binding(get: { model.exportedFile.map(ExportedFile.init) }, set: { model.exportedFile = $0?.url })) { file in
            ExportSheet(url: file.url)
        }
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "lock").foregroundStyle(Palette.saffron)
                Text("Your map stays on this iPhone").outfit(19)
            }
            VStack(alignment: .leading, spacing: 8) {
                bullet("Encrypted with iOS data protection")
                bullet("No account, never sent to a server")
                bullet("Works offline; place names fetched when online")
                bullet("City outlines from OpenStreetMap use the city name only")
            }
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
            HStack {
                Text("Stored").outfit(14).opacity(0.8)
                Spacer()
                Text("\(Format.count(model.tileCount)) tiles · \(Format.inflected("^[\(model.walkCount) walk](inflect: true)")) · \(Format.bytes(model.storeSize))")
                    .outfit(14, weight: 500)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .glass(.darkOak, cornerRadius: 28)
        .accessibilityElement(children: .combine)
    }

    private func bullet(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            StatusDot(color: Palette.saffron)
            Text(text).outfit(15).opacity(0.9)
        }
    }

    private func exportButton(_ title: String, format: ExportDocument.Format) -> some View {
        Button { Task { await model.export(format) } } label: {
            Text(verbatim: title).outfit(15, weight: 500).foregroundStyle(Palette.oak)
                .fixedSize()
                .padding(.horizontal, 14).frame(height: 40)
                .background(Capsule().fill(Palette.paper.opacity(0.75)))
        }
        .buttonStyle(.plain)
        .disabled(model.tileCount == 0)
    }

    /// FR-25: outlines of newly visited cities, so their percentage is known.
    private var outlinesCard: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $settings.downloadCityOutlines) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Download city outlines").outfit(17).foregroundStyle(Palette.oak)
                    Text("Sends only a city's name to OpenStreetMap, once, so its explored percentage can be shown.")
                        .outfit(13).foregroundStyle(Palette.oakMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(OakToggleStyle())
            Text("Map outlines © OpenStreetMap contributors (ODbL)")
                .outfit(12).foregroundStyle(Palette.oakMuted)
        }
        .padding(18)
        .glass(.light, cornerRadius: 28)
    }

    private var replayCard: some View {
        Button {
            if model.isReplaying { Task { await model.stopReplay() } } else { replaying = true }
        } label: {
            GlassRow(systemImage: "ladybug", title: model.isReplaying ? "Stop GPX replay" : "Replay a GPX route",
                     subtitle: "Simulated location for testing") {
                Text("Debug build").outfit(12, weight: 500).foregroundStyle(Palette.oak)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Palette.faintBlue.opacity(0.7)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18).padding(.vertical, 4)
        .glass(.light, cornerRadius: 28)
        .fileImporter(isPresented: $replaying, allowedContentTypes: Self.gpxTypes) { result in
            if case .success(let url) = result { Task { await model.startReplay(from: url) } }
        }
    }

    private var deleteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Delete all location data").outfit(17, weight: 500).foregroundStyle(Palette.oak)
            Text("Removes every discovered tile, city and achievement from this iPhone. You'll be asked to confirm. This can't be undone.")
                .outfit(14).foregroundStyle(Palette.oakMuted)
            Button { confirmingDelete = true } label: {
                Label("Delete all data", systemImage: "trash")
            }
            .buttonStyle(PillButtonStyle(kind: .outlineAlert))
            .padding(.top, 4)
        }
        .padding(18)
        .glass(.light, cornerRadius: 28)
    }
}

private struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Hands the exported file to the share sheet (Files, AirDrop, Mail…).
private struct ExportSheet: View {
    let url: URL

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc").font(.system(size: 36)).foregroundStyle(Palette.oak)
            Text(url.lastPathComponent).outfit(17).foregroundStyle(Palette.oak)
            ShareLink(item: url) { Label("Save or send", systemImage: "square.and.arrow.up") }
                .buttonStyle(PillButtonStyle(kind: .oak))
        }
        .padding(24)
        .presentationDetents([.height(260)])
    }
}
