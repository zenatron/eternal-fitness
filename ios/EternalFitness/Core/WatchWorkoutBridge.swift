import Foundation
import HealthKit
import Observation
import WatchConnectivity

/// Keeps Eternal's workout and the Watch's in step.
///
/// Starting a workout here wakes Eternal on the Watch, which runs a strength
/// training session: heart rate, calories, ring credit. Starting one on the
/// Watch asks this side to start the Eternal workout. Either way the session
/// is mirrored here, and that channel carries the rest: which workout it is,
/// what's next for the wrist to show, pause and resume both ways, sets ticked
/// off and rests skipped on the Watch, live heart rate and calories back. On
/// finish the Watch saves its workout to Health and replies with its id and
/// totals, so the session is linked to it directly instead of by time.
///
/// Everything here is best effort: with no Watch, the Watch app missing, or
/// the Watch out of reach, the workout runs on the phone alone and the
/// time-based linking still applies.
@Observable
final class WatchWorkoutBridge: NSObject {
    static let shared = WatchWorkoutBridge()

    private static let enabledKey = "watchStartsWorkouts"
    private static let stateKey = "watchWorkoutState"

    enum Status: Equatable {
        /// Not tracking a workout.
        case off
        /// Asked the Watch to start; waiting for it.
        case starting
        case running
        /// The Watch could not be started; the workout runs here only.
        case unreachable
        /// The Watch's workout was ended on the wrist and saved; the Eternal
        /// one is still open here.
        case savedOnWatch
    }

    /// Something the wrist asked for, handled by the workout controller.
    enum WristAction {
        case completeSet, skipRest, addRest, pause, resume, metrics
        case logSet(setId: String, reps: Int?, weight: Double?)
        case logCardio(setId: String, distance: Double?)
    }

    /// A workout the wrist started: from a template, as one cardio exercise
    /// (a library key), or empty.
    struct StartRequest: Sendable { var templateId: String?; var exerciseKey: String? }

    /// Whether starting a workout here starts one on the Watch.
    var isEnabled: Bool = UserDefaults.standard.object(forKey: WatchWorkoutBridge.enabledKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }

    private(set) var status: Status = .off
    /// Whether a Watch is paired with the Eternal app on it.
    private(set) var hasWatchApp = false
    /// Live from the Watch while it records; nil when it isn't.
    private(set) var heartRate: Double?
    private(set) var activeCalories: Double?
    /// Live cardio figures for the whole Watch workout, on a cardio one.
    private(set) var cardio: WatchCardio?
    /// What the Watch is recording the workout as.
    var activity: WatchActivity? { tracked?.activity }

    /// Set by the app: what to do when the wrist asks for something.
    var onWristAction: ((WristAction) -> Void)?
    /// Set by the app: start the Eternal workout for one started on the
    /// Watch, from a template id or empty. Returns why it couldn't, or nil.
    var onStartRequest: ((StartRequest) async -> String?)? {
        didSet {
            guard onStartRequest != nil, let request = queuedStart else { return }
            queuedStart = nil
            Task { await startRequested(request) }
        }
    }

    /// The workout being tracked, kept across launches so a relaunched app
    /// still knows which Watch workout belongs to it.
    private struct Tracked: Codable {
        var key: String
        var name: String
        var result: WatchWorkoutResult?
        /// Whether the Watch's workout ever reached this side.
        var attached = false
        var activity: WatchActivity?
    }

    private var tracked: Tracked? = UserDefaults.standard.data(forKey: WatchWorkoutBridge.stateKey)
        .flatMap { try? JSONDecoder().decode(Tracked.self, from: $0) } {
        didSet { UserDefaults.standard.set(tracked.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.stateKey) }
    }

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    /// A Watch session that arrived before anything here tracked one:
    /// started on the wrist, or left over. Waits briefly for its hello.
    private var untracked: HKWorkoutSession?
    /// Its hello asked for an Eternal workout, which is being started.
    private var untrackedStarting = false
    /// A start from the wrist that arrived before the app was ready for it.
    private var queuedStart: StartRequest?
    /// Templates given before WatchConnectivity was ready, sent once it is.
    private var pendingTemplates: [WorkoutTemplate]?
    private var waiting: CheckedContinuation<WatchWorkoutResult?, Never>?
    private var startTimeout: Task<Void, Never>?
    private var lastProgress: WatchProgress?

