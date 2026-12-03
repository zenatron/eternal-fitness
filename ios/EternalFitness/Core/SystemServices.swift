import ActivityKit
import Foundation
import HealthKit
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
        activity = try? Activity.request(attributes: .init(workoutName: name),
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

/// Saves finished workouts to Apple Health, when the person turns it on.
final class HealthExporter {
    static let shared = HealthExporter()
    static let enabledKey = "healthExportEnabled"

    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Asks for permission. Returns whether saving is now allowed.
    func enable() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
            let ok = store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
            UserDefaults.standard.set(ok, forKey: Self.enabledKey)
            return ok
        } catch {
            return false
        }
    }

    func disable() { UserDefaults.standard.set(false, forKey: Self.enabledKey) }

    func save(name: String, start: Date, end: Date, activeSeconds: Int) async {
        guard isEnabled, isAvailable else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        // Health shows start to end; use the trained seconds so pauses don't count.
        let effectiveStart = max(start, end.addingTimeInterval(-Double(max(activeSeconds, 60))))
        do {
            try await builder.beginCollection(at: effectiveStart)
            try await builder.addMetadata([HKMetadataKeyWorkoutBrandName: "Eternal Fitness", "EternalWorkoutName": name])
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        } catch {
            // Health refusing a save is not worth interrupting a finished workout over.
        }
    }
}
