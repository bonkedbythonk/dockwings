// The two wings beside the Dock. Every widget has a home side and a
// priority; WingPlan measures all of them and fills both sides from the
// screen corners inward, most important first. A widget always stays on its
// home side; one that doesn't fit goes to a later page there. Widgets rise
// in and out, slide when neighbours change, bump when their content changes,
// and magnify with the Dock's own setting. Widgets that fit nowhere go onto
// extra pages per side; a two-finger swipe up or down over a wing flips pages.
import SwiftUI

enum Side { case left, right }

/// One widget: whether it has something to show, its home side, how much it
/// matters when space runs out (higher stays longer), and a value that
/// changes whenever its content does (to trigger the bump).
struct WingItem {
    let id: String
    let home: Side
    let show: Bool
    let priority: Int
    let bump: AnyHashable
    var view: AnyView
    /// What to measure for layout: the widget at its widest, so hovering
    /// never reshuffles the wings.
    let widest: AnyView
    /// For a widget that can grow: builds it with the spare width on its side.
    var flex: ((CGFloat) -> AnyView)?
    /// A smaller form (icon only) used when the wing is short of room, before
    /// any widget has to move to a later page.
    var compact: AnyView?

    init<V: View, W: View>(_ id: String, _ home: Side, show: Bool, priority: Int, bump: AnyHashable = 0,
                           @ViewBuilder _ view: () -> V, @ViewBuilder widest: () -> W) {
        self.id = id
        self.home = home
        self.show = show
        self.priority = priority
        self.bump = bump
        self.view = AnyView(view())
        self.widest = AnyView(widest())
    }

    init<V: View>(_ id: String, _ home: Side, show: Bool, priority: Int, bump: AnyHashable = 0, @ViewBuilder _ view: () -> V) {
        self.init(id, home, show: show, priority: priority, bump: bump, view, widest: view)
    }

    func compact<V: View>(@ViewBuilder _ view: () -> V) -> WingItem {
        var item = self
        item.compact = AnyView(view())
        return item
    }
}

/// Every model a widget reads; passed to both wings.
struct WingModels {
    let music: Music
    let weather: Weather
    let claude: ClaudeStatus
    let todos: Todos
    let jobs: Jobs
    let latest: Latest
    let clipboard: Clipboard
    let batteries: Batteries
    let wanikani: WaniKani
    let shelf: Shelf
}

/// Widths and space shared by both wings, and the assignment of widgets to
/// sides.
@MainActor
final class WingPlan: ObservableObject {
    @Published private(set) var widths: [String: CGFloat] = [:]
    @Published private(set) var space: [Side: CGFloat] = [.left: 0, .right: 0]
    /// Which side each widget is on right now (drawers anchor with this).
    private(set) var placedSide: [String: Side] = [:]
    /// The page each side shows; extra widgets live on later pages.
    @Published var page: [Side: Int] = [.left: 0, .right: 0]
    private(set) var pageCount: [Side: Int] = [.left: 1, .right: 1]
    /// Widgets on a side's later pages (kept apart: both sides recompute
    /// `placedSide` for the main page).
    private var extras: [Side: Set<String>] = [:]
    /// Widgets shown in their compact form right now (set by `assign`).
    private var compacted: Set<String> = []
    /// When each compact widget may grow back at the earliest.
    private var compactUntil: [String: Date] = [:]
    private var regrowPending = false
    /// The widgets shown when something last had to shrink.
    private var crowd: Set<String> = []
    static let compactHold: TimeInterval = 20

    /// Measured width of a widget as shown: compact or full.
    private func width(_ id: String) -> CGFloat {
        widths[compacted.contains(id) ? id + "~compact" : id] ?? 140
    }

    /// Side a widget is shown on, main page or later.
    func side(of id: String) -> Side? {
        placedSide[id] ?? extras.first { $0.value.contains(id) }?.key
    }

