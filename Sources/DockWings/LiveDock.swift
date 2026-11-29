// Live dock: with "Live dock" on (Settings › Extras) DockWings hides the macOS Dock (RealDock) and draws
// its own at the bottom of the screen, in place of the wings: Finder, the Dock's own apps
// (com.apple.dock persistent-apps), running apps that aren't kept in it, its stacks (persistent-others)
// and the Trash, on a glass bar with running dots, Dock-style magnification (WingPointer), the name over
// the icon under the pointer, and a right-click menu. AppDelegate places the panel and feeds the pointer;
// DockTiles.swift adds the live tiles.
import AppKit
import SwiftUI

struct DockEntry: Identifiable, Equatable {
    enum Kind { case app, item, trash, divider }
    let id: String
    let kind: Kind
    let url: URL?
    let bundleID: String?
    let name: String
}

@MainActor
final class LiveDock: ObservableObject {
    static let shared = LiveDock()
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "liveDock") }

    @Published private(set) var entries: [DockEntry] = []
    @Published private(set) var running: Set<String> = []
    let pointer = WingPointer()
    /// Everything the dock draws (bar plus magnified icons), in the panel's top-left coordinates.
    var barFrame: CGRect = .zero
    private var icons: [String: NSImage] = [:]

    /// Icon size: the Dock's own tile size, so the live dock matches what the owner set.
    static var tile: CGFloat {
        let size = UserDefaults(suiteName: "com.apple.dock")?.double(forKey: "tilesize") ?? 0
        return size > 0 ? min(max(size, 32), 72) : 50
    }

    func icon(for entry: DockEntry) -> NSImage {
        if let icon = icons[entry.id] { return icon }
        let icon: NSImage
        if entry.kind == .trash {
            icon = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns") ?? NSImage()
        } else {
            icon = entry.url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()
        }
        icons[entry.id] = icon
        return icon
    }

    /// Re-reads the Dock's lists and the running apps; publishes only what changed.
    func refresh() {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        let finder = DockEntry(id: "com.apple.finder", kind: .app, url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
                               bundleID: "com.apple.finder", name: "Finder")
        let pinned = [finder] + Self.tiles("persistent-apps").filter { $0.bundleID != finder.bundleID }
        let kept = Set(pinned.compactMap(\.bundleID))
        let regular = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let extra: [DockEntry] = regular.compactMap { app in
            guard let id = app.bundleIdentifier, !kept.contains(id), let url = app.bundleURL else { return nil }
            return DockEntry(id: id, kind: .app, url: url, bundleID: id,
                             name: app.localizedName ?? url.deletingPathExtension().lastPathComponent)
        }
        var list = pinned
        if !extra.isEmpty { list += [Self.divider("apps")] + extra }
        list += [Self.divider("others")] + Self.tiles("persistent-others")
        list.append(DockEntry(id: "trash", kind: .trash, url: URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"),
                              bundleID: nil, name: "Trash"))
        if list != entries { entries = list }
        let ids = Set(regular.compactMap(\.bundleIdentifier))
        if ids != running { running = ids }
    }

    func open(_ entry: DockEntry) {
        guard let url = entry.url else { return }
        if entry.kind == .app {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func quit(_ entry: DockEntry) {
        guard let id = entry.bundleID else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
    }

    private static func divider(_ id: String) -> DockEntry {
        DockEntry(id: "divider." + id, kind: .divider, url: nil, bundleID: nil, name: "")
    }

    /// One of the Dock's tile lists. Spacers are skipped; anything that isn't an app opens like a file.
    private static func tiles(_ key: String) -> [DockEntry] {
        guard let list = CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString) as? [[String: Any]] else { return [] }
        return list.compactMap { tile in
            guard let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any],
                  let string = file["_CFURLString"] as? String else { return nil }
            let url = URL(string: string).flatMap { $0.isFileURL ? $0 : nil } ?? URL(fileURLWithPath: string)
            let isApp = url.pathExtension == "app"
            let bundleID = data["bundle-identifier"] as? String ?? (isApp ? Bundle(url: url)?.bundleIdentifier : nil)
            let name = data["file-label"] as? String ?? url.deletingPathExtension().lastPathComponent
            return DockEntry(id: bundleID ?? url.path, kind: isApp ? .app : .item, url: url, bundleID: bundleID, name: name)
        }
    }
}

/// The dock's contents, standing on the bottom of its panel.
struct LiveDockView: View {
    @ObservedObject var dock: LiveDock
    @ObservedObject var pointer: WingPointer
    let models: DockModels
    let tile: CGFloat
    @ObservedObject private var presence = Presence.shared

    /// The Claude tile follows the Claude app, or else the last kept app.
    private var claudeAfter: String? {
        if dock.entries.contains(where: { $0.bundleID == "com.anthropic.claudefordesktop" }) { return "com.anthropic.claudefordesktop" }
        return dock.entries.prefix { $0.kind != .divider }.last?.id
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(dock.entries) { entry in
                    if entry.kind == .divider {
                        Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: tile * 0.8)
                            .padding(.horizontal, 3).padding(.bottom, tile * 0.1 + 7)
                    } else if let id = entry.bundleID, PlayerSlot.players.contains(id) {
                        PlayerSlot(entry: entry, dock: dock, pointer: pointer, music: models.music, tile: tile)
                    } else {
                        DockIcon(entry: entry, dock: dock, pointer: pointer, tile: tile)
                    }
                    if entry.id == claudeAfter {
                        ClaudeTile(claude: models.claude, tile: tile)
                    }
                }
            }
            .environment(\.ambient, presence.visible)
            .animation(.spring(duration: 0.35, bounce: 0.1), value: dock.entries)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 3)
            .background(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white.opacity(0.13))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
                    .frame(height: tile + 18)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dock.barFrame = $0 }
            .onPreferenceChange(IconFrames.self) { frames in
                MainActor.assumeIsolated { pointer.frames = frames }
            }
            .padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

struct IconFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct DockIcon: View {
    let entry: DockEntry
    @ObservedObject var dock: LiveDock
    @ObservedObject var pointer: WingPointer
    let tile: CGFloat

    var body: some View {
        let frame = pointer.frames[entry.id]
        let size = tile * pointer.scale(at: frame)
        let pointed = pointer.x.map { x in frame.map { $0.minX - 3...$0.maxX + 3 ~= x } ?? false } ?? false
        let running = entry.bundleID.map(dock.running.contains) ?? false
        VStack(spacing: 3) {
            Button { dock.open(entry) } label: {
                Image(nsImage: dock.icon(for: entry)).resizable().interpolation(.high)
                    .frame(width: size, height: size)
            }
            .buttonStyle(.plain)
            Circle().fill(running ? .white.opacity(0.85) : .clear).frame(width: 4, height: 4)
        }
        .background(GeometryReader { g in
            Color.clear.preference(key: IconFrames.self, value: [entry.id: g.frame(in: .global)])
        })
        .overlay(alignment: .top) {
            if pointed {
                Text(entry.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .fixedSize().offset(y: -30).allowsHitTesting(false)
            }
        }
        .contextMenu {
            if entry.kind != .trash { Button("Open") { dock.open(entry) } }
            if running { Button("Quit") { dock.quit(entry) } }
            if let url = entry.url, entry.kind != .trash {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }
}
