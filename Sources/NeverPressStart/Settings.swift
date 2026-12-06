import AppKit
import ServiceManagement
import SwiftUI

/// A user-adjustable duration, stored in UserDefaults as whole minutes.
enum Setting: String, CaseIterable, Identifiable {
    case work = "workMinutes"
    case snooze = "snoozeMinutes"
    case idle = "idleMinutes"
    case longSnooze = "longSnoozeMinutes"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .work: return "Work period"
        case .snooze: return "Break snooze"
        case .idle: return "Idle counts as break after"
        case .longSnooze: return "Long snooze"
        }
    }

    var defaultMinutes: Int {
        switch self {
        case .work: return 20
        case .snooze: return 5
        case .idle: return 5
        case .longSnooze: return 60
        }
    }

    var range: ClosedRange<Int> {
        switch self {
        case .work: return 1...180
        case .snooze, .idle: return 1...60
        case .longSnooze: return 5...480
        }
    }

    var step: Int { self == .longSnooze ? 5 : 1 }

    private var envKey: String {
        switch self {
        case .work: return "FOCUS_WORK_SECONDS"
        case .snooze: return "FOCUS_SNOOZE_SECONDS"
        case .idle: return "FOCUS_IDLE_SECONDS"
        case .longSnooze: return "FOCUS_LONG_SNOOZE_SECONDS"
        }
    }

    /// The FOCUS_* env var in seconds, a testing hook that overrides the stored value.
    var envOverride: TimeInterval? {
        ProcessInfo.processInfo.environment[envKey].flatMap(TimeInterval.init).flatMap { $0 > 0 ? $0 : nil }
    }

    func clamp(_ minutes: Int) -> Int { min(max(minutes, range.lowerBound), range.upperBound) }

    var seconds: TimeInterval {
        envOverride ?? TimeInterval(clamp(UserDefaults.standard.object(forKey: rawValue) as? Int ?? defaultMinutes) * 60)
    }
}

/// How many characters of the current focus the menu bar shows.
enum FocusDisplay {
    /// The current focus itself, set from the menu field or the Next focus extension.
    static let currentKey = "focus"
    static let key = "focusDisplayLength"
    static let title = "Characters shown in menu bar"
    static let defaultLength = 10
    static let range = 1...40

    static func clamp(_ length: Int) -> Int { min(max(length, range.lowerBound), range.upperBound) }

    static var length: Int { clamp(UserDefaults.standard.object(forKey: key) as? Int ?? defaultLength) }

    static func displayed(_ focus: String) -> String {
        var prefix = focus.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(length)
        while prefix.last?.isWhitespace == true { prefix.removeLast() }
        return String(prefix)
    }
}

/// Launch at login via SMAppService. The system is the source of truth; nothing is cached here.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var error: String?

    var isOn: Bool { status == .enabled || status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
        log("launch at login \(on ? "on" : "off"): status=\(status.rawValue)")
    }
}

/// Parses typed numbers for NumberRow and DurationRow, clamping to the allowed range.
enum TypedNumber {
    /// The typed whole number clamped to `range`, or nil when it isn't a number. Empty counts as `empty`.
    static func parse(_ text: String, empty: Int? = nil) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return empty.map(Double.init) }
        // In Double: a huge typed number must clamp, not overflow Int.
        return Double(text).flatMap { $0.isNaN ? nil : $0.rounded() }
    }

    static func clamp(_ number: Double, to range: ClosedRange<Int>) -> Int {
        Int(min(max(number, Double(range.lowerBound)), Double(range.upperBound)))
    }

    /// Shift-click steps 10x, per the HIG's macOS stepper guidance. Read from the click, not the live keyboard.
    static var stepMultiplier: Int { NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? 10 : 1 }
}

/// A typed value outside the range is clamped, with a caption naming the range.
private struct RangeHint: View {
    let text: String?
    var body: some View {
        if let text { Text(text).font(.caption).foregroundStyle(.secondary) }
    }
}