    /// Next or previous page on a side, wrapping around.
    func flip(_ side: Side, by step: Int) {
        let count = pageCount[side] ?? 1
        guard count > 1 else { return }
        // A drawer belongs to a widget that's about to leave; close it.
        if let open = Drawers.shared.open, self.side(of: open) == side { Drawers.shared.open = nil }
        withAnimation(.spring(duration: 0.5, bounce: 0.15)) {
            page[side] = ((page[side] ?? 0) + step + count) % count
        }
    }

    /// The pages of one side: the main page (from `assign`), then the home
    /// widgets that didn't fit anywhere, packed into as many pages as needed.
    /// `pinned` (the WaniKani tile mid-review) is shown on every page, so
    /// later pages keep room for it.
    func pages(_ items: [WingItem], for side: Side, pinned: String? = nil) -> [[WingItem]] {
        let first = assign(items, to: side)
        var room = room(side)
        if let pinned, placedSide[pinned] == side { room -= width(pinned) + Self.minSpacing }
        var pages: [[WingItem]] = [first]
        // First fit: each leftover joins the earliest later page with room,
        // so a small widget fills a gap instead of waiting for a new page.
        var used: [CGFloat] = []
        for item in items.sorted(by: { $0.priority > $1.priority })
        where item.home == side && placedSide[item.id] == nil {
            let width = widths[item.id] ?? 140
            if let i = used.indices.first(where: { used[$0] + Self.minSpacing + width <= room }) {
                pages[i + 1].append(item)
                used[i] += Self.minSpacing + width
            } else {
                pages.append([item])
                used.append(width)
            }
        }
        // Later pages keep the same corner-to-Dock order as the main page.
        let order = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) })
        for i in pages.indices.dropFirst() { pages[i].sort { order[$0.id]! < order[$1.id]! } }
        extras[side] = Set(pages.dropFirst().flatMap { $0.map(\.id) })
        if pageCount[side] != pages.count {
            let count = pages.count
            DispatchQueue.main.async {
                self.pageCount[side] = count
                if (self.page[side] ?? 0) >= count { self.page[side] = 0 }
            }
        }
        return pages
    }

    static let spacing: CGFloat = 26
    /// Dock bar: the left line's distance from the apps (as far as the Dock's
    /// own separator is from them on the right), and how far widgets keep
    /// from the apps on that side.
    static let barLineInset: CGFloat = 14
    static let barLeftDockEnd: CGFloat = 40
    static let margin: CGFloat = 20
    /// When widgets need the room, the Dock-end margin gives way down to
    /// this first, then the spacing between widgets down to `minSpacing`.
    static let minDockMargin: CGFloat = 20
    static let minSpacing: CGFloat = 12

    /// Widest a side's widgets can be, with the Dock-end margin at its smallest.
    private func room(_ side: Side) -> CGFloat {
        (space[side] ?? 0) - Self.margin - Self.minDockMargin
    }

    /// Dock-end margin and widget spacing for a side: full while widgets fit
    /// with them, smaller when a widget would otherwise move to another page.
    func fit(_ items: [WingItem], on side: Side) -> (dockMargin: CGFloat, spacing: CGFloat) {
        let widgets = items.reduce(0) { $0 + width($1.id) }
        let gaps = CGFloat(max(items.count - 1, 0))
        let free = (space[side] ?? 0) - Self.margin - widgets
        let dockMargin = free - gaps * Self.spacing
        if dockMargin >= Self.minDockMargin || gaps == 0 {
            return (min(Self.margin, max(Self.minDockMargin, dockMargin)), Self.spacing)
        }
        return (Self.minDockMargin, max(Self.minSpacing, (free - Self.minDockMargin) / gaps))
    }

    /// Apps dragged in among a side's spacers (Dock bar), in that wing's
    /// coordinates: widgets go around them.
    @Published private(set) var holes: [Side: [ClosedRange<CGFloat>]] = [:]

    func setSpace(left: CGFloat, right: CGFloat, holes: [Side: [ClosedRange<CGFloat>]] = [:]) {
        // Room for widgets is the side minus its holes (and a gap at each).
        func room(_ w: CGFloat, _ side: Side) -> CGFloat {
            w - (holes[side] ?? []).reduce(0) { $0 + $1.upperBound - $1.lowerBound + Self.spacing }
        }
        let next: [Side: CGFloat] = [.left: room(left, .left), .right: room(right, .right)]
        if space != next { space = next }
        if self.holes != holes { self.holes = holes }
    }

    func measured(_ id: String, _ width: CGFloat) {
        if abs((widths[id] ?? 0) - width) > 0.5 { widths[id] = width }
    }

    /// Room left over on a side after its widgets, for one that can grow.
    func spare(_ items: [WingItem], on side: Side) -> CGFloat {
        let used = items.reduce(0) { $0 + width($1.id) } + CGFloat(max(items.count - 1, 0)) * Self.spacing
        return max(0, (space[side] ?? 0) - 2 * Self.margin - used - 8)
    }

    /// Widgets for one side, in display order (screen corner first).
    func assign(_ items: [WingItem], to side: Side) -> [WingItem] {
        // Short of room: widgets with a compact form shrink, least important
        // first, until everything fits or none is left to shrink. Shrinking
        // that brings no widget back onto the main page is undone. A widget
        // shrinks at once but grows back only after the room has stayed free
        // for a while, so the wing doesn't flip back and forth (or at once when a widget leaves).
        let now = Date()
        let shrinkable = items.filter { $0.compact != nil && widths[$0.id + "~compact"] != nil }
            .sorted { $0.priority < $1.priority }
        // A widget that took the room has left (music moved to the notch, a
        // screenshot dragged away): the shrunk ones grow back at once.
        let ids = Set(items.map(\.id))
        if !crowd.isSubset(of: ids) { compactUntil = [:]; crowd = [] }
        let held = Set(shrinkable.map(\.id).filter { (compactUntil[$0] ?? .distantPast) > now })
        func missing(_ placed: [String: Side]) -> Int { items.filter { placed[$0.id] == nil }.count }
        func choose(from start: Set<String>) -> (placed: [String: Side], compacted: Set<String>) {
            compacted = start
            let first = place(items).placed
            var best = (missing: missing(first), placed: first, compacted: start)
            for item in shrinkable where best.missing > 0 && !start.contains(item.id) {
                compacted.insert(item.id)
                let next = place(items).placed
                if missing(next) < best.missing { best = (missing(next), next, compacted) }
            }
            return (best.placed, best.compacted.filter { best.placed[$0] != nil })
        }
        let needed = choose(from: []).compacted
        for id in needed { compactUntil[id] = now.addingTimeInterval(Self.compactHold) }
        if !needed.isEmpty { crowd = ids }
        let (placed, chosen) = choose(from: needed.union(held))
        compacted = chosen
        // Held ones grow back once their time is up: draw again then.
        if !held.subtracting(needed).isEmpty, !regrowPending {
            regrowPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.compactHold + 0.2) {
                self.regrowPending = false
                self.objectWillChange.send()
            }
        }
        placedSide = placed
        // Home widgets keep their order; guests sit at the Dock end.
        let shown = items.map { item -> WingItem in
            guard compacted.contains(item.id), let small = item.compact else { return item }
            var item = item
            item.view = small
            item.flex = nil
            return item
        }
        let home = shown.filter { $0.home == side && placed[$0.id] == side }
        let guests = shown.filter { $0.home != side && placed[$0.id] == side }
        return side == .left ? home + guests : guests + home
    }

    /// Which side each widget goes on, at the widths they have now.
    private func place(_ items: [WingItem]) -> (placed: [String: Side], used: [Side: CGFloat]) {
        var used: [Side: CGFloat] = [.left: 0, .right: 0]
        var placed: [String: Side] = [:]
        let ranked = items.sorted { $0.priority > $1.priority }
        func tryPlace(_ item: WingItem, on candidate: Side) {
            let extra = width(item.id) + (used[candidate]! > 0 ? Self.minSpacing : 0)
            if used[candidate]! + extra <= room(candidate) {
                used[candidate]! += extra
                placed[item.id] = candidate
            }
        }
        // Widgets stay on their home side; leftovers go to a later page there
        // (moving across made the wings reshuffle).
        for item in ranked { tryPlace(item, on: item.home) }
        return (placed, used)
    }
}

