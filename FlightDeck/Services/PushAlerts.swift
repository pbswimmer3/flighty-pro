import UIKit

/// Alerts from the live service, which arrive with the app closed.
///
/// iOS hands these three moments only to an app delegate. Nothing registers
/// for them until a flight is followed live and alerts are on.
final class PushDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var onAddress: ((String) -> Void)?
    /// An alert came in, and iOS started the app for it: a chance to bring the
    /// Live Activity along. When it does is up to iOS, so widgets and planned
    /// alerts don't wait for it (`AlertNews`).
    @MainActor static var onAlert: ((UUID?) async -> Void)?

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Self.onAddress?(token.map { String(format: "%02x", $0) }.joined())
    }

    /// No push capability in this build, or no connection. Changes are then
    /// noticed when the app refreshes, as for everyone else.
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    // Not the `async` one, which could answer iOS from another thread.
    func application(_ application: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        let flight = PushedFlight.id(in: info)
        Task { @MainActor in
            await Self.onAlert?(flight)
            completionHandler(.newData)
        }
    }

    @MainActor static func register() {
        #if DEBUG && targetEnvironment(simulator)
        // The server on this Mac delivers with `simctl push`, by simulator.
        if let id = ProcessInfo.processInfo.environment["SIMULATOR_UDID"] { onAddress?("simulator-\(id)") }
        #else
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }
}
