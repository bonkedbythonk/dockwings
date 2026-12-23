// First-time setup and the Settings window. Setup runs once (until
// `SetUpDone` is set): pick widgets and integrations, the Dock style, then only
// the permissions those need. Nothing else starts until it is finished, when
// DockWings restarts. Settings opens whenever DockWings is launched again
// (Spotlight, Finder); widget and Dock changes restart it when the window closes.
import AppKit
import CoreLocation
import EventKit
import ServiceManagement
import SwiftUI

/// The widgets you can switch off, in display order.
enum WidgetPrefs {
    typealias Widget = (id: String, name: String, symbol: String, detail: String)
    /// Useful on any Mac.
    static let general: [Widget] = [
        ("music", "Music", "music.note", "What is playing in Music or Spotify, with controls."),
        ("weather", "Weather", "cloud.sun", "Uses your location."),
        ("todo", "Reminders", "checklist", "What is due, from your default list."),
        ("latest", "Latest screenshot or download", "photo", "Drag it straight out of the Dock."),
        ("clipboard", "Clipboard history", "doc.on.clipboard", "Recent copies. Skips passwords and keys."),
        ("batteries", "Batteries", "battery.75percent", "Mac, AirPods and other devices."),
        ("mac", "Battery time and temperature", "laptopcomputer", "Time left and how warm the Mac is."),
        ("health", "Mac health warnings", "cpu", "Shows only when something is wrong."),
        ("inuse", "Microphone and camera in use", "mic", "Which app is listening or watching."),
    ]
    /// Need another app or account: off unless picked.
    static let integrations: [Widget] = [
        ("claude", "Claude Code", "asterisk", "Session status. Adds hooks to ~/.claude/settings.json."),
        ("wanikani", "WaniKani", "character.book.closed.ja", "Japanese reviews. Paste your API token in Settings."),
        ("job", "Finished commands", "terminal", "Long terminal commands. Needs one line in ~/.zshrc."),
    ]
    /// Only for people who have the tool that feeds it.
    private static let phone: Widget = ("phone", "Phone apps about to expire", "iphone.gen3", "Sideloaded apps, from app-refresh.")
    static var all: [Widget] {
        let has = FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Application Support/app-refresh")
        return general + integrations + (has ? [phone] : [])
    }

    static func key(_ id: String) -> String { "off.\(id)" }
    static func on(_ id: String) -> Bool { !UserDefaults.standard.bool(forKey: key(id)) }
}

/// Adds or removes DockWings in Claude Code's hooks (~/.claude/settings.json),
/// leaving every other setting as it is.
enum ClaudeHooks {
    private static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    private static let events = ["UserPromptSubmit", "PreToolUse", "PermissionRequest", "Notification", "Stop", "SessionEnd"]
    /// How long a permission prompt waits for Allow or Deny in DockWings.
    static let permissionWait: TimeInterval = 20
    private static var command: String { "\"\(Bundle.main.executablePath ?? "")\" --claude" }

    static var installed: Bool {
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("DockWings") && text.contains("--claude")
    }

    static func set(_ on: Bool) {
        // A file that exists but doesn't parse is left alone: writing over it
        // would lose the user's own settings.
        var json: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: file.path) {
            guard let data = try? Data(contentsOf: file),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            json = parsed
        }
        var hooks = json["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var groups = (hooks[event] as? [[String: Any]] ?? []).filter { group in
                !((group["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String ?? "").contains("--claude") && ($0["command"] as? String ?? "").contains("DockWings") })
            }
            let timeout = event == "PermissionRequest" ? Int(permissionWait) + 10 : 5
            if on { groups.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]]) }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        json["hooks"] = hooks.isEmpty ? nil : hooks
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file)
        }
    }
}

/// Live permission states, refreshed when a window appears.
@MainActor
final class Permissions: ObservableObject {
    @Published var accessibility = false
    @Published var screen = false
    @Published var reminders = false
    @Published var location = false
    @Published var claude = false
    @Published var loginItem = false

    func refresh() {
        accessibility = AXIsProcessTrusted()
        screen = CGPreflightScreenCaptureAccess()
        reminders = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        let status = CLLocationManager().authorizationStatus
        location = status == .authorizedAlways || status == .authorized
        claude = ClaudeHooks.installed
        loginItem = Launcher.isOn
    }

