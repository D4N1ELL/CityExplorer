import UIKit

/// Starts tracking at every launch, including when iOS relaunches the app in
/// the background for a location event, where no scene or view is created
/// (FR-06). The session starts out assuming background; the scene's first
/// `.active` phase (see `MyApp`) moves it to the foreground.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let session = AppContainer.shared.trackingSession
        Task { await session.activate() }
        return true
    }
}
