import UIKit
import CoreLocation
import Foundation
import Observation

/// What a gym has, in the groups a person would name when looking around the
/// room: "dumbbells, a bench, a cable stack". Each group stands for the
/// library's finer equipment names (see `ExerciseTraits.kind(of:)`).
nonisolated enum EquipmentKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case dumbbells, barbell, rack, bench, kettlebells, cables, machines, pullUpBar, dipStation, bands, smallGear, cardioMachines, conditioning

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dumbbells: "Dumbbells"
        case .barbell: "Barbell and plates"
        case .rack: "Squat rack"
        case .bench: "Bench"
        case .kettlebells: "Kettlebells"
        case .cables: "Cable stack"
        case .machines: "Plate and pin machines"
        case .pullUpBar: "Pull-up bar"
        case .dipStation: "Dip station"
        case .bands: "Resistance bands"
        case .smallGear: "Box, ball, ab wheel"
        case .cardioMachines: "Treadmill, bike, rower"
        case .conditioning: "Sled, ropes, tyre"
        }
    }

    /// The SF Symbol that draws this equipment, or nil when there isn't one
    /// (dip bars; see `EquipmentIcon`). The equipment glyphs arrived in
    /// iOS 27.3, so check `hasArt` before showing any of them.
    var symbol: String? {
        switch self {
        case .dumbbells: "dumbbell.fill"
        case .barbell: "barbell"
        case .rack: "squat.rack"
        case .bench: "utility.bench.angled"
        case .kettlebells: "kettlebell"
        case .cables: "cable.pulley.machine"
        case .machines: "extension.bench"
        case .pullUpBar: "pullup.bar"
        case .dipStation: nil
        case .bands: "resistance.band"
        case .smallGear: "gym.bag.fill"
        case .cardioMachines: "figure.run.treadmill"
        case .conditioning: "figure.highintensity.intervaltraining"
        }
    }

    /// True on systems that draw the equipment itself. Before iOS 27.3 the
    /// nearest symbols are people mid-lift, which say nothing about the
    /// equipment, so the list goes without icons there.
    static let hasArt = UIImage(systemName: "squat.rack") != nil

    /// One line on what counts, so "machines" isn't a guess.
    var detail: String {
        switch self {
        case .dumbbells: "Any pair, even a short rack"
        case .barbell: "Straight, EZ or trap bar, with plates"
        case .rack: "Squat or power rack"
        case .bench: "Flat or adjustable"
        case .kettlebells: "One or more"
        case .cables: "Crossover, pulldown or functional trainer"
        case .machines: "Leg press, chest press, leg curl and the like"
        case .pullUpBar: "Doorframe bars count"
        case .dipStation: "Parallel bars or a captain's chair"
        case .bands: "Loop or handle bands"
        case .smallGear: "Plyo box, medicine ball, ab wheel"
        case .cardioMachines: "Any cardio machine"
        case .conditioning: "Sled, battle ropes, sandbag"
        }
    }
}

/// A place you train and what it has. "Pinned" gyms carry a spot on the map:
/// near it, the app picks that gym on its own.
nonisolated struct Gym: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var equipment: Set<EquipmentKind>
    var latitude: Double?
    var longitude: Double?

    var isPinned: Bool { latitude != nil && longitude != nil }
    var location: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    /// Everything: the commercial gym, where nothing is ruled out.
    var isFull: Bool { equipment.isSuperset(of: EquipmentKind.allCases) }

    var summary: String {
        if isFull { return "Everything" }
        if equipment.isEmpty { return "Bodyweight only" }
        let names = EquipmentKind.allCases.filter(equipment.contains).map(\.label)
        return names.count > 3 ? names.prefix(3).joined(separator: ", ") + " +\(names.count - 3)" : names.joined(separator: ", ")
    }

    static let presets: [Gym] = [
        Gym(name: "Commercial gym", equipment: Set(EquipmentKind.allCases)),
        Gym(name: "Apartment gym", equipment: [.dumbbells, .bench, .cables, .cardioMachines]),
        Gym(name: "Home", equipment: [.dumbbells, .bench, .bands, .pullUpBar]),
        Gym(name: "Hotel", equipment: [.dumbbells, .cardioMachines]),
        Gym(name: "No equipment", equipment: []),
    ]
}