struct WingSide: View {
    let side: Side
    let models: WingModels
    @ObservedObject var plan: WingPlan
    @ObservedObject var pointer: WingPointer
    @ObservedObject private var presence = Presence.shared
    @ObservedObject private var inkState = Ink.shared
    @ObservedObject private var health = Health.shared
    @ObservedObject private var inUse = InUse.shared
    @ObservedObject private var phone = PhoneApps.shared
    @ObservedObject private var music: Music
    @ObservedObject private var weather: Weather
    /// Not observed: the wing redraws on `claudeGlance`, the widget on every step.
    private let claude: ClaudeStatus
    @ObservedObject private var claudeGlance: ClaudeGlance
    @ObservedObject private var todos: Todos
    @ObservedObject private var jobs: Jobs
    @ObservedObject private var latest: Latest
    @ObservedObject private var clipboard: Clipboard
    @ObservedObject private var batteries: Batteries
    @ObservedObject private var wanikani: WaniKani
    @ObservedObject private var shelf: Shelf
    /// Bumped when a widget is switched on or off in Settings.
    @State private var prefsVersion = 0
    /// The widget a fresh notch alert is about, and a count that hops it.
    @State private var attention: (id: String, count: Int) = ("", 0)
    @State private var lastPointsAt: String?
    private let musicInNotch = Config.bar && Notch.locate() != nil

