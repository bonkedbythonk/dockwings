// Live tiles in the live dock (LiveDock.swift): a dock app with something live widens into a tile, and live
// things without an app get a tile of their own. Each tile observes only its own model, so a change redraws
// that tile alone, and its text column has a fixed width, so the dock only changes width when a tile comes
// or goes. Music: the playing app's icon becomes the cover, song, artist and bars; under the pointer it grows
// with progress and controls; a click opens the music drawer. Claude: its own tile (animated mark, what it
// is doing, the project, a count badge) after the Claude app, or after the last kept app.
import SwiftUI

@MainActor
struct DockModels {
    let music: Music
    let claude: ClaudeStatus
}

extension Music {
    /// The playing app's bundle id, so the live dock knows which icon becomes the music tile.
    var playerBundleID: String? {
        switch player {
        case "Tide": "local.music-sample"
        case "Music": "com.apple.Music"
        case "Spotify": "com.spotify.client"
        default: nil
        }
    }
}

private func widgetOn(_ id: String) -> Bool { !UserDefaults.standard.bool(forKey: WidgetPrefs.key(id)) }

/// A dock app that can play music: the music tile while it plays, its plain icon otherwise.
struct PlayerSlot: View {
    let entry: DockEntry
    @ObservedObject var dock: LiveDock
    @ObservedObject var pointer: WingPointer
    @ObservedObject var music: Music
    let tile: CGFloat

    static let players: Set<String> = ["local.music-sample", "com.apple.Music", "com.spotify.client"]

    var body: some View {
        if widgetOn("music"), !music.title.isEmpty, !music.idle, music.playerBundleID == entry.bundleID {
            MusicTile(entry: entry, dock: dock, pointer: pointer, music: music, tile: tile)
        } else {
            DockIcon(entry: entry, dock: dock, pointer: pointer, tile: tile)
        }
    }
}

private struct MusicTile: View {
    let entry: DockEntry
    @ObservedObject var dock: LiveDock
    @ObservedObject var pointer: WingPointer
    @ObservedObject var music: Music
    let tile: CGFloat

    var body: some View {
        let frame = pointer.frames["music"]
        let pointed = pointer.x.map { x in frame.map { $0.minX...$0.maxX ~= x } ?? false } ?? false
        let cover = pointed ? round(tile * 1.6) : tile
        VStack(spacing: 3) {
            HStack(spacing: 10) {
                Button { Drawers.shared.toggle("music") } label: {
                    Image(nsImage: music.art ?? dock.icon(for: entry)).resizable().interpolation(.high).scaledToFill()
                        .frame(width: cover, height: cover)
                        .clipShape(RoundedRectangle(cornerRadius: cover * 0.22, style: .continuous))
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(music.artist).font(.system(size: 11)).opacity(0.75).lineLimit(1)
                    if pointed {
                        // Once a second, and only while the pointer is on the tile.
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Capsule().fill(.white.opacity(0.25)).frame(height: 3)
                                .overlay(alignment: .leading) {
                                    GeometryReader { g in
                                        Capsule().fill(.white).frame(width: g.size.width * music.progress(at: context.date), height: 3)
                                    }
                                }
                        }
                        .padding(.top, 3)
                        HStack(spacing: 4) {
                            control("backward.fill", "Previous") { music.previous() }
                            control(music.isPlaying ? "pause.fill" : "play.fill", music.isPlaying ? "Pause" : "Play") { music.playPause() }
                            control("forward.fill", "Next") { music.next() }
                        }
                    }
                }
                .frame(width: 160, alignment: .leading)
                EqualizerBars(playing: music.isPlaying, live: music.live)
                    .padding(.trailing, 14)
            }
            .foregroundStyle(.white)
            .background(RoundedRectangle(cornerRadius: cover * 0.24, style: .continuous).fill(.black.opacity(pointed ? 0.36 : 0.28)))
            Circle().fill(.white.opacity(0.85)).frame(width: 4, height: 4)
        }
        .background(GeometryReader { g in
            Color.clear.preference(key: IconFrames.self, value: ["music": g.frame(in: .global)])
        })
        .animation(.spring(duration: 0.3, bounce: 0.15), value: pointed)
    }

    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 34, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Claude Code's own tile, while there are sessions.
struct ClaudeTile: View {
    @ObservedObject var claude: ClaudeStatus
    let tile: CGFloat

    var body: some View {
        if widgetOn("claude"), let (id, session) = claude.focus {
            VStack(spacing: 3) {
                Button {
                    // Waiting for you: straight to that chat. Otherwise the drawer.
                    if session.state == .waiting { claude.open(session: id) } else { Drawers.shared.toggle("claude") }
                } label: {
                    HStack(spacing: 8) {
                        ZStack(alignment: .topTrailing) {
                            ClaudeMark(state: session.state, activity: session.activity, seed: id)
                                .frame(width: tile, height: tile)
                            if claude.sessions.count > 1 {
                                Text("\(claude.sessions.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                                    .frame(minWidth: 18, minHeight: 18).background(Capsule().fill(.white))
                                    .offset(x: 4, y: -4)
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(text(session)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(session.project).font(.system(size: 11)).opacity(0.75).lineLimit(1)
                        }
                        .frame(width: 160, alignment: .leading)
                        .padding(.trailing, 12)
                    }
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: tile * 0.24, style: .continuous).fill(.black.opacity(0.28)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Color.clear.frame(width: 4, height: 4)
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: IconFrames.self, value: ["claude": g.frame(in: .global)])
            })
        }
    }

    private func text(_ s: ClaudeStatus.Session) -> String {
        switch s.state {
        case .waiting: "Needs your answer"
        case .done: "Done"
        case .working: s.activity.isEmpty ? "Working" : s.activity
        }
    }
}
