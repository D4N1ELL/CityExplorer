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
            let session = AppContainer.shared.trackingSession
            switch phase {
            case .background: Task { await session.appDidEnterBackground() }
            case .active: Task { await session.appWillEnterForeground() }
            default: break
            }
        }
    }
}
