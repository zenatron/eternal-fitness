import Foundation
import Testing
@testable import EternalFitness

/// Bodies as the server sends them. One field the app insists on and the
/// server leaves out blanks a whole screen, so these are kept word for word.
struct PayloadTests {
    @Test func aDashboardWithAPlannedWorkout() throws {
        let json = """
        {"activityData":[{"date":"2026-11-22","completed":false}],"streak":39,"longestStreak":72,"forgeHeat":0.36,"forgeCoolsAt":"2026-12-23T23:44:24.939Z",
        "progress":{"workoutsCompleted":4,"workoutsThisMonth":2,"personalRecords":0,"weightProgress":{"current":0,"goal":0,"startingWeight":null,"unit":"lbs","percentage":0,"remaining":0,"direction":"maintain","reached":false}},
        "recentActivity":[{"id":"a","title":"Legs","completedAt":"2026-12-18T23:00:00.000Z","volumeLabel":"20.8k lbs","volume":20800,"activeCalories":null}],
        "stats":{"totalWorkouts":0,"hoursTrained":0,"totalExercises":0,"activeWeeks":0,"totalVolume":{"amount":0,"unit":"lbs","percentIncrease":0}},
        "upcomingWorkouts":[{"id":"b","scheduledAt":"2026-12-22T04:30:00.000Z","notes":"Keep the last set light.","workoutTemplateId":"t","workoutTemplate":{"id":"t","name":"Push Day"}},
                            {"id":"c","scheduledAt":"2026-12-24T04:30:00.000Z","notes":null,"workoutTemplateId":null,"workoutTemplate":null}],
        "totalPoints":0,"level":1}
        """
        let d = try JSONCoding.decoder.decode(Dashboard.self, from: Data(json.utf8))
        #expect(d.upcomingWorkouts?.map(\.title) == ["Push Day", "Workout"])
        #expect(d.progress.workoutsThisMonth == 2)
    }

    @Test func aLeaderboardWithCheers() throws {
        let json = """
        {"leaderboard":[{"rank":1,"userId":"u","name":"Ana Ruiz","points":9200,"level":16,"totalWorkouts":23,"isCurrentUser":false,"avatarUrl":"/api/crew/u/avatar?v=1",
        "latest":{"sessionId":"s","at":"2026-12-21T22:43:43.368Z","reactions":[{"userId":"me","name":"Phil","kind":"fire"}]},"weekXp":780,"weekWorkouts":3,"recent":["2026-12-21T22:43:43.368Z"]},
        {"rank":2,"userId":"v","name":"Cy","points":2100,"level":5,"totalWorkouts":20,"isCurrentUser":false,"avatarUrl":null,"latest":null,"weekXp":0,"weekWorkouts":0,"recent":[]}],"currentUserRank":2}
        """
        let board = try JSONCoding.decoder.decode(Leaderboard.self, from: Data(json.utf8))
        #expect(board.leaderboard.first?.latest?.reactions.first?.kind == .fire)
    }
}
