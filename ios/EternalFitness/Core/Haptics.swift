import UIKit

/// Haptics fired from model code, where SwiftUI's `sensoryFeedback` can't reach.
/// Views use `sensoryFeedback` directly. The vocabulary is a gym's:
/// a set lands rigid, a start strikes heavy, a record rings out.
enum Haptics {
    /// A set ticked off: short and hard, like a plate settling on the floor.
    static func setDone() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }

    /// The last set of an exercise.
    static func exerciseDone() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    /// A workout begins.
    static func start() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }

    /// Rest is over: the same buzz as any timer, so it registers through a pocket.
    static func restOver() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }

    /// Small toggles: favourites, accents, units.
    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }

    /// New personal records: a success, then one heavy knock per record (up to three).
    static func records(_ count: Int) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard count > 0 else { return }
        Task { @MainActor in
            for _ in 0..<min(count, 3) {
                try? await Task.sleep(for: .milliseconds(180))
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
            }
        }
    }
}
