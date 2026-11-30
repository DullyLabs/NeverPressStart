import AppKit
import Testing
@testable import NeverPressStart

/// A test window that is key without the test runner being the active app, as Settings is in use.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}

/// Nested in SettingsTests so it never runs alongside tests that clear the same UserDefaults keys.
extension SettingsTests {
    /// Types into the real Settings window with key events sent through the app, as a keyboard does.
    @MainActor @Suite struct NumberFieldTests {
        private let key = Setting.work.rawValue

        init() { UserDefaults.standard.removeObject(forKey: key) }

        private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }

        private func fields(in view: NSView) -> [NSTextField] {
            view.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? fields(in: $0) }.filter(\.isEditable)
        }

        private func press(_ characters: String, keyCode: UInt16, in window: NSWindow) {
            for phase in [NSEvent.EventType.keyDown, .keyUp] {
                NSApp.sendEvent(NSEvent.keyEvent(with: phase, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, characters: characters,
                                                  charactersIgnoringModifiers: characters, isARepeat: false,
                                                  keyCode: keyCode)!)
            }
            settle()
        }

        /// Opens Settings, types `text` into Work period, presses Return or Tab, then closes the window.
        private func enterWorkPeriod(_ text: String, tab: Bool = false, commit: Bool = true, beforeCommit: () -> Void = {}) throws {
            let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 400),
                                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = try #require(SettingsWindowController().window?.contentViewController)
            window.makeKeyAndOrderFront(nil)
            settle()
            let field = try #require(fields(in: window.contentView!).first)
            window.makeFirstResponder(field)
            settle()
            (field.currentEditor() as? NSTextView)?.selectAll(nil)
            text.forEach { press(String($0), keyCode: 0, in: window) }
            beforeCommit()
            if commit { tab ? press("\t", keyCode: 48, in: window) : press("\r", keyCode: 36, in: window) }
            window.performClose(nil)
            settle()
        }

        @Test func enteredThenReturnIsSaved() throws {
            try enterWorkPeriod("15")
            #expect(UserDefaults.standard.integer(forKey: key) == 15)
        }

        @Test func enteredThenWindowClosedIsSaved() throws {
            try enterWorkPeriod("15", commit: false)
            #expect(UserDefaults.standard.integer(forKey: key) == 15)
        }

        @Test func enteredThenTabIsUsedByReset() throws {
            try enterWorkPeriod("1", tab: true)
            #expect(Setting.work.seconds == 60)
        }

        @Test func enteredOutOfRangeIsClamped() throws {
            try enterWorkPeriod("999")
            #expect(UserDefaults.standard.integer(forKey: key) == 180)
        }

        @Test func halfTypedValueIsNotSaved() throws {
            UserDefaults.standard.set(25, forKey: key)
            try enterWorkPeriod("999") { #expect(UserDefaults.standard.integer(forKey: key) == 25) }
        }

        @Test func notANumberKeepsStoredValue() throws {
            UserDefaults.standard.set(25, forKey: key)
            try enterWorkPeriod("abc")
            #expect(UserDefaults.standard.integer(forKey: key) == 25)
        }

        @Test func typedNumberParsing() {
            #expect(TypedNumber.parse(" 15 ") == 15)
            #expect(TypedNumber.parse("abc") == nil)
            #expect(TypedNumber.parse("") == nil)
            #expect(TypedNumber.clamp(TypedNumber.parse("0")!, to: 1...180) == 1)
            #expect(TypedNumber.clamp(TypedNumber.parse(String(repeating: "9", count: 40))!, to: 1...180) == 180)
        }
    }
}
