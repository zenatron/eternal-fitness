import CoreLocation
import Foundation
import HealthKit
import Observation

/// What a finished workout becomes in Apple Health. Worked out when the
/// workout is finished, while the exercise library is at hand, and stored with
/// a queued completion so an offline finish writes the same thing when it
/// finally uploads.
nonisolated struct HealthWorkoutDraft: Codable, Hashable, Sendable {
    nonisolated enum Activity: String, Codable, Sendable {
        case strength, running, walking, cycling, rowing, elliptical, stairs, swimming, jumpRope, mixedCardio
    }

    /// The kinds of distance Health keeps apart; metres of each.
    nonisolated enum DistanceKind: String, Codable, Sendable {
        case walkingRunning, cycling, rowing, swimming
    }

    var name: String
    var start: Date
    var end: Date
    /// Seconds actually trained; pauses don't count.
    var activeSeconds: Int
    var activity: Activity
    var outdoor: Bool
    var distances: [DistanceKind: Double]

    /// A session with any strength work stays strength training; only an
    /// all-cardio session takes a cardio type, and the matching one when every
    /// cardio exercise agrees.
    static func make(name: String, start: Date, end: Date, activeSeconds: Int,
                     session: ActiveSession, lookup: (String) -> LibraryExercise?) -> HealthWorkoutDraft {
        var hasStrength = false
        var cardio: [Activity] = []
        var outdoor = false
        var distances: [DistanceKind: Double] = [:]
        for exercise in session.template.exercises {
            let done = (session.performance[exercise.id]?.sets ?? []).filter(\.isDone)
            guard !done.isEmpty else { continue }
            let lib = lookup(exercise.exerciseKey)
            // Without a library entry, a set with distance and no reps is the cardio shape.
            let isCardio = lib?.isCardio ?? done.allSatisfy { ($0.actualReps ?? 0) == 0 && ($0.actualDistance ?? 0) > 0 }
            guard isCardio else { hasStrength = true; continue }
            let label = "\(exercise.exerciseKey) \(lib?.name ?? exercise.name)".lowercased()
            let activity = Self.activity(for: label)
            cardio.append(activity)
            if label.contains("outdoor") { outdoor = true }
            let meters = done.reduce(0) { $0 + max(0, $1.actualDistance ?? 0) }
            if meters > 0, let kind = activity.distanceKind { distances[kind, default: 0] += meters }
        }
        let activity: Activity
        if hasStrength || cardio.isEmpty { activity = .strength }
        else if Set(cardio).count == 1 { activity = cardio[0] }
        else { activity = .mixedCardio }
        return HealthWorkoutDraft(name: name, start: start, end: end, activeSeconds: activeSeconds,
                                  activity: activity, outdoor: activity != .strength && outdoor, distances: distances)
    }

    private static func activity(for label: String) -> Activity {
        if label.contains("run") || label.contains("treadmill") || label.contains("sprint") { return .running }
        if label.contains("walk") && !label.contains("lunge") { return .walking }
        if label.contains("cycl") || label.contains("bike") { return .cycling }
        if label.contains("row") { return .rowing }
        if label.contains("elliptical") { return .elliptical }
        if label.contains("stair") { return .stairs }
        if label.contains("swim") { return .swimming }
        if label.contains("jump rope") || label.contains("jump-rope") || label.contains("skipping") { return .jumpRope }
        return .mixedCardio
    }
}

nonisolated extension HealthWorkoutDraft.Activity {
    var distanceKind: HealthWorkoutDraft.DistanceKind? {
        switch self {
        case .running, .walking: .walkingRunning
        case .cycling: .cycling
        case .rowing: .rowing
        case .swimming: .swimming
        default: nil
        }
    }

    var hkType: HKWorkoutActivityType {
        switch self {
        case .strength: .traditionalStrengthTraining
        case .running: .running
        case .walking: .walking
        case .cycling: .cycling
        case .rowing: .rowing
        case .elliptical: .elliptical
        case .stairs: .stairClimbing
        case .swimming: .swimming
        case .jumpRope: .jumpRope
        case .mixedCardio: .mixedCardio
        }
    }
}