    /// Call once at launch: the system may launch the app in the background
    /// just to hand over a mirrored session, and drops it if no one listens.
    func activate() {
        store.workoutSessionMirroringStartHandler = { session in
            Task { @MainActor in WatchWorkoutBridge.shared.attach(session) }
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: Workout

    /// Starts, or adopts, the Watch workout for a phone workout. `key`
    /// identifies the workout: the same one its completion is sent with.
    func start(key: String, name: String, activity: WatchActivity = .strength) async {
        // Started on the wrist: its session is already here, as whatever it
        // was started as.
        if let session = untracked {
            untracked = nil
            tracked = Tracked(key: key, name: name, attached: true,
                              activity: WatchActivity(session.workoutConfiguration))
            adopt(session)
            return
        }
        if tracked?.key == key, status == .running || status == .starting { return }
        guard isEnabled, hasWatchApp, HealthSync.shared.isEnabled, HKHealthStore.isHealthDataAvailable() else { return }
        tracked = Tracked(key: key, name: name, activity: activity)
        status = .starting
        let config = activity.configuration(metric: AppModel.useMetricSnapshot)
        do {
            try await store.startWatchApp(toHandle: config)
        } catch {
            if tracked?.key == key, status == .starting { status = .unreachable }
            return
        }
        // Launched, but its session never came back: on the charger, locked,
        // or Health access refused on the Watch.
        startTimeout?.cancel()
        startTimeout = Task {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, self.tracked?.key == key, self.status == .starting else { return }
            self.status = .unreachable
        }
    }

    /// Tries again after the Watch could not be reached.
    func retry() async {
        guard let tracked, status == .unreachable else { return }
        status = .off
        await start(key: tracked.key, name: tracked.name, activity: tracked.activity ?? .strength)
    }

    /// The key of the workout, if the Watch was recording it.
    func trackedKey(for key: String) -> String? {
        guard let tracked, tracked.key == key, tracked.attached || tracked.result != nil else { return nil }
        return key
    }

    /// Ends the Watch workout and returns what it saved, or nil if it could not
    /// be reached in time. A Watch workout already ended on the wrist answers
    /// at once.
    func finish(key: String, timeout: Duration = .seconds(6)) async -> WatchWorkoutResult? {
        guard let tracked, tracked.key == key else { return nil }
        defer { stopTracking() }
        if let result = tracked.result { return result }
        guard session != nil else { return nil }
        send(.finish)
        return await withCheckedContinuation { continuation in
            waiting = continuation
            Task {
                try? await Task.sleep(for: timeout)
                self.resolve(nil)
            }
        }
    }

    /// Throws the Watch workout away along with the phone's.
    func discard() {
        guard tracked != nil else { return }
        send(.discard)
        stopTracking()
    }

    func pause() { if status == .running { send(.pause) } }
    func resume() { if status == .running { send(.resume) } }

    /// What the wrist should show. Sent only when it changed.
    func update(progress: WatchProgress) {
        guard status == .running, progress != lastProgress else { return }
        lastProgress = progress
        send(.progress(progress))
    }

    private func stopTracking() {
        tracked = nil
        session = nil
        status = .off
        heartRate = nil
        activeCalories = nil
        cardio = nil
        lastProgress = nil
        startTimeout?.cancel()
    }

    private func resolve(_ result: WatchWorkoutResult?) {
        guard let waiting else { return }
        self.waiting = nil
        waiting.resume(returning: result)
    }

    // MARK: Templates

    /// Keeps the Watch's start list current. Favourites first, then the rest
    /// by name; only ones with exercises, since an empty one is "Empty workout".
    func publish(templates: [WorkoutTemplate]) {
        guard WCSession.isSupported() else { return }
        guard WCSession.default.activationState == .activated else { pendingTemplates = templates; return }
        guard WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let list = templates
            .filter { !$0.exercises.isEmpty }
            .sorted { $0.favorite != $1.favorite ? $0.favorite : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .prefix(30)
            .map { WatchTemplate(id: $0.id, name: $0.name, exercises: $0.exercises.count) }
        guard let data = try? JSONEncoder().encode(Array(list)) else { return }
        try? WCSession.default.updateApplicationContext([WatchTemplate.contextKey: data])
    }

    // MARK: Mirroring

    private func attach(_ session: HKWorkoutSession) {
        session.delegate = self
        guard tracked != nil else {
            // Started on the wrist (its hello says so), or one whose phone
            // workout ended while the Watch was out of reach.
            untracked = session
            untrackedStarting = false
            Task {
                try? await Task.sleep(for: .seconds(8))
                guard self.untracked === session, !self.untrackedStarting else { return }
                self.untracked = nil
                // Saved, not thrown away: the time-based linking finds it a home.
                Self.send(.finish, over: session)
            }
            return
        }
        adopt(session)
    }

    private func adopt(_ session: HKWorkoutSession) {
        session.delegate = self
        self.session = session
        tracked?.attached = true
        startTimeout?.cancel()
        status = .running
        lastProgress = nil
        if let tracked { send(.context(key: tracked.key, name: tracked.name)) }
        // Prompts the controller to send the progress right away.
        onWristAction?(.metrics)
    }

    private func send(_ message: WatchMessage) {
        guard let session else { return }
        Self.send(message, over: session)
    }

    private static func send(_ message: WatchMessage, over session: HKWorkoutSession) {
        guard let data = message.data else { return }
        Task { try? await session.sendToRemoteWorkoutSession(data: data) }
    }

    private func received(_ message: WatchMessage, from source: HKWorkoutSession) {
        switch message {
        case .hello(let startedOnWatch, let templateId, let exerciseKey):
            guard source === untracked else { return }
            if startedOnWatch {
                untrackedStarting = true
                Task { await startRequested(StartRequest(templateId: templateId, exerciseKey: exerciseKey)) }
            } else {
                untracked = nil
                Self.send(.finish, over: source)
            }
        case .metrics(let hr, let kcal):
            guard source === session else { return }
            heartRate = hr
            activeCalories = kcal
            onWristAction?(.metrics)
        case .completeSet: if source === session { onWristAction?(.completeSet) }
        case .cardio(let figures):
            guard source === session else { return }
            cardio = figures
        case .logCardio(let setId, let distance):
            if source === session { onWristAction?(.logCardio(setId: setId, distance: distance)) }
        case .logSet(let setId, let reps, let weight):
            if source === session { onWristAction?(.logSet(setId: setId, reps: reps, weight: weight)) }
        case .skipRest: if source === session { onWristAction?(.skipRest) }
        case .addRest: if source === session { onWristAction?(.addRest) }
        case .pausedOnWatch: if source === session { onWristAction?(.pause) }
        case .resumedOnWatch: if source === session { onWristAction?(.resume) }
        case .saved(let result):
            // Kept for the finish, which may come later if it was ended on the wrist.
            if tracked != nil, result.key == nil || result.key == tracked?.key {
                tracked?.result = result
                if waiting == nil { status = .savedOnWatch }
            }
            heartRate = nil
            resolve(result)
        case .discarded:
            resolve(nil)
        default:
            break
        }
    }

    /// The wrist started a workout: start the Eternal one to go with it.
    private func startRequested(_ request: StartRequest) async {
        guard let onStartRequest else {
            queuedStart = request
            return
        }
        if let problem = await onStartRequest(request), let session = untracked {
            // The Watch keeps recording on its own; it is saved when ended there.
            untracked = nil
            Self.send(.startFailed(problem), over: session)
        }
    }

    private func ended(_ source: HKWorkoutSession) {
        if source === untracked { untracked = nil; return }
        guard source === session else { return }
        session = nil
        heartRate = nil
        if tracked != nil, status == .running { status = tracked?.result != nil ? .savedOnWatch : .off }
        resolve(tracked?.result)
    }

    fileprivate func refreshWatchState() {
        let s = WCSession.default
        hasWatchApp = s.activationState == .activated && s.isPaired && s.isWatchAppInstalled
        if let pending = pendingTemplates { pendingTemplates = nil; publish(templates: pending) }
    }
}

extension WatchWorkoutBridge: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        Task { @MainActor in WatchWorkoutBridge.shared.ended(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let messages = data.compactMap(WatchMessage.init(data:))
        Task { @MainActor in
            for message in messages { WatchWorkoutBridge.shared.received(message, from: workoutSession) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: (any Error)?) {
        Task { @MainActor in WatchWorkoutBridge.shared.ended(workoutSession) }
    }
}

extension WatchWorkoutBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in WatchWorkoutBridge.shared.refreshWatchState() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchWorkoutBridge.shared.refreshWatchState() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // A different Watch was paired: listen for it.
        session.activate()
    }
}
