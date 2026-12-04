import AppIntents

/// What Siri, Spotlight and the Shortcuts app offer with no setup.
struct EternalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenWorkoutIntent(),
            phrases: ["Open my workout in \(.applicationName)", "Start training in \(.applicationName)"],
            shortTitle: "Open workout",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: CompleteNextSetIntent(),
            phrases: ["Done set in \(.applicationName)", "Log my set in \(.applicationName)"],
            shortTitle: "Done set",
            systemImageName: "checkmark.circle.fill"
        )
        AppShortcut(
            intent: SkipRestIntent(),
            phrases: ["Skip rest in \(.applicationName)"],
            shortTitle: "Skip rest",
            systemImageName: "forward.end.fill"
        )
    }
}