struct NumberRow: View {
    let title: String
    let range: ClosedRange<Int>
    var step = 1
    var unit: String?
    var disabled = false
    @AppStorage private var value: Int
    // Typed text is a draft, saved on Return, Tab or closing the window.
    @State private var text = ""
    @State private var hint: String?
    @FocusState private var focused: Bool

    init(_ title: String, key: String, default defaultValue: Int, range: ClosedRange<Int>,
         step: Int = 1, unit: String? = nil, disabled: Bool = false) {
        (self.title, self.range, self.step, self.unit, self.disabled) = (title, range, step, unit, disabled)
        _value = AppStorage(wrappedValue: defaultValue, key)
    }

    init(_ setting: Setting) {
        self.init(setting.title, key: setting.rawValue, default: setting.defaultMinutes, range: setting.range,
                  step: setting.step, unit: "min", disabled: setting.envOverride != nil)
    }

    private var rangeText: String { "\(range.lowerBound)–\(range.upperBound)" + (unit.map { " \($0)" } ?? "") }

    var body: some View {
        LabeledContent(title) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    TextField(title, text: $text)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 48)
                        .focused($focused)
                        .onSubmit(commit)
                        .help(rangeText)
                    Stepper(title, onIncrement: { nudge(1) }, onDecrement: { nudge(-1) })
                        .labelsHidden()
                    if let unit { Text(unit) }
                }
                RangeHint(text: hint)
            }
        }
        .disabled(disabled)
        .onAppear(perform: show)
        .onChange(of: value, show)
        // The caption stays until the user edits the text again, even after the field loses focus.
        .onChange(of: text) { _, text in if text != String(value) { hint = nil } }
        // Clamp on commit, not per keystroke, so e.g. "30" can be typed into a 5...480 field.
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in commit() }
    }

    private func show() { text = String(value) }

    private func commit() {
        guard let typed = TypedNumber.parse(text) else { return show() }
        value = TypedNumber.clamp(typed, to: range)
        if Double(value) != typed { hint = "Allowed: \(rangeText)" }
        show()
    }

    private func nudge(_ direction: Int) {
        value = TypedNumber.clamp(Double(value + direction * step * TypedNumber.stepMultiplier), to: range)
        hint = nil
        show()
    }
}

/// A seconds value typed as separate minutes and seconds fields, sharing one stepper.
struct DurationRow: View {
    private enum Field { case minutes, seconds }

    let title: String
    let range: ClosedRange<Int>
    var step = 1
    @AppStorage private var value: Int
    @State private var minutes = ""
    @State private var seconds = ""
    @State private var hint: String?
    @FocusState private var focus: Field?

    init(_ title: String, key: String, default defaultValue: Int, range: ClosedRange<Int>, step: Int = 1) {
        (self.title, self.range, self.step) = (title, range, step)
        _value = AppStorage(wrappedValue: defaultValue, key)
    }

