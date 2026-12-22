import Foundation
import Testing
@testable import EternalFitness

/// A workout on the phone must survive anything the network does.
@Suite(.serialized) @MainActor
final class WorkoutSyncTests {
    let api: APIClient
    private let folder = FileManager.default.temporaryDirectory.appending(path: "workout-\(UUID().uuidString)")

    init() {
        FakeServer.reset()
        ResponseCache.clear()
        Storage.override = folder
        api = APIClient(session: Session(server: URL(string: "http://fake.test")!, token: "t"), protocols: [FakeServer.self])
    }

    deinit {
        Storage.override = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private var plan: TemplateData {
        TemplateData(metadata: TemplateMetadata(name: "Push"), exercises: [
            TemplateExercise(id: "ex-1", exerciseKey: "Bench Press", name: "Bench Press",
                             sets: [TemplateSet(id: "s-1", targetReps: .exact(5), targetWeight: 100),
                                    TemplateSet(id: "s-2", targetReps: .exact(5), targetWeight: 100)])])
    }

    /// The app killed and opened again.
    private func relaunch() -> WorkoutController { WorkoutController(api: api) }

    private func started() async throws -> WorkoutController {
        let w = relaunch()
        try await w.startPlan(name: "Push", data: plan)
        await w.syncNow()
        #expect(w.syncState == .synced)
        return w
    }

    private func reachable(_ on: Bool) { FakeServer.update { $0.reachable = on } }

    @Test func startsWithNoSignalAndHandsOverLater() async throws {
        reachable(false)
        let w = relaunch()
        try await w.startPlan(name: "Push", data: plan)
        await w.completeNextSet()
        #expect(w.active != nil)
        #expect(w.syncState == .offline)

        let again = relaunch()
        let began = try #require(again.active?.startedAt)
        reachable(true)
        await again.reconcile()
        await again.syncNow()
        #expect(again.syncState == .synced)
        #expect(FakeServer.now.active?["startedAt"] as? String == JSONCoding.isoString(began))
        #expect(again.totals.done == 1)
        #expect(FakeServer.now.active?["version"] as? Int ?? 0 > 1)
    }

    @Test func anOldCachedAnswerNeverEndsAWorkout() async throws {
        // The server said "nothing in progress" once, and that was cached.
        let _: ActiveSessionEnvelope = try await api.get("api/session/active")
        let w = try await started()
        reachable(false)
        await w.reconcile()
        #expect(w.active != nil)
    }

    @Test func aServerThatLostTheWorkoutGetsItBack() async throws {
        let w = try await started()
        reachable(false)
        await w.completeNextSet()
        FakeServer.update { $0.active = nil; $0.reachable = true }
        await w.reconcile()
        await w.syncNow()
        #expect(w.totals.done == 1)
        #expect(FakeServer.now.active != nil)
    }

    @Test func finishedOnAnotherDeviceIsDroppedHere() async throws {
        let w = try await started()
        FakeServer.update { $0.active = nil }
        await w.reconcile()
        #expect(w.active == nil)
    }

    @Test func anOfflineDiscardStaysDiscarded() async throws {
        let w = try await started()
        reachable(false)
        await w.discard()
        #expect(FakeServer.now.active != nil)
        reachable(true)
        let again = relaunch()
        await again.reconcile()
        #expect(again.active == nil)
        #expect(FakeServer.now.active == nil)
    }

    @Test func aNewWorkoutStartsOverAnUnsentDiscard() async throws {
        let w = try await started()
        reachable(false)
        await w.discard()
        reachable(true)
        // Two starts within a second count as the same workout.
        try await Task.sleep(for: .seconds(1.1))
        try await w.startPlan(name: "Pull", data: plan)
        #expect(w.active?.templateName == "Pull")
        #expect(FakeServer.now.active?["templateName"] as? String == "Pull")
    }

    @Test func aFinishWithNoSignalIsNotOfferedBackAsRunning() async throws {
        let w = try await started()
        await w.completeNextSet()
        reachable(false)
        #expect(await w.finish(notes: "") == nil)
        #expect(w.hasUnsentWorkouts)
        reachable(true)
        let again = relaunch()
        await again.reconcile()
        #expect(again.active == nil)
        #expect(!again.hasUnsentWorkouts)
        #expect(FakeServer.now.completed.count == 1)
        #expect(FakeServer.now.active == nil)
    }

    @Test func aWorkoutOpenElsewhereIsNotOverwritten() async throws {
        reachable(false)
        let w = relaunch()
        try await w.startPlan(name: "Mine", data: plan)
        await w.completeNextSet()
        FakeServer.update {
            $0.reachable = true
            $0.active = ["templateId": "adhoc", "templateName": "Theirs", "originalTemplate": ["metadata": ["name": "Theirs"], "exercises": [Any]()],
                         "startedAt": "2026-12-01T10:00:00.000Z", "performance": [String: Any](), "isTimerActive": true, "version": 1]
        }
        await w.reconcile()
        #expect(w.active?.templateName == "Mine")
        #expect(w.syncState == .phoneOnly)
        await w.syncNow()
        #expect(w.syncState == .phoneOnly)
        #expect(FakeServer.now.active?["templateName"] as? String == "Theirs")
        _ = await w.finish(notes: "")
        #expect(FakeServer.now.active?["templateName"] as? String == "Theirs")
        #expect(FakeServer.now.active?["version"] as? Int == 1)
        #expect(FakeServer.now.completed.count == 1)
    }

    @Test func aRestSurvivesTheAppBeingClosed() async throws {
        let w = try await started()
        w.startRest(seconds: 90)
        w.adjustRest(by: 30)
        let again = relaunch()
        let set = try #require(w.restEndsAt)
        let left = try #require(again.restEndsAt).timeIntervalSince(set)
        #expect(abs(left) < 0.01) // kept to the millisecond
        #expect(again.restTotal == w.restTotal)
        again.skipRest()
        #expect(relaunch().restEndsAt == nil)
    }

    @Test func undoPutsBackWhatWasRemovedAndKeepsWhatWasDoneSince() async throws {
        var two = plan
        two.exercises.append(TemplateExercise(id: "ex-2", exerciseKey: "Row", name: "Row", sets: [TemplateSet(id: "r-1", targetReps: .exact(8), targetWeight: 60)]))
        let w = relaunch()
        try await w.startPlan(name: "Push", data: two)
        await w.completeNextSet()
        let bench = try #require(w.active?.template.exercises.first)
        let undoLift = try #require(w.removeExercise(bench))
        #expect(w.active?.template.exercises.map(\.id) == ["ex-2"])
        await w.completeNextSet()
        undoLift()
        #expect(w.active?.template.exercises.map(\.id) == ["ex-1", "ex-2"])
        #expect(w.totals.done == 2)

        let set = try #require(w.performance(for: bench).sets.first)
        let undoSet = try #require(w.removeSet(from: bench, setId: set.setId))
        #expect(w.totals.done == 1)
        undoSet()
        #expect(w.performance(for: bench).sets.map(\.setId) == ["s-1", "s-2"])
        #expect(w.totals.done == 2)
        // A second press, or one after the workout ended, does nothing.
        undoLift()
        #expect(w.active?.template.exercises.count == 2)
        await w.discard()
        undoSet()
        #expect(w.active == nil)
    }

    @Test func aStartWhoseReplyWasLostIsNotStartedTwice() async throws {
        FakeServer.update { $0.loseReplies = true }
        let w = relaunch()
        try await w.startPlan(name: "Push", data: plan)
        #expect(FakeServer.now.active != nil)
        FakeServer.update { $0.loseReplies = false }
        await w.reconcile()
        await w.syncNow()
        #expect(w.syncState == .synced)
        #expect(w.active?.templateName == "Push")
    }

    @Test func signingOutLeavesNothingBehind() async throws {
        let w = try await started()
        reachable(false)
        _ = await w.finish(notes: "")
        w.forgetEverything()
        #expect(w.active == nil && !w.hasUnsentWorkouts)
        let next = relaunch()
        #expect(next.active == nil && !next.hasUnsentWorkouts)
    }
}

@Suite struct DateCodingTests {
    @Test func datesSurviveBeingWrittenAndRead() throws {
        for ms in 0..<1000 {
            let text = "2026-12-21T18:04:09.\(String(format: "%03d", ms))Z"
            let date = try #require(JSONCoding.parseISODate(text))
            #expect(JSONCoding.isoString(date) == text)
        }
    }
}
