import AppKit

/// A one-off note set from the menu that the next break screen shows prominently, with a sound,
/// until the user clicks Done. Always on, so it isn't an `OverlayExtension`.
@MainActor
final class BreakReminder {
    static let key = "breakReminder"

    let defaults: UserDefaults
    private let rows = NSHashTable<ReminderRow>.weakObjects()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var text: String {
        get { defaults.string(forKey: Self.key) ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed != text else { return }
            if trimmed.isEmpty { defaults.removeObject(forKey: Self.key) } else { defaults.set(trimmed, forKey: Self.key) }
            rows.allObjects.forEach { $0.isHidden = true }   // a card already up shows old text; the new one waits for the next break
        }
    }

    var isPending: Bool { !text.isEmpty }

    /// Clears the reminder and hides it on every display.
    func done() { text = "" }

    /// A fresh row for one overlay window; hidden (so detached from the stack) when nothing is pending.
    func makeOverlayView() -> NSView {
        let row = ReminderRow(text: text) { [weak self] in self?.done() }
        row.isHidden = !isPending
        rows.add(row)
        return row
    }

    /// Once per break: chime and have VoiceOver read the reminder.
    func overlayWillShow() {
        guard isPending else { return }
        NSSound(named: "Glass")?.play()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "Reminder: \(text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        log("break reminder shown")
    }
}

/// Bell, the reminder in large text and a Done button, on a yellow-tinted card so it stands out from the grey chips.
private final class ReminderRow: NSStackView {
    init(text: String, onDone: @escaping () -> Void) {
        super.init(frame: .zero)
        let bell = NSImageView(image: NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil) ?? NSImage())
        bell.symbolConfiguration = .init(pointSize: 30, weight: .semibold)
        bell.contentTintColor = .systemYellow

        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 30, weight: .semibold)
        label.textColor = .white
        label.preferredMaxLayoutWidth = 700
        label.isSelectable = false
        label.setAccessibilityLabel("Reminder: \(text)")

        let done = ClosureButton(action: onDone)   // no key equivalent: Return and Esc mean Back to work
        done.title = "Done"
        done.bezelStyle = .glass
        done.controlSize = .large
        done.font = .systemFont(ofSize: 17, weight: .semibold)
        done.setAccessibilityLabel("Mark reminder done")

        setViews([bell, label, done], in: .center)
        orientation = .horizontal
        alignment = .centerY
        spacing = 16
        edgeInsets = NSEdgeInsets(top: 16, left: 24, bottom: 16, right: 20)
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.2).cgColor
        layer?.borderColor = NSColor.systemYellow.withAlphaComponent(0.6).cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 20
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
