import Foundation
import SwiftUI
import Testing
import UIKit
@testable import EternalFitness

@MainActor
struct GymSyncTests {
    private func store() -> GymStore { GymStore(defaults: UserDefaults(suiteName: "gyms-\(UUID().uuidString)")!) }
    private let home = Gym(name: "Home", equipment: [.dumbbells, .bench], latitude: 40.7, longitude: -74)

    @Test func theFirstSyncKeepsBothSides() throws {
        let gyms = store()
        gyms.save(home)
        gyms.toggleFavorite("Bench Press")
        let hotel = TrainingSetup.Place(id: UUID(), name: "Hotel", equipment: ["dumbbells"])
        let sent = try #require(gyms.merge(.init(gyms: [hotel], favoriteExercises: ["Squat"]), userId: "me"))
        #expect(sent.gyms.map(\.name) == ["Hotel", "Home"])
        #expect(sent.favoriteExercises == ["Bench Press", "Squat"])
        gyms.sent(sent)
        #expect(gyms.merge(sent, userId: "me") == nil)
    }

    @Test func aLocationNeverLeavesThePhoneAndIsKeptOnIt() throws {
        let gyms = store()
        gyms.save(home)
        let sent = try #require(gyms.merge(nil, userId: "me"))
        #expect(!String(decoding: try JSONEncoder().encode(sent), as: UTF8.self).contains("40.7"))
        gyms.sent(sent)
        var renamed = sent
        renamed.gyms[0].name = "Garage"
        #expect(gyms.merge(renamed, userId: "me") == nil)
        #expect(gyms.gyms.first?.name == "Garage")
        #expect(gyms.gyms.first?.isPinned == true)
    }

    @Test func aDeleteMadeHereWinsAndStaysDeleted() throws {
        let gyms = store()
        gyms.save(home)
        let first = try #require(gyms.merge(nil, userId: "me"))
        gyms.sent(first)
        gyms.delete(home)
        let sent = try #require(gyms.merge(first, userId: "me"))
        #expect(sent.gyms.isEmpty)
        gyms.sent(sent)
        #expect(gyms.merge(sent, userId: "me") == nil)
        #expect(gyms.gyms.isEmpty)
    }

    @Test func anotherAccountDoesNotGetTheseGyms() throws {
        let gyms = store()
        gyms.save(home)
        gyms.sent(try #require(gyms.merge(nil, userId: "me")))
        #expect(gyms.merge(nil, userId: "you") == nil)
        #expect(gyms.gyms.isEmpty)
    }

    @Test func anUneventfulSyncKeepsWhatANewerVersionAdded() throws {
        let gyms = store()
        let remote = TrainingSetup(gyms: [.init(id: UUID(), name: "Lab", equipment: ["dumbbells", "hoverboard"])], favoriteExercises: [])
        _ = gyms.merge(remote, userId: "me")
        #expect(gyms.merge(remote, userId: "me") == nil)
    }
}

struct HeatTests {
    /// Dates sit on every shade of the ramp; none may drop below 4.3:1.
    @Test func datesReadOnEveryHeat() {
        func channel(_ v: CGFloat) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func luminance(_ c: UIColor) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: nil)
            return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
        }
        for heat in stride(from: 0.3, through: 1, by: 0.01) {
            let a = luminance(UIColor(Heat.color(heat))), b = luminance(UIColor(Heat.ink(heat)))
            let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
            #expect(ratio >= 4.3, "heat \(heat): \(ratio)")
        }
    }
}
