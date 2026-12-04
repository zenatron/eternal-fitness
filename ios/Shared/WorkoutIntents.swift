import AppIntents

/// What the Live Activity's buttons do. Both targets compile these intents so the
/// widget can draw `Button(intent:)`, but a `LiveActivityIntent` always runs in
/// the app's process (launched in the background if needed). The app registers
/// the real work here at startup, which keeps the extension free of app code.
@MainActor
enum WorkoutIntentBridge {
    static var completeNextSet: (@MainActor () async -> Void)?
    static var skipRest: (@MainActor () async -> Void)?
    static var addRest: (@MainActor (_ seconds: Double) async -> Void)?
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
        await WorkoutIntentBridge.addRest?(30)
        return .result()
    }
}
