import CoreHaptics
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

/// The results screen's haptics, played on Core Haptics so a strike, the
/// stamp and the quench each feel like what they are: a struck billet is a
/// short dull knock, the stamp a heavy thud, and the quench a sharp hiss that
/// dies away. Falls back to the stock generators where Core Haptics is absent.
final class ForgeHaptics {
    private let engine: CHHapticEngine?

    init() {
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics, let e = try? CHHapticEngine() {
            e.isAutoShutdownEnabled = true
            e.playsHapticsOnly = true
            try? e.start()
            engine = e
        } else {
            engine = nil
        }
    }

    /// One blow of the hammer; `heat` (0...1) hardens it as the metal heats.
    func strike(_ heat: Double) {
        let i = Float(0.45 + 0.45 * heat)
        guard engine != nil else { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: CGFloat(i)); return }
        play([transient(i, sharpness: 0.35 + 0.3 * Float(heat), at: 0)])
    }

    /// The final blow drives the stamp home, then the billet hisses as it cools.
    func stampAndQuench() {
        guard engine != nil else { UINotificationFeedbackGenerator().notificationOccurred(.success); return }
        let hiss = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 0.55), .init(parameterID: .hapticSharpness, value: 0.95),
        ], relativeTime: 0.09, duration: 1.0)
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.9), .init(relativeTime: 0.25, value: 0.45), .init(relativeTime: 1.0, value: 0),
        ], relativeTime: 0.09)
        play([transient(1, sharpness: 0.15, at: 0), transient(0.7, sharpness: 0.3, at: 0.05), hiss], curves: [fade])
    }

    /// A small punch pressing a record's mark into the metal.
    func hallmark() {
        guard engine != nil else { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(); return }
        play([transient(0.85, sharpness: 0.9, at: 0)])
    }

    private func transient(_ intensity: Float, sharpness: Float, at t: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: t)
    }

    private func play(_ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) {
        guard let engine, let pattern = try? CHHapticPattern(events: events, parameterCurves: curves) else { return }
        try? engine.start()
        try? engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
    }
}
