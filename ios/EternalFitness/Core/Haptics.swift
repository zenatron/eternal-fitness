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

    /// The results screen, which plays as a forge sequence rather than one buzz.
    enum Forge {
        private static let ratchet = UIImpactFeedbackGenerator(style: .light)
        private static let hammer = UIImpactFeedbackGenerator(style: .heavy)
        private static let stamp = UIImpactFeedbackGenerator(style: .rigid)

        static func prepare() { ratchet.prepare(); hammer.prepare(); stamp.prepare() }
        /// One notch of the XP counter; `p` (0...1) firms the notches up as it climbs.
        static func notch(_ p: Double) { ratchet.impactOccurred(intensity: 0.35 + 0.5 * p) }
        /// The XP lands: the hammer on the anvil.
        static func strike() { hammer.impactOccurred(intensity: 1) }
        /// A record or achievement pressed into the card.
        static func press() { stamp.impactOccurred(intensity: 0.9) }
        static func levelUp() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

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
