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
}
