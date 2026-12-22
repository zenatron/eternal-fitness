import AppIntents

/// What the Live Activity's buttons do. Both targets compile these intents so the
/// widget can draw `Button(intent:)`, but a `LiveActivityIntent` always runs in
/// the app's process (launched in the background if needed). The app registers
/// the real work here at startup, which keeps the extension free of app code.
@MainActor
enum WorkoutIntentBridge {
    static var completeNextSet: (@MainActor () async -> Void)?
    static var skipRest: (@MainActor () async -> Void)?
    static var addRest: (@MainActor () async -> Void)?
    static var togglePause: (@MainActor () async -> Void)?
    /// Brings the workout up (or the Workouts tab when none runs). Set once the
    /// tabs exist; a request that arrives before that waits in `openRequested`.
    static var openWorkout: (@MainActor () -> Void)?
    static var openRequested = false
}

/// Opens the app to the workout in progress. Behind the Control Center
/// control, the Action button and "Open my workout" in Siri.
nonisolated struct OpenWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Open workout"
    static let description = IntentDescription("Opens the workout in progress, or your workouts when none is running.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let open = WorkoutIntentBridge.openWorkout { open() } else { WorkoutIntentBridge.openRequested = true }
        return .result()
    }
}

/// Ticks off the next set with the numbers already shown, from the Lock Screen
/// or Dynamic Island. Also offered to Shortcuts and the Action button.
nonisolated struct CompleteNextSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Done set"
    static let description = IntentDescription("Ticks off the next set of the workout in progress, with the weight and reps it shows.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.completeNextSet?()
        return .result()
    }
}

nonisolated struct TogglePauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or resume workout"
    static let description = IntentDescription("Pauses the workout in progress, or carries on with a paused one.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.togglePause?()
        return .result()
    }
}

nonisolated struct SkipRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skip rest"
    static let description = IntentDescription("Ends the rest timer of the workout in progress.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.skipRest?()
        return .result()
    }
}

nonisolated struct AddRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add 30 seconds of rest"
    static let description = IntentDescription("Adds 30 seconds to the running rest timer.")

    @MainActor
    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.addRest?()
        return .result()
    }
}
