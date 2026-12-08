import Foundation
import Observation
import WatchConnectivity

/// The phone's templates, for starting a workout from the wrist. The phone
/// keeps them in its application context; this reads the latest.
@Observable
final class PhoneLink: NSObject {
    static let shared = PhoneLink()

    private(set) var templates: [WatchTemplate] = []

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    fileprivate func apply(_ context: [String: Any]) {
        guard let data = context[WatchTemplate.contextKey] as? Data,
              let list = try? JSONDecoder().decode([WatchTemplate].self, from: data) else { return }
        templates = list
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        nonisolated(unsafe) let context = session.receivedApplicationContext
        Task { @MainActor in PhoneLink.shared.apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        nonisolated(unsafe) let context = applicationContext
        Task { @MainActor in PhoneLink.shared.apply(context) }
    }
}