/// What the account keeps of `GymStore`: everything but where the gyms are
/// and which one is in use, which are about this phone.
nonisolated struct TrainingSetup: Codable, Hashable, Sendable {
    struct Place: Codable, Hashable, Sendable {
        var id: UUID
        var name: String
        /// `EquipmentKind` names; one this version doesn't know is ignored.
        var equipment: [String]
    }
    var gyms: [Place]
    var favoriteExercises: [String]
}

/// The gyms, which one is in use, and favourite exercises. They work from this
/// phone alone; `sync` keeps the account's copy in step, so a new phone has them.
@Observable
final class GymStore {
    private(set) var gyms: [Gym]
    /// Chosen by hand, or by being near a pinned gym.
    private(set) var currentId: UUID?
    /// True when the location picked the current gym.
    private(set) var pickedByLocation = false
    private(set) var favoriteExercises: Set<String>

    private static let gymsKey = "gyms.v1"
    private static let currentKey = "gyms.current"
    private static let favoritesKey = "exerciseFavorites.v1"
    /// Set until the account has the last change made here.
    private static let unsentKey = "gyms.unsent"
    /// Whose gyms these are, once they've been synced.
    private static let ownerKey = "gyms.owner"

    private let defaults: UserDefaults
    /// Sends a change soon after it's made; set once signed in.
    @ObservationIgnored var changed: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        gyms = defaults.data(forKey: Self.gymsKey).flatMap { try? JSONDecoder().decode([Gym].self, from: $0) } ?? []
        currentId = defaults.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:))
        favoriteExercises = Set(defaults.stringArray(forKey: Self.favoritesKey) ?? [])
    }

    /// The gym in use. With none set up, everything is available, so nothing
    /// is hidden from someone who never opened the gym screen.
    var current: Gym? { gyms.first { $0.id == currentId } ?? gyms.first }

    /// What the current gym allows; nil means no limit.
    var available: Set<EquipmentKind>? { current.flatMap { $0.isFull ? nil : $0.equipment } }

    func select(_ gym: Gym?) {
        currentId = gym?.id
        pickedByLocation = false
        defaults.set(gym?.id.uuidString, forKey: Self.currentKey)
    }

    func save(_ gym: Gym) {
        if let i = gyms.firstIndex(where: { $0.id == gym.id }) { gyms[i] = gym } else { gyms.append(gym) }
        if currentId == nil { currentId = gym.id }
        persist()
    }

    func delete(_ gym: Gym) {
        gyms.removeAll { $0.id == gym.id }
        if currentId == gym.id { currentId = gyms.first?.id }
        persist()
    }

    func isFavorite(_ key: String) -> Bool { favoriteExercises.contains(key) }

    func toggleFavorite(_ key: String) {
        if favoriteExercises.contains(key) { favoriteExercises.remove(key) } else { favoriteExercises.insert(key) }
        persist()
    }

    /// What the account should hold for this phone's gyms.
    var setup: TrainingSetup {
        TrainingSetup(gyms: gyms.map { .init(id: $0.id, name: $0.name, equipment: $0.equipment.map(\.rawValue).sorted()) },
                      favoriteExercises: favoriteExercises.sorted())
    }

    /// Brings this phone and `userId`'s account together. Returns what to send,
    /// nil when the account is already right; call `sent` once it has it.
    ///
    /// The first time, both sides are kept: gyms set up before syncing existed
    /// mustn't vanish. After that a change made here wins, and otherwise the
    /// account does. Pins stay on the phone that made them.
    func merge(_ remote: TrainingSetup?, userId: String) -> TrainingSetup? {
        let owner = defaults.string(forKey: Self.ownerKey)
        if let owner, owner != userId {
            // Someone else signed in on this phone.
            gyms = []; favoriteExercises = []; currentId = nil; pickedByLocation = false
            defaults.set(false, forKey: Self.unsentKey)
        }
        let unsent = defaults.bool(forKey: Self.unsentKey)
        defaults.set(userId, forKey: Self.ownerKey)
        var added = false
        if let remote, owner != userId || !unsent {
            let here = Dictionary(gyms.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var merged = remote.gyms.map { place in
                Gym(id: place.id, name: place.name, equipment: Set(place.equipment.compactMap(EquipmentKind.init(rawValue:))),
                    latitude: here[place.id]?.latitude, longitude: here[place.id]?.longitude)
            }
            var favorites = Set(remote.favoriteExercises)
            if owner == nil {
                merged += gyms.filter { g in !merged.contains { $0.id == g.id } }
                favorites.formUnion(favoriteExercises)
                added = merged.count > remote.gyms.count || favorites.count > remote.favoriteExercises.count
            }
            gyms = merged
            favoriteExercises = favorites
            if !gyms.contains(where: { $0.id == currentId }) { currentId = gyms.first?.id }
        }
        store()
        let mine = setup
        let send = switch (remote, owner) {
        case (nil, _): !mine.gyms.isEmpty || !mine.favoriteExercises.isEmpty
        case (_, nil): added
        default: owner == userId && unsent
        }
        defaults.set(send, forKey: Self.unsentKey)
        return send ? mine : nil
    }

    /// The account has `setup`; anything changed since is still to send.
    func sent(_ setup: TrainingSetup) {
        if setup == self.setup { defaults.set(false, forKey: Self.unsentKey) }
    }

    /// Picks the pinned gym within 250 m, if there is one. Called with a
    /// fresh fix when the Workouts screen opens.
    func arrive(at location: CLLocation) {
        let near = gyms.compactMap { g in g.location.map { (g, $0.distance(from: location)) } }
            .filter { $0.1 < 250 }
            .min { $0.1 < $1.1 }?.0
        guard let near, near.id != currentId || !pickedByLocation else { return }
        currentId = near.id
        pickedByLocation = true
        defaults.set(near.id.uuidString, forKey: Self.currentKey)
    }

    private func persist() {
        store()
        defaults.set(true, forKey: Self.unsentKey)
        changed?()
    }

    private func store() {
        defaults.set(favoriteExercises.sorted(), forKey: Self.favoritesKey)
        defaults.set(try? JSONEncoder().encode(gyms), forKey: Self.gymsKey)
        defaults.set(currentId?.uuidString, forKey: Self.currentKey)
    }
}

/// One location fix at a time, only when asked and only while the app is
/// open. Permission is asked the first time someone pins a gym, never before.
@MainActor
final class GymLocator: NSObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = GymLocator()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []
    private var authorizing: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isAuthorized: Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    var isDenied: Bool {
        [.denied, .restricted].contains(manager.authorizationStatus)
    }

    /// A fix, asking for permission first if it never has. Nil when refused or unavailable.
    func locate(askingPermission: Bool) async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined {
            guard askingPermission else { return nil }
            await withCheckedContinuation { c in
                authorizing = c
                manager.requestWhenInUseAuthorization()
            }
        }
        guard isAuthorized else { return nil }
        return await withCheckedContinuation { c in
            waiting.append(c)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        authorizing?.resume()
        authorizing = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }

    private func finish(_ location: CLLocation?) {
        let w = waiting
        waiting = []
        w.forEach { $0.resume(returning: location) }
    }
}

nonisolated enum Symbol {
    /// `preferred` when this system has that SF Symbol, else `fallback`.
    static func newest(_ preferred: String, else fallback: String) -> String {
        UIImage(systemName: preferred) != nil ? preferred : fallback
    }
}
