import Foundation
import HealthKit

/// What the Watch records a workout as. Strength for anything with lifting
/// in it; for an all-cardio session, the activity that cardio is, so the
/// Watch measures distance, pace, route and elevation the way the Workout
/// app would.
nonisolated enum WatchActivity: String, Codable, CaseIterable, Hashable, Sendable {
    case strength
    case outdoorRun, indoorRun, outdoorWalk, indoorWalk, hike
    case outdoorCycle, indoorCycle, rower, elliptical, stairs
    case poolSwim, jumpRope, hiit, mixedCardio

    /// The ones offered when starting on the Watch, in that order.
    static let cardio: [WatchActivity] = [.outdoorRun, .indoorRun, .outdoorWalk, .hike, .outdoorCycle, .indoorCycle,
                                          .rower, .elliptical, .stairs, .poolSwim, .hiit, .jumpRope, .mixedCardio]

    var isCardio: Bool { self != .strength }

    var title: String {
        switch self {
        case .strength: "Strength"
        case .outdoorRun: "Outdoor Run"
        case .indoorRun: "Indoor Run"
        case .outdoorWalk: "Outdoor Walk"
        case .indoorWalk: "Indoor Walk"
        case .hike: "Hike"
        case .outdoorCycle: "Outdoor Cycle"
        case .indoorCycle: "Indoor Cycle"
        case .rower: "Rower"
        case .elliptical: "Elliptical"
        case .stairs: "Stair Stepper"
        case .poolSwim: "Pool Swim"
        case .jumpRope: "Jump Rope"
        case .hiit: "HIIT"
        case .mixedCardio: "Mixed Cardio"
        }
    }

    var symbol: String {
        switch self {
        case .strength: "figure.strengthtraining.traditional"
        case .outdoorRun, .indoorRun: "figure.run"
        case .outdoorWalk, .indoorWalk: "figure.walk"
        case .hike: "figure.hiking"
        case .outdoorCycle, .indoorCycle: "figure.outdoor.cycle"
        case .rower: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .stairs: "figure.stair.stepper"
        case .poolSwim: "figure.pool.swim"
        case .jumpRope: "figure.jumprope"
        case .hiit: "figure.highintensity.intervaltraining"
        case .mixedCardio: "figure.mixed.cardio"
        }
    }

    /// The library exercise a workout started on the Watch logs as.
    var exerciseKey: String? {
        switch self {
        case .strength: nil
        case .outdoorRun: "Outdoor Running"
        case .indoorRun: "Treadmill Running"
        case .outdoorWalk, .indoorWalk: "Walking"
        case .hike: "Hiking"
        case .outdoorCycle: "Outdoor Cycling"
        case .indoorCycle: "Stationary Bike"
        case .rower: "Rowing Machine"
        case .elliptical: "Elliptical"
        case .stairs: "Stair Climber"
        case .poolSwim: "Swimming"
        case .jumpRope: "Jump Rope"
        case .hiit: "HIIT"
        case .mixedCardio: "Mixed Cardio"
        }
    }

    var activityType: HKWorkoutActivityType {
        switch self {
        case .strength: .traditionalStrengthTraining
        case .outdoorRun, .indoorRun: .running
        case .outdoorWalk, .indoorWalk: .walking
        case .hike: .hiking
        case .outdoorCycle, .indoorCycle: .cycling
        case .rower: .rowing
        case .elliptical: .elliptical
        case .stairs: .stairClimbing
        case .poolSwim: .swimming
        case .jumpRope: .jumpRope
        case .hiit: .highIntensityIntervalTraining
        case .mixedCardio: .mixedCardio
        }
    }

    var isOutdoor: Bool { [.outdoorRun, .outdoorWalk, .hike, .outdoorCycle].contains(self) }

    /// How it reads the pace: per km or mile on foot, speed on a bike, per
    /// 100 on a swim, per 500 m on a rower; nil where distance isn't measured.
    enum Pace: Sendable { case perDistance, speed, per100, per500 }

    var pace: Pace? {
        switch self {
        case .outdoorRun, .indoorRun, .outdoorWalk, .indoorWalk, .hike: .perDistance
        case .outdoorCycle, .indoorCycle: .speed
        case .poolSwim: .per100
        case .rower: .per500
        default: nil
        }
    }

    /// The distance the Watch adds up for it, if any.
    var distanceType: HKQuantityType? {
        switch self {
        case .outdoorRun, .indoorRun, .outdoorWalk, .indoorWalk, .hike: HKQuantityType(.distanceWalkingRunning)
        case .outdoorCycle, .indoorCycle: HKQuantityType(.distanceCycling)
        case .poolSwim: HKQuantityType(.distanceSwimming)
        case .rower: HKQuantityType(.distanceRowing)
        default: nil
        }
    }

    /// The live speed the Watch reports, when it has one.
    var speedType: HKQuantityType? {
        switch self {
        case .outdoorRun, .indoorRun: HKQuantityType(.runningSpeed)
        case .outdoorCycle, .indoorCycle: HKQuantityType(.cyclingSpeed)
        case .rower: HKQuantityType(.rowingSpeed)
        default: nil
        }
    }

    var powerType: HKQuantityType? {
        switch self {
        case .outdoorRun, .indoorRun: HKQuantityType(.runningPower)
        case .outdoorCycle, .indoorCycle: HKQuantityType(.cyclingPower)
        default: nil
        }
    }

    /// Steps a minute on foot, revolutions on a bike (with a sensor).
    var cadenceType: HKQuantityType? {
        switch self {
        case .outdoorRun, .indoorRun, .outdoorWalk, .indoorWalk, .hike: HKQuantityType(.stepCount)
        case .outdoorCycle, .indoorCycle: HKQuantityType(.cyclingCadence)
        default: nil
        }
    }

    func configuration(metric: Bool) -> HKWorkoutConfiguration {
        let config = HKWorkoutConfiguration()
        config.activityType = activityType
        config.locationType = isOutdoor ? .outdoor : .indoor
        if self == .poolSwim {
            config.swimmingLocationType = .pool
            config.lapLength = metric ? HKQuantity(unit: .meter(), doubleValue: 25) : HKQuantity(unit: .yard(), doubleValue: 25)
        }
        return config
    }

    /// Read back from the configuration the phone started the Watch with.
    init(_ config: HKWorkoutConfiguration) {
        let outdoor = config.locationType == .outdoor
        switch config.activityType {
        case .running: self = outdoor ? .outdoorRun : .indoorRun
        case .walking: self = outdoor ? .outdoorWalk : .indoorWalk
        case .hiking: self = .hike
        case .cycling: self = outdoor ? .outdoorCycle : .indoorCycle
        case .rowing: self = .rower
        case .elliptical: self = .elliptical
        case .stairClimbing, .stairs: self = .stairs
        case .swimming: self = .poolSwim
        case .jumpRope: self = .jumpRope
        case .highIntensityIntervalTraining: self = .hiit
        case .mixedCardio, .crossTraining: self = .mixedCardio
        default: self = .strength
        }
    }

    /// The activity a library exercise is, from its name: "Treadmill
    /// Running" runs indoors, "Outdoor Cycling" rides outside.
    static func of(exercise label: String) -> WatchActivity {
        let l = label.lowercased()
        let outdoor = l.contains("outdoor")
        if l.contains("hik") { return .hike }
        if l.contains("run") || l.contains("treadmill") || l.contains("sprint") { return outdoor ? .outdoorRun : .indoorRun }
        if l.contains("walk") && !l.contains("lunge") { return .outdoorWalk }
        if l.contains("cycl") || l.contains("bike") { return outdoor ? .outdoorCycle : .indoorCycle }
        if l.contains("row") { return .rower }
        if l.contains("elliptical") { return .elliptical }
        if l.contains("stair") { return .stairs }
        if l.contains("swim") { return .poolSwim }
        if l.contains("jump rope") || l.contains("skipping") { return .jumpRope }
        if l.contains("hiit") || l.contains("interval") { return .hiit }
        return .mixedCardio
    }
}

/// Live cardio figures from the Watch, for the whole workout so far.
nonisolated struct WatchCardio: Codable, Hashable, Sendable {
    /// Meters.
    var distance: Double?
    /// Meters a second, as the Watch reads it now.
    var speed: Double?
    /// Meters climbed, from the route's altitude.
    var elevationGain: Double?
    /// Steps or revolutions a minute.
    var cadence: Double?
    /// Watts.
    var power: Double?
}
