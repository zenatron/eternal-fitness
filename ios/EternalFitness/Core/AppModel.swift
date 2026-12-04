import Foundation
import Observation
import SwiftUI

/// App-wide state: who is signed in, their preferences, and the data most
/// screens share (templates, the exercise library, recovery).
@Observable
final class AppModel {
    let session: Session
    let api: APIClient
    let workout: WorkoutController

    var profile: Profile?
    var templates: [WorkoutTemplate] = []
    var library: [LibraryExercise] = []
    /// The muscles the workout just finished worked, as heat, for the "saved" screen.
    /// Captured before finishing clears the session.
    var lastSessionHeat: [BodyRegion: RegionRecovery] = [:]
    /// What the finished workout added up to, read before finishing clears it.
    var lastSessionTotals: (seconds: Double, sets: Int, volume: Double)?
    /// XP before the workout was saved, so the results screen can fill the
    /// level bar from where it was rather than from zero.
    var pointsBefore: Int?
    private(set) var libraryByKey: [String: LibraryExercise] = [:]
    var recovery: [BodyRegion: RegionRecovery] = [:]
    var accent: AccentTheme = .forge
    var needsSignIn = false
    /// Bumped after a write that changes history, so list screens reload.
    var historyRevision = 0

    /// For code outside the view tree (notification text) that needs units.
    nonisolated(unsafe) static var useMetricSnapshot = false

    var useMetric: Bool { profile?.useMetric ?? false }

    init() {
        session = Session()
        api = APIClient(session: session)
        workout = WorkoutController(api: api)
        // Lock Screen and Dynamic Island buttons run here, in the app's process.
        let w = workout
        w.exerciseLookup = { [weak self] key in self?.exercise(key) }
        WorkoutIntentBridge.completeNextSet = { await w.completeNextSet() }
        WorkoutIntentBridge.skipRest = { w.skipRest() }
        WorkoutIntentBridge.addRest = { w.adjustRest(by: $0) }
        if let raw = UserDefaults.standard.string(forKey: "accent"), let a = AccentTheme(rawValue: raw) { accent = a }
        api.onUnauthorized = { [weak self] in
            self?.session.signOut()
            self?.needsSignIn = true
        }
        // Paint from cache before the network answers.
        profile = api.cached("api/profile")
        templates = api.cached("api/template") ?? []
        if let lib: LibraryPayload = api.cached("api/exercises") { setLibrary(lib.exercises) }
        Self.useMetricSnapshot = useMetric
    }

    func bootstrap() async {
        guard session.isSignedIn else { return }
        async let p: Void = loadProfile()
        async let t: Void = loadTemplates()
        async let l: Void = loadLibrary()
        async let r: Void = loadRecovery()
        async let w: Void = workout.reconcile()
        _ = await (p, t, l, r, w)
        await syncTimeZone()
    }

    func loadProfile() async {
        guard let p: Profile = try? await api.get("api/profile") else { return }
        profile = p
        Self.useMetricSnapshot = p.useMetric
        // The account's theme wins unless this phone never had one set.
        if let raw = p.accentTheme, let a = AccentTheme(rawValue: raw) { setAccentLocally(a) }
    }

    func loadTemplates() async {
        if let list: [WorkoutTemplate] = try? await api.get("api/template") { templates = list }
    }

    func loadLibrary() async {
        if let payload: LibraryPayload = try? await api.get("api/exercises") { setLibrary(payload.exercises) }
    }

    func loadRecovery() async {
        if let payload: RecoveryPayload = try? await api.get("api/recovery", query: ["days": "14"]) {
            recovery = Recovery.compute(events: payload.events)
        }
    }

    private func setLibrary(_ list: [LibraryExercise]) {
        library = list
        libraryByKey = Dictionary(list.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func exercise(_ key: String) -> LibraryExercise? {
        libraryByKey[key] ?? library.first { $0.name.caseInsensitiveCompare(key) == .orderedSame }
    }

    // MARK: Preferences

    private func setAccentLocally(_ a: AccentTheme) {
        accent = a
        UserDefaults.standard.set(a.rawValue, forKey: "accent")
    }

    func setAccent(_ a: AccentTheme) async {
        Haptics.tick()
        setAccentLocally(a)
        struct Payload: Encodable { let accentTheme: String }
        try? await api.sendIgnoringResult("PATCH", "api/profile", body: Payload(accentTheme: a.rawValue))
    }

    func setUseMetric(_ metric: Bool) async {
        struct Payload: Encodable { let useMetric: Bool }
        try? await api.sendIgnoringResult("PATCH", "api/profile", body: Payload(useMetric: metric))
        await loadProfile()
    }

    /// Streaks and calendar days are computed server-side in the person's
    /// zone, which only a client can report.
    private func syncTimeZone() async {
        let tz = TimeZone.current.identifier
        guard profile != nil, profile?.timeZone != tz else { return }
        struct Payload: Encodable { let timeZone: String }
        try? await api.sendIgnoringResult("PATCH", "api/profile", body: Payload(timeZone: tz))
    }

    func toggleFavorite(_ template: WorkoutTemplate) async {
        if let i = templates.firstIndex(where: { $0.id == template.id }) { templates[i].favorite.toggle() }
        Haptics.tick()
        try? await api.sendIgnoringResult("POST", "api/template/\(template.id)/favorite")
        await loadTemplates()
    }

    func signOut() {
        Task { await workout.discardLocalOnly() }
        session.signOut()
        ResponseCache.clear()
        profile = nil
        templates = []
        recovery = [:]
        needsSignIn = true
    }

    /// Templates ranked by how recovered their muscles are, best first.
    var suggestions: [(template: WorkoutTemplate, score: Double, tired: [BodyRegion])] {
        guard !recovery.isEmpty else { return [] }
        return templates.compactMap { t in
            Recovery.readiness(of: t, library: libraryByKey, recovery: recovery).map { (t, $0.score, $0.tired) }
        }
        .sorted { $0.score > $1.score }
    }
}

extension WorkoutController {
    /// Drops local workout state without telling the server (sign-out).
    func discardLocalOnly() async {
        Storage.remove(Storage.activeFile)
        Storage.remove(Storage.dirtyFile)
        Storage.remove(Storage.pendingFile)
    }
}

extension AppModel {
    /// One session's load on the body: done sets weighted by how much each lift
    /// works each region, scaled so the hardest-worked muscle reads as just
    /// worked. Drawn on the results sheet after a live or a logged workout.
    func sessionHeat(_ done: [(exerciseKey: String, sets: Int)]) -> [BodyRegion: RegionRecovery] {
        var load: [BodyRegion: Double] = [:]
        for (key, sets) in done where sets > 0 {
            guard let lib = exercise(key) else { continue }
            for (region, weight) in lib.regions {
                if let r = BodyRegion(rawValue: region) { load[r, default: 0] += weight * Double(sets) }
            }
        }
        guard let peak = load.values.max(), peak > 0 else { return [:] }
        return Dictionary(uniqueKeysWithValues: load.map { region, l in
            (region, RegionRecovery(region: region, freshness: 1 - 0.95 * (l / peak), hoursSinceTrained: 0))
        })
    }
}
