<div align="center">
  <img src="art/AppIcon.png" alt="DockWings" width="128">
  <h1>DockWings</h1>
  <p>Quiet widgets inside the macOS Dock.</p>

  <p>
    <img src="https://img.shields.io/github/v/release/bonkedbythonk/dockwings?style=flat-square&label=latest" alt="Latest release">
    <img src="https://img.shields.io/badge/macOS-26%2B-lightgrey?style=flat-square" alt="macOS 26 or later">
    <img src="https://img.shields.io/badge/license-GPLv3-blue?style=flat-square" alt="License">
  </p>
</div>

<img src="docs/screenshots/demo-b.png" alt="DockWings in the Dock: file shelf, music, latest screenshot, clipboard">

DockWings puts small widgets ("wings") in the empty space on either side of your Dock: just text and icons, which turn dark on bright wallpapers. You pick which ones you want, and each takes space only when it has something to show.

## Install

You need a Mac with Apple silicon and macOS 26 or later. Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/bonkedbythonk/dockwings/main/Scripts/install.sh | bash
```

Run the same line again to update.

<details>
<summary>Installing by hand</summary>

Download `DockWings.zip` from [Releases](https://github.com/bonkedbythonk/dockwings/releases) and move DockWings to Applications. It isn't notarized, so macOS blocks the first launch: open it once, then go to System Settings > Privacy & Security and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/DockWings.app`.

</details>

DockWings isn't signed with a developer certificate, so macOS may ask for Accessibility and Screen Recording again after an update. Turn DockWings off and on in System Settings, Privacy & Security if a widget stops working after one.

## First launch

<img src="docs/screenshots/setup.png" alt="Setup: choosing widgets" width="420">

Setup asks which widgets you want, and only the permissions those need. Nothing on your Mac changes until you finish it. Open DockWings again from Spotlight or Finder to get to Settings.

DockWings pads the Dock edge to edge with blank spacer tiles and puts the widgets inside it, restarting the Dock when the number of tiles changes. If you'd rather keep a normal Dock with the widgets beside it, run `defaults write local.dockwings Bar -bool NO`, restart DockWings, and drag the blank tiles out of the Dock.

## Widgets

- **Music**: now playing from Music or Spotify, with controls, in the notch or the Dock. Swipe sideways to seek or skip.
- **Weather**, **Reminders** (what's due; the drawer lists all and adds new ones), **batteries** (Mac, AirPods and more).
- **Latest screenshot or download**, **clipboard history**, a **file shelf** you drop files on.
- **Mac health**: shows only when something is wrong: an app using too much CPU or memory or not responding, low disk space, a hot Mac, a dev server left running, or (if you pick a folder) work not committed for a day.
- **Microphone and camera**: which app is using them.
- **Notch**: on Macs with one, alerts grow out of it: the playing track, AirPods and power changes, downloads, and volume and brightness in place of the system overlay. Each can be turned off.
- **Buddy**: an optional Shimeji character that walks along the Dock. Find characters in Settings, or import a zip, rar, 7z or folder. Ctrl+Option+B shows or hides them.

Swipe up or down on a wing for more pages when there isn't room for everything.

## Integrations

All off unless you pick them.

- **Claude Code**: which sessions are working, waiting for you or done; allow or deny from the notch. Adds hooks to `~/.claude/settings.json`.
- **WaniKani**: reviews and lessons, done right in the drawer. Needs your own API token.
- **Finished commands**: long terminal commands. Needs one line in `~/.zshrc`, copied from setup.
- **[Tide](https://github.com/bonkedbythonk/tide)**: if it's your player, the music drawer adds search, lyrics and the queue.

## Uninstall

1. In Settings, switch off Claude Code (removes its hooks) and Open at login, then close Settings.
2. Open Settings again and quit DockWings.
3. Drag the blank spacer tiles out of the Dock.
4. Delete DockWings from Applications. If you added the line to `~/.zshrc`, remove it.

## Disclaimer

Personal project, no support promised. Apple silicon only. Buddy characters are made by their own artists and aren't part of DockWings.

## Building

```bash
./build.sh            # build/DockWings.app
./build.sh --install  # also replaces /Applications/DockWings.app and restarts it
```

`defaults write local.dockwings Demo a` (or `b`, `cycle`) fills every widget with made-up data, which is where the screenshots above come from; `defaults delete local.dockwings Demo` turns it off.

Copyright (C) 2026 Thomas. Licensed under [GPLv3](LICENSE).
