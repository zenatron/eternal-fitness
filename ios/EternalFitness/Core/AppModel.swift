import Foundation
import Observation
import SwiftUI
import WidgetKit

/// App-wide state: who is signed in, their preferences, and the data most
/// screens share (templates, the exercise library, recovery).
@Observable
final class AppModel {
    let session: Session
    let api: APIClient
    let workout: WorkoutController
    /// Gyms, the one in use, and favourite exercises.
    let gyms = GymStore()

    var profile: Profile?
    var templates: [WorkoutTemplate] = [] {
        didSet { WatchWorkoutBridge.shared.publish(templates: templates) }
    }
    var library: [LibraryExercise] = []
    /// The muscles the workout just finished worked, as heat, for the "saved" screen.
    /// Captured before finishing clears the session.
    var lastSessionHeat: [BodyRegion: RegionRecovery] = [:]
    /// What the finished workout added up to, read before finishing clears it.
    var lastSessionTotals: (seconds: Double, sets: Int, volume: Double)?
    /// The finished workout lift by lift, against last time; nil for one logged after the fact.
    var lastSessionRecap: SessionRecap?
    /// XP before the workout was saved, so the results screen can fill the
    /// level bar from where it was rather than from zero.
    var pointsBefore: Int?
    private(set) var libraryByKey: [String: LibraryExercise] = [:]
    var recovery: [BodyRegion: RegionRecovery] = [:]
    var accent: AccentTheme = .forge
    var needsSignIn = false
    /// A server named by an invite link, waiting for the sign-in screen to check it.
    var invitedServer: URL?
    let notices = Notices()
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
        WorkoutIntentBridge.addRest = { w.adjustRest(by: RestStep.seconds) }
        WorkoutIntentBridge.togglePause = { w.togglePause() }
        WatchWorkoutBridge.shared.onWristAction = { w.handleWrist($0) }
        WatchWorkoutBridge.shared.onStartRequest = { [weak self] request in
            await self?.startFromWatch(templateId: request.templateId, exerciseKey: request.exerciseKey) ?? "Eternal isn't ready on your iPhone."
        }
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
        await syncGyms()
        await syncTimeZone()
        // Push goes to installs, so only token sign-ins register.
        if session.token != nil {
            let api = self.api
            PushRegistration.shared.upload = { token in
                #if DEBUG
                let environment = "sandbox"
                #else
                let environment = "production"
                #endif
                try? await api.sendIgnoringResult("POST", "api/push/apns", body: ["token": token, "environment": environment])
            }
            await PushRegistration.registerIfAllowed()
        }
    }

    func loadProfile() async {
        guard let p: Profile = try? await api.get("api/profile") else { return }
        profile = p
        Self.useMetricSnapshot = p.useMetric
        // The account's theme wins unless this phone never had one set.
        if accentUnsent {
            // Picked with no signal: the choice here is the newer one.
            await sendAccent()
        } else if let raw = p.accentTheme, let a = AccentTheme(rawValue: raw) { setAccentLocally(a) }
    }

    /// The Watch started a workout: start the Eternal one to match, or pair
    /// it with the one already open. Returns why it couldn't, or nil.
    func startFromWatch(templateId: String?, exerciseKey: String? = nil) async -> String? {
        guard session.isSignedIn else { return "Sign in to Eternal on your iPhone first." }
        if workout.active == nil { await workout.reconcile() }
        if workout.active != nil {
            await workout.joinWatch()
            return nil
        }
        do {
            if let templateId {
                if !templates.contains(where: { $0.id == templateId }) { await loadTemplates() }
                guard let template = templates.first(where: { $0.id == templateId }) else {
                    return "That template isn't on your iPhone any more."
                }
                try await workout.start(template)
            } else if let exerciseKey {
                // A run or ride started on the wrist: log it as that exercise.
                if library.isEmpty { await loadLibrary() }
                if let lib = library.first(where: { $0.key == exerciseKey }) {
                    try await workout.startCardio(lib)
                } else {
                    try await workout.startEmpty()
                }
            } else {
                try await workout.startEmpty()
            }
            return nil
        } catch {
            return "Your iPhone couldn't start the workout: \(error.localizedDescription)"
        }
    }

    private var gymSync: Task<Void, Never>?

    /// Keeps the account's gyms and favourites in step with this phone's.
    /// Quiet when it can't: they work from here either way, and it tries again
    /// on the next change or launch.
    private func syncGyms() async {
        guard let userId = profile?.id else { return }
        struct Payload: Decodable { let setup: TrainingSetup? }
        gyms.changed = { [weak self] in
            self?.gymSync?.cancel()
            self?.gymSync = Task { [weak self] in
                // Ticking through a gym's equipment is one change, not ten.
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { await self?.syncGyms() }
            }
        }
        guard let remote: Payload = try? await api.getFresh("api/training-setup"), profile?.id == userId,
              let mine = gyms.merge(remote.setup, userId: userId) else { return }
        do {
            try await api.sendIgnoringResult("PUT", "api/training-setup", body: mine)
            gyms.sent(mine)
        } catch {}
    }

    func loadTemplates() async {
        if let list: [WorkoutTemplate] = try? await api.get("api/template") { templates = list }
    }

    func loadLibrary() async {
        if let payload: LibraryPayload = try? await api.get("api/exercises") { setLibrary(payload.exercises) }
    }

    struct NewExercise: Encodable {
        var name: String
        var muscles: [String]
        var equipment: [String]
        var exerciseType: String
        var perSide: Bool
    }

    /// Adds a custom exercise and puts it straight into the library.
    func addExercise(_ new: NewExercise) async throws -> LibraryExercise {
        let created: CreatedExercise = try await api.send("POST", "api/exercises", body: new)
        setLibrary(library + [created.exercise])
        return created.exercise
    }

    func deleteExercise(_ exercise: LibraryExercise) async {
        guard let id = exercise.customId else { return }
        setLibrary(library.filter { $0.key != exercise.key })
        do { try await api.sendIgnoringResult("DELETE", "api/exercises/\(id)") }
        catch {
            setLibrary(library + [exercise])
            notices.problem("\(exercise.name) wasn't deleted.", error) { Task { await self.deleteExercise(exercise) } }
        }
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

    #if DEBUG
    /// Sample library for the preview harness.
    func previewLibrary(_ list: [LibraryExercise]) { setLibrary(list) }
    #endif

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
        accentUnsent = true
        await sendAccent()
    }

    /// Set until the account has the accent picked here.
    private var accentUnsent: Bool {
        get { UserDefaults.standard.bool(forKey: "accentUnsent") }
        set { UserDefaults.standard.set(newValue, forKey: "accentUnsent") }
    }

    private func sendAccent() async {
        struct Payload: Encodable { let accentTheme: String }
        let sending = accent
        do {
            try await api.sendIgnoringResult("PATCH", "api/profile", body: Payload(accentTheme: sending.rawValue))
            if accent == sending { accentUnsent = false }
        } catch let error as APIError where error.isConnectivity {
            // It shows here already; the next profile load sends it.
        } catch { notices.problem("The accent is only changed on this phone.", error) }
    }

    /// Switches units. The server converts every weight it holds, unless
    /// `convert` is false: then only the label changes, for numbers that were
    /// in the other unit all along.
    func setUseMetric(_ metric: Bool, convert: Bool) async {
        struct Payload: Encodable { let useMetric: Bool; let convert: Bool }
        do {
            try await api.sendIgnoringResult("PATCH", "api/profile", body: Payload(useMetric: metric, convert: convert))
        } catch {
            notices.problem("Units weren't changed.", error)
            return
        }
        // Everything cached is in the old unit.
        ResponseCache.clear()
        await loadProfile()
        async let t: Void = loadTemplates()
        async let r: Void = loadRecovery()
        async let l: Void = loadLibrary()
        _ = await (t, r, l)
        historyRevision += 1
        Haptics.tick()
    }

    /// Streaks and calendar days are computed server-side in the person's
    /// zone, which only a client can report.
    private func syncTimeZone() async {
        let tz = TimeZone.current.identifier
        guard profile != nil, profile?.timeZone != tz else { return }
        struct Payload: Encodable { let timeZone: String }
        try? await api.sendIgnoringResult("PATCH", "api/profile", body: Payload(timeZone: tz))
    }

    /// Builds workouts from the library for the gym in use.
    var builder: WorkoutBuilder {
        WorkoutBuilder(library: library, gear: gyms.available, favorites: gyms.favoriteExercises,
                       templates: templates, recovery: recovery)
    }

    /// The level plans start at: beginner until there's a history to say otherwise.
    var planLevel: ExerciseTraits.Level {
        if let raw = UserDefaults.standard.string(forKey: "planLevel"), let n = Int(raw), let l = ExerciseTraits.Level(rawValue: n) { return l }
        return templates.isEmpty ? .beginner : .intermediate
    }

    func toggleFavorite(_ template: WorkoutTemplate) async {
        if let i = templates.firstIndex(where: { $0.id == template.id }) { templates[i].favorite.toggle() }
        Haptics.tick()
        do { try await api.sendIgnoringResult("POST", "api/template/\(template.id)/favorite") }
        catch {
            if let i = templates.firstIndex(where: { $0.id == template.id }) { templates[i].favorite = template.favorite }
            notices.problem("\(template.name) wasn't \(template.favorite ? "removed from" : "added to") your favorites.", error)
            return
        }
        await loadTemplates()
    }

    /// True once it's gone from the server.
    @discardableResult
    func deleteTemplate(_ template: WorkoutTemplate) async -> Bool {
        let index = templates.firstIndex { $0.id == template.id }
        templates.removeAll { $0.id == template.id }
        do { try await api.sendIgnoringResult("DELETE", "api/template/\(template.id)") }
        catch {
            if let index { templates.insert(template, at: min(index, templates.count)) }
            notices.problem("\(template.name) wasn't deleted.", error) { Task { await self.deleteTemplate(template) } }
            return false
        }
        await loadTemplates()
        return true
    }

    func signOut() {
        workout.forgetEverything()
        // Revoke this install's token on the server too, so it is not left
        // valid in the devices list. Best effort: offline, it stays until
        // revoked from another device.
        if let token = session.token {
            let api = self.api
            // The token is cleared below before this runs, so it goes explicitly.
            Task { try? await api.sendIgnoringResult("DELETE", "api/devices/current", headers: ["Authorization": "Bearer \(token)"]) }
        }
        PushRegistration.shared.forget()
        gymSync?.cancel()
        gyms.changed = nil
        accentUnsent = false
        PictureCache.clear()
        session.signOut()
        ResponseCache.clear()
        WidgetSnapshot.remove()
        WidgetCenter.shared.reloadAllTimelines()
        profile = nil
        templates = []
        recovery = [:]
        needsSignIn = true
    }

    /// Hands Today's forge and best-fit template to the widgets. Reloads their
    /// timelines only when something they show has changed.
    func publishWidgetSnapshot(_ d: Dashboard) {
        let best = suggestions.first
        let next = WidgetSnapshot(streak: d.streak, heat: d.forgeHeat ?? 0, heatAt: .now, coolsAt: d.forgeCoolsAt,
                                  suggestion: best?.template.name, readiness: best?.score)
        let previous = WidgetSnapshot.load()
        next.save()
        if previous?.streak != next.streak || previous?.coolsAt != next.coolsAt || previous?.suggestion != next.suggestion {
            WidgetCenter.shared.reloadAllTimelines()
        }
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
