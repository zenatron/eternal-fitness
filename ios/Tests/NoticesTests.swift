import Foundation
import Testing
@testable import EternalFitness

@MainActor
struct NoticesTests {
    @Test func aProblemSaysWhyAndCanBeRetried() throws {
        let notices = Notices()
        var tries = 0
        notices.problem("Push Day wasn't deleted.", APIError.offline) { tries += 1 }
        let shown = try #require(notices.current)
        #expect(shown.kind == .problem)
        #expect(shown.text.hasPrefix("Push Day wasn't deleted. "))
        #expect(shown.text.contains(try #require(APIError.offline.errorDescription)))
        shown.action?.run()
        #expect(tries == 1)
    }

    @Test func leavingAScreenIsNotAProblem() {
        let notices = Notices()
        notices.problem("Nothing went wrong.", CancellationError())
        notices.problem("Nothing went wrong.", URLError(.cancelled))
        #expect(notices.current == nil)
    }

    @Test func aNewerNoticeReplacesTheOneShowing() {
        let notices = Notices()
        notices.undo("Set removed.") {}
        notices.say("Saved.")
        #expect(notices.current?.text == "Saved.")
        #expect(notices.current?.action == nil)
        notices.dismiss()
        #expect(notices.current == nil)
    }
}
