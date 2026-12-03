import Combine
import Foundation
import Observation

/// View 1: three swipeable pages explaining fog, exploration and privacy (FR-01).
@MainActor
@Observable
final class OnboardingViewModel {
    struct Page: Identifiable {
        let id: Int
        let title: String
        let body: String
        let chips: [(symbol: String, text: String, isAccent: Bool)]
    }

    let pages: [Page] = [
        Page(id: 0, title: String(localized: "Your city is hidden in fog"),
             body: String(localized: "Walk or cycle through a street and the fog lifts there for good. Every new block you pass becomes part of your map."),
             chips: [("circle.fill", String(localized: "Works in the background"), true),
                     ("circle.fill", String(localized: "Stays on your phone"), false)]),
        Page(id: 1, title: String(localized: "Every street counts"),
             body: String(localized: "Districts fill up as you explore. Watch your city's percentage grow, keep a daily streak and unlock achievements."),
             chips: [("circle.fill", String(localized: "Walking and cycling only"), true),
                     ("circle.fill", String(localized: "Cities and districts"), false)]),
        Page(id: 2, title: String(localized: "Your map stays yours"),
             body: String(localized: "No account and no server. Your location history is encrypted on this iPhone, and you can pause or delete it at any time."),
             chips: [("circle.fill", String(localized: "No account needed"), true),
                     ("circle.fill", String(localized: "Delete any time"), false)]),
    ]

    var currentPage = 0

    var isLastPage: Bool { currentPage == pages.count - 1 }

    /// - Returns: `true` when onboarding is finished and Permissions should show.
    func advance() -> Bool {
        guard !isLastPage else { return true }
        currentPage += 1
        return false
    }
}

/// View 2: explains and requests location (Always) and notifications (FR-02, FR-03).
@MainActor
@Observable
final class PermissionsViewModel {
    @ObservationIgnored private let authorizer: any LocationAuthorizing
    @ObservationIgnored private let notifications: NotificationService
    @ObservationIgnored private let session: TrackingSession
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    private(set) var authorization = LocationAuthorization.notDetermined
    private(set) var notificationsAllowed = false
    private(set) var isRequesting = false

    init(authorizer: any LocationAuthorizing, notifications: NotificationService, session: TrackingSession, settings: AppSettings) {
        self.authorizer = authorizer
        self.notifications = notifications
        self.session = session
        self.settings = settings
    }

    func onAppear() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self, authorizer] in
            for await value in await authorizer.authorizationUpdates() {
                self?.authorization = value
            }
        }
        Task { notificationsAllowed = await notifications.isAuthorized() }
    }

    var whileUsingStatus: String {
        switch authorization.level {
        case .whenInUse, .always: String(localized: "Step 1 · allowed")
        case .denied, .restricted, .servicesDisabled: String(localized: "Step 1 · off")
        case .notDetermined: String(localized: "Step 1")
        }
    }

    var alwaysStatus: String {
        authorization.level == .always ? String(localized: "Step 2 · allowed") : String(localized: "Step 2")
    }

    var notificationsStatus: String {
        notificationsAllowed ? String(localized: "Allowed") : String(localized: "Optional")
    }

    /// Asks for "When In Use", then upgrades to "Always", then notifications.
    func allowAlways() async {
        isRequesting = true
        defer { isRequesting = false }
        if authorization.level == .notDetermined {
            await authorizer.requestWhenInUse()
            await waitForAuthorizationChange(from: .notDetermined)
        }
        if authorization.level == .whenInUse {
            await authorizer.requestAlways()
            await waitForAuthorizationChange(from: .whenInUse, timeout: .seconds(20))
        }
        await finish()
    }

    func allowWhileUsing() async {
        isRequesting = true
        defer { isRequesting = false }
        if authorization.level == .notDetermined {
            await authorizer.requestWhenInUse()
            await waitForAuthorizationChange(from: .notDetermined)
        }
        await finish()
    }

    private func finish() async {
        notificationsAllowed = await notifications.requestAuthorization()
        await session.start()
        settings.onboardingCompleted = true
    }

    /// iOS answers permission prompts asynchronously; wait for the answer.
    private func waitForAuthorizationChange(from level: LocationAuthorization.Level, timeout: Duration = .seconds(60)) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while authorization.level == level, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }
}