    private let location_ = CLLocationManager()

    func askAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func askReminders() {
        guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else { return openPrivacy("Privacy_Reminders") }
        EKEventStore().requestFullAccessToReminders { _, _ in }
    }

    func askLocation() {
        guard location_.authorizationStatus == .notDetermined else { return openPrivacy("Privacy_LocationServices") }
        location_.requestWhenInUseAuthorization()
    }

    func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    func setLogin(_ on: Bool) {
        Launcher.set(on)
        refresh()
        // launchd now runs its own copy: this one steps aside.
        if on, !Launcher.underLaunchd { NSApp.terminate(nil) }
    }

    func setClaude(_ on: Bool) {
        ClaudeHooks.set(on)
        refresh()
    }
}

/// One permission or extra: icon, text, and a status or switch.
private struct Row<Trailing: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.vertical, 4)
    }
}

private struct Status: View {
    let ok: Bool
    let fix: () -> Void

    var body: some View {
        if ok {
            Label("On", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon).foregroundStyle(.green).font(.system(size: 12))
        } else {
            Button("Allow", action: fix).controlSize(.small)
        }
    }
}

/// The permissions the switched-on widgets need, shared by setup and Settings.
private struct PermissionRows: View {
    @ObservedObject var p: Permissions
    var wants: (String) -> Bool = WidgetPrefs.on

    var body: some View {
        Row(symbol: "dock.rectangle", title: "Accessibility", detail: "To find exactly where the Dock is.") {
            Status(ok: p.accessibility) { p.askAccessibility() }
        }
        Row(symbol: "rectangle.dashed.badge.record", title: "Screen Recording",
            detail: "Optional. To pick readable text colours from what is behind the wings. Nothing is saved.") {
            Status(ok: p.screen) {
                if !CGRequestScreenCaptureAccess() { p.openPrivacy("Privacy_ScreenCapture") }
            }
        }
        if wants("todo") {
            Row(symbol: "checklist", title: "Reminders", detail: "To show and add items from your default list.") {
                Status(ok: p.reminders) { p.askReminders() }
            }
        }
        if wants("weather") {
            Row(symbol: "location", title: "Location", detail: "For the weather, rounded to about 10 km.") {
                Status(ok: p.location) { p.askLocation() }
            }
        }
        Text("Music, Desktop/Downloads and Bluetooth ask the first time they're used.")
            .font(.system(size: 11)).foregroundStyle(.secondary)
    }
}

/// The line to add to ~/.zshrc for finished-command notices.
private struct ShellHookRow: View {
    @State private var copied = false

    var body: some View {
        Row(symbol: "terminal", title: "Finished commands", detail: "Add one line to ~/.zshrc to report terminal commands over 20 s.") {
            Button(copied ? "Copied" : "Copy line") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("source \"\(Bundle.main.bundlePath)/Contents/Resources/zsh-hook.zsh\"", forType: .string)
                copied = true
            }
            .controlSize(.small)
        }
    }
}

private struct DockStylePicker: View {
    @Binding var bar: Bool

