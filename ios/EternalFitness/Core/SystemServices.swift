import ActivityKit
import Foundation
import UserNotifications

/// Owns the workout's Live Activity.
final class LiveActivityController {
    private var activity: Activity<WorkoutActivityAttributes>?
    /// The newest state not yet handed over, and the task handing it over. One
    /// at a time: a set ticked off changes the state several times in a row,
    /// and separate tasks could land in any order and leave an old one showing.
    private var pending: WorkoutActivityAttributes.ContentState?
    private var sending: Task<Void, Never>?

    init() {
        // Adopt one left behind by a previous launch rather than stacking a second.
        activity = Activity<WorkoutActivityAttributes>.activities.first
    }

    /// Going stale when rest ends has the system draw the activity again soon
    /// after, so it moves on to the next set even while the app is suspended.
    private static func content(_ state: WorkoutActivityAttributes.ContentState) -> ActivityContent<WorkoutActivityAttributes.ContentState> {
        .init(state: state, staleDate: state.isResting ? state.restEndsAt : nil)
    }

    func start(name: String, state: WorkoutActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if activity != nil { update(name: name, state: state); return }
        let accent = UserDefaults.standard.string(forKey: "accent").flatMap(AccentTheme.init(rawValue:)) ?? .forge
        activity = try? Activity.request(attributes: .init(workoutName: name, accentHex: accent.darkHex),
                                         content: Self.content(state),
                                         pushType: nil)
    }

    func update(name: String, state: WorkoutActivityAttributes.ContentState) {
        guard let activity else { start(name: name, state: state); return }
        pending = state
        guard sending == nil else { return }
        nonisolated(unsafe) let target = activity
        sending = Task { [weak self] in
            while let next = self?.pending {
                self?.pending = nil
                await target.update(Self.content(next))
            }
            self?.sending = nil
        }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        pending = nil
        let last = sending
        sending = nil
        nonisolated(unsafe) let target = activity
        Task {
            await last?.value
            await target.end(nil, dismissalPolicy: .immediate)
        }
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