    init(side: Side, models: WingModels, plan: WingPlan, pointer: WingPointer) {
        self.side = side
        self.models = models
        self.plan = plan
        self.pointer = pointer
        music = models.music; weather = models.weather; claude = models.claude; claudeGlance = models.claude.glance; todos = models.todos
        jobs = models.jobs; latest = models.latest; clipboard = models.clipboard; batteries = models.batteries
        wanikani = models.wanikani
        shelf = models.shelf
    }

    private var items: [WingItem] {
        let focus = claude.focus
        // Active things (a Claude chat working or waiting, music playing, a
        // fresh file or connection, a Mac that needs charging) keep the best
        // spots. WaniKani ranks above everything passive, and right after a
        // natural pause it moves up to the first page for a moment, still
        // below anything active.
        let claudeActive = focus.map { $0.session.state != .done } ?? false
        let list = [
            // Left wing, corner to Dock: passive info at the corner, music by the Dock.
            // The Batteries widget shows the Mac too: no second Mac widget then.
            WingItem("mac", .left, show: (health.batteryTime != nil || health.celsius != nil) && !batteries.items.contains { $0.id == "mac" }, priority: health.needsCharge ? 7 : 0,
                     bump: health.needsCharge) { MacView(health: health) },
            WingItem("weather", .left, show: weather.temperature != nil, priority: 1, bump: weather.symbol) { WeatherView(weather: weather) },
            // While a file is dragged the shelf outranks everything, and while
            // it holds files it stays in view.
            WingItem("shelf", .left, show: shelf.visible, priority: shelf.dragging ? 9 : 7,
                     bump: shelf.items.count) { ShelfView(shelf: shelf) },
            {
                let item = WingItem("wanikani", .left, show: wanikani.connected && !wanikani.inNotch,
                                    priority: wanikani.reviewing ? 8 : wanikani.celebrating ? 7 : !wanikani.hasWork ? 1 : wanikani.nudging ? 5 : 4,
                                    bump: "\(wanikani.doneToday)\(wanikani.lessonsToday)\(wanikani.nudging)\(wanikani.celebrating)\(wanikani.reviewing)") { WaniKaniView(wk: wanikani) }
                // With the Dock bar WaniKani stays full; music shrinks instead.
                return Config.bar ? item : item.compact { WaniKaniView(wk: wanikani, compact: true) }
            }(),
            WingItem("health", .left, show: health.issue != nil, priority: health.issue?.critical == true ? 8 : health.issue?.folder != nil || health.issue?.port != nil ? 2 : 5,
                     bump: health.issue?.key) { HealthView(health: health) },
            {
                // With the Dock bar music lives in the notch only, playing or
                // paused: a bare title in the wing said too little.
                let inNotch = musicInNotch
                var item = WingItem("music", .left, show: !music.title.isEmpty && !music.idle && !inNotch, priority: music.settled ? 3 : 6, bump: music.trackKey) {
                    MusicView(music: music, height: pointer.boxHeight)
                }
                item.flex = { [music, pointer] extra in AnyView(MusicView(music: music, height: pointer.boxHeight, extra: extra)) }
                return Config.bar ? item.compact { MusicView(music: music, height: pointer.boxHeight, compact: true) } : item
            }(),
            WingItem("claude", .right, show: focus != nil, priority: claudeActive ? 7 : 2, bump: "\(focus?.id ?? "")\(String(describing: focus?.session.state))") { ClaudeView(claude: claude) }
                .compact { ClaudeView(claude: claude, compact: true) },
            WingItem("job", .right, show: jobs.job != nil, priority: 6, bump: jobs.job?.date) { JobView(jobs: jobs) },
            WingItem("latest", .right, show: latest.item != nil, priority: latest.item?.isScreenshot == true ? 10 : 6, bump: latest.item?.url) { LatestView(latest: latest) },
            WingItem("todo", .right, show: !todos.upcoming.isEmpty || todos.denied, priority: 3, bump: todos.upcoming.count) { TodoView(todos: todos, height: pointer.boxHeight) },
            WingItem("clipboard", .right, show: clipboard.recent && !clipboard.entries.isEmpty, priority: 2, bump: clipboard.entries.first?.id) { ClipboardView(clipboard: clipboard) },
            WingItem("phone", .right, show: phone.status != nil, priority: 5, bump: phone.status?.reason) { PhoneAppsView(phone: phone) },
            WingItem("inuse", .right, show: inUse.active, priority: 6, bump: inUse.state) { InUseView(inUse: inUse) },
            WingItem("batteries", .right, show: !batteries.items.isEmpty, priority: batteries.isNews ? 7 : 2, bump: batteries.news) { BatteriesView(batteries: batteries) },
        ].filter { $0.show && !UserDefaults.standard.bool(forKey: WidgetPrefs.key($0.id)) }
        // During a review WaniKani is only its tile, at the Dock end of its wing.
        return wanikani.reviewing ? list.filter { $0.id != "wanikani" } + list.filter { $0.id == "wanikani" } : list
    }

