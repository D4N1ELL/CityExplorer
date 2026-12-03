import SwiftUI

/// View 2 (FR-02, FR-03, NFR-11): every permission explains its purpose.
struct PermissionsView: View {
    @State var model: PermissionsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageDots(count: 3, current: 2)
                .padding(.top, 12)
            Text("Two permissions to clear the fog")
                .outfit(34, weight: 300, relativeTo: .largeTitle)
                .foregroundStyle(Palette.oak)
                .padding(.top, 22)
            Text("Your location never leaves this iPhone. It's stored encrypted and you can delete it at any time.")
                .outfit(15).foregroundStyle(Palette.oakMuted)
                .padding(.top, 10)

            Spacer(minLength: 24)

            VStack(spacing: 10) {
                PermissionRow(systemImage: "mappin.and.ellipse", title: "Location · While using", status: model.whileUsingStatus,
                              detail: "Reveals the streets you walk while the map is open.", highlighted: true)
                PermissionRow(systemImage: "location", title: "Location · Always", status: model.alwaysStatus,
                              detail: "Keeps clearing fog when your phone is in your pocket. You can pause it from the map.")
                PermissionRow(systemImage: "bell", title: "Notifications", status: model.notificationsStatus,
                              detail: "Tells you when you enter a new district or unlock an achievement.")
            }

            Spacer(minLength: 24)

            VStack(spacing: 10) {
                Button("Allow \u{201C}Always\u{201D} location") { Task { await model.allowAlways() } }
                    .buttonStyle(PillButtonStyle(kind: .oak))
                Button("Only while using the app") { Task { await model.allowWhileUsing() } }
                    .buttonStyle(PillButtonStyle(kind: .glass))
            }
            .disabled(model.isRequesting)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background { ScreenBackground() }
        .task { model.onAppear() }
    }
}

private struct PermissionRow: View {
    let systemImage: String
    let title: LocalizedStringKey
    let status: String
    let detail: LocalizedStringKey
    var highlighted = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .foregroundStyle(Palette.oak)
                .frame(width: 44, height: 44)
                .background(Circle().fill(highlighted ? Palette.orange.opacity(0.3) : Palette.paper.opacity(0.6)))
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).outfit(17, weight: 500).foregroundStyle(Palette.oak)
                    Spacer()
                    Text(status).outfit(12).foregroundStyle(Palette.oakMuted)
                }
                Text(detail).outfit(14).foregroundStyle(Palette.oakMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .glass(.light, cornerRadius: 24)
        .accessibilityElement(children: .combine)
    }
}
