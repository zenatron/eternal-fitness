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
    }
    nonisolated struct LinkResult: Decodable, Sendable { let sessionId: String; let status: String }
    nonisolated struct LinkResponse: Decodable, Sendable { let results: [LinkResult] }

    /// What a run of links did.
    struct Outcome { var linked = 0; var conflicts = 0; var duplicatesRemoved = 0 }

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
                            maxHeartRate: p.workout.maxHeartRate.map { $0.rounded() })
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
    /// since. Cheap enough for every return to the foreground. Returns how
    /// many it linked, so callers know to reload.
    @discardableResult
    func reconcileRecent() async -> Int {
        guard health.isEnabled, health.isAvailable else { return 0 }
        guard let page: SessionPage = try? await api.get("api/session-json", query: ["limit": "40"]) else { return 0 }
        // The server is the record: adopt links made on another device.
        for s in page.sessions { if let w = s.healthWorkoutId { health.markLinked(sessionId: s.id, workoutId: w) } }
        let since = Date.now.addingTimeInterval(-10 * 86400)
        let open = page.sessions.compactMap { s -> SessionWindow? in
            guard let at = s.completedAt, at > since, s.healthWorkoutId == nil, !health.isLinked(session: s.id) else { return nil }
            return SessionWindow(id: s.id, completedAt: at, duration: s.duration)
        }
        guard let earliest = open.map(\.start).min() else { return 0 }
        let workouts = await health.externalWorkouts(from: earliest.addingTimeInterval(-3 * 3600), to: .now)
            .filter { !health.isLinked(workout: $0.id) }
        let pairs = HealthMatcher.match(open, workouts).map { ($0.session.id, $0.workout) }
        guard !pairs.isEmpty else { return 0 }
        return (try? await link(pairs))?.linked ?? 0
    }
}