    /// Mid-review the WaniKani tile stays on every page of its side.
    private func withReviewTile(_ page: [WingItem], _ pages: [[WingItem]]) -> [WingItem] {
        guard wanikani.reviewing, !page.contains(where: { $0.id == "wanikani" }),
              let tile = pages.joined().first(where: { $0.id == "wanikani" }) else { return page }
        return page + [tile]
    }

    var body: some View {
        let _ = prefsVersion
        let shown = items
        // With the Dock bar the screenshot thumbnail sits above the Dock: no need to step aside.
        let hidden = !presence.shown || (side == .right && presence.screenshotThumbnail && !Config.bar)
        let pages = plan.pages(shown, for: side, pinned: wanikani.reviewing ? "wanikani" : nil)
        let pageIndex = min(plan.page[side] ?? 0, pages.count - 1)
        let visible = hidden ? [] : withReviewTile(pages[pageIndex], pages)
        let spare = plan.spare(visible, on: side)
        let fit = plan.fit(visible, on: side)
        ZStack(alignment: Alignment(horizontal: side == .left ? .leading : .trailing, vertical: .bottom)) {
            WingRow(spacing: fit.spacing, margin: WingPlan.margin, fromRight: side == .right, holes: plan.holes[side] ?? [], split: Config.bar,
                    dockEnd: Config.bar && side == .left ? WingPlan.barLeftDockEnd : WingPlan.margin) {
                ForEach(visible, id: \.id) { item in
                    let dark = inkState.dark[item.id] ?? inkState.dark[Ink.key(side)] ?? false
                    (item.flex?(spare) ?? item.view)
                        .modifier(Legibility(dark: dark, mixed: inkState.mixed.contains(item.id)))
                        .environment(\.inkDark, dark)
                        .animation(.smooth(duration: 0.6), value: dark)
                        .modifier(Bump(trigger: item.bump))
                        // A notch alert about this widget: it hops like a Dock
                        // icon asking for attention.
                        .modifier(Hop(trigger: attention.id == item.id ? attention.count : 0))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("wing")) } action: { pointer.frames[item.id] = $0 }
                        .scaleEffect(pointer.scale(at: pointer.frames[item.id]), anchor: .bottom)
                        .transition(.rise)
                        // Last, so the row's layout sees it.
                        .layoutValue(key: CornerItem.self, value: Config.bar && CornerItem.ids.contains(item.id))
                }
            }
            .frame(height: pointer.boxHeight)
            // Dock bar: a line at the apps' left edge, matching the Dock's own
            // separator on their right, so the apps read as the middle.
            .overlay(alignment: .trailing) {
                if Config.bar && side == .left {
                    Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: pointer.boxHeight * 0.72)
                        .padding(.trailing, WingPlan.barLineInset)
                }
            }
            // Page dots at the screen-corner end when a side has more pages.
            .overlay(alignment: side == .left ? .leading : .trailing) {
                if pages.count > 1 && !hidden {
                    VStack(spacing: 4) {
                        ForEach(0..<pages.count, id: \.self) { i in
                            Circle().fill(ink(i == pageIndex ? 0.85 : 0.3)).frame(width: 4, height: 4)
                        }
                    }
                    .padding(.horizontal, 7)
                    .modifier(Legibility(dark: inkState.dark[Ink.key(side)] ?? false))
                    .environment(\.inkDark, inkState.dark[Ink.key(side)] ?? false)
                    .transition(.opacity)
                }
            }
            .foregroundStyle(ink(0.88))
            // Quieter than the Dock at rest, brighter while the pointer is there.
            // Inside the Dock widgets are as bright as the app icons.
            .opacity(Config.bar ? 1 : pointer.x != nil ? 0.9 : 0.7)
            .environment(\.ambient, presence.visible && !hidden)
            .animation(.spring(duration: 0.55, bounce: 0.18), value: visible.map(\.id))
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.8), value: pointer.x)
            .animation(.smooth(duration: 0.3), value: pointer.x != nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: side == .left ? .leading : .trailing, vertical: .bottom))
        // Invisible copies, only to learn each widget's natural width; in the
        // background so they never affect the layout.
        .background(alignment: .bottomLeading) {
            ZStack {
                ForEach(shown, id: \.id) { item in
                    item.widest.fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { plan.measured(item.id, $0) }
                    if let small = item.compact {
                        small.fixedSize()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { plan.measured(item.id + "~compact", $0) }
                    }
                }
            }
            .frame(height: pointer.boxHeight)
            .environment(\.ambient, false)
            .hidden()
        }
        .coordinateSpace(.named("wing"))
        // SwiftUI subscribes again on every redraw and gets the current value
        // each time: only a real change may hop (else it redraws forever).
        .onReceive(Notch.shared.$pointsAt) { id in
            guard Config.bar, id != lastPointsAt else { return }
            lastPointsAt = id
            if let id { attention = (id, attention.count + 1) }
        }
        // Playing again moves music to the main page; follow it there.
        .onChange(of: music.isPlaying) { _, playing in
            guard playing, plan.side(of: "music") == side, (plan.page[side] ?? 0) != 0 else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.15)) { plan.page[side] = 0 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            withAnimation(.spring(duration: 0.5, bounce: 0.15)) { prefsVersion += 1 }
        }
    }
}

