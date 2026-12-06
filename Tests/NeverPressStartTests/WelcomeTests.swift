import Foundation
import Testing
@testable import NeverPressStart

struct WelcomeTests {
    @Test func firstLaunchShowsWelcomeOnce() throws {
        let suite = "WelcomeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Welcome.isFirstRun(defaults: defaults))
        #expect(!Welcome.isFirstRun(defaults: defaults))
    }

    @Test func countdownFollowsSnoozeAndIdle() {
        let now = Date()
        #expect(Welcome.timeLeft(.working(deadline: now.addingTimeInterval(90)), now: now) == "01:30")
        #expect(Welcome.timeLeft(.snoozed(until: now.addingTimeInterval(3000)), now: now) == "Snoozed, 50:00")
        #expect(Welcome.timeLeft(.snoozed(until: now.addingTimeInterval(2999)), now: now) == "Snoozed, 49:59")
        #expect(Welcome.timeLeft(.idle, now: now) == "Waiting for you to come back")
        #expect(Welcome.timeLeft(.overlay(since: now), now: now) == nil)
    }
}
