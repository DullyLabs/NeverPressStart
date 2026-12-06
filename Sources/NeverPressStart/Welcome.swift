import AppKit
import SwiftUI

/// The one-time first-launch window, also shown when the running app is opened again.
enum Welcome {
    static let shownKey = "welcomeShown"

    /// True only the first time it's asked, per defaults domain.
    static func isFirstRun(defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: shownKey) else { return false }
        defaults.set(true, forKey: shownKey)
        return true
    }

    /// What the window's countdown shows: the time left, or the state when no work countdown runs.
    static func timeLeft(_ state: PomodoroEngine.State, now: Date = Date()) -> String? {
        switch state {
        case .working(let deadline): return mmss(deadline.timeIntervalSince(now))
        case .paused(let remaining): return mmss(remaining)
        case .snoozed(let until): return "Snoozed, \(mmss(until.timeIntervalSince(now)))"
        case .idle, .asleep: return "Waiting for you to come back"
        case .overlay: return nil
        }
    }

    static func mmss(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval.rounded(.up)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

@MainActor
private final class WelcomeModel: ObservableObject {
    @Published var timeLeft = ""
}

private struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel
    let workMinutes: String
    let onDone: () -> Void
    let onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your \(workMinutes) work timer has started")
                .font(.title2.bold())
            HStack(spacing: 6) {
                Image(systemName: "timer")
                Text(model.timeLeft).monospacedDigit()
            }
            .font(.title3)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityElement(children: .combine)
            Text("That's the countdown at the top right of your menu bar. When it reaches 0, a break screen covers your displays.")
            Text("Click the countdown for Pause, Snooze and Settings.")
            HStack {
                Spacer()
                Button("Open Settings…", action: onSettings)
                Button("Got it", action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 380)
        .padding(24)
    }
}

@MainActor
final class WelcomeWindowController: NSWindowController {
    private let model = WelcomeModel()

    init(workMinutes: String, onSettings: @escaping () -> Void) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Never Press Start"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentViewController = NSHostingController(rootView: WelcomeView(
            model: model, workMinutes: workMinutes,
            onDone: { [weak window] in window?.close() },
            onSettings: { [weak window] in window?.close(); onSettings() }))
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var timeLeft: String {
        get { model.timeLeft }
        set { model.timeLeft = newValue }
    }

    func show() {
        // Same as SettingsWindowController.show(): macOS may decline an accessory app's activate().
        window?.orderFrontRegardless()
        window?.makeKey()
        NSApp.activate()
    }
}
