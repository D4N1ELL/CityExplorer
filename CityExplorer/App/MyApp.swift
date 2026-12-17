import SwiftUI

@main
struct MyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .background: AppContainer.shared.sceneChanged(isInBackground: true)
            case .active: AppContainer.shared.sceneChanged(isInBackground: false)
            default: break
            }
        }
    }
}
