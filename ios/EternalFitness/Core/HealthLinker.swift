import Foundation

/// An Eternal session as a stretch of time, for matching against Health.
nonisolated struct SessionWindow: Hashable, Sendable {
    let id: String
    let start: Date
    let end: Date

    /// Sessions store when they finished and how long was trained (pauses
    /// excluded), so the start is reconstructed back from the finish. A
    /// floor of five minutes keeps a quick log from becoming a point.
    init(id: String, completedAt: Date, duration: Double?) {
        self.id = id
        self.end = completedAt
        self.start = completedAt.addingTimeInterval(-max(duration ?? 0, 300))
    }

    init(id: String, start: Date, end: Date) {
        self.id = id
        self.start = start
        self.end = max(end, start.addingTimeInterval(60))
    }
}

/// Pairs sessions with the Health workouts that recorded the same training.
///
/// Two workouts are the same training when most of the shorter one falls
/// inside the longer: the Watch is usually started a minute before the first
/// set and stopped a few minutes after the last, and Eternal's window is the
/// trained time only. Each side is used once, best overlap first.
nonisolated enum HealthMatcher {
    static let minimumShare = 0.5

    static func share(_ a: (Date, Date), _ b: (Date, Date)) -> Double {
        let overlap = min(a.1, b.1).timeIntervalSince(max(a.0, b.0))
        guard overlap > 0 else { return 0 }
        let shorter = max(60, min(a.1.timeIntervalSince(a.0), b.1.timeIntervalSince(b.0)))
        return min(1, overlap / shorter)
    }

    static func match(_ sessions: [SessionWindow], _ workouts: [ExternalWorkout]) -> [(session: SessionWindow, workout: ExternalWorkout)] {
        var candidates: [(Double, SessionWindow, ExternalWorkout)] = []
        for s in sessions {
            for w in workouts {
                let share = share((s.start, s.end), (w.start, w.end))
                if share >= minimumShare { candidates.append((share, s, w)) }
            }
        }
        // Best overlap first; ties to the workout closest in length.
        candidates.sort { a, b in
            if a.0 != b.0 { return a.0 > b.0 }
            let da = abs(a.1.end.timeIntervalSince(a.1.start) - a.2.duration)
            let db = abs(b.1.end.timeIntervalSince(b.1.start) - b.2.duration)
            return da < db
        }
        var usedSessions = Set<String>(), usedWorkouts = Set<UUID>()
        var out: [(SessionWindow, ExternalWorkout)] = []
        for (_, s, w) in candidates where !usedSessions.contains(s.id) && !usedWorkouts.contains(w.id) {
            usedSessions.insert(s.id); usedWorkouts.insert(w.id)
            out.append((s, w))
        }
        return out.sorted { $0.0.end > $1.0.end }
    }
}

/// Sends matches to the server and tidies Health afterwards.
struct HealthLinker {
    let api: APIClient
    var health: HealthSync { .shared }

    nonisolated struct LinkPayload: Encodable, Sendable {
        let sessionId: String
        let workoutId: String
        let source: String
        let activeCalories: Double?
        let avgHeartRate: Double?
        let maxHeartRate: Double?
        let metrics: MetricsPayload?
    }

    /// A cardio workout's distance, climb, cadence, power and speed.
    nonisolated struct MetricsPayload: Codable, Hashable, Sendable {
        var activity: String?
        var distance: Double?
        var elevationGain: Double?
        var avgCadence: Double?
        var avgPower: Double?
        var avgSpeed: Double?
        var hasRoute: Bool?
    }
    nonisolated struct LinkResult: Decodable, Sendable { let sessionId: String; let status: String }
    nonisolated struct LinkResponse: Decodable, Sendable { let results: [LinkResult] }

    /// What a run of links did.
    struct Outcome { var linked = 0; var conflicts = 0; var duplicatesRemoved = 0; var imported = 0 }

