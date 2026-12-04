import AppKit
import Testing
@testable import NeverPressStart

@MainActor
struct BreakReminderTests {
    /// Issue #47: a one-off reminder shows on the next break screen and clears once marked done.
    @Test func reminderShowsUntilDone() {
        let defaults = UserDefaults(suiteName: "BreakReminderTests")!
        defaults.removePersistentDomain(forName: "BreakReminderTests")
        let reminder = BreakReminder(defaults: defaults)
        #expect(!reminder.isPending)
        #expect(reminder.makeOverlayView().isHidden)

        reminder.text = "  Send Dilini $120 birthday money \n"
        #expect(defaults.string(forKey: "breakReminder") == "Send Dilini $120 birthday money")
        let rows = [reminder.makeOverlayView(), reminder.makeOverlayView()]   // two displays
        #expect(rows.allSatisfy { !$0.isHidden })
        #expect(BreakReminder(defaults: defaults).isPending)   // survives a relaunch

        reminder.done()
        #expect(!reminder.isPending)
        #expect(defaults.object(forKey: "breakReminder") == nil)
        #expect(rows.allSatisfy { $0.isHidden })
        #expect(reminder.makeOverlayView().isHidden)   // not on the break after
        defaults.removePersistentDomain(forName: "BreakReminderTests")
    }
}
