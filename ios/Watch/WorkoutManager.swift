import Foundation
import HealthKit
import Observation
import WatchKit

/// The Watch's half of an Eternal workout: a strength-training session,
/// started from the iPhone app or here, and mirrored to the phone.
///
/// While it runs the Watch measures heart rate and calories, the workout
/// counts toward the rings, and the phone streams what's next so sets can be
/// ticked off from the wrist. When the phone finishes, the Watch saves the
/// workout to Health and sends its id back, so the phone links the two
/// without guessing by time.
@Observable
final class WorkoutManager: NSObject {
    static let shared = WorkoutManager()

    enum Phase: Equatable { case idle, starting, running, paused, saving, saved, failed(String) }

    private(set) var phase: Phase = .idle
    private(set) var name = "Strength training"
    private(set) var heartRate: Double?
    private(set) var activeCalories: Double = 0
    private(set) var lastResult: WatchWorkoutResult?
    /// What the phone says is next; nil until it has said.
    private(set) var progress: WatchProgress?
    /// Whether the phone is following along. False for a workout started
    /// here with the phone out of reach: it records here only.
    private(set) var phoneConnected = false
    /// Something the person should know that doesn't stop the workout.
    private(set) var notice: String?
    /// A wrist "Done" waiting for the phone to confirm, so a double tap
    /// doesn't tick off two sets.
    private(set) var awaitingSet = false
    /// The next set's reps and weight as changed with the Crown; nil until
    /// changed, and cleared when the phone moves on to another set.
    var draftReps: Int?
    var draftWeight: Double?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private(set) var builder: HKLiveWorkoutBuilder?
    /// The phone's key for this workout, once it has said.
    private var key: String?
    private var ending = false
    private var lastMetricsSent = Date.distantPast
    private var restAlarm: Task<Void, Never>?
    private var setTimeout: Task<Void, Never>?
    private var reconnect: Task<Void, Never>?
    /// Mirroring can report success while nothing reaches the phone; this
    /// notices when the phone never says which workout this is.
    private var contextTimeout: Task<Void, Never>?
    /// Started from the wrist, and the template it was started from.
    private var startedHere = false
    private var templateId: String?
    /// The phone declined this workout: don't keep knocking.
    private var standalone = false

    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    var isActive: Bool { session != nil }

    // MARK: Start

    private func authorize() async {
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        try? await store.requestAuthorization(toShare: share, read: read)
    }

    static var strengthConfiguration: HKWorkoutConfiguration {
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        return config
    }

    /// Starts a workout from the wrist, and asks the phone to start the
    /// Eternal one: from `template`, or empty.
    func startHere(template: WatchTemplate?) async {
        await start(Self.strengthConfiguration, startedHere: true, template: template)
    }