    nonisolated struct ImportPayload: Encodable, Sendable {
        let workoutId: String
        let activity: String
        let indoor: Bool
        let name: String
        let start: Date
        let end: Date
        let duration: Double
        let distance: Double?
        let source: String
        let activeCalories: Double?
        let avgHeartRate: Double?
        let maxHeartRate: Double?
        let metrics: MetricsPayload?
    }
    nonisolated struct ImportResult: Decodable, Sendable { let workoutId: String; let status: String; let sessionId: String? }
    nonisolated struct ImportResponse: Decodable, Sendable { let results: [ImportResult] }

    /// Adds cardio workouts as sessions. Ones already added come back as
    /// "exists" and are only marked linked here.
    func importCardio(_ workouts: [ExternalWorkout]) async throws -> Int {
        var imported = 0
        let eligible = workouts.filter { $0.cardioKind != nil }
        for start in stride(from: 0, to: eligible.count, by: 100) {
            let batch = eligible[start..<min(start + 100, eligible.count)].map { w in
                ImportPayload(workoutId: w.id.uuidString, activity: w.cardioKind!, indoor: w.indoor, name: w.sessionName,
                              start: w.start, end: w.end, duration: max(1, w.moving.rounded()),
                              distance: w.distanceMeters.map { $0.rounded() }, source: w.source,
                              activeCalories: w.activeCalories.map { ($0 * 10).rounded() / 10 },
                              avgHeartRate: w.avgHeartRate.map { $0.rounded() }, maxHeartRate: w.maxHeartRate.map { $0.rounded() },
                              metrics: w.metrics)
            }
            let response: ImportResponse = try await api.send("POST", "api/session/health-import", body: ["workouts": batch])
            for r in response.results {
                guard let id = r.sessionId else { continue }
                health.markLinked(sessionId: id, workoutId: r.workoutId)
                if r.status == "imported" { imported += 1 }
            }
        }
        return imported
    }

    /// Links each pair, in batches the server accepts, then deletes any
    /// workout Eternal itself wrote for those sessions.
    func link(_ pairs: [(sessionId: String, workout: ExternalWorkout)]) async throws -> Outcome {
        var outcome = Outcome()
        let byId = Dictionary(pairs.map { ($0.sessionId, $0.workout) }, uniquingKeysWith: { a, _ in a })
        for start in stride(from: 0, to: pairs.count, by: 200) {
            let batch = pairs[start..<min(start + 200, pairs.count)].map { p in
                LinkPayload(sessionId: p.sessionId, workoutId: p.workout.id.uuidString, source: p.workout.source,
                            activeCalories: p.workout.activeCalories.map { ($0 * 10).rounded() / 10 },
                            avgHeartRate: p.workout.avgHeartRate.map { $0.rounded() },
                            maxHeartRate: p.workout.maxHeartRate.map { $0.rounded() },
                            metrics: p.workout.metrics)
            }
            let response: LinkResponse = try await api.send("POST", "api/session/health-links", body: ["links": batch])
            for r in response.results {
                switch r.status {
                case "linked":
                    guard let w = byId[r.sessionId] else { continue }
                    health.markLinked(sessionId: r.sessionId, workoutId: w.id.uuidString)
                    outcome.linked += 1
                    if await health.deleteOwnWorkout(sessionId: r.sessionId) { outcome.duplicatesRemoved += 1 }
                case "conflict": outcome.conflicts += 1
                default: break
                }
            }
        }
        return outcome
    }

    /// Whether a session's own time disagrees with its Watch workout's enough
    /// to ask which to keep: five minutes at either end, or a fifth of the time.
    static func timesDiffer(completedAt: Date?, duration: Double?, watch w: ExternalWorkout) -> Bool {
        guard let completedAt else { return true }
        let trained = duration ?? 0
        return abs(completedAt.timeIntervalSince(w.end)) > 300
            || abs(trained - w.moving) > max(300, 0.2 * w.moving)
    }

    /// Moves a session to the Watch's times: finished when it stopped, as
    /// long as it was moving. Totals, streak and records follow the edit.
    func useWatchTime(sessionId: String, watch w: ExternalWorkout) async throws {
        nonisolated struct Payload: Encodable, Sendable { let completedAt: Date; let duration: Int }
        try await api.sendIgnoringResult("PUT", "api/session/\(sessionId)",
                                         body: Payload(completedAt: min(w.end, .now), duration: max(60, Int(w.moving.rounded()))))
    }