    var body: some View {
        LabeledContent(title) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    field("\(title) minutes", $minutes, .minutes)
                    Text("min")
                    field("\(title) seconds", $seconds, .seconds)
                    Text("sec")
                    Stepper(title, onIncrement: { nudge(1) }, onDecrement: { nudge(-1) })
                        .labelsHidden()
                }
                RangeHint(text: hint)
            }
        }
        .onAppear(perform: split)
        .onChange(of: value, split)
        .onChange(of: minutes) { clearHintIfEdited() }
        .onChange(of: seconds) { clearHintIfEdited() }
        // Commit on leaving a field, so typing 90 seconds becomes 1 min 30 sec.
        .onChange(of: focus) { commit() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in commit() }
    }

    private func field(_ label: String, _ text: Binding<String>, _ id: Field) -> some View {
        TextField(label, text: text)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: 36)
            .focused($focus, equals: id)
            .onSubmit(commit)
            .help("\(range.lowerBound)–\(range.upperBound) sec")
    }

    /// Total seconds typed, unclamped; an empty field counts as 0, anything else that isn't a number is nil.
    static func total(minutes: String, seconds: String) -> Double? {
        guard let m = TypedNumber.parse(minutes, empty: 0), let s = TypedNumber.parse(seconds, empty: 0) else { return nil }
        return m * 60 + s
    }

    private func clearHintIfEdited() {
        if Self.total(minutes: minutes, seconds: seconds) != Double(value) { hint = nil }
    }

    private func split() {
        let (m, s) = value.quotientAndRemainder(dividingBy: 60)
        (minutes, seconds) = (String(m), String(s))
    }

    private func commit() {
        guard let typed = Self.total(minutes: minutes, seconds: seconds) else { return split() }
        value = TypedNumber.clamp(typed, to: range)
        if Double(value) != typed { hint = "Allowed: \(range.lowerBound)–\(range.upperBound) sec" }
        split()
    }

    private func nudge(_ direction: Int) {
        value = TypedNumber.clamp(Double(value + direction * step * TypedNumber.stepMultiplier), to: range)
        hint = nil
        split()
    }
}

/// An editable list of strings stored as a UserDefaults array: edit in place, delete, or add at the end.
struct StringListEditor: View {
    let key: String
    let defaults: UserDefaults
    let placeholder: String
    @State private var items: [String]
    @State private var draft = ""
    @FocusState private var draftFocused: Bool
    @Environment(\.isEnabled) private var isEnabled

    init(key: String, defaults: UserDefaults = .standard, placeholder: String) {
        (self.key, self.defaults, self.placeholder) = (key, defaults, placeholder)
        _items = State(initialValue: defaults.stringArray(forKey: key) ?? [])
    }

    var body: some View {
        // Index-safe bindings: a row being edited can outlive its index after a delete.
        ForEach(Array(items.enumerated()), id: \.offset) { index, _ in
            HStack {
                TextField(placeholder, text: Binding(get: { items.indices.contains(index) ? items[index] : "" },
                                                     set: { if items.indices.contains(index) { items[index] = $0 } }),
                          prompt: Text(placeholder))
                    .labelsHidden()
                Button("Delete", systemImage: "minus.circle") { items.remove(at: index) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        }
        HStack {
            // macOS forms show only `prompt` as placeholder text; the label stays as the VoiceOver name.
            TextField(placeholder, text: $draft, prompt: Text(placeholder))
                .labelsHidden()
                .focused($draftFocused)
                .onSubmit(add)
            Button("Add", action: add).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: items) { _, items in defaults.set(items, forKey: key) }
        // Focus the add box on arrival so typing lands even if the first click only activates the window.
        // Set after the push animation settles; focus set in onAppear is dropped by the navigation push.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            draftFocused = isEnabled
        }
        .onChange(of: isEnabled) { _, enabled in draftFocused = enabled }
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        items.append(text)
        draft = ""
        draftFocused = true
    }
}

/// A row in the Extensions list: title, summary and On/Off, opening the extension's page.
struct ExtensionRow: View {
    let ext: any OverlayExtension
    @AppStorage private var isOn: Bool

    init(_ ext: any OverlayExtension) {
        self.ext = ext
        _isOn = AppStorage(wrappedValue: false, ext.enabledKey)
    }

    var body: some View {
        NavigationLink(value: ext.id) {
            HStack {
                VStack(alignment: .leading) {
                    Text(ext.title)
                    Text(ext.summary).foregroundStyle(.secondary)
                }
                Spacer()
                Text(isOn ? "On" : "Off").foregroundStyle(.secondary)
            }
        }
    }
}

/// An extension's own page: the toggle, its description and any extra settings.
private struct ExtensionPage: View {
    let ext: any OverlayExtension
    let back: () -> Void
    @AppStorage private var isOn: Bool