    /// Starts the workout. A repeat while one runs is the phone retrying: it
    /// lost touch, so reach out to it again rather than start a second.
    func start(_ configuration: HKWorkoutConfiguration, startedHere: Bool = false, template: WatchTemplate? = nil) async {
        if session != nil {
            if !startedHere && (key == nil || !phoneConnected) {
                standalone = false
                await mirror()
            }
            return
        }
        phase = .starting
        name = startedHere ? template?.name ?? "Empty workout" : "Strength training"
        key = nil
        heartRate = nil
        activeCalories = 0
        lastResult = nil
        progress = nil
        notice = nil
        awaitingSet = false
        ending = false
        self.startedHere = startedHere
        templateId = template?.id
        standalone = false
        await authorize()
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            attach(session, builder)
            let start = Date.now
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            phase = .running
        } catch {
            reset()
            phase = .failed("Couldn't start the workout. Check that Eternal may write workouts in Settings › Health on your iPhone.")
            return
        }
        await mirror()
    }

    /// Picks up a workout still running after the Watch app was relaunched.
    func recover() async {
        guard session == nil, let session = try? await store.recoverActiveWorkoutSession() else { return }
        attach(session, session.associatedWorkoutBuilder())
        phase = session.state == .paused ? .paused : .running
        await mirror()
    }

    private func attach(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder) {
        session.delegate = self
        builder.delegate = self
        self.session = session
        self.builder = builder
    }

    /// The workout still records without the phone; it just won't hear back,
    /// and keeps trying to reach it.
    private func mirror() async {
        guard let session else { return }
        do {
            try await session.startMirroringToCompanionDevice()
            phoneConnected = true
            // Until the phone has said which workout this is, a wrist start
            // still wants one; after, it's a reconnect.
            await send(.hello(startedOnWatch: startedHere && key == nil, templateId: templateId))
            if key == nil { watchForContext() }
        } catch {
            phoneConnected = false
            if startedHere && key == nil { notice = "Your iPhone isn't connected. Recording on the Watch only." }
            scheduleReconnect()
        }
    }

    private func watchForContext() {
        contextTimeout?.cancel()
        contextTimeout = Task {
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, session != nil, !ending, key == nil, progress == nil else { return }
            phoneConnected = false
            notice = "Can't reach Eternal on your iPhone. Recording here; end it here when you're done."
            scheduleReconnect()
        }
    }

    /// Tries the phone again in a while: it may be back in range, or its app
    /// relaunched after being closed mid-workout.
    private func scheduleReconnect() {
        guard reconnect == nil, !standalone else { return }
        reconnect = Task {
            try? await Task.sleep(for: .seconds(15))
            reconnect = nil
            guard !Task.isCancelled, session != nil, !ending, !phoneConnected, !standalone else { return }
            await mirror()
        }
    }

    // MARK: Controls

    /// From the wrist: pause here and tell the phone.
    func pauseHere() {
        session?.pause()
        Task { await send(.pausedOnWatch) }
    }

    func resumeHere() {
        session?.resume()
        Task { await send(.resumedOnWatch) }
    }

    func completeSet() {
        guard phoneConnected, !awaitingSet, progress?.exercise != nil else { return }
        awaitingSet = true
        WKInterfaceDevice.current().play(.click)
        if let p = progress, let setId = p.setId {
            let reps = draftReps ?? p.reps
            let weight = p.weight == nil ? nil : draftWeight ?? p.weight
            Task { await send(.logSet(setId: setId, reps: reps, weight: weight)) }
        } else {
            Task { await send(.completeSet) }
        }
        // The phone's progress clears it; this only stops a lost reply locking the button.
        setTimeout?.cancel()
        setTimeout = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { awaitingSet = false }
        }
    }

    func skipRest() { Task { await send(.skipRest) } }
    func addRest() { Task { await send(.addRest) } }

    /// Saves the workout to Health and tells the phone which one it is.
    func finish() async {
        guard let session, let builder, !ending else { return }
        ending = true
        phase = .saving
        cancelRestAlarm()
        let end = Date.now
        // Stopped, not ended: mirroring stays up long enough to send the id.
        session.stopActivity(with: end)
        do {
            try await builder.endCollection(at: end)
            if let key { try await builder.addMetadata([WatchMessage.metadataKey: key]) }
            if let workout = try await builder.finishWorkout() {
                let result = summary(of: workout, builder: builder)
                lastResult = result
                await send(.saved(result))
            }
            session.end()
            reset()
            phase = .saved
            WKInterfaceDevice.current().play(.success)
        } catch {
            session.end()
            reset()
            phase = .failed("Couldn't save the workout to Health.")
        }
    }

    /// Throws the workout away: the phone's was discarded.
    func discard() async {
        guard let session, let builder, !ending else { return }
        ending = true
        cancelRestAlarm()
        builder.discardWorkout()
        await send(.discarded)
        session.end()
        reset()
        phase = .idle
    }

    /// Back to waiting, after the summary was seen.
    #if DEBUG
    /// A running workout with a set to change, for simulators, where the
    /// phone's progress can't arrive. Launch with -demoSet.
    func demoSet() {
        name = "Push Day"
        phase = .running
        phoneConnected = true
        progress = WatchProgress(exercise: "Bench Press", detail: "8 × 135 lbs", done: 3, total: 12,
                                 restEndsAt: nil, paused: false, setId: "demo", reps: 8, weight: 135,
                                 metric: false, setNumber: 2, setCount: 4)
    }
    #endif

    func dismiss() {
        guard session == nil else { return }
        phase = .idle
        lastResult = nil
    }

    private func reset() {
        session = nil
        builder = nil
        key = nil
        ending = false
        progress = nil
        phoneConnected = false
        awaitingSet = false
        setTimeout?.cancel()
        reconnect?.cancel()
        reconnect = nil
        contextTimeout?.cancel()
        startedHere = false
        templateId = nil
    }

    private func summary(of workout: HKWorkout, builder: HKLiveWorkoutBuilder) -> WatchWorkoutResult {
        let heart = builder.statistics(for: HKQuantityType(.heartRate))
        let energy = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        return WatchWorkoutResult(
            workoutId: workout.uuid.uuidString, key: key,
            start: workout.startDate, end: workout.endDate,
            activeSeconds: workout.duration,
            activeCalories: energy.flatMap { $0 > 0 ? $0 : nil },
            avgHeartRate: heart?.averageQuantity()?.doubleValue(for: Self.bpm),
            maxHeartRate: heart?.maximumQuantity()?.doubleValue(for: Self.bpm))
    }

    // MARK: Rest

    /// A tap on the wrist when rest is over: the Watch is where it's felt.
    private func scheduleRestAlarm(_ end: Date?) {
        cancelRestAlarm()
        guard let end, end > .now else { return }
        restAlarm = Task {
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(.notification)
        }
    }

    private func cancelRestAlarm() {
        restAlarm?.cancel()
        restAlarm = nil
    }

    // MARK: Phone

    private func send(_ message: WatchMessage) async {
        guard let session, phoneConnected, let data = message.data else { return }
        try? await session.sendToRemoteWorkoutSession(data: data)
    }

    private func received(_ message: WatchMessage) async {
        switch message {
        case .context(let key, let name):
            self.key = key
            self.name = name
            notice = nil
            phoneConnected = true
            contextTimeout?.cancel()
        case .progress(let p):
            let restChanged = p.restEndsAt != progress?.restEndsAt
            if p.setId != progress?.setId { draftReps = nil; draftWeight = nil }
            progress = p
            awaitingSet = false
            if restChanged { scheduleRestAlarm(p.restEndsAt) }
        case .finish: await finish()
        case .discard: await discard()
        case .pause: session?.pause()
        case .resume: session?.resume()
        case .startFailed(let reason):
            // The phone let go of this one: it records here only.
            phoneConnected = false
            standalone = true
            notice = "\(reason) The Watch keeps recording; end it here when you're done."
        default: break
        }
    }

    fileprivate func stateChanged(to state: HKWorkoutSessionState) {
        switch state {
        case .running: if !ending { phase = .running }
        case .paused: if !ending { phase = .paused }
        case .ended:
            // Ended from outside (the system): nothing to save.
            if !ending && session != nil { reset(); phase = .idle }
        default: break
        }
    }

    fileprivate func collected(heartRate: Double?, calories: Double?) {
        if let heartRate { self.heartRate = heartRate }
        if let calories { activeCalories = calories }
        // Often enough to look live, rarely enough to spare the battery.
        guard Date.now.timeIntervalSince(lastMetricsSent) >= 5 else { return }
        lastMetricsSent = .now
        Task { await send(.metrics(heartRate: self.heartRate, calories: activeCalories)) }
    }

    fileprivate func disconnected() {
        phoneConnected = false
        if session != nil && !ending { scheduleReconnect() }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.stateChanged(to: toState) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let messages = data.compactMap(WatchMessage.init(data:))
        Task { @MainActor in
            for message in messages { await self.received(message) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: (any Error)?) {
        Task { @MainActor in self.disconnected() }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heart = collectedTypes.contains(HKQuantityType(.heartRate))
            ? workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: bpm) : nil
        let energy = collectedTypes.contains(HKQuantityType(.activeEnergyBurned))
            ? workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) : nil
        Task { @MainActor in self.collected(heartRate: heart, calories: energy) }
    }
}