/// A short springy hop whenever `trigger` changes: something new arrived.
private struct Bump: ViewModifier {
    let trigger: AnyHashable

    func body(content: Content) -> some View {
        let grow = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1.0 : 1.09
        return content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, scale in
            view.scaleEffect(scale, anchor: .bottom)
        } keyframes: { _ in
            SpringKeyframe(grow, duration: 0.16, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.45, spring: .bouncy)
        }
    }
}

/// The Dock's attention bounce: two hops, the second smaller. None with
/// Reduce Motion on.
private struct Hop: ViewModifier {
    let trigger: Int

    func body(content: Content) -> some View {
        let height: CGFloat = trigger == 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 10
        return content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, y in
            view.offset(y: y)
        } keyframes: { _ in
            SpringKeyframe(-height, duration: 0.2, spring: .snappy)
            SpringKeyframe(0, duration: 0.28, spring: .smooth)
            SpringKeyframe(-height / 2, duration: 0.16, spring: .snappy)
            SpringKeyframe(0, duration: 0.3, spring: .bouncy)
        }
    }
}

/// Quiet readings (weather, the Mac, batteries) that sit in the screen
/// corner with the Dock bar; everything else sits by the apps.
struct CornerItem: LayoutValueKey {
    static let defaultValue = false
    static let ids: Set<String> = ["weather", "mac", "batteries"]
}