    /// Right after a finish: links the workout the Watch recorded alongside it,
    /// from the totals it sent, without waiting for Health to sync it across.
    func link(sessionId: String, watch r: WatchWorkoutResult) async -> Bool {
        guard health.isEnabled, let id = UUID(uuidString: r.workoutId) else { return false }
        if health.isLinked(session: sessionId) { return true }
        let activity = r.activity ?? .strength
        var workout = ExternalWorkout(id: id, activity: activity.activityType, start: r.start, end: r.end,
                                      source: "Apple Watch", distanceMeters: r.distance,
                                      activeCalories: r.activeCalories, avgHeartRate: r.avgHeartRate,
                                      maxHeartRate: r.maxHeartRate, activeDuration: r.activeSeconds, indoor: !activity.isOutdoor)
        workout.elevationGain = r.elevationGain
        workout.avgCadence = r.avgCadence
        workout.avgPower = r.avgPower
        workout.hasRoute = r.hasRoute
        return ((try? await link([(sessionId, workout)]))?.linked ?? 0) > 0
    }

    /// Right after a finish: links the Watch workout if it is already saved.
    /// Usually it isn't yet (the Watch is stopped after the phone), and the
    /// next `reconcileRecent` picks it up.
    @discardableResult
    func linkIfRecorded(sessionId: String, start: Date, end: Date) async -> Bool {
        guard health.isEnabled, !health.isLinked(session: sessionId) else { return health.isLinked(session: sessionId) }
        let window = SessionWindow(id: sessionId, start: start, end: end)
        let workouts = await health.externalWorkouts(from: start.addingTimeInterval(-3 * 3600), to: end.addingTimeInterval(3 * 3600))
        guard let pair = HealthMatcher.match([window], workouts.filter { !health.isLinked(workout: $0.id) }).first else { return false }
        return ((try? await link([(sessionId, pair.workout)]))?.linked ?? 0) > 0
    }

    /// Links the last ten days' unlinked sessions to Watch workouts saved
    /// since, then adds the cardio left over as sessions of its own. Cheap
    /// enough for every return to the foreground. Returns how many sessions
    /// changed, so callers know to reload.
    ///
    /// `allowImport` is false while a workout is in progress: a run recorded
    /// on the Watch during it should link to it when it finishes, not become
    /// a session first and leave it nothing to link.
    @discardableResult
    func reconcileRecent(allowImport: Bool = true) async -> Int {
        guard health.isEnabled, health.isAvailable else { return 0 }
        guard let page: SessionPage = try? await api.get("api/session-json", query: ["limit": "40"]) else { return 0 }
        // The server is the record: adopt links made on another device.
        for s in page.sessions { if let w = s.healthWorkoutId { health.markLinked(sessionId: s.id, workoutId: w) } }
        let since = Date.now.addingTimeInterval(-10 * 86400)
        let open = page.sessions.compactMap { s -> SessionWindow? in
            guard let at = s.completedAt, at > since, s.healthWorkoutId == nil, !health.isLinked(session: s.id) else { return nil }
            return SessionWindow(id: s.id, completedAt: at, duration: s.duration)
        }
        let workouts = await health.externalWorkouts(from: since, to: .now).filter { !health.isLinked(workout: $0.id) }
        var changed = 0
        let pairs = HealthMatcher.match(open, workouts).map { ($0.session.id, $0.workout) }
        if !pairs.isEmpty { changed += (try? await link(pairs))?.linked ?? 0 }

        // Cardio nothing matched. Twenty minutes after it ends, so a run
        // logged in Eternal straight afterwards links rather than doubles.
        guard allowImport else { return changed }
        let matched = Set(pairs.map(\.1.id))
        let settled = Date.now.addingTimeInterval(-20 * 60)
        let cardio = workouts.filter { !matched.contains($0.id) && $0.end < settled && health.wantsImport($0) }
        if !cardio.isEmpty { changed += (try? await importCardio(cardio)) ?? 0 }
        return changed
    }
}
