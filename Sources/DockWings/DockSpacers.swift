// Dock bar: pads the Dock with blank spacer tiles (after Finder, and after
// the separator) so each wing has room for its widgets. The Dock is as long
// as its tiles, so changing its width means rewriting the two spacer runs in
// com.apple.dock and restarting the Dock (a moment of flicker). To keep that
// rare, a side widens only after its widgets have needed more room for 25
// seconds (a Claude session starting or a long name passing by is not worth a
// restart; meanwhile widgets shrink or take a later page), and narrows only
// after it has needed less for 20 seconds; never past the widest macOS allows
// (overfilling shrinks every icon). Counted again when an app opens or
// quits, the Dock's width changes, and every 5 s. Only spacer tiles are touched.
import AppKit

@MainActor
enum DockSpacers {
    private static var pending: DispatchWorkItem?
    private static var lastRestart = Date.distantPast
    /// Width each wing wants for all its widgets (screen points), from WingPlan.
    static var wanted: (() -> (left: CGFloat, right: CGFloat)?)?
    /// Since when a side has wanted fewer spacers than it has.
    private static var narrowSince: Date?
    static let narrowAfter: TimeInterval = 20
    private static var widenSince: Date?
    static let widenAfter: TimeInterval = 25

    static func start() {
        guard Config.bar else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.activationPolicy == .regular else { return }
                MainActor.assumeIsolated { schedule() }
            }
        }
        // Resizing the Dock (its tile size) changes how many spacers fit, and
        // the Dock can change width without an app opening or quitting (a
        // running app's icon merging into its pinned one): count again then.
        var size = tileSize()
        var width = DockGeometry.usableDock()?.rect.width
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let now = tileSize()
                let wide = DockGeometry.usableDock()?.rect.width
                if now != size || wide != width { size = now; width = wide; schedule() }
            }
        }
        // Widgets coming and going (and the narrowing wait running out).
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { if pending == nil { adjust() } }
        }
        schedule()
    }

    private static func tileSize() -> Double {
        let id = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(id)
        return (CFPreferencesCopyAppValue("tilesize" as CFString, id) as? NSNumber)?.doubleValue ?? 0
    }

    /// Waits for the Dock to show the change (and for a burst of launches
    /// to settle) before counting.
    private static func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { pending = nil; adjust() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private static func adjust() {
        guard let screen = NSScreen.main, let items = DockGeometry.items() else { return }
        // Magnification grows the tiles under the pointer: measured then, the
        // spacers come out wrong. Count once it has left.
        if let dock = DockGeometry.usableDock()?.rect, dock.insetBy(dx: 0, dy: -60).contains(NSEvent.mouseLocation) {
            schedule()
            return
        }
        // Restarting again within seconds would be a flicker storm.
        guard Date().timeIntervalSince(lastRestart) > 8 else { schedule(); return }
        // No spacers on a side yet (first run, or back from a normal Dock): add
        // one each, the next pass measures them and sizes the runs.
        let seeded = current()
        if seeded.left == 0 || seeded.right == 0 {
            rewrite(Spacers(left: max(1, seeded.left), right: max(1, seeded.right)))
            return
        }
        let tile = CGFloat(tileSize() > 0 ? tileSize() : 54)
        // macOS keeps the Dock's list at least 68 pt from each screen edge
        // (measured on macOS 27, tile sizes 46 and 54).
        let widest = screen.frame.width - 136
        let isSpacer = { (item: (subrole: String, width: CGFloat)) in item.subrole == "AXSpacerDockItem" }
        let spacers = items.filter(isSpacer).count
        // A full spacer's width (the half-width one is narrower).
        let spacerWidth = items.filter(isSpacer).map(\.width).max() ?? 0
        guard spacerWidth > 0, let list = DockGeometry.usableDock()?.rect.width,
              let first = items.firstIndex(where: isSpacer) else { return }
        // A tile's slot at its set size (measured: 48 pt at 46, 58 pt at 54).
        // When the Dock overflows, macOS shrinks every tile by the same factor.
        let slot = 1.25 * tile - 9.5
        let shrink = min(1, spacerWidth / slot)
        let per = spacerWidth / shrink
        // Most spacers that fit: up to the edge, or fewer to stop an overflow.
        let most: Int
        if list < widest - 1 {
            // Room left: the real tile width says how many more fit.
            most = spacers + Int(((widest - list) / spacerWidth).rounded(.down))
        } else if shrink < 0.97 {
            // Overflowing: drop enough to bring the tiles back to full size.
            most = max(0, spacers - Int(((list / shrink - widest) / slot).rounded(.up)))
        } else {
            most = spacers
        }
        // The apps sit in the middle of the screen when both sides of them
        // are equally wide: Finder and its spacers on the left, the separator,
        // its spacers and the Trash (and any stacks) on the right. The side
        // that is short of fixed tiles gets whole spacers to make up for
        // them, and the Dock's half-width spacer for the rest.
        let leftFixed = items[..<first].reduce(0) { $0 + $1.width } / shrink
        let separator = items.lastIndex { $0.subrole == "AXSeparatorDockItem" }
        let rightFixed = (separator.map { items[$0...].filter { !isSpacer($0) }.reduce(0) { $0 + $1.width } } ?? 0) / shrink
        let diff = rightFixed - leftFixed
        let whole = Int((diff / per).rounded())
        let rest = diff - CGFloat(whole) * per
        let half = abs(rest) > per / 4
        let now = current()
        // Both sides get the room the busier one needs (at least one spacer:
        // the wings are found by their spacer runs).
        let room = most - abs(whole) - (half ? 1 : 0)
        var base = max(1, room / 2)
        if let want = wanted?() ?? nil {
            func tiles(_ w: CGFloat) -> Int { max(1, Int((w / per).rounded(.up))) }
            base = min(max(tiles(want.left), tiles(want.right)), max(1, room / 2))
        }
        // Wider only after needing more for a while, narrower only after needing
        // less for a while (an overflow is fixed at once).
        let nowBase = min(now.left - max(0, whole), now.right - max(0, -whole))
        widenSince = base > nowBase ? (widenSince ?? Date()) : nil
        let widened = widenSince.map { Date().timeIntervalSince($0) >= widenAfter } ?? false
        if base > nowBase, !widened, now.left + now.right <= most { base = nowBase }
        narrowSince = base < nowBase ? (narrowSince ?? Date()) : nil
        let waited = narrowSince.map { Date().timeIntervalSince($0) >= narrowAfter } ?? false
        if base < nowBase, !waited, now.left + now.right <= most { base = min(nowBase, max(1, room / 2)) }
        let next = Spacers(left: base + max(0, whole), right: base + max(0, -whole), halfLeft: half && rest > 0, halfRight: half && rest < 0)
        guard next != now else { return }
        narrowSince = nil
        widenSince = nil
        rewrite(next)
    }

    /// Takes every spacer run out again (switching to a normal Dock).
    static func remove() {
        if current() != Spacers(left: 0, right: 0) { rewrite(Spacers(left: 0, right: 0)) }
    }

    struct Spacers: Equatable {
        var left: Int
        var right: Int
        var halfLeft = false
        var halfRight = false
    }

    private static func isSpacer(_ t: [String: Any]) -> Bool { isFull(t) || isHalf(t) }
    private static func isFull(_ t: [String: Any]) -> Bool { (t["tile-type"] as? String) == "spacer-tile" }
    private static func isHalf(_ t: [String: Any]) -> Bool { (t["tile-type"] as? String) == "small-spacer-tile" }

    /// The spacers there are now: the leading run of persistent-apps and
    /// those in persistent-others.
    private static func current() -> Spacers {
        let id = "com.apple.dock" as CFString
        let apps = CFPreferencesCopyAppValue("persistent-apps" as CFString, id) as? [[String: Any]] ?? []
        let others = CFPreferencesCopyAppValue("persistent-others" as CFString, id) as? [[String: Any]] ?? []
        let lead = apps.prefix(while: isSpacer)
        return Spacers(left: lead.filter(isFull).count, right: others.filter(isFull).count,
                       halfLeft: lead.contains(where: isHalf), halfRight: others.contains(where: isHalf))
    }

    /// Sets the spacers in the leading run of persistent-apps and in
    /// persistent-others, keeping every other tile as it is.
    private static func rewrite(_ next: Spacers) {
        let id = "com.apple.dock" as CFString
        guard var apps = CFPreferencesCopyAppValue("persistent-apps" as CFString, id) as? [[String: Any]] else { return }
        let others = CFPreferencesCopyAppValue("persistent-others" as CFString, id) as? [[String: Any]] ?? []
        let spacer: [String: Any] = ["tile-type": "spacer-tile", "tile-data": [String: Any]()]
        let halfSpacer: [String: Any] = ["tile-type": "small-spacer-tile", "tile-data": [String: Any]()]
        apps.removeFirst(apps.prefix(while: isSpacer).count)
        apps.insert(contentsOf: Array(repeating: spacer, count: next.left) + (next.halfLeft ? [halfSpacer] : []), at: 0)
        let keptOthers = others.filter { !isSpacer($0) }
        CFPreferencesSetAppValue("persistent-apps" as CFString, apps as CFArray, id)
        CFPreferencesSetAppValue("persistent-others" as CFString, ((next.halfRight ? [halfSpacer] : []) + Array(repeating: spacer, count: next.right) + keptOthers) as CFArray, id)
        CFPreferencesAppSynchronize(id)
        lastRestart = Date()
        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        kill.arguments = ["Dock"]
        try? kill.run()
        // Measure again once the new Dock is up; the first count can be off by one.
        schedule()
    }
}
