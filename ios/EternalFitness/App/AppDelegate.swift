import UIKit
import UserNotifications

/// Here for the APNs callbacks, which SwiftUI has no modifier for, and to
/// listen for the Watch's workout from the first moment of a launch.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Before anything else: a launch may be only to hand over the Watch's workout.
        WatchWorkoutBridge.shared.activate()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await PushRegistration.shared.received(token: hex) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // The simulator without a paired device, or no aps entitlement: no
        // pushes, and nothing the person can act on.
        print("APNs registration failed:", error.localizedDescription)
    }
}

/// Hands the APNs token to the server, once per token per launch.
@MainActor
final class PushRegistration {
    static let shared = PushRegistration()
    /// Set by AppModel: posts the token for this install.
    var upload: ((_ token: String) async -> Void)?
    private var lastSent: String?

    func received(token: String) async {
        guard token != lastSent, let upload else { return }
        lastSent = token
        await upload(token)
    }

    func forget() { lastSent = nil }

    /// Registers with APNs if the person has already allowed notifications.
    /// Never prompts: the prompt comes from Profile, or from the first rest timer.
    static func registerIfAllowed() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if status == .authorized || status == .provisional || status == .ephemeral {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Asks, then registers on a yes. Returns whether notifications are allowed.
    static func requestAndRegister() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
        return granted
    }
}
