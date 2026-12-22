import Foundation
import Observation
import UIKit

/// The workout in progress.
///
/// The server keeps one active workout per person (`userStats.activeWorkoutData`),
/// shared with the web app, so a session started at the gym on the phone can
/// be finished on the laptop and the other way round. This controller keeps a
/// local copy that is the source of truth on this device:
///
/// - every edit is written to disk first, so a killed app or a dead zone in
///   the basement loses nothing;
/// - edits reach the server as a debounced PATCH carrying the optimistic
///   `version`; a 409 means another device wrote in between, and the phone
///   re-reads the version and writes its state again;
/// - finishing uses the same Idempotency-Key format as the web
///   (`complete:<template>:<startedAt ms>`), so a retried or cross-device
///   completion is logged exactly once. With no signal it is queued and sent
///   on the next launch or return to the foreground.
@Observable
final class WorkoutController {
    struct PendingCompletion: Codable {
        var idempotencyKey: String
        var duration: Int
        var notes: String
        var completedAt: Date
        var workoutName: String
        var startedAt: Date
        var snapshot: ActiveSession
        /// What to save to Apple Health once the server has the session.
        /// Optional so completions queued by older builds still load.
        var health: HealthWorkoutDraft?
        /// Set when the Watch was recording this workout: Health then holds
        /// off writing Eternal's own copy until the Watch's has had time to
        /// arrive and be linked.
        var watchKey: String?
        /// The unit its weights are in, in case the account's changes before
        /// this arrives.
        var useMetric: Bool?
        /// Whether the server had this workout open. When it didn't, there is
        /// no stored copy to bring up to date, only someone else's to spoil.
        var registered: Bool?
        /// What the Watch saved, when it answered the finish in time.
        var watchWorkout: WatchWorkoutResult?
    }

    /// `phoneOnly`: another device has a workout of its own open, so this one
    /// stays here until it's finished.
    enum SyncState: Equatable { case synced, saving, offline, conflict, phoneOnly }

    private(set) var active: ActiveSession?
    private(set) var syncState: SyncState = .synced
    /// When the rest countdown ends; nil when no rest is running.
    private(set) var restEndsAt: Date? { didSet { if restEndsAt != oldValue { saveRest() } } }
    /// Wakes when the rest ends, so a cardio set's clock starts on time
    /// even with nothing on screen to notice.
    private var restWake: Task<Void, Never>?

    /// The clock on the cardio set in progress. It starts when the set comes
    /// up (at the start, or when the rest before it ends) and runs on the
    /// workout's own time, so a pause stops it too.
    nonisolated struct CardioTimer: Codable, Equatable, Sendable {
        var setId: String
        /// The workout's elapsed seconds when the set began.
        var startElapsed: Double
        /// The Watch's whole-workout distance then, when it measures one.
        var distanceBase: Double?
        /// What the set held when the clock started: an edit since wins.
        var seededDuration: Double?
        var seededDistance: Double?
    }

    private(set) var cardioTimer: CardioTimer? = UserDefaults.standard.data(forKey: WorkoutController.cardioTimerKey)
        .flatMap { try? JSONDecoder().decode(CardioTimer.self, from: $0) } {
        didSet {
            guard cardioTimer != oldValue else { return }
            UserDefaults.standard.set(cardioTimer.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.cardioTimerKey)
        }
    }
    private static let cardioTimerKey = "cardioTimer"
    private(set) var restTotal: TimeInterval = 0
    /// Finished workouts the server has not confirmed yet, oldest first. A
    /// queue, not one slot: a second workout finished with no signal used to
    /// overwrite the first one's only copy.
    private(set) var pendingCompletions: [PendingCompletion] = []
    /// Why the server turned the oldest queued workout down, when it answered
    /// but did not save it. The workout stays queued either way.
    private(set) var completionProblem: String?
    var lastResult: CompletionResult?
    /// What the Watch measured for the workout just finished, for the results screen.
    private(set) var lastWatchWorkout: WatchWorkoutResult?
    /// When the Live Activity last took new Watch figures; they change every
    /// few seconds, and the activity has an update budget.
    private var watchFiguresShownAt = Date.distantPast

    var hasUnsentWorkouts: Bool { !pendingCompletions.isEmpty }

    private let api: APIClient
    private var dirty = false
    /// Whether the server has the workout in progress. False for one started
    /// with no signal, until it can be handed over.
    private var registered = true
    /// Workouts finished or discarded here, newest last. If the server still
    /// shows one (the discard never reached it), it is ended there, not
    /// brought back here.
    private var closedKeys: [String] = Storage.load([String].self, from: Storage.closedFile) ?? []
    private var syncTask: Task<Void, Never>?
    private let liveActivity = LiveActivityController()
    /// Resolves an exercise key against the library; set by AppModel. Used to
    /// tell cardio from strength for Apple Health.
    var exerciseLookup: (String) -> LibraryExercise? = { _ in nil }

    init(api: APIClient) {
        self.api = api
        active = Storage.load(ActiveSession.self, from: Storage.activeFile)
        pendingCompletions = Storage.load([PendingCompletion].self, from: Storage.pendingQueueFile) ?? []
        // Builds before the queue kept a single completion in its own file.
        if let legacy = Storage.load(PendingCompletion.self, from: Storage.pendingFile) {
            if !pendingCompletions.contains(where: { $0.idempotencyKey == legacy.idempotencyKey }) {
                pendingCompletions.insert(legacy, at: 0)
            }
            Storage.save(pendingCompletions, to: Storage.pendingQueueFile)
            Storage.remove(Storage.pendingFile)
        }
        dirty = Storage.load(Bool.self, from: Storage.dirtyFile) ?? false
        registered = Storage.load(Bool.self, from: Storage.registeredFile) ?? true
        // iOS often closes an app behind a locked screen, mid-rest included.
        if active != nil, let rest = Storage.load(Rest.self, from: Storage.restFile), rest.endsAt > .now {
            restTotal = rest.total
            restEndsAt = rest.endsAt
            wakeAfterRest(rest.endsAt)
        }
    }

    private struct Rest: Codable { var endsAt: Date; var total: TimeInterval }

    private func saveRest() {
        if let restEndsAt { Storage.save(Rest(endsAt: restEndsAt, total: restTotal), to: Storage.restFile) }
        else { Storage.remove(Storage.restFile) }
    }

    var isRunning: Bool { active?.isTimerActive ?? false }

    // MARK: Lifecycle

    /// Reconciles with the server: adopts a workout started elsewhere, drops
    /// one finished or discarded elsewhere, and flushes anything queued.
    func reconcile() async {
        await flushPending()
        await HealthSync.shared.flush()
        do {
            let envelope: ActiveSessionEnvelope = try await api.getFresh("api/session/active")
            let remote = envelope.activeSession.map(Self.normalised)
            let local = active.map { WorkoutMerge.Local(session: $0, dirty: dirty, registered: registered) }
            switch WorkoutMerge.decide(local: local, remote: remote,
                                       finishing: Set(pendingCompletions.map(\.idempotencyKey)), closed: Set(closedKeys)) {
            case .nothing: break
            case .adoptRemote:
                if let remote { setActive(remote, dirty: false, registered: true) }
            case .dropLocal: clearLocal()
            case .register:
                if let mine = active { setActive(mine, dirty: true, registered: false) }
                scheduleSync(immediately: true)
            case .resend:
                if var mine = active {
                    mine.version = remote?.version
                    setActive(mine, dirty: true, registered: true)
                }
                scheduleSync(immediately: true)
            case .keepOnPhone:
                if let mine = active { setActive(mine, dirty: true, registered: false) }
                syncState = .phoneOnly
            case .endRemote:
                if let remote { await endOnServer(remote) }
                // With that one gone, there's room for the workout here.
                if active != nil, dirty || !registered { scheduleSync(immediately: true) }
            }
        } catch {
            if dirty { syncState = .offline }
        }
        refreshLiveActivity()
    }

