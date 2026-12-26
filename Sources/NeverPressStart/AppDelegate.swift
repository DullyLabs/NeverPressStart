import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSTextFieldDelegate {
    private let engine = PomodoroEngine()
    private let reminder = BreakReminder()
    private lazy var overlay = OverlayController(
        reminder: reminder,
        snoozeSeconds: { [weak self] in self?.engine.snoozeSeconds ?? 0 },
        onBackToWork: { [weak self] in self?.engine.backToWork() },
        onSnooze: { [weak self] in self?.engine.snooze() }
    )
    private var statusItem: NSStatusItem!
    private let stoppedItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let startItem = NSMenuItem(title: "Start timer", action: #selector(reset), keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "")
    private let resetItem = NSMenuItem(title: "Reset timer", action: #selector(reset), keyEquivalent: "")
    private let keepIdleItem = NSMenuItem(title: "", action: #selector(keepIdleAsWork), keyEquivalent: "")
    private let longSnoozeItem = NSMenuItem(title: "", action: #selector(longSnooze), keyEquivalent: "")
    private lazy var settingsWindow = SettingsWindowController()
    private var welcomeWindow: WelcomeWindowController?
    private let focusField = NSTextField()
    private let reminderField = NSTextField()
    private var focusAtOpen = ""
    private var reminderAtOpen = ""
    private var focus: String {
        get { UserDefaults.standard.string(forKey: FocusDisplay.currentKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: FocusDisplay.currentKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        statusItem.button?.imagePosition = .imageLeading

        let menu = NSMenu()
        menu.addItem(makeFieldItem(focusField, placeholder: "Current focus", view: FocusItemView.self))
        menu.addItem(makeFieldItem(reminderField, placeholder: "Remind me at next break", view: NSView.self))
        stoppedItem.isEnabled = false
        menu.addItem(stoppedItem)
        menu.addItem(startItem)
        menu.addItem(keepIdleItem)
        menu.addItem(pauseItem)
        menu.addItem(NSMenuItem(title: "Take break now", action: #selector(breakNow), keyEquivalent: ""))
        menu.addItem(longSnoozeItem)
        menu.addItem(makeFocusForItem())
        menu.addItem(resetItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Quit Never Press Start", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.items.filter { $0.action != #selector(NSApplication.terminate(_:)) }.forEach { $0.target = self }
        menu.autoenablesItems = false   // otherwise pauseItem.isEnabled is ignored
        menu.delegate = self
        statusItem.menu = menu

        engine.onStateChange = { [weak self] state in self?.stateChanged(state) }
        engine.onTick = { [weak self] in self?.updateStatus() }
        engine.meetings = OverlayExtensions.calendar

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        engine.start()
        NSApp.mainMenu = Self.mainMenu()
        if Welcome.isFirstRun() { showWelcome() }
    }

    /// Opening the app again while it runs (Finder, Spotlight) shows the welcome window, so it's never silent.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWelcome()
        return false
    }

    private func showWelcome() {
        if case .overlay = engine.state { return }
        if welcomeWindow?.window?.isVisible != true {   // rebuilt so a changed work period shows
            welcomeWindow = WelcomeWindowController(workMinutes: Self.duration(engine.workSeconds)) { [weak self] in
                self?.openSettings()
            }
        }
        updateStatus()
        welcomeWindow?.show()
    }

    /// Never shown (LSUIElement), but it routes ⌘Q, ⌘W and the edit shortcuts to the Settings window.
    private static func mainMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            items.forEach { menu.addItem(withTitle: $0.0, action: $0.1, keyEquivalent: $0.2) }
            let item = NSMenuItem()
            item.submenu = menu
            return item
        }
        let main = NSMenu()
        main.addItem(submenu("Never Press Start", [("Quit Never Press Start", #selector(NSApplication.terminate(_:)), "q")]))
        main.addItem(submenu("File", [("Close", #selector(NSWindow.performClose(_:)), "w")]))
        main.addItem(submenu("Edit", [
            ("Undo", Selector(("undo:")), "z"),
            ("Redo", Selector(("redo:")), "Z"),
            ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        return main
    }

    private func stateChanged(_ state: PomodoroEngine.State) {
        if case .overlay(let since) = state {
            overlay.show(since: since)
            welcomeWindow?.close()
        } else {
            overlay.hide()
        }
        pauseItem.title = { switch state { case .paused, .snoozed: return "Resume"; default: return "Pause" } }()
        pauseItem.isEnabled = { switch state { case .working, .paused, .snoozed: return true; default: return false } }()
        updateStatus()
    }

    /// The upcoming calendar event, while working or paused.
    private var upcomingEvent: CalendarEvents.Event? {
        switch engine.state {
        case .working, .paused: return OverlayExtensions.calendar.upcoming()
        default: return nil
        }
    }

    private func updateStatus() {
        if let text = Welcome.timeLeft(engine.state) { welcomeWindow?.timeLeft = text }
        if let event = upcomingEvent {
            setStatus(symbol: "calendar", text: CalendarEvents.menuBarText(event, now: Date()), showsFocus: false)
            return
        }
        switch engine.state {
        case .working(let deadline):
            setStatus(symbol: "timer", text: Self.mmss(deadline.timeIntervalSinceNow))
        case .paused(let remaining):
            setStatus(symbol: "pause.fill", text: Self.mmss(remaining))
        case .idle, .asleep:
            setStatus(symbol: "figure.walk", text: "")
        case .snoozed(let until):
            setStatus(symbol: "zzz", text: Self.mmss(until.timeIntervalSinceNow))
        case .overlay:
            setStatus(symbol: "cup.and.saucer.fill", text: "")
            overlay.refresh()
        }
    }

    private func setStatus(symbol: String?, text: String, showsFocus: Bool = true) {
        guard let button = statusItem.button else { return }
        button.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        button.title = [text, showsFocus ? FocusDisplay.displayed(focus) : ""].filter { !$0.isEmpty }.joined(separator: " ")
        button.setAccessibilityLabel(["Never Press Start", text].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// Only the focus field's view takes first responder when the menu opens.
    private func makeFieldItem(_ field: NSTextField, placeholder: String, view viewType: NSView.Type) -> NSMenuItem {
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        field.usesSingleLineMode = true
        field.delegate = self
        field.frame = NSRect(x: 14, y: 4, width: 172, height: 22)
        field.autoresizingMask = [.width]
        let view = viewType.init(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
        view.autoresizingMask = [.width]
        view.addSubview(field)
        let item = NSMenuItem()
        item.view = view
        return item
    }

    /// "Focus for" > 25 / 40 / 60 min: one period of that length, without changing Settings.
    private func makeFocusForItem() -> NSMenuItem {
        let submenu = NSMenu()
        for minutes in [25, 40, 60] {
            let item = NSMenuItem(title: "\(minutes) min", action: #selector(focusFor(_:)), keyEquivalent: "")
            item.target = self
            item.tag = minutes
            submenu.addItem(item)
        }
        let item = NSMenuItem(title: "Focus for", action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    func menuWillOpen(_ menu: NSMenu) {
        keepIdleItem.isHidden = engine.idleWorkDeadline == nil
        if let deadline = engine.idleWorkDeadline {
            keepIdleItem.title = "I wasn’t away: back to \(Self.mmss(deadline.timeIntervalSinceNow))"
        }
        // Set only here: opening the menu is input, so the timer can restart while it's open.
        let reason = Self.stoppedReason(engine)
        stoppedItem.title = reason ?? ""
        stoppedItem.isHidden = reason == nil
        startItem.isHidden = reason == nil
        pauseItem.isHidden = reason != nil
        resetItem.isHidden = reason != nil   // same as Start timer
        engine.userSeen()
        longSnoozeItem.title = "Snooze \(Self.duration(engine.longSnoozeSeconds))"
        focusAtOpen = focus
        reminderAtOpen = reminder.text
        focusField.stringValue = focus   // the break screen may have changed these
        reminderField.stringValue = reminder.text
    }

    func menuDidClose(_ menu: NSMenu) {
        // The menu sometimes handles Esc itself, so it never reaches cancelOperation below.
        if let event = NSApp.currentEvent, [.keyDown, .keyUp].contains(event.type), event.keyCode == 53 { cancelEdits() }
        focusField.stringValue = focus
        reminderField.stringValue = reminder.text
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField,
              let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView else { return }
        edited(field, editor)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            break
        case #selector(NSResponder.cancelOperation(_:)):
            cancelEdits()
        case Selector(("noop:")):
            // Menu tracking never checks a main menu, so Cmd shortcuts arrive here as noop:.
            guard let event = NSApp.currentEvent, event.modifierFlags.contains(.command),
                  let action = Self.editActions[event.charactersIgnoringModifiers ?? ""] else { return false }
            textView.tryToPerform(action, with: nil)   // walks up to the window for undo:/redo:
            if let field = control as? NSTextField { edited(field, textView) }
            return true
        default:
            return false
        }
        statusItem.menu?.cancelTracking()
        return true
    }

    private func edited(_ field: NSTextField, _ editor: NSTextView) {
        guard !editor.hasMarkedText() else { return }   // let an IME finish composing first
        if field === reminderField {
            reminder.text = editor.string
        } else {
            focus = editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
            updateStatus()
        }
    }

    /// Esc closes the menu and discards the edits made while it was open.
    private func cancelEdits() {
        focus = focusAtOpen
        reminder.text = reminderAtOpen
        focusField.stringValue = focus
        reminderField.stringValue = reminder.text
        updateStatus()
    }

    private static let editActions: [String: Selector] = [
        "a": #selector(NSText.selectAll(_:)), "c": #selector(NSText.copy(_:)),
        "x": #selector(NSText.cut(_:)), "v": #selector(NSText.paste(_:)),
        "z": Selector(("undo:")), "Z": Selector(("redo:")),
    ]

    /// Why the timer stopped by itself; nil unless the user counts as away.
    static func stoppedReason(_ engine: PomodoroEngine) -> String? {
        switch engine.state {
        case .idle where engine.idleIsBreak: return "Timer stopped: no input for \(duration(engine.idleSeconds))"
        case .idle: return "Timer stopped: screen locked or off"
        case .asleep: return "Timer stopped: Mac went to sleep"
        default: return nil
        }
    }

    /// "1 hour", "2 hours", "20 min", "20 s".
    private static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        if s % 3600 == 0 { return s == 3600 ? "1 hour" : "\(s / 3600) hours" }
        if s % 60 == 0 { return "\(s / 60) min" }
        return "\(s) s"
    }

    private static func mmss(_ interval: TimeInterval) -> String { Welcome.mmss(interval) }

    @objc private func togglePause() { engine.togglePause() }
    @objc private func keepIdleAsWork() { engine.keepIdleAsWork() }
    @objc private func reset() { engine.reset() }
    @objc private func focusFor(_ sender: NSMenuItem) { engine.focus(for: TimeInterval(sender.tag * 60)) }
    @objc private func breakNow() { engine.breakNow() }
    @objc private func longSnooze() { engine.longSnooze() }
    @objc private func openSettings() { settingsWindow.show() }

    @objc private func screensChanged() {
        // Rebuild so each display (including newly attached ones) gets a window.
        if case .overlay(let since) = engine.state { overlay.show(since: since) }
    }
}

/// Focuses the field as soon as the menu puts it in a window; an accessory app's menu field won't take typing otherwise.
private final class FocusItemView: NSView {
    override func viewDidMoveToWindow() {
        guard let window, let field = subviews.first else { return }
        window.makeFirstResponder(field)
    }
}
