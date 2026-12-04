import ActivityKit
import Foundation
import UserNotifications

/// Owns the workout's Live Activity.
final class LiveActivityController {
    private var activity: Activity<WorkoutActivityAttributes>?

    init() {
        // Adopt one left behind by a previous launch rather than stacking a second.
        activity = Activity<WorkoutActivityAttributes>.activities.first
    }

    func start(name: String, state: WorkoutActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if activity != nil { update(name: name, state: state); return }
        let accent = UserDefaults.standard.string(forKey: "accent").flatMap(AccentTheme.init(rawValue:)) ?? .forge
        activity = try? Activity.request(attributes: .init(workoutName: name, accentHex: accent.darkHex),
                                         content: .init(state: state, staleDate: nil),
                                         pushType: nil)
    }

    func update(name: String, state: WorkoutActivityAttributes.ContentState) {
        guard let activity else { start(name: name, state: state); return }
        nonisolated(unsafe) let target = activity
        Task { await target.update(.init(state: state, staleDate: nil)) }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        nonisolated(unsafe) let target = activity
        Task { await target.end(nil, dismissalPolicy: .immediate) }
    }
}

/// The rest-over alert, for when the phone is in a pocket.
enum Notifications {
    private static let restId = "rest-over"

    static func scheduleRest(at date: Date, next: String?) {
        let center = UNUserNotificationCenter.current()
        Task {
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            center.removePendingNotificationRequests(withIdentifiers: [restId])
            let content = UNMutableNotificationContent()
            content.title = "Rest's over"
            content.body = next.map { "Up next: \($0)" } ?? "Back to it."
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let interval = max(1, date.timeIntervalSinceNow)
            let request = UNNotificationRequest(identifier: restId, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
            try? await center.add(request)
        }
    }

    static func cancelRest() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [restId])
    }
}