/// A wing's row of widgets, packed from its screen-corner end with `margin`
/// and `spacing`, vertically centred. With `split` (Dock bar) corner items
/// pack from the corner and the rest from the Dock end, leaving the gap in
/// between; when they don't both fit, everything packs from the corner. A
/// widget that would cover a hole (an app dragged in among the Dock bar's
/// spacers) moves past it.
struct WingRow: Layout {
    var spacing: CGFloat
    var margin: CGFloat
    var fromRight: Bool
    var holes: [ClosedRange<CGFloat>]
    var split = false
    /// Gap kept at the Dock end by the group packed there.
    var dockEnd: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.reduce(0) { $0 + $1.width } + CGFloat(max(sizes.count - 1, 0)) * spacing + margin
        return CGSize(width: proposal.width ?? natural, height: proposal.height ?? sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let all = Array(subviews.indices)
        let corner = all.filter { subviews[$0][CornerItem.self] }
        let rest = all.filter { !subviews[$0][CornerItem.self] }
        let total = sizes.reduce(0) { $0 + $1.width } + CGFloat(max(sizes.count - 1, 0)) * spacing + margin + dockEnd
        let near = bounds.width - margin
        if split && !rest.isEmpty && total <= bounds.width {
            // Corner group from the corner, the rest from the Dock end.
            if fromRight { pack(corner, leftFrom: near, sizes, subviews, bounds); pack(rest, rightFrom: dockEnd, sizes, subviews, bounds) }
            else { pack(corner, rightFrom: margin, sizes, subviews, bounds); pack(rest, leftFrom: bounds.width - dockEnd, sizes, subviews, bounds) }
        } else if fromRight {
            pack(all, leftFrom: near, sizes, subviews, bounds)
        } else {
            pack(all, rightFrom: margin, sizes, subviews, bounds)
        }
    }

    /// Places `indices` (in screen order) leftwards, the last one's right edge at `x`.
    private func pack(_ indices: [Int], leftFrom start: CGFloat, _ sizes: [CGSize], _ subviews: Subviews, _ bounds: CGRect) {
        var x = start
        for i in indices.reversed() {
            let w = sizes[i].width
            if let hole = holes.first(where: { x - w < $0.upperBound + spacing / 2 && x > $0.lowerBound - spacing / 2 }) { x = hole.lowerBound - spacing }
            subviews[i].place(at: CGPoint(x: bounds.minX + x - w, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(sizes[i]))
            x -= w + spacing
        }
    }

    /// Places `indices` (in screen order) rightwards, the first one's left edge at `x`.
    private func pack(_ indices: [Int], rightFrom start: CGFloat, _ sizes: [CGSize], _ subviews: Subviews, _ bounds: CGRect) {
        var x = start
        for i in indices {
            let w = sizes[i].width
            if let hole = holes.first(where: { x < $0.upperBound + spacing / 2 && x + w > $0.lowerBound - spacing / 2 }) { x = hole.upperBound + spacing }
            subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(sizes[i]))
            x += w + spacing
        }
    }
}