    /// Ends one workout on the server, and only that one: a workout another
    /// device started since is left alone. Retried by `reconcile`.
    private func endOnServer(_ session: ActiveSession) async {
        guard let started = session.startedAt else { return }
        try? await api.sendIgnoringResult("DELETE", "api/session/active", query: ["startedAt": JSONCoding.isoString(started)])
    }

    private func close(_ key: String) {
        closedKeys.removeAll { $0 == key }
        closedKeys = Array((closedKeys + [key]).suffix(30))
        Storage.save(closedKeys, to: Storage.closedFile)
    }

    enum StartError: LocalizedError {
        case alreadyActive
        var errorDescription: String? { "You already have a workout running. Finish or discard it first." }
    }

    func start(_ template: WorkoutTemplate) async throws {
        guard let data = template.workoutData else { return }
        try await start(templateId: template.id, name: template.name, data: data)
    }

    /// The template id the server accepts for a workout with no saved template behind it.
    static let adhocTemplateId = "adhoc"

    var isAdhoc: Bool { active?.templateId == Self.adhocTemplateId }

    /// Start with nothing planned; exercises are added as they happen. Named for
    /// when it is ("Thursday evening"), so History reads naturally without any typing.
    func startEmpty() async throws {
        let name = Self.adhocName(for: .now)
        let data = TemplateData(metadata: TemplateMetadata(name: name, workoutType: "strength"), exercises: [])
        try await start(templateId: Self.adhocTemplateId, name: name, data: data)
    }

    /// A built plan, started without saving it as a template first.
    func startPlan(name: String, data: TemplateData) async throws {
        try await start(templateId: Self.adhocTemplateId, name: name, data: data)
    }

    /// A run, ride or swim on its own: one cardio exercise, named for it.
    func startCardio(_ lib: LibraryExercise) async throws {
        let exercise = TemplateExercise(id: "exercise-\(Int(Date.now.timeIntervalSince1970 * 1000))", exerciseKey: lib.key,
                                        name: lib.name, muscles: lib.muscles, equipment: lib.equipment, perSide: lib.perSide,
                                        sets: [TemplateSet(id: "set-1", type: "standard", targetWeight: 0, restTime: 0)],
                                        restBetweenSets: 0)
        let data = TemplateData(metadata: TemplateMetadata(name: lib.name, workoutType: "cardio"), exercises: [exercise])
        try await start(templateId: Self.adhocTemplateId, name: lib.name, data: data)
    }

    static func adhocName(for date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let part = switch hour {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<22: "evening"
        default: "night"
        }
        return "\(date.formatted(.dateTime.weekday(.wide))) \(part)"
    }