nonisolated extension HealthWorkoutDraft.DistanceKind {
    var quantityType: HKQuantityType {
        switch self {
        case .walkingRunning: HKQuantityType(.distanceWalkingRunning)
        case .cycling: HKQuantityType(.distanceCycling)
        case .rowing: HKQuantityType(.distanceRowing)
        case .swimming: HKQuantityType(.distanceSwimming)
        }
    }
}

/// A workout another app (usually the Watch) logged, shown read-only.
nonisolated struct ExternalWorkout: Identifiable, Hashable, Sendable {
    let id: UUID
    let activity: HKWorkoutActivityType
    let start: Date
    let end: Date
    let source: String
    let distanceMeters: Double?
    /// What the Watch measured, when it did.
    var activeCalories: Double? = nil
    var avgHeartRate: Double? = nil
    var maxHeartRate: Double? = nil
    /// Seconds moving; Health leaves pauses out. Falls back to the span.
    var activeDuration: TimeInterval? = nil
    var indoor: Bool = false
    /// Cardio the Watch measured: meters climbed, cadence, watts.
    var elevationGain: Double? = nil
    var avgCadence: Double? = nil
    var avgPower: Double? = nil
    /// Known only for a Watch workout Eternal started; nil means unknown.
    var hasRoute: Bool? = nil

    var title: String { activity.displayName }

    /// The cardio to keep with the session it links to or becomes.
    var metrics: HealthLinker.MetricsPayload? {
        guard cardioKind != nil else { return nil }
        let speed = distanceMeters.flatMap { d in moving > 0 ? d / moving : nil }
        return HealthLinker.MetricsPayload(
            activity: cardioKind, distance: distanceMeters?.rounded(), elevationGain: elevationGain?.rounded(),
            avgCadence: avgCadence?.rounded(), avgPower: avgPower?.rounded(),
            avgSpeed: speed.map { ($0 * 100).rounded() / 100 }, hasRoute: hasRoute)
    }
    var moving: TimeInterval { activeDuration.flatMap { $0 > 0 ? $0 : nil } ?? duration }

    /// The kind Eternal adds as a cardio session, or nil for workouts it
    /// doesn't (strength, which belongs linked to a logged session; yoga).
    var cardioKind: String? {
        switch activity {
        case .running: "running"
        case .walking: "walking"
        case .hiking: "hiking"
        case .cycling, .handCycling: "cycling"
        case .swimming: "swimming"
        case .rowing: "rowing"
        case .elliptical: "elliptical"
        case .stairClimbing, .stairs: "stairs"
        case .jumpRope: "jumpRope"
        case .highIntensityIntervalTraining: "hiit"
        case .mixedCardio, .crossTraining, .cardioDance, .kickboxing: "mixedCardio"
        default: nil
        }
    }

    /// "Outdoor Run", "Indoor Ride", "Walk".
    var sessionName: String {
        switch activity {
        case .running, .cycling, .walking: (indoor ? "Indoor " : "Outdoor ") + title
        default: title
        }
    }
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// A reading from Health: the latest sample and when it was taken.
struct HealthReading: Equatable {
    let value: Double
    let date: Date
}

/// Two-way Apple Health sync.
///
/// - Links: when the Watch recorded the same training as an Eternal session
///   (see HealthLinker), the two are linked. The session gets the Watch's
///   calories and heart rate, Eternal writes nothing of its own to Health for
///   it (and deletes anything it already wrote), and the Watch workout stops
///   showing as a separate one in Eternal. Each counts once on each side.
///
/// - Writes: each finished workout becomes one `HKWorkout`, keyed by the
///   server's session id (as `HKMetadataKeyExternalUUID` and as a sync
///   identifier, which Health itself refuses to duplicate). Writes are queued
///   on disk before they are tried, so a write survives the app being killed
///   between the upload and the save.
/// - Reads: latest body mass and height, offered to the profile, and recent
///   workouts from other apps.
///
/// Permission is asked for only from the Profile toggle, never at launch.
@Observable
final class HealthSync {
    static let shared = HealthSync()

    /// Kept from the write-only version so people who turned it on stay on.
    private static let enabledKey = "healthExportEnabled"
    private static let writtenKey = "healthWrittenSessions"
    private static let weightSeenKey = "healthWeightSeenAt"
    private static let heightSeenKey = "healthHeightSeenAt"
    private static let linkedKey = "healthLinkedSessions"
    private static let importKey = "healthImportsCardio"
    private static let skippedKindsKey = "healthSkippedCardioKinds"
    private static let keptTimeKey = "healthKeptEternalTime"

    enum WriteAccess { case allowed, denied, notAsked }

    private let store = HKHealthStore()

    let isAvailable = HKHealthStore.isHealthDataAvailable()
    private(set) var isEnabled = UserDefaults.standard.bool(forKey: HealthSync.enabledKey)
    private(set) var writeAccess: WriteAccess = .notAsked
    /// True when Health has types we have not asked about yet (people who
    /// connected the write-only version); the Profile offers to ask.
    private(set) var needsReview = false
    private(set) var weight: HealthReading?
    private(set) var height: HealthReading?
    private(set) var externalWorkouts: [ExternalWorkout] = []

    private static var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(),
         HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
         HKQuantityType(.distanceRowing), HKQuantityType(.distanceSwimming)]
    }

    private static var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.bodyMass), HKQuantityType(.height),
         HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
         // A Watch run or ride's route, power and cadence, for its session page.
         HKSeriesType.workoutRoute(), HKQuantityType(.stepCount),
         HKQuantityType(.runningPower), HKQuantityType(.cyclingPower), HKQuantityType(.cyclingCadence)]
    }

    // MARK: Connect

    /// Shows Health's permission sheet. Returns whether the sync is on.
    /// Health never says whether reading was allowed, so a refused read just
    /// looks like no data; the Profile says as much.
    @discardableResult
    func connect() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
        } catch {
            return false
        }
        setEnabled(true)
        await refreshAccess()
        await refresh()
        await flush()
        return true
    }

    func disconnect() {
        setEnabled(false)
        weight = nil
        height = nil
        externalWorkouts = []
    }

    private func setEnabled(_ on: Bool) {
        isEnabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
    }

    func refreshAccess() async {
        guard isAvailable else { return }
        writeAccess = switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: .allowed
        case .sharingDenied: .denied
        default: .notAsked
        }
        let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        needsReview = isEnabled && status == .shouldRequest
    }

    // MARK: Read

    /// Re-reads weight, height and outside workouts. Quiet when off or refused.
    func refresh() async {
        guard isEnabled, isAvailable else { return }
        async let w = latest(.bodyMass, unit: .gramUnit(with: .kilo))
        async let h = latest(.height, unit: .meterUnit(with: .centi))
        async let x = recentExternalWorkouts(days: 14)
        (weight, height, externalWorkouts) = await (w, h, x)
    }

    // MARK: Cardio

    /// Whether cardio the Watch records is added to Eternal as sessions.
    var importsCardio: Bool = UserDefaults.standard.object(forKey: HealthSync.importKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(importsCardio, forKey: Self.importKey) }
    }

    /// Kinds left out. Walks start out: the Watch records every dog walk, and
    /// most people don't call that training. Turned on from Link Watch workouts.
    var skippedCardioKinds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: HealthSync.skippedKindsKey) ?? ["walking"]) {
        didSet { UserDefaults.standard.set(Array(skippedCardioKinds), forKey: Self.skippedKindsKey) }
    }

    func wantsImport(_ w: ExternalWorkout) -> Bool {
        guard importsCardio, let kind = w.cardioKind else { return false }
        return !skippedCardioKinds.contains(kind)
    }

    /// Sessions whose own time the person chose to keep over the Watch's.
    func keptEternalTime(_ sessionId: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Self.keptTimeKey) ?? []).contains(sessionId)
    }

    func keepEternalTime(_ sessionId: String) {
        var kept = UserDefaults.standard.stringArray(forKey: Self.keptTimeKey) ?? []
        kept.append(sessionId)
        UserDefaults.standard.set(Array(kept.suffix(1000)), forKey: Self.keptTimeKey)
    }

    // MARK: Links

    /// Session id → linked HKWorkout UUID. Mirrors the server, so the Today
    /// card can hide linked Watch workouts and writes can be skipped offline.
    private(set) var linked: [String: String] = UserDefaults.standard.dictionary(forKey: HealthSync.linkedKey) as? [String: String] ?? [:]

    func isLinked(workout id: UUID) -> Bool { linked.values.contains(id.uuidString) }
    func isLinked(session id: String) -> Bool { linked[id] != nil }

    func markLinked(sessionId: String, workoutId: String) {
        linked[sessionId] = workoutId
        UserDefaults.standard.set(linked, forKey: Self.linkedKey)
        externalWorkouts.removeAll { $0.id.uuidString == workoutId }
        removePending(sessionId: sessionId)
    }

    func markUnlinked(sessionId: String) {
        linked[sessionId] = nil
        UserDefaults.standard.set(linked, forKey: Self.linkedKey)
    }

    /// Every workout other apps saved between two dates, oldest first, with
    /// what the Watch measured. Unbounded: a backfill wants all of them.
    func externalWorkouts(from start: Date, to end: Date) async -> [ExternalWorkout] {
        guard isEnabled, isAvailable else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let workouts = try? await descriptor.result(for: store) else { return [] }
        return workouts.compactMap(external)
    }

    /// Removes the workout Eternal wrote for a session, now that a linked
    /// Watch workout stands for it. Only ever touches Eternal's own samples.
    func deleteOwnWorkout(sessionId: String) async -> Bool {
        guard isEnabled, isAvailable else { return false }
        removePending(sessionId: sessionId)
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [sessionId])
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        guard let found = try? await descriptor.result(for: store) else { return false }
        let mine = found.filter { $0.sourceRevision.source.bundleIdentifier == Bundle.main.bundleIdentifier }
        guard !mine.isEmpty else { return false }
        do { try await store.delete(mine); return true } catch { return false }
    }

    private func removePending(sessionId: String) {
        guard var queue = Storage.load([PendingWrite].self, from: Self.pendingFile),
              queue.contains(where: { $0.sessionId == sessionId }) else { return }
        queue.removeAll { $0.sessionId == sessionId }
        // Counts as handled, so a replayed completion doesn't queue it again.
        written.insert(sessionId)
        if queue.isEmpty { Storage.remove(Self.pendingFile) } else { Storage.save(queue, to: Self.pendingFile) }
    }

    private func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> HealthReading? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1)
        guard let sample = try? await descriptor.result(for: store).first else { return nil }
        return HealthReading(value: sample.quantity.doubleValue(for: unit), date: sample.endDate)
    }

    private func recentExternalWorkouts(days: Int) async -> [ExternalWorkout] {
        let since = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 30)
        guard let workouts = try? await descriptor.result(for: store) else { return [] }
        // Linked ones are already sessions here; showing them again double-counts.
        return workouts.compactMap(external).filter { !isLinked(workout: $0.id) }
    }

    /// A workout another app saved, or nil for Eternal's own.
    private func external(_ w: HKWorkout) -> ExternalWorkout? {
        if w.sourceRevision.source.bundleIdentifier == Bundle.main.bundleIdentifier
            || (w.metadata?[HKMetadataKeyWorkoutBrandName] as? String) == Self.brand { return nil }
        let distance = w.totalDistance?.doubleValue(for: .meter())
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let energy = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        let heart = w.statistics(for: HKQuantityType(.heartRate))
        var out = ExternalWorkout(id: w.uuid, activity: w.workoutActivityType, start: w.startDate, end: w.endDate,
                                  source: w.sourceRevision.source.name, distanceMeters: distance.flatMap { $0 > 0 ? $0 : nil },
                                  activeCalories: energy.flatMap { $0 > 0 ? $0 : nil },
                                  avgHeartRate: heart?.averageQuantity()?.doubleValue(for: bpm),
                                  maxHeartRate: heart?.maximumQuantity()?.doubleValue(for: bpm),
                                  activeDuration: w.duration,
                                  indoor: (w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) ?? false)
        out.elevationGain = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
        let power = w.statistics(for: HKQuantityType(.runningPower)) ?? w.statistics(for: HKQuantityType(.cyclingPower))
        out.avgPower = power?.averageQuantity()?.doubleValue(for: .watt())
        if let rpm = w.statistics(for: HKQuantityType(.cyclingCadence))?.averageQuantity()?.doubleValue(for: bpm) {
            out.avgCadence = rpm
        } else if let steps = w.statistics(for: HKQuantityType(.stepCount))?.sumQuantity()?.doubleValue(for: .count()), w.duration > 60 {
            out.avgCadence = steps / (w.duration / 60)
        }
        return out
    }

    /// The route a workout recorded outdoors, or none.
    func route(workoutId: String) async -> [CLLocation] {
        guard isEnabled, isAvailable, let uuid = UUID(uuidString: workoutId) else { return [] }
        let find = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: uuid))],
                                           sortDescriptors: [], limit: 1)
        guard let workout = try? await find.result(for: store).first else { return [] }
        let routes = HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
                                             sortDescriptors: [], limit: 1)
        guard let route = try? await routes.result(for: store).first else { return [] }
        var points: [CLLocation] = []
        do {
            for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) { points.append(location) }
        } catch {
            return points
        }
        return points
    }

    /// One workout by its Health id, as linked sessions store it.
    func workout(id: String) async -> ExternalWorkout? {
        guard isEnabled, isAvailable, let uuid = UUID(uuidString: id) else { return nil }
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: uuid))],
                                                 sortDescriptors: [], limit: 1)
        return (try? await descriptor.result(for: store))?.first.flatMap(external)
    }

    // MARK: Profile offers

    /// Health's weight in the person's units, when it is newer than the last
    /// one offered and differs from the server's. Nil otherwise.
    func weightOffer(profile: Profile) -> Double? {
        guard let weight, isNewer(weight, key: Self.weightSeenKey) else { return nil }
        let value = ((profile.useMetric ? weight.value : weight.value * 2.2046226218) * 10).rounded() / 10
        guard profile.weight.map({ abs($0 - value) >= 0.05 }) ?? true else { return nil }
        return value
    }

    func heightOffer(profile: Profile) -> Double? {
        guard let height, isNewer(height, key: Self.heightSeenKey) else { return nil }
        let value = (profile.useMetric ? height.value : height.value / 2.54).rounded()
        guard profile.height.map({ $0.rounded() != value }) ?? true else { return nil }
        return value
    }

    /// Accepted or dismissed: either way, don't offer this sample again.
    func markWeightSeen() { if let weight { UserDefaults.standard.set(weight.date, forKey: Self.weightSeenKey) } }
    func markHeightSeen() { if let height { UserDefaults.standard.set(height.date, forKey: Self.heightSeenKey) } }

    private func isNewer(_ reading: HealthReading, key: String) -> Bool {
        guard let seen = UserDefaults.standard.object(forKey: key) as? Date else { return true }
        return reading.date > seen
    }

    // MARK: Write

    private static let brand = "Eternal Fitness"

    nonisolated private struct PendingWrite: Codable, Sendable {
        var sessionId: String
        var draft: HealthWorkoutDraft
        /// Not written before this: a Watch workout for it may still arrive.
        var notBefore: Date?
    }

    private static var pendingFile: URL { Storage.directory.appending(path: "health-pending.json") }

    private var written: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.writtenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue.suffix(500)), forKey: Self.writtenKey) }
    }

    /// Records a workout the server has accepted. Called for every successful
    /// completion, including queued ones and replays of one already sent;
    /// the session id makes repeats a no-op.
    func record(sessionId: String, draft: HealthWorkoutDraft, holdUntil: Date? = nil) async {
        // A linked session is already in Health, as the Watch's workout.
        guard isEnabled, isAvailable, !written.contains(sessionId), !isLinked(session: sessionId) else { return }
        var queue = Storage.load([PendingWrite].self, from: Self.pendingFile) ?? []
        if !queue.contains(where: { $0.sessionId == sessionId }) {
            queue.append(PendingWrite(sessionId: sessionId, draft: draft, notBefore: holdUntil))
            Storage.save(queue, to: Self.pendingFile)
        }
        await flush()
    }

    private var flushing = false

    /// Saves anything queued. Called after connecting and on each reconcile.
    func flush() async {
        guard isEnabled, isAvailable, !flushing else { return }
        flushing = true
        defer { flushing = false }
        var queue = Storage.load([PendingWrite].self, from: Self.pendingFile) ?? []
        guard !queue.isEmpty else { return }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }
        var remaining: [PendingWrite] = []
        for item in queue where !written.contains(item.sessionId) && !isLinked(session: item.sessionId) {
            if let hold = item.notBefore, hold > .now { remaining.append(item); continue }
            if await save(item) { written.insert(item.sessionId) } else { remaining.append(item) }
        }
        queue = remaining
        if queue.isEmpty { Storage.remove(Self.pendingFile) } else { Storage.save(queue, to: Self.pendingFile) }
    }

    /// True when the workout is in Health afterwards, whether saved now or before.
    private func save(_ item: PendingWrite) async -> Bool {
        if await exists(sessionId: item.sessionId) { return true }
        let d = item.draft
        let config = HKWorkoutConfiguration()
        config.activityType = d.activity.hkType
        config.locationType = d.outdoor ? .outdoor : .indoor
        if d.activity == .swimming { config.swimmingLocationType = d.outdoor ? .openWater : .pool }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        // Health draws a workout from start to end; take the trained time back
        // from the end so pauses don't count toward Exercise minutes.
        let start = max(d.start, d.end.addingTimeInterval(-Double(max(d.activeSeconds, 60))))
        do {
            try await builder.beginCollection(at: start)
            let samples: [HKSample] = d.distances.compactMap { kind, meters in
                guard meters > 0 else { return nil }
                return HKQuantitySample(type: kind.quantityType, quantity: HKQuantity(unit: .meter(), doubleValue: meters),
                                        start: start, end: d.end)
            }
            if !samples.isEmpty { try await builder.addSamples(samples) }
            try await builder.addMetadata([
                HKMetadataKeyExternalUUID: item.sessionId,
                HKMetadataKeySyncIdentifier: "eternal-session-\(item.sessionId)",
                HKMetadataKeySyncVersion: 1,
                HKMetadataKeyWorkoutBrandName: Self.brand,
                HKMetadataKeyIndoorWorkout: !d.outdoor,
                "EternalWorkoutName": d.name,
            ])
            try await builder.endCollection(at: d.end)
            _ = try await builder.finishWorkout()
            return true
        } catch {
            // Most likely written already under the same sync identifier by
            // another try; check rather than guess.
            return await exists(sessionId: item.sessionId)
        }
    }

    private func exists(sessionId: String) async -> Bool {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [sessionId])
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [], limit: 1)
        return ((try? await descriptor.result(for: store))?.isEmpty == false)
    }
}

