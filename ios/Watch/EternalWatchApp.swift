import HealthKit
import SwiftUI
import WatchKit

@main
struct EternalWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            WorkoutScreen()
        }
    }
}

/// The system wakes the app here when the phone starts a workout, even with
/// the app closed.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        PhoneLink.shared.activate()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoSet") { WorkoutManager.shared.demoSet() }
        #endif
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { await WorkoutManager.shared.start(workoutConfiguration) }
    }

    func handleActiveWorkoutRecovery() {
        Task { await WorkoutManager.shared.recover() }
    }
}