    /// The server is asked first, briefly, because it knows if a workout is
    /// already open on another device. With no answer the workout starts here
    /// anyway and is handed over when there's a connection.
    private func start(templateId: String, name: String, data: TemplateData, retrying: Bool = true) async throws {
        guard active == nil else { throw StartError.alreadyActive }
        // To the millisecond, as the server keeps it: the start is the workout's identity.
        let now = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 * 1000).rounded() / 1000)
        var session = ActiveSession(templateId: templateId, templateName: name, originalTemplate: data,
                                    startedAt: now, performance: [:], sessionNotes: "", isTimerActive: true,
                                    accumulatedSeconds: 0, segmentStartedAt: now, version: 1)
        var known = false
        do {
            let answer = try await register(session, timeout: 5)
            session.version = answer.version
            // Servers before 4.3 choose the start themselves.
            if let theirs = answer.startedAt { session.startedAt = theirs; session.segmentStartedAt = theirs }
            known = true
        } catch let error as APIError where error.isConnectivity {
            // Started here; `scheduleSync` hands it over.
        } catch RegisterError.another {
            await reconcile()
            // What was in the way was a workout already over on this phone.
            if active == nil, retrying { return try await start(templateId: templateId, name: name, data: data, retrying: false) }
            throw StartError.alreadyActive
        }
        // Two taps, or the Watch at the same moment: the first one stands.
        guard active == nil else { throw StartError.alreadyActive }
        session = Self.normalised(session)
        seedPerformance(&session)
        setActive(session, dirty: true, registered: known)
        Haptics.start()
        if known { scheduleSync(immediately: true) } else { syncState = .offline }
        lastWatchWorkout = nil
        liveActivity.start(name: session.templateName, state: activityState())
        let key = Self.completionKey(session)
        let activity = watchActivity(for: session.template)
        cardioTimer = nil
        armCardioTimer()
        Task { await WatchWorkoutBridge.shared.start(key: key, name: session.templateName, activity: activity) }
    }

    private enum RegisterError: Error { case another }

    /// Gives the server a workout that started on this phone. Answering
    /// "already active" about this very workout (an earlier try whose reply
    /// was lost) counts as done.
    private func register(_ session: ActiveSession, timeout: TimeInterval? = nil) async throws -> (version: Int?, startedAt: Date?) {
        struct Payload: Encodable { let templateId: String; let templateName: String; let template: TemplateData; let startedAt: Date? }
        do {
            let envelope: ActiveSessionEnvelope = try await api.send("POST", "api/session/active",
                body: Payload(templateId: session.templateId, templateName: session.templateName,
                              template: session.originalTemplate, startedAt: session.startedAt), timeout: timeout)
            return (envelope.activeSession?.version, envelope.activeSession?.startedAt)
        } catch APIError.server(let status, _) where status == 409 {
            let envelope: ActiveSessionEnvelope = try await api.getFresh("api/session/active")
            guard let remote = envelope.activeSession, WorkoutMerge.same(remote, session) else { throw RegisterError.another }
            return (remote.version, nil)
        }
    }

    /// Identifies a workout from its start: the completion's idempotency key,
    /// and the key the Watch's workout carries.
    static func completionKey(_ session: ActiveSession) -> String {
        WorkoutMerge.key(session)
    }

    /// Pairs the Watch with the workout already running here: one started on
    /// the wrist while this one was open, or the Watch turned on mid-workout.
    func joinWatch() async {
        guard let active else { return }
        await WatchWorkoutBridge.shared.start(key: Self.completionKey(active), name: active.templateName,
                                              activity: watchActivity(for: active.template))
        refreshLiveActivity()
    }

    /// Something asked for on the Watch.
    func handleWrist(_ action: WatchWorkoutBridge.WristAction) {
        guard active != nil else { return }
        switch action {
        case .completeSet: Task { await completeNextSet() }
        case .logSet(let setId, let reps, let weight): Task { await logSet(setId: setId, reps: reps, weight: weight) }
        case .logCardio(let setId, let distance): Task { await logCardio(setId: setId, watchDistance: distance) }
        case .skipRest: skipRest()
        case .addRest: adjustRest(by: RestStep.seconds)
        case .pause: if isRunning { togglePause() }
        case .resume: if !isRunning { togglePause() }
        case .metrics:
            if Date.now.timeIntervalSince(watchFiguresShownAt) >= 15 { refreshLiveActivity() }
            else { pushProgressToWatch() }
        }
    }

    func discard() async {
        WatchWorkoutBridge.shared.discard()
        restEndsAt = nil
        guard let session = active else { return }
        // Remembered before anything is sent: with no signal, the next
        // reconcile ends it on the server instead of bringing it back.
        close(Self.completionKey(session))
        clearLocal()
        await endOnServer(session)
    }

    /// Finishes the workout. Returns the server's result, or nil when it was
    /// queued for later because the server could not be reached.
    func finish(notes: String) async -> CompletionResult? {
        guard var session = active else { return nil }
        if isRunning { pauseInPlace(&session) }
        session.sessionNotes = notes
        setActive(session, dirty: true)
        let started = session.startedAt ?? .now
        let duration = Int(elapsed(of: session).rounded())
        let completedAt = Date.now
        let key = Self.completionKey(session)
        let watchKey = WatchWorkoutBridge.shared.trackedKey(for: key)
        let watchWorkout = await WatchWorkoutBridge.shared.finish(key: key)
        lastWatchWorkout = watchWorkout
        let pending = PendingCompletion(
            idempotencyKey: key,
            duration: duration,
            notes: notes,
            completedAt: completedAt,
            workoutName: session.templateName,
            startedAt: started,
            snapshot: session,
            health: HealthWorkoutDraft.make(name: session.templateName, start: started, end: completedAt,
                                            activeSeconds: duration, session: session, lookup: exerciseLookup),
            watchKey: watchKey,
            useMetric: AppModel.useMetricSnapshot,
            registered: registered,
            watchWorkout: watchWorkout
        )
        enqueue(pending)
        restEndsAt = nil
        Notifications.cancelRest()

        let result = await sendCompletion(pending)
        liveActivity.end()
        clearLocal()
        lastResult = result
        return result
    }

    private func enqueue(_ pending: PendingCompletion) {
        pendingCompletions.removeAll { $0.idempotencyKey == pending.idempotencyKey }
        pendingCompletions.append(pending)
        Storage.save(pendingCompletions, to: Storage.pendingQueueFile)
    }

    private func dequeue(_ key: String) {
        close(key)
        pendingCompletions.removeAll { $0.idempotencyKey == key }
        if pendingCompletions.isEmpty { Storage.remove(Storage.pendingQueueFile) }
        else { Storage.save(pendingCompletions, to: Storage.pendingQueueFile) }
    }

    /// Sends one finished workout. Returns the server's result, or nil while it
    /// stays queued. It leaves the queue only when the server confirms the
    /// workout is saved — now or by an earlier attempt — never on a guess.
    private func sendCompletion(_ pending: PendingCompletion) async -> CompletionResult? {
        // Servers before 4.1 complete from their stored copy, so bring it up to
        // date first. Best effort: a current server takes the snapshot below,
        // and a 404 here (nothing stored) no longer means anything.
        if pending.registered != false { _ = try? await pushState(pending.snapshot) }
        do {
            struct Payload: Encodable {
                let duration: Int; let notes: String; let completedAt: Date; let snapshot: JSONValue; let useMetric: Bool?
            }
            let result: CompletionResult = try await api.send(
                "POST", "api/session/active/complete",
                body: Payload(duration: pending.duration, notes: pending.notes, completedAt: pending.completedAt,
                              snapshot: try Self.snapshotBody(pending.snapshot), useMetric: pending.useMetric),
                headers: ["Idempotency-Key": pending.idempotencyKey])
            dequeue(pending.idempotencyKey)
            completionProblem = nil
            // A replay of a completion already sent carries the same session id,
            // so Health still gets exactly one workout.
            if let id = result.session?.id {
                // A Watch workout already saved for the same training stands
                // for this one in Health; writing another would count it twice.
                let linker = HealthLinker(api: api)
                var linked = false
                if let watch = pending.watchWorkout { linked = await linker.link(sessionId: id, watch: watch) }
                if !linked { linked = await linker.linkIfRecorded(sessionId: id, start: pending.startedAt, end: pending.completedAt) }
                if !linked {
                    let draft = pending.health ?? HealthWorkoutDraft.make(
                        name: pending.workoutName, start: pending.startedAt, end: pending.completedAt,
                        activeSeconds: pending.duration, session: pending.snapshot, lookup: exerciseLookup)
                    // The Watch recorded it but its workout isn't here yet: give
                    // it a few hours to sync and link before writing our own.
                    let hold = pending.watchKey != nil ? pending.completedAt.addingTimeInterval(3 * 3600) : nil
                    await HealthSync.shared.record(sessionId: id, draft: draft, holdUntil: hold)
                }
            }
            return result
        } catch let error as APIError {
            switch error {
            case .offline, .timedOut, .unauthorized, .notConfigured:
                // Retried on the next launch or return to the foreground.
                break
            case .server(let status, _) where status == 409 || status == 429 || status >= 500:
                // 409 is the same completion still being written by an earlier
                // attempt; the retry gets its stored result.
                break
            case .server(_, let message):
                completionProblem = "Your server didn't accept this workout: \(message) It's kept on this phone and will be sent again."
            case .decoding:
                // Saved, but the answer was unreadable: it will replay as a duplicate.
                break
            }
            return nil
        } catch {
            return nil
        }
    }

    /// The workout exactly as this phone holds it, for the server to save.
    private static func snapshotBody(_ s: ActiveSession) throws -> JSONValue {
        var body: [String: JSONValue] = [
            "templateId": .string(s.templateId),
            "templateName": .string(s.templateName),
            "originalTemplate": try .from(s.originalTemplate),
            "performance": try .from(s.performance),
            "sessionNotes": .string(s.sessionNotes ?? ""),
            "accumulatedSeconds": .number((s.accumulatedSeconds ?? 0).rounded()),
        ]
        if let started = s.startedAt { body["startedAt"] = .string(JSONCoding.isoString(started)) }
        if let modified = s.modifiedTemplate { body["modifiedTemplate"] = try .from(modified) }
        return .object(body)
    }

    /// Sends queued completions, oldest first. Called on launch and on return
    /// to the foreground. Stops at the first that can't be sent, so they arrive
    /// in the order they were finished.
    func flushPending() async {
        for pending in pendingCompletions {
            guard let result = await sendCompletion(pending) else { return }
            lastResult = result
        }
    }

    // MARK: Timer

    func elapsed(at now: Date = .now) -> TimeInterval {
        guard let active else { return 0 }
        return elapsed(of: active, at: now)
    }

    private func elapsed(of session: ActiveSession, at now: Date = .now) -> TimeInterval {
        let accumulated = session.accumulatedSeconds ?? 0
        guard session.isTimerActive ?? false, let origin = session.segmentStartedAt ?? session.startedAt else { return max(0, accumulated) }
        return max(0, accumulated + now.timeIntervalSince(origin))
    }

    func togglePause() {
        guard var session = active else { return }
        if session.isTimerActive ?? false {
            pauseInPlace(&session)
            WatchWorkoutBridge.shared.pause()
        } else {
            WatchWorkoutBridge.shared.resume()
            session.isTimerActive = true
            session.segmentStartedAt = .now
            session.lastPauseTime = nil
        }
        session.pausedTime = (session.accumulatedSeconds ?? 0).rounded()
        commit(session)
    }

    private func pauseInPlace(_ session: inout ActiveSession) {
        session.accumulatedSeconds = elapsed(of: session)
        session.segmentStartedAt = nil
        session.isTimerActive = false
        session.lastPauseTime = .now
    }

    // MARK: Rest

    func startRest(seconds: TimeInterval) {
        guard seconds > 0 else { return }
        restTotal = seconds
        let end = Date.now.addingTimeInterval(seconds)
        restEndsAt = end
        Notifications.scheduleRest(at: end, next: nextSetDescription())
        wakeAfterRest(end)
        refreshLiveActivity()
    }

    private func wakeAfterRest(_ end: Date) {
        restWake?.cancel()
        restWake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow) + 0.2))
            guard !Task.isCancelled, let self, self.restEndsAt == end else { return }
            self.restEndsAt = nil
            self.armCardioTimer(turnCameAt: end)
            self.refreshLiveActivity()
        }
    }

    func adjustRest(by delta: TimeInterval) {
        guard let end = restEndsAt else { return }
        let next = end.addingTimeInterval(delta)
        if next <= .now { skipRest(); return }
        restTotal = max(restTotal + delta, next.timeIntervalSinceNow)
        restEndsAt = next
        Notifications.scheduleRest(at: next, next: nextSetDescription())
        wakeAfterRest(next)
        refreshLiveActivity()
    }

    func skipRest() {
        restEndsAt = nil
        Notifications.cancelRest()
        refreshLiveActivity()
    }

    /// Called by the view once the countdown passes zero while on screen.
    func restFinished() {
        guard restEndsAt != nil else { return }
        restEndsAt = nil
        Haptics.restOver()
        refreshLiveActivity()
    }

    // MARK: Sets

    func performance(for exercise: TemplateExercise) -> ExercisePerformance {
        active?.performance[exercise.id] ?? Self.seed(exercise)
    }

    func update(exercise: TemplateExercise, setId: String, _ change: (inout PerformedSet) -> Void) {
        guard var session = active else { return }
        var perf = session.performance[exercise.id] ?? Self.seed(exercise)
        guard let i = perf.sets.firstIndex(where: { $0.setId == setId }) else { return }
        change(&perf.sets[i])
        perf.totalVolume = Volume.sets(perf.sets, perSide: exercise.perSide)
        session.performance[exercise.id] = perf
        commit(session)
    }

    func toggleComplete(exercise: TemplateExercise, setId: String) {
        // Ticking off the cardio set on the clock: its time and the Watch's
        // distance go in first.
        if cardioTimer?.setId == setId,
           let set = performance(for: exercise).sets.first(where: { $0.setId == setId }), !set.completed {
            fillCardio(exercise: exercise, setId: setId, watchDistance: WatchWorkoutBridge.shared.cardio?.distance)
        }
        var nowComplete = false
        update(exercise: exercise, setId: setId) { set in
            set.completed.toggle()
            set.skipped = false
            nowComplete = set.completed
        }
        if nowComplete {
            // Rigid, like a plate landing, for a set; a success pattern when it closes out the exercise.
            if performance(for: exercise).sets.allSatisfy({ $0.completed || $0.isSkipped }) {
                Haptics.exerciseDone()
            } else {
                Haptics.setDone()
            }
            let templateSet = exercise.sets.first { $0.id == setId }
            let rest = templateSet?.restTime ?? exercise.restBetweenSets ?? 90
            if let next = nextUp, let superset = active?.template.superset(containing: exercise.id),
               superset.exercises.contains(next.exercise.id), next.exercise.id != superset.exercises.first {
                // Mid-round in a superset: straight on to the next lift, no rest.
                skipRest()
            } else if let superset = active?.template.superset(containing: exercise.id), hasWorkLeft {
                // A superset round is done: one rest for the whole round.
                startRest(seconds: superset.restBetweenSupersets ?? rest)
            } else if hasWorkLeft {
                startRest(seconds: rest)
            } else {
                skipRest()
            }
        }
        refreshLiveActivity()
    }

    func skip(exercise: TemplateExercise, setId: String) {
        update(exercise: exercise, setId: setId) { $0.skipped = true; $0.completed = false }
        refreshLiveActivity()
    }

    func addSet(to exercise: TemplateExercise) {
        guard var session = active else { return }
        var template = session.template
        guard let ei = template.exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        let last = template.exercises[ei].sets.last
        let newId = "extra-set-\(Int(Date.now.timeIntervalSince1970 * 1000))"
        var newSet = last ?? TemplateSet(id: newId, targetReps: .exact(10), targetWeight: 0, restTime: 60)
        newSet.id = newId
        template.exercises[ei].sets.append(newSet)
        session.modifiedTemplate = template
        var perf = session.performance[exercise.id] ?? Self.seed(exercise)
        let previous = perf.sets.last
        perf.sets.append(PerformedSet(setId: newId,
                                      actualReps: previous?.actualReps ?? newSet.targetReps?.low,
                                      actualWeight: previous?.actualWeight ?? newSet.targetWeight,
                                      actualDuration: previous?.actualDuration ?? newSet.targetDuration,
                                      actualDistance: previous?.actualDistance ?? newSet.targetDistance))
        session.performance[exercise.id] = perf
        commit(session)
    }

    /// A copy of a set straight after it, with its numbers, not yet done.
    func duplicateSet(in exercise: TemplateExercise, setId: String) {
        guard var session = active else { return }
        var template = session.template
        guard let ei = template.exercises.firstIndex(where: { $0.id == exercise.id }),
              let si = template.exercises[ei].sets.firstIndex(where: { $0.id == setId }) else { return }
        let newId = "extra-set-\(Int(Date.now.timeIntervalSince1970 * 1000))"
        var copy = template.exercises[ei].sets[si]
        copy.id = newId
        template.exercises[ei].sets.insert(copy, at: si + 1)
        session.modifiedTemplate = template
        var perf = session.performance[exercise.id] ?? Self.seed(exercise)
        let pi = perf.sets.firstIndex { $0.setId == setId }
        var done = pi.map { perf.sets[$0] } ?? PerformedSet(setId: newId)
        done.setId = newId
        done.completed = false
        done.skipped = false
        perf.sets.insert(done, at: pi.map { $0 + 1 } ?? perf.sets.count)
        session.performance[exercise.id] = perf
        commit(session)
        refreshLiveActivity()
    }

    /// The numbers the set editor changes.
    enum SetField: Hashable, Sendable { case reps, weight, duration, distance, rpe }

    /// Writes what the set editor holds, in one save however many ticks the
    /// dial moved. `following` copies the changed numbers to every later set
    /// not yet done; off, those sets get back what they had when the editor
    /// opened (`originals`), so switching it back is an undo.
    func applyEdit(exercise: TemplateExercise, setId: String, edited: PerformedSet, fields: Set<SetField>,
                   following: Bool, originals: [String: PerformedSet]) {
        guard var session = active else { return }
        var perf = session.performance[exercise.id] ?? Self.seed(exercise)
        guard let i = perf.sets.firstIndex(where: { $0.setId == setId }) else { return }
        func copy(_ fields: Set<SetField>, from src: PerformedSet, to dst: inout PerformedSet) {
            if fields.contains(.reps) { dst.actualReps = src.actualReps }
            if fields.contains(.weight) { dst.actualWeight = src.actualWeight }
            if fields.contains(.duration) { dst.actualDuration = src.actualDuration }
            if fields.contains(.distance) { dst.actualDistance = src.actualDistance }
            if fields.contains(.rpe) { dst.actualRpe = src.actualRpe }
        }
        copy([.reps, .weight, .duration, .distance, .rpe], from: edited, to: &perf.sets[i])
        // Effort belongs to the set that was lifted, never copied forward.
        let carried = fields.subtracting([.rpe])
        for j in perf.sets.indices where j > i && !perf.sets[j].isDone {
            if following {
                copy(carried, from: edited, to: &perf.sets[j])
            } else if let before = originals[perf.sets[j].setId] {
                copy([.reps, .weight, .duration, .distance], from: before, to: &perf.sets[j])
            }
        }
        perf.totalVolume = Volume.sets(perf.sets, perSide: exercise.perSide)
        guard perf != session.performance[exercise.id] else { return }
        session.performance[exercise.id] = perf
        commit(session)
    }

    /// Gives every later set that isn't done yet this set's numbers.
    func copyToFollowing(in exercise: TemplateExercise, setId: String) {
        guard var session = active, var perf = session.performance[exercise.id],
              let i = perf.sets.firstIndex(where: { $0.setId == setId }) else { return }
        let source = perf.sets[i]
        for j in perf.sets.indices where j > i && !perf.sets[j].isDone {
            perf.sets[j].actualReps = source.actualReps
            perf.sets[j].actualWeight = source.actualWeight
            perf.sets[j].actualDuration = source.actualDuration
            perf.sets[j].actualDistance = source.actualDistance
        }
        session.performance[exercise.id] = perf
        commit(session)
        refreshLiveActivity()
    }

    /// Standard, warm-up or drop set.
    func setType(_ type: String, in exercise: TemplateExercise, setId: String) {
        editTemplate { data in
            guard let ei = data.exercises.firstIndex(where: { $0.id == exercise.id }),
                  let si = data.exercises[ei].sets.firstIndex(where: { $0.id == setId }) else { return }
            data.exercises[ei].sets[si].type = type
        }
    }

    func unskip(exercise: TemplateExercise, setId: String) {
        update(exercise: exercise, setId: setId) { $0.skipped = false }
        refreshLiveActivity()
    }

    /// Returns what puts it back, for Undo; nil when nothing was removed.
    @discardableResult
    func removeSet(from exercise: TemplateExercise, setId: String) -> (() -> Void)? {
        guard var session = active else { return nil }
        var template = session.template
        guard let ei = template.exercises.firstIndex(where: { $0.id == exercise.id }),
              template.exercises[ei].sets.count > 1 else { return nil }
        let key = Self.completionKey(session)
        let planned = template.exercises[ei].sets.firstIndex { $0.id == setId }.map { ($0, template.exercises[ei].sets[$0]) }
        let sets = session.performance[exercise.id]?.sets ?? []
        let performed = sets.firstIndex { $0.setId == setId }.map { ($0, sets[$0]) }
        template.exercises[ei].sets.removeAll { $0.id == setId }
        session.modifiedTemplate = template
        session.performance[exercise.id]?.sets.removeAll { $0.setId == setId }
        if let p = session.performance[exercise.id] {
            session.performance[exercise.id]?.totalVolume = Volume.sets(p.sets, perSide: exercise.perSide)
        }
        commit(session)
        return { [weak self] in
            // Only its own set goes back: whatever was done since stays.
            guard let self, var session = self.active, Self.completionKey(session) == key else { return }
            var template = session.template
            guard let ei = template.exercises.firstIndex(where: { $0.id == exercise.id }),
                  !(session.performance[exercise.id]?.sets.contains { $0.setId == setId } ?? false) else { return }
            if let (i, set) = planned { template.exercises[ei].sets.insert(set, at: min(i, template.exercises[ei].sets.count)) }
            session.modifiedTemplate = template
            if let (i, set) = performed, var perf = session.performance[exercise.id] {
                perf.sets.insert(set, at: min(i, perf.sets.count))
                perf.totalVolume = Volume.sets(perf.sets, perSide: exercise.perSide)
                session.performance[exercise.id] = perf
            }
            self.commit(session)
        }
    }

    /// Adds a lift mid-workout. With a previous performance it starts from what
    /// you did last time (same number of sets, same numbers), so an unplanned
    /// session is as quick to log as a planned one.
    func addExercise(_ lib: LibraryExercise, last: LastPerformance? = nil) {
        guard var session = active else { return }
        var template = session.template
        let id = "exercise-\(Int(Date.now.timeIntervalSince1970 * 1000))"
        var sets: [TemplateSet]
        if lib.isCardio {
            // No made-up time: the set's clock measures it.
            sets = [TemplateSet(id: "set-1", type: "standard", targetWeight: 0, restTime: 0)]
        } else {
            let previous = (last?.sets ?? []).filter { ($0.reps ?? 0) > 0 }.prefix(6)
            sets = previous.enumerated().map { i, v in
                TemplateSet(id: "set-\(i + 1)", type: "standard", targetReps: .exact(v.reps ?? 10),
                            targetWeight: v.weight ?? 0, restTime: 60)
            }
            if sets.isEmpty {
                sets = [TemplateSet(id: "set-1", type: "standard", targetReps: .exact(10), targetWeight: 0, restTime: 60)]
            }
        }
        let exercise = TemplateExercise(id: id, exerciseKey: lib.key, name: lib.name, muscles: lib.muscles,
                                        equipment: lib.equipment, perSide: lib.perSide, sets: sets,
                                        restBetweenSets: lib.isCardio ? 0 : 60)
        template.exercises.append(exercise)
        session.modifiedTemplate = template
        session.performance[id] = Self.seed(exercise)
        commit(session)
    }

    /// Returns what puts it back, for Undo; nil when nothing was removed.
    @discardableResult
    func removeExercise(_ exercise: TemplateExercise) -> (() -> Void)? {
        guard var session = active else { return nil }
        var template = session.template
        guard template.exercises.count > 1 || isAdhoc,
              let index = template.exercises.firstIndex(where: { $0.id == exercise.id }) else { return nil }
        let key = Self.completionKey(session)
        let removed = template.exercises.remove(at: index)
        let supersets = template.supersets
        let performed = session.performance[exercise.id]
        template.normaliseSupersets()
        let left = template
        session.modifiedTemplate = template
        session.performance[exercise.id] = nil
        commit(session)
        return { [weak self] in
            guard let self, var session = self.active, Self.completionKey(session) == key else { return }
            var template = session.template
            guard !template.exercises.contains(where: { $0.id == removed.id }) else { return }
            template.exercises.insert(removed, at: min(index, template.exercises.count))
            // Its superset comes back too, unless they were rearranged since.
            if template.exercises.map(\.id).filter({ $0 != removed.id }) == left.exercises.map(\.id), session.template.supersets == left.supersets {
                template.supersets = supersets
            }
            template.normaliseSupersets()
            session.modifiedTemplate = template
            session.performance[removed.id] = performed
            self.commit(session)
        }
    }

    // MARK: Order and supersets

    /// Reorders the lifts. Sets already done keep their numbers: performance is
    /// keyed by exercise id, not position.
    func moveExercises(fromOffsets source: IndexSet, toOffset destination: Int) {
        editTemplate { $0.moveExercises(fromOffsets: source, toOffset: destination) }
    }

    func moveBlocks(fromOffsets source: IndexSet, toOffset destination: Int) {
        editTemplate { $0.moveBlocks(fromOffsets: source, toOffset: destination) }
    }

    func splitSuperset(before exercise: TemplateExercise) {
        editTemplate { $0.splitSuperset(before: exercise.id) }
    }

    func supersetWithNext(_ exercise: TemplateExercise) {
        editTemplate { $0.supersetWithNext(exercise.id) }
    }

    /// Supersets with any lift in the workout: the partner (and its own
    /// superset, if any) moves up or down to sit right after this one.
    func superset(_ exercise: TemplateExercise, with partner: TemplateExercise) {
        editTemplate { $0.superset(exercise.id, with: partner.id) }
    }

    func removeFromSuperset(_ exercise: TemplateExercise) {
        editTemplate { $0.removeFromSuperset(exercise.id) }
    }

    private func editTemplate(_ change: (inout TemplateData) -> Void) {
        guard var session = active else { return }
        var template = session.template
        change(&template)
        guard template != session.template else { return }
        session.modifiedTemplate = template
        commit(session)
    }

    func setNotes(_ notes: String, for exercise: TemplateExercise) {
        guard var session = active else { return }
        var perf = session.performance[exercise.id] ?? Self.seed(exercise)
        perf.exerciseNotes = notes.isEmpty ? nil : notes
        session.performance[exercise.id] = perf
        commit(session)
    }

    // MARK: Progress

    var totals: (done: Int, total: Int, volume: Double) {
        guard let active else { return (0, 0, 0) }
        var done = 0, total = 0, volume = 0.0
        for ex in active.template.exercises {
            let perf = active.performance[ex.id] ?? Self.seed(ex)
            total += perf.sets.filter { !$0.isSkipped }.count
            done += perf.sets.filter(\.isDone).count
            volume += Volume.sets(perf.sets, perSide: ex.perSide)
        }
        return (done, total, volume)
    }

    var hasWorkLeft: Bool { nextUp != nil }

    /// The next set to do. Exercises run in order; a superset runs round by
    /// round — set 1 of each lift, then set 2 of each — so the next set
    /// alternates between its lifts.
    var nextUp: (exercise: TemplateExercise, set: PerformedSet)? {
        guard let active else { return nil }
        for block in active.template.blocks {
            let perfs = block.map { active.performance[$0.id] ?? Self.seed($0) }
            let rounds = perfs.map(\.sets.count).max() ?? 0
            for round in 0..<rounds {
                for (ex, perf) in zip(block, perfs) where perf.sets.indices.contains(round) {
                    let set = perf.sets[round]
                    if !set.completed && !set.isSkipped { return (ex, set) }
                }
            }
        }
        return nil
    }

    private func nextSetDescription() -> String? {
        guard let next = nextUp else { return nil }
        guard let detail = nextSetDetail() else { return next.exercise.name }
        return "\(next.exercise.name) · \(detail)"
    }

    /// Just the numbers of the next set: "8 × 135 lbs", "20 min · 3 mi", or nil
    /// when there's nothing worth showing (a blank set). A timed set is one with
    /// a duration and no reps; cardio sets carry reps of 0, not nil.
    private func nextSetDetail() -> String? {
        guard let set = nextUp?.set else { return nil }
        let metric = AppModel.useMetricSnapshot
        if let d = set.actualDuration, d > 0, (set.actualReps ?? 0) == 0 {
            let distance = set.actualDistance.flatMap { $0 > 0 ? Format.distance(meters: $0, metric: metric) : nil }
            return [Format.duration(seconds: d), distance].compactMap { $0 }.joined(separator: " · ")
        }
        if (set.actualReps ?? 0) == 0 && (set.actualWeight ?? 0) == 0 { return nil }
        return Format.set(weight: set.actualWeight, reps: set.actualReps, metric: metric)
    }

    // MARK: Persistence and sync

    private func commit(_ session: ActiveSession) {
        setActive(session, dirty: true)
        scheduleSync()
        refreshLiveActivity()
    }

    #if DEBUG
    /// A sample session for the preview harness; never synced.
    func previewAdopt(_ session: ActiveSession) { setActive(session, dirty: false) }
    #endif

    private func setActive(_ session: ActiveSession, dirty: Bool, registered: Bool? = nil) {
        var s = session
        seedPerformance(&s)
        active = s
        self.dirty = dirty
        if let registered, registered != self.registered {
            self.registered = registered
            Storage.save(registered, to: Storage.registeredFile)
        }
        Storage.save(s, to: Storage.activeFile)
        Storage.save(dirty, to: Storage.dirtyFile)
    }

    /// Drops the in-progress workout. Never touches the completion queue: a
    /// queued workout leaves it only when the server confirms it.
    private func clearLocal() {
        syncTask?.cancel()
        active = nil
        dirty = false
        registered = true
        restEndsAt = nil
        restWake?.cancel()
        cardioTimer = nil
        syncState = .synced
        Storage.remove(Storage.activeFile)
        Storage.remove(Storage.dirtyFile)
        Storage.remove(Storage.registeredFile)
        Notifications.cancelRest()
        liveActivity.end()
    }

    /// Signing out: nothing of this account may stay, on disk or in memory,
    /// where the next one to sign in would find it.
    func forgetEverything() {
        WatchWorkoutBridge.shared.discard()
        clearLocal()
        pendingCompletions = []
        completionProblem = nil
        closedKeys = []
        lastResult = nil
        lastWatchWorkout = nil
        for file in [Storage.pendingFile, Storage.pendingQueueFile, Storage.closedFile] { Storage.remove(file) }
    }

    /// Pushes now and waits for it. Used where the app may be suspended right
    /// after, such as a Lock Screen button that woke it in the background.
    func syncNow() async {
        scheduleSync(immediately: true)
        await syncTask?.value
    }

    /// The Lock Screen "Done set": ticks off whatever the Live Activity shows as next.
    func completeNextSet() async {
        guard let next = nextUp else { return }
        toggleComplete(exercise: next.exercise, setId: next.set.setId)
        await syncNow()
    }

    /// Done on the wrist, with the reps and weight as changed there. A set
    /// already ticked off (on the phone, in between) is left alone.
    func logSet(setId: String, reps: Int?, weight: Double?) async {
        guard let exercise = active?.template.blocks.joined().first(where: { ex in
                  performance(for: ex).sets.contains { $0.setId == setId } }),
              let set = performance(for: exercise).sets.first(where: { $0.setId == setId }),
              !set.completed else { return }
        update(exercise: exercise, setId: setId) { set in
            if let reps { set.actualReps = max(0, reps) }
            if let weight { set.actualWeight = max(0, weight) }
        }
        toggleComplete(exercise: exercise, setId: setId)
        await syncNow()
    }

    // MARK: Cardio

    func isCardio(_ exercise: TemplateExercise) -> Bool {
        exerciseLookup(exercise.exerciseKey)?.isCardio
            ?? (exercise.sets.first?.targetReps == nil && exercise.sets.first?.targetDuration != nil)
    }

    /// What the Watch records a workout as: the cardio activity when every
    /// exercise is cardio of one kind, mixed cardio when they differ, and
    /// strength as soon as there's lifting (or nothing yet).
    func watchActivity(for template: TemplateData) -> WatchActivity {
        guard !template.exercises.isEmpty else { return .strength }
        var kinds = Set<WatchActivity>()
        for ex in template.exercises {
            guard isCardio(ex) else { return .strength }
            kinds.insert(.of(exercise: "\(ex.exerciseKey) \(exerciseLookup(ex.exerciseKey)?.name ?? ex.name)"))
        }
        return kinds.count == 1 ? kinds.first! : .mixedCardio
    }

    /// Starts the clock on the next set if it's cardio and its turn has come:
    /// not while a rest runs. `turnCameAt` back-dates it to when the rest
    /// ended, for a wake that came late.
    func armCardioTimer(turnCameAt: Date? = nil) {
        guard let next = nextUp, isCardio(next.exercise) else { cardioTimer = nil; return }
        if let end = restEndsAt, end > .now { cardioTimer = nil; return }
        guard cardioTimer?.setId != next.set.setId else { return }
        cardioTimer = nil
        guard isRunning else { return }
        let late = turnCameAt.map { max(0, Date.now.timeIntervalSince($0)) } ?? 0
        let start = max(0, elapsed() - late)
        let watch = WatchWorkoutBridge.shared
        cardioTimer = CardioTimer(setId: next.set.setId, startElapsed: start,
                                  distanceBase: watch.activity?.distanceType != nil ? watch.cardio?.distance ?? 0 : nil,
                                  seededDuration: next.set.actualDuration, seededDistance: next.set.actualDistance)
    }

    /// Starts the cardio set's clock again from now.
    func restartCardioTimer() {
        guard var t = cardioTimer else { return }
        t.startElapsed = elapsed()
        if t.distanceBase != nil { t.distanceBase = WatchWorkoutBridge.shared.cardio?.distance ?? 0 }
        cardioTimer = t
        refreshLiveActivity()
    }

    /// The running set's time so far.
    func cardioSeconds(at now: Date = .now) -> Double? {
        cardioTimer.map { max(0, elapsed(at: now) - $0.startElapsed) }
    }

    /// The running set's distance so far, when the Watch measures it.
    var cardioDistance: Double? {
        guard let base = cardioTimer?.distanceBase, let total = WatchWorkoutBridge.shared.cardio?.distance else { return nil }
        return max(0, total - base)
    }

    private func fillCardio(exercise: TemplateExercise, setId: String, watchDistance: Double?) {
        guard let t = cardioTimer, t.setId == setId else { return }
        let seconds = (elapsed() - t.startElapsed).rounded()
        var meters: Double?
        if let total = watchDistance, let base = t.distanceBase { meters = max(0, total - base).rounded() }
        update(exercise: exercise, setId: setId) { set in
            // Typed in while it ran: what was typed stands.
            if set.actualDuration == t.seededDuration, seconds >= 1 { set.actualDuration = seconds }
            if set.actualDistance == t.seededDistance, let meters, meters > 0 { set.actualDistance = meters }
        }
        cardioTimer = nil
    }

    /// Done on a cardio set from the wrist.
    func logCardio(setId: String, watchDistance: Double?) async {
        guard let exercise = active?.template.blocks.joined().first(where: { ex in
                  performance(for: ex).sets.contains { $0.setId == setId } }),
              let set = performance(for: exercise).sets.first(where: { $0.setId == setId }),
              !set.completed else { return }
        if cardioTimer?.setId == setId { fillCardio(exercise: exercise, setId: setId, watchDistance: watchDistance) }
        toggleComplete(exercise: exercise, setId: setId)
        await syncNow()
    }

    func scheduleSync(immediately: Bool = false) {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            if !immediately { try? await Task.sleep(for: .seconds(1.5)) }
            guard !Task.isCancelled, let self, let session = self.active, self.dirty else { return }
            self.syncState = .saving
            do {
                var sending = session
                if !self.registered {
                    let answer = try await self.register(session)
                    guard var current = self.active, WorkoutMerge.same(current, session) else { return }
                    // Servers before 4.3 choose the start themselves.
                    current.startedAt = answer.startedAt ?? current.startedAt
                    current.version = answer.version
                    self.setActive(current, dirty: true, registered: true)
                    sending = current
                }
                if let version = try await self.pushState(sending) {
                    guard var current = self.active, WorkoutMerge.same(current, sending) else { return }
                    current.version = version
                    // Only clean if nothing changed while the request was in flight.
                    let unchanged = current.performance == sending.performance && current.modifiedTemplate == sending.modifiedTemplate
                        && current.isTimerActive == sending.isTimerActive
                    self.setActive(current, dirty: !unchanged)
                    if !unchanged { self.scheduleSync() }
                }
                self.syncState = .synced
            } catch {
                // A newer sync replaced this one; it reports for itself.
                guard !Task.isCancelled, let current = self.active, WorkoutMerge.same(current, session) else { return }
                switch error {
                case RegisterError.another:
                    self.setActive(current, dirty: true, registered: false)
                    self.syncState = .phoneOnly
                case APIError.server(let status, _) where status == 404 && self.registered:
                    // The server no longer has it. The sets here are unsent, so offer it again.
                    self.setActive(current, dirty: true, registered: false)
                    self.syncState = .offline
                default:
                    self.syncState = .offline
                }
            }
        }
    }

    /// PATCHes the full state. Returns the server's new version.
    private func pushState(_ session: ActiveSession, retrying: Bool = true) async throws -> Int? {
        let body = try Self.patchBody(session)
        do {
            let response: ActiveSessionEnvelope = try await api.send("PATCH", "api/session/active", body: body)
            return response.activeSession?.version
        } catch APIError.server(let status, _) where status == 409 && retrying {
            // Another device wrote in between. This phone is the one in the
            // lifter's hand, so its state wins; take the current version and resend.
            syncState = .conflict
            let envelope: ActiveSessionEnvelope = try await api.getFresh("api/session/active")
            guard let remote = envelope.activeSession else { return nil }
            // Not a newer copy of this workout but a different one: leave it be.
            guard WorkoutMerge.same(remote, session) else { throw RegisterError.another }
            var mine = session
            mine.version = remote.version
            return try await pushState(mine, retrying: false)
        }
    }

    private static func patchBody(_ s: ActiveSession) throws -> JSONValue {
        var body: [String: JSONValue] = [
            "performance": try .from(s.performance),
            "exerciseProgress": try exerciseProgress(s),
            "sessionNotes": .string(s.sessionNotes ?? ""),
            "isTimerActive": .bool(s.isTimerActive ?? false),
            "accumulatedSeconds": .number((s.accumulatedSeconds ?? 0).rounded()),
            "pausedTime": .number((s.accumulatedSeconds ?? 0).rounded()),
            // Explicit null clears; see ActiveSessionUpdatePayload on the web.
            "segmentStartedAt": s.segmentStartedAt.map { .string(JSONCoding.isoString($0)) } ?? .null,
            "lastPauseTime": s.lastPauseTime.map { .string(JSONCoding.isoString($0)) } ?? .null,
        ]
        if let modified = s.modifiedTemplate { body["modifiedTemplate"] = try .from(modified) }
        if let started = s.startedAt { body["startedAt"] = .string(JSONCoding.isoString(started)) }
        if let v = s.version { body["version"] = .number(Double(v)) }
        return .object(body)
    }

    /// The web tracker resumes from `exerciseProgress`, not `performance`, so
    /// write both or a workout continued in the browser would lose this
    /// phone's sets.
    private static func exerciseProgress(_ s: ActiveSession) throws -> JSONValue {
        var out: [String: JSONValue] = [:]
        for ex in s.template.exercises {
            let perf = s.performance[ex.id] ?? seed(ex)
            let sets = try perf.sets.map { try JSONValue.from($0) }
            out[ex.id] = .object([
                "exerciseId": .string(ex.id),
                "sets": .array(sets),
                "exerciseNotes": perf.exerciseNotes.map(JSONValue.string) ?? .null,
                "completed": .bool(perf.sets.allSatisfy { $0.completed || $0.isSkipped }),
            ])
        }
        return .object(out)
    }

    /// Backfills the timing fields for sessions written by older web builds.
    static func normalised(_ session: ActiveSession) -> ActiveSession {
        var s = session
        if s.accumulatedSeconds == nil {
            s.accumulatedSeconds = s.pausedTime ?? 0
            if s.isTimerActive ?? false { s.segmentStartedAt = s.lastPauseTime ?? s.startedAt }
        }
        // A web session resumed here may only carry exerciseProgress.
        if s.performance.isEmpty, case .object(let progress)? = s.exerciseProgress {
            for ex in s.template.exercises {
                guard let entry = progress[ex.id], let sets = try? entry["sets"]?.decode([PerformedSet].self) else { continue }
                s.performance[ex.id] = ExercisePerformance(exerciseKey: ex.exerciseKey, perSide: ex.perSide, sets: sets,
                                                           exerciseNotes: nil, totalVolume: Volume.sets(sets, perSide: ex.perSide))
            }
        }
        return s
    }

    private func seedPerformance(_ session: inout ActiveSession) {
        for ex in session.template.exercises {
            var perf = session.performance[ex.id] ?? Self.seed(ex)
            let have = Set(perf.sets.map(\.setId))
            for set in ex.sets where !have.contains(set.id) {
                perf.sets.append(PerformedSet(setId: set.id, actualReps: set.targetReps?.low, actualWeight: set.targetWeight,
                                              actualDuration: set.targetDuration, actualDistance: set.targetDistance))
            }
            perf.perSide = ex.perSide
            session.performance[ex.id] = perf
        }
    }

    static func seed(_ exercise: TemplateExercise) -> ExercisePerformance {
        ExercisePerformance(
            exerciseKey: exercise.exerciseKey,
            perSide: exercise.perSide,
            sets: exercise.sets.map {
                PerformedSet(setId: $0.id, actualReps: $0.targetReps?.low, actualWeight: $0.targetWeight,
                             actualDuration: $0.targetDuration, actualDistance: $0.targetDistance)
            },
            totalVolume: 0
        )
    }

    // MARK: Live Activity

    private func activityState() -> WorkoutActivityAttributes.ContentState {
        let t = totals
        let paused = !(active?.isTimerActive ?? false)
        let elapsed = self.elapsed()
        return .init(
            currentExercise: nextUp?.exercise.name,
            nextSet: nextSetDetail(),
            completedSets: t.done,
            totalSets: t.total,
            restEndsAt: restEndsAt,
            elapsedOrigin: paused ? nil : Date.now.addingTimeInterval(-elapsed),
            pausedElapsed: Int(elapsed),
            heartRate: WatchWorkoutBridge.shared.heartRate.map { Int($0.rounded()) },
            activeCalories: WatchWorkoutBridge.shared.activeCalories.map { Int($0.rounded()) }
        )
    }

    func refreshLiveActivity() {
        guard let active else { liveActivity.end(); return }
        armCardioTimer()
        watchFiguresShownAt = .now
        liveActivity.update(name: active.templateName, state: activityState())
        pushProgressToWatch()
    }

    /// What the wrist shows: the same as the Live Activity.
    private func pushProgressToWatch() {
        guard active != nil else { return }
        let t = totals
        var progress = WatchProgress(
            exercise: nextUp?.exercise.name, detail: nextSetDetail(), done: t.done, total: t.total,
            restEndsAt: restEndsAt, paused: !isRunning)
        if let next = nextUp {
            let sets = performance(for: next.exercise).sets
            progress.setNumber = (sets.firstIndex { $0.setId == next.set.setId } ?? 0) + 1
            progress.setCount = sets.count
            progress.metric = AppModel.useMetricSnapshot
            // Reps and weight change on the wrist; a timed set (duration, no reps) doesn't.
            let timed = (next.set.actualDuration ?? 0) > 0 && (next.set.actualReps ?? 0) == 0
            if isCardio(next.exercise) {
                // The clock is the phone's; the Watch shows it and the distance since.
                progress.setId = next.set.setId
                let seconds = cardioSeconds() ?? 0
                if let t = cardioTimer, isRunning {
                    // Stable while it runs, so unchanged progress isn't resent.
                    progress.cardioSince = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 - seconds).rounded())
                    progress.cardioDistanceBase = t.distanceBase
                } else {
                    progress.cardioSeconds = seconds.rounded()
                    progress.cardioDistanceBase = cardioTimer?.distanceBase
                }
                let target = next.exercise.sets.first { $0.id == next.set.setId }
                progress.cardioGoalSeconds = target?.targetDuration
                progress.cardioGoalDistance = target?.targetDistance
            } else if !timed {
                progress.setId = next.set.setId
                progress.reps = next.set.actualReps ?? 0
                progress.weight = (next.set.actualWeight ?? 0) > 0 ? next.set.actualWeight : nil
                progress.metric = AppModel.useMetricSnapshot
            }
        }
        WatchWorkoutBridge.shared.update(progress: progress)
    }
}

/// Small JSON files in Application Support for the in-progress workout.
nonisolated enum Storage {
    /// Set by tests, so they never touch a real workout.
    nonisolated(unsafe) static var override: URL?

    static var directory: URL {
        if let override {
            try? FileManager.default.createDirectory(at: override, withIntermediateDirectories: true)
            return override
        }
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "workout")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var activeFile: URL { directory.appending(path: "active.json") }
    /// The single-completion file of builds before the queue; read once and migrated.
    static var pendingFile: URL { directory.appending(path: "pending-completion.json") }
    static var pendingQueueFile: URL { directory.appending(path: "pending-completions.json") }
    static var dirtyFile: URL { directory.appending(path: "dirty.json") }
    static var registeredFile: URL { directory.appending(path: "registered.json") }
    static var restFile: URL { directory.appending(path: "rest.json") }
    static var closedFile: URL { directory.appending(path: "closed.json") }

    static func save<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONCoding.encoder.encode(value) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONCoding.decoder.decode(T.self, from: data)
    }

    static func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }
}
