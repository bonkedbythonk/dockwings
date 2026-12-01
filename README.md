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

<img src="docs/screenshots/demo-a.png" alt="DockWings in the Dock: file shelf, CPU warning, Claude Code, latest screenshot, camera and microphone in use">
<img src="docs/screenshots/demo-b.png" alt="DockWings in the Dock: file shelf, music, latest screenshot, clipboard">
<p align="center"><img src="docs/screenshots/notch.png" alt="Notch card: a Claude Code session wants to run swift build" width="350"></p>

## What it does

DockWings stretches the Dock edge to edge and fills it with small widgets ("wings") on either side of your apps: just text and icons, which turn dark on bright wallpapers. On a Mac with a notch, the playing track and alerts live in the notch.

To stretch the Dock, DockWings pads it with blank spacer tiles. If you'd rather keep a normal Dock with the wings in the empty strips beside it, run `defaults write local.dockwings Bar -bool NO`, restart DockWings, and drag the blank tiles out of the Dock.

- **Music**: now playing (in the notch, or the Dock without one) from [Tide](https://github.com/bonkedbythonk/tide), Music or Spotify, with controls. Swipe sideways to seek or skip. With Tide the drawer adds search, lyrics and the queue.
- **Claude Code**: which sessions are working, waiting for you or done.
- **WaniKani**: reviews and lessons waiting, with reviews right in the drawer. Needs your own API token.
- **Reminders**: what's overdue or due today; the drawer has the full list and adds new ones.
- **File shelf**: drop files on it to keep them at hand, drag them out again.
- **Weather, batteries** (Mac, AirPods and more), **clipboard history**, the **latest screenshot or download**, **finished terminal commands**, and which app is using the **microphone or camera**.
- **Mac health**: shows only when something is wrong: an app using too much CPU or memory, an app not responding (Force Quit), low disk space, a hot Mac, a dev server left running (Stop), or recent work not committed for a day.
- **Notch**: on Macs with a notch, alerts grow out of it: the playing track, Claude Code needing you (allow or deny from there), AirPods and power changes, downloads, and the volume and brightness keys in place of the system HUD. Each part can be turned off in Settings.
- **Buddy**: an optional Shimeji character that walks along the Dock. Find characters in Settings, Buddy (search itch.io, or import a zip, rar, 7z or folder). Ctrl+Option+B shows or hides them.

Swipe up or down on a wing for more pages when there isn't room for everything. Only widgets with something to show take space.

## Install

You need macOS 26 or later. Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/bonkedbythonk/dockwings/main/Scripts/install.sh | bash
```

Run the same line again to update.

The first launch walks you through the permissions: Accessibility (to find exactly where the Dock is), Screen Recording (to pick light or dark text from what's behind the wings), Reminders and Location, each optional. It can also add the Claude Code hooks and the terminal hook, and start DockWings at login. Open DockWings again from Spotlight or Finder to get back to Settings.

DockWings isn't signed with a developer certificate, so macOS may ask for Accessibility and Screen Recording again after an update. Turn DockWings off and on in System Settings, Privacy & Security if a widget stops working after one.

<details>
<summary>Installing by hand</summary>

Download `DockWings.zip` from [Releases](https://github.com/bonkedbythonk/dockwings/releases) and move DockWings to Applications. It isn't notarized, so macOS blocks the first launch: open it once, then go to System Settings > Privacy & Security and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/DockWings.app`.

</details>

## Disclaimer

Personal project, no support promised. Built and tested on an Apple silicon Mac; the Intel build is untested. Buddy characters are made by their own artists and aren't part of DockWings.

## Building

```bash
./build.sh            # build/DockWings.app
./build.sh --install  # also replaces /Applications/DockWings.app and restarts it
```

`defaults write local.dockwings Demo a` (or `b`, `cycle`) fills every widget with made-up data, which is where the screenshots above come from; `defaults delete local.dockwings Demo` turns it off.

Copyright (C) 2026 Thomas. Licensed under [GPLv3](LICENSE).