nonisolated extension HKWorkoutActivityType {
    var displayName: String {
        switch self {
        case .running: "Run"
        case .walking: "Walk"
        case .hiking: "Hike"
        case .cycling: "Ride"
        case .swimming: "Swim"
        case .rowing: "Row"
        case .elliptical: "Elliptical"
        case .stairClimbing, .stairs: "Stairs"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .highIntensityIntervalTraining: "HIIT"
        case .traditionalStrengthTraining: "Strength training"
        case .functionalStrengthTraining: "Functional strength"
        case .coreTraining: "Core training"
        case .crossTraining: "Cross training"
        case .mixedCardio: "Cardio"
        case .jumpRope: "Jump rope"
        case .dance, .cardioDance, .socialDance: "Dance"
        case .soccer: "Football"
        case .basketball: "Basketball"
        case .tennis: "Tennis"
        case .golf: "Golf"
        case .climbing: "Climbing"
        case .boxing, .kickboxing: "Boxing"
        case .martialArts: "Martial arts"
        case .flexibility: "Stretching"
        case .cooldown: "Cooldown"
        case .mindAndBody: "Mind and body"
        default: "Workout"
        }
    }

    var symbol: String {
        switch self {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .rowing: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .stairClimbing, .stairs: "figure.stair.stepper"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .highIntensityIntervalTraining: "figure.highintensity.intervaltraining"
        case .traditionalStrengthTraining: "figure.strengthtraining.traditional"
        case .functionalStrengthTraining: "figure.strengthtraining.functional"
        case .coreTraining: "figure.core.training"
        case .jumpRope: "figure.jumprope"
        case .dance, .cardioDance, .socialDance: "figure.dance"
        case .soccer: "figure.soccer"
        case .basketball: "figure.basketball"
        case .tennis: "figure.tennis"
        case .golf: "figure.golf"
        case .climbing: "figure.climbing"
        case .boxing, .kickboxing: "figure.boxing"
        case .flexibility, .cooldown: "figure.flexibility"
        default: "figure.mixed.cardio"
        }
    }
}