    init(_ ext: any OverlayExtension, back: @escaping () -> Void) {
        (self.ext, self.back) = (ext, back)
        _isOn = AppStorage(wrappedValue: false, ext.enabledKey)
    }

    var body: some View {
        Form {
            Section {
                Toggle(ext.toggleTitle, isOn: $isOn)
            } header: {
                // In-content back button and title: the pane switcher owns the window toolbar and title,
                // so NavigationStack's own back button and navigationTitle don't fit here.
                VStack(alignment: .leading, spacing: 8) {
                    Button("Extensions", systemImage: "chevron.left", action: back).buttonStyle(.borderless)
                    Text(ext.title).font(.title2.bold()).foregroundStyle(.primary)
                }
            } footer: {
                Text(ext.summary).foregroundStyle(.secondary)
            }
            if let settings = ext.settingsView {
                Section { settings }.disabled(!isOn)
            }
        }
        .formStyle(.grouped)
        .navigationBarBackButtonHidden()
    }
}

private struct GeneralPane: View {
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        Form {
            Section {
                ForEach(Setting.allCases) { NumberRow($0) }
            } footer: {
                Text("Work and snooze changes apply from the next period.").foregroundStyle(.secondary)
            }
            Section {
                NumberRow(FocusDisplay.title, key: FocusDisplay.key, default: FocusDisplay.defaultLength,
                          range: FocusDisplay.range)
            }
            Section {
                Toggle("Launch at login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
                if loginItem.status == .requiresApproval {
                    Text("Allow Never Press Start in System Settings > General > Login Items.")
                        .foregroundStyle(.secondary)
                    Button("Open Login Items Settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error = loginItem.error {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .settingsPane()
    }
}

private struct ExtensionsPane: View {
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                ForEach(OverlayExtensions.all, id: \.id) { ExtensionRow($0) }
            }
            .formStyle(.grouped)
            .navigationDestination(for: String.self) { id in
                if let ext = OverlayExtensions.all.first(where: { $0.id == id }) {
                    ExtensionPage(ext) { path.removeAll() }
                }
            }
        }
        .frame(width: 420, height: 480)   // fits every wrapped row; same size for the list and every page, so the window doesn't jump
    }
}

private extension View {
    func settingsPane() -> some View {
        formStyle(.grouped).frame(width: 420).fixedSize(horizontal: false, vertical: true)
    }
}

/// Toolbar pane switcher (HIG Settings) that remembers the last viewed pane.
private final class SettingsTabViewController: NSTabViewController {
    private static let paneKey = "settingsPane"

    init(panes: [(title: String, symbol: String, view: AnyView)]) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        let saved = UserDefaults.standard.integer(forKey: Self.paneKey)
        for pane in panes {
            let host = NSHostingController(rootView: pane.view)
            host.sizingOptions = .preferredContentSize
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
            addTabViewItem(item)
        }
        selectedTabViewItemIndex = panes.indices.contains(saved) ? saved : 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        UserDefaults.standard.set(selectedTabViewItemIndex, forKey: Self.paneKey)
    }
}

/// One reusable Settings window hosting the SwiftUI panes.
@MainActor
final class SettingsWindowController: NSWindowController {
    private let loginItem = LoginItem()

    init() {
        let window = NSWindow(contentViewController: SettingsTabViewController(panes: [
            ("General", "gearshape", AnyView(GeneralPane(loginItem: loginItem))),
            ("Extensions", "puzzlepiece.extension", AnyView(ExtensionsPane())),
        ]))
        window.toolbarStyle = .preference
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        NotificationCenter.default.addObserver(
            self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification, object: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        // orderFrontRegardless puts it in front even when macOS declines the cooperative activate().
        window?.orderFrontRegardless()
        window?.makeKey()
        NSApp.activate()
    }

    @objc private func becameKey() { loginItem.refresh() }
}
