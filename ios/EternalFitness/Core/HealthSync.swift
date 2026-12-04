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
struct ExternalWorkout: Identifiable, Hashable {
    let id: UUID
    let activity: HKWorkoutActivityType
    let start: Date
    let end: Date
    let source: String
    let distanceMeters: Double?

    var title: String { activity.displayName }
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// A reading from Health: the latest sample and when it was taken.
struct HealthReading: Equatable {
    let value: Double
    let date: Date
}

/// Two-way Apple Health sync.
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
        [HKObjectType.workoutType(), HKQuantityType(.bodyMass), HKQuantityType(.height)]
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
        let mine = Bundle.main.bundleIdentifier
        return workouts.compactMap { w in
            // Ours already show as real sessions.
            if w.sourceRevision.source.bundleIdentifier == mine
                || (w.metadata?[HKMetadataKeyWorkoutBrandName] as? String) == Self.brand { return nil }
            let distance = w.totalDistance?.doubleValue(for: .meter())
            return ExternalWorkout(id: w.uuid, activity: w.workoutActivityType, start: w.startDate, end: w.endDate,
                                   source: w.sourceRevision.source.name, distanceMeters: distance.flatMap { $0 > 0 ? $0 : nil })
        }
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
    }

    private static var pendingFile: URL { Storage.directory.appending(path: "health-pending.json") }

    private var written: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.writtenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue.suffix(500)), forKey: Self.writtenKey) }
    }

    /// Records a workout the server has accepted. Called for every successful
    /// completion, including queued ones and replays of one already sent;
    /// the session id makes repeats a no-op.
    func record(sessionId: String, draft: HealthWorkoutDraft) async {
        guard isEnabled, isAvailable, !written.contains(sessionId) else { return }
        var queue = Storage.load([PendingWrite].self, from: Self.pendingFile) ?? []
        if !queue.contains(where: { $0.sessionId == sessionId }) {
            queue.append(PendingWrite(sessionId: sessionId, draft: draft))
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
        for item in queue where !written.contains(item.sessionId) {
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

extension HKWorkoutActivityType {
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