    var body: some View {
        Picker("Dock style", selection: $bar) {
            Text("Stretched: widgets inside the Dock").tag(true)
            Text("Normal: widgets beside the Dock").tag(false)
        }
        .pickerStyle(.radioGroup)
        Text("Stretched adds blank spacer tiles to your Dock and restarts it when their number changes. Switching to Normal removes them.")
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Starts a fresh copy, so widget and Dock choices take effect.
@MainActor
private func restart() {
    UserDefaults.standard.synchronize()
    let task = Process()
    if Launcher.underLaunchd {
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = ["kickstart", "-k", "gui/\(getuid())/\(Launcher.label)"]
        try? task.run()
    } else {
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 $1 2>/dev/null; do sleep 0.2; done; open \"$0\"",
                          Bundle.main.bundlePath, "\(ProcessInfo.processInfo.processIdentifier)"]
        try? task.run()
        NSApp.terminate(nil)
    }
}

/// First-time setup: welcome, widgets, Dock style, permissions, extras.
struct SetupView: View {
    @ObservedObject var p: Permissions
    // `SetupPage` is a test aid for screenshots.
    @State private var page = UserDefaults.standard.integer(forKey: "SetupPage")
    @State private var picked = Set(WidgetPrefs.general.map(\.id)).subtracting(["clipboard"])
    @State private var bar = true
    @State private var atLogin = true
    private let last = 4

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0:
                    VStack(spacing: 14) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                        Text("Welcome to DockWings").font(.system(size: 24, weight: .bold))
                        Text("Quiet widgets in the empty space beside your Dock. You pick which ones, and they only show up when they have something to say.")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
                    }
                case 1:
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Choose widgets").font(.system(size: 20, weight: .bold))
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(WidgetPrefs.general, id: \.id) { choice($0) }
                                Text("Integrations").font(.system(size: 15, weight: .semibold)).padding(.top, 10)
                                ForEach(WidgetPrefs.integrations, id: \.id) { choice($0) }
                            }
                        }
                    }
                case 2:
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Dock style").font(.system(size: 20, weight: .bold))
                        DockStylePicker(bar: $bar).labelsHidden()
                    }
                case 3:
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Permissions").font(.system(size: 20, weight: .bold))
                        PermissionRows(p: p) { picked.contains($0) }
                    }
                default:
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Last things").font(.system(size: 20, weight: .bold))
                        if picked.contains("job") { ShellHookRow() }
                        Row(symbol: "power", title: "Open at login", detail: "Start DockWings when you log in.") {
                            Toggle("", isOn: $atLogin).toggleStyle(.switch).labelsHidden()
                        }
                        Text("Open DockWings again from Spotlight to get to Settings.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(28)
            .id(page)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))

            HStack {
                HStack(spacing: 6) {
                    ForEach(0...last, id: \.self) { Circle().fill($0 == page ? Color.primary : Color.secondary.opacity(0.3)).frame(width: 6, height: 6) }
                }
                Spacer()
                if page > 0 { Button("Back") { withAnimation(.smooth) { page -= 1 } } }
                Button(page == last ? "Done" : "Continue") {
                    if page == last { finish() } else { withAnimation(.smooth) { page += 1 } }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
        .frame(width: 520, height: 520)
        .onAppear { p.refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in p.refresh() }
    }

    private func choice(_ widget: WidgetPrefs.Widget) -> some View {
        Row(symbol: widget.symbol, title: widget.name, detail: widget.detail) {
            Toggle("", isOn: Binding(get: { picked.contains(widget.id) },
                                     set: { if $0 { picked.insert(widget.id) } else { picked.remove(widget.id) } }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    private func finish() {
        let defaults = UserDefaults.standard
        for widget in WidgetPrefs.all { defaults.set(!picked.contains(widget.id), forKey: WidgetPrefs.key(widget.id)) }
        defaults.set(bar, forKey: "Bar")
        defaults.set(true, forKey: "SetUpDone")
        if picked.contains("claude") { p.setClaude(true) }
        // launchd's copy reads these straight away.
        defaults.synchronize()
        // Turning the agent on starts launchd's copy and quits this one. Already
        // under launchd, registering again would end this process midway.
        if atLogin, !Launcher.underLaunchd {
            p.setLogin(true)
            if Launcher.isOn { return }
        }
        if !atLogin, Launcher.underLaunchd { Launcher.set(false) }
        restart()
    }
}

/// Settings: widgets, Dock, permissions, extras.
struct SettingsView: View {
    @ObservedObject var p: Permissions
    @AppStorage("Bar") private var bar = true
    @AppStorage("reposFolder") private var repos: String?
    @AppStorage(WidgetPrefs.key("claude")) private var claudeOff = false
    @AppStorage(WidgetPrefs.key("wanikani")) private var wanikaniOff = false
    @AppStorage(WidgetPrefs.key("job")) private var jobOff = false
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private let hasTide = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Music.tideID) != nil

    var body: some View {
        Form {
            Section("Widgets") {
                ForEach(WidgetPrefs.all, id: \.id) { widget in
                    WidgetToggle(id: widget.id, name: widget.name, symbol: widget.symbol)
                }
                if hasTide { LyricsToggle() }
            }
            Section("Dock") { DockStylePicker(bar: $bar) }
            Section("Notch") { NotchToggles(claude: !claudeOff) }
            Section("Buddy") { BuddyRows() }
            if !wanikaniOff { Section("WaniKani") { WaniKaniTokenRow() } }
            Section("Permissions") { PermissionRows(p: p) }
            Section("Extras") {
                if !jobOff { ShellHookRow() }
                Row(symbol: "folder.badge.questionmark", title: "Warn about uncommitted work",
                    detail: repos.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "Pick the folder your git projects are in.") {
                    HStack {
                        if repos != nil { Button("Off") { repos = nil }.controlSize(.small) }
                        Button("Choose…") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            if panel.runModal() == .OK { repos = panel.url?.path }
                        }
                        .controlSize(.small)
                    }
                }
                Row(symbol: "power", title: "Open at login", detail: "Start DockWings when you log in.") {
                    Toggle("", isOn: Binding(get: { p.loginItem }, set: { p.setLogin($0) })).toggleStyle(.switch).labelsHidden()
                }
            }
            Section {
                HStack {
                    Text("DockWings \(version)").foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit DockWings") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 600)
        .onAppear { p.refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in p.refresh() }
    }
}

private struct WidgetToggle: View {
    let id: String
    let name: String
    let symbol: String
    @AppStorage private var off: Bool

    init(id: String, name: String, symbol: String) {
        self.id = id
        self.name = name
        self.symbol = symbol
        _off = AppStorage(wrappedValue: false, WidgetPrefs.key(id))
    }

    var body: some View {
        Toggle(isOn: Binding(get: { !off && (id != "claude" || ClaudeHooks.installed) }, set: {
            off = !$0
            // Claude Code's hooks come and go with its widget.
            if id == "claude" { ClaudeHooks.set($0) }
        })) {
            Label(name, systemImage: symbol)
        }
    }
}

/// Opens the setup or Settings window, one at a time, in front.
@MainActor
final class Windows {
    private let permissions = Permissions()
    private var window: NSWindow?

    private var closing: NSObjectProtocol?

    func showSetup() { show(title: "Welcome", SetupView(p: permissions)) }

    func showSettings() {
        show(title: "DockWings Settings", SettingsView(p: permissions))
        let before = Self.choices()
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let token = self?.closing { NotificationCenter.default.removeObserver(token) }
                let after = Self.choices()
                guard after.on != before.on || after.bar != before.bar else { return }
                if before.bar, !after.bar { DockSpacers.remove() }
                restart()
            }
        }
    }

    /// What needs a restart to take effect.
    private static func choices() -> (on: [Bool], bar: Bool) {
        (WidgetPrefs.all.map { WidgetPrefs.on($0.id) }, UserDefaults.standard.object(forKey: "Bar") as? Bool ?? true)
    }

    private func show<V: View>(title: String, _ view: V) {
        window?.close()
        let controller = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: controller)
        window.title = title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        // Size first, keep it inside the visible screen, then centre it, so it
        // never opens under the menu bar.
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        var size = controller.view.fittingSize
        size.height = min(size.height, visible.height - 60)
        window.setContentSize(size)
        let frame = window.frame
        window.setFrameOrigin(NSPoint(x: visible.midX - frame.width / 2,
                                      y: max(visible.minY, visible.midY - frame.height / 2)))
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// Paste a WaniKani personal access token; doing reviews in the drawer needs
/// one made with the reviews:create permission. Kept in the Keychain, never
/// shown again; to replace it, remove it and paste the new one.
private struct WaniKaniTokenRow: View {
    @State private var token = ""
    @State private var saved = WaniKaniToken.load() != nil

    @ObservedObject private var wk = WaniKani.shared

    var body: some View {
        if saved {
            WaniKaniStatus(wk: wk)
            GoalStepper()
            HStack {
                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button("Remove token") {
                    WaniKaniToken.save(nil)
                    saved = false
                    NotificationCenter.default.post(name: .wanikaniToken, object: nil)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SecureField("Personal access token", text: $token)
                Text("Tick \"reviews: create\" when making the token to do reviews in the drawer.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    Link("Get a token", destination: URL(string: "https://www.wanikani.com/settings/personal_access_tokens")!)
                        .font(.system(size: 12))
                    Spacer()
                    Button("Save") {
                        WaniKaniToken.save(token.trimmingCharacters(in: .whitespacesAndNewlines))
                        token = ""
                        saved = true
                        NotificationCenter.default.post(name: .wanikaniToken, object: nil)
                    }
                    .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

extension Notification.Name {
    static let wanikaniToken = Notification.Name("DockWingsWaniKaniToken")
    static let audioConnected = Notification.Name("DockWingsAudioConnected")
    static let powerChanged = Notification.Name("DockWingsPowerChanged")
    /// A natural pause: a Claude chat finished or the music was paused.
    static let breakMoment = Notification.Name("DockWingsBreakMoment")
}

private struct GoalStepper: View {
    @AppStorage("wkGoal") private var goal = 15

    var body: some View {
        Stepper("Lessons per day: \(goal)", value: $goal, in: 0...100, step: 5)
            .onChange(of: goal) { NotificationCenter.default.post(name: .wanikaniToken, object: nil) }
    }
}

/// What WaniKani reports right now, so you can tell why the widget shows or not.
private struct WaniKaniStatus: View {
    @ObservedObject var wk: WaniKani

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.system(size: 12))
            Spacer()
            Button("Refresh") { wk.refresh() }.controlSize(.small)
        }
    }

    private var icon: String { wk.failed ? "exclamationmark.triangle.fill" : wk.connected ? "checkmark.circle.fill" : "clock" }
    private var color: Color { wk.failed ? .orange : wk.connected ? .green : .secondary }

    private var text: String {
        if wk.failed { return "Token rejected or WaniKani unreachable. Check the token." }
        if !wk.connected { return "Checking…" }
        let base = "Level \(wk.level) · \(wk.reviews) reviews waiting · lessons \(wk.lessonsToday) of \(wk.goal) today"
        return base + (wk.hasWork ? " · Showing" : " · All done, hidden")
    }
}

/// The notch's parts, each on unless turned off.
private struct NotchToggles: View {
    @AppStorage("notchAlerts") private var alerts = true
    @AppStorage("notchHUD") private var hud = true
    @AppStorage("claudeApprovals") private var approvals = true
    let claude: Bool

    var body: some View {
        Toggle(isOn: $alerts) { Label("Alerts in the notch", systemImage: "rectangle.topthird.inset.filled") }
        Toggle(isOn: $hud) { Label("Volume and brightness in the notch", systemImage: "speaker.wave.2") }
        if claude {
            Toggle(isOn: $approvals) { Label("Allow or deny Claude Code from the notch", systemImage: "checkmark.shield") }
        }
    }
}

/// The Shimeji characters on the Dock (Buddy.swift): on/off, which are out, their size.
private struct BuddyRows: View {
    @AppStorage("buddy") private var on = false
    @AppStorage("buddySize") private var size = 56.0
    @State private var out = BuddyRoster.paths

    var body: some View {
        Toggle(isOn: $on) { Label("Character on the Dock", systemImage: "figure.walk") }
        LabeledContent {
            HStack(spacing: 8) {
                Button("Library…") {
                    on = true
                    if Drawers.shared.anchorX == 0 { Drawers.shared.anchorX = Drawers.shared.dockCenter }
                    Drawers.shared.open = "buddy"
                }
                Button("Folder…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.message = "Choose a Shimeji folder (the one with shime1.png, or the pack around it)"
                    if panel.runModal() == .OK, let url = panel.url, ShimejiPack.load(url.path) != nil {
                        if !BuddyRoster.paths.contains(url.path) { BuddyRoster.toggle(url.path) }
                        out = BuddyRoster.paths
                    }
                }
            }
        } label: {
            Label(out.isEmpty ? "No Shimeji character" : out.count == 1 ? (out[0] as NSString).lastPathComponent : "\(out.count) characters",
                  systemImage: "sparkles")
        }
        Slider(value: $size, in: 32...128, step: 4) { Label("Size", systemImage: "arrow.up.and.down") }
    }
}

/// Music shows the current lyric line instead of the artist (when Tide has
/// synced lyrics).
private struct LyricsToggle: View {
    @AppStorage("musicLyrics") private var on = true

    var body: some View {
        Toggle(isOn: $on) { Label("Lyrics in the music widget", systemImage: "quote.bubble") }
    }
}
