## New

- **The Dock goes edge to edge** with the wings inside it, padded with blank spacer tiles; on a Mac with a notch the playing track and WaniKani move into the notch. This is now the default. `defaults write local.dockwings Bar -bool NO` brings back the wings beside a normal Dock (drag the blank tiles out afterwards).
- **Mac health** now also catches apps not responding (with Force Quit), apps using 6 GB of memory or more, apps that kept the Mac awake while you were away, dev servers left running for hours (with Stop), and recent projects with changes not committed for a day. "Ignore" hides a problem until it changes.
- **Notch**: volume and brightness show in the top band of an open card instead of closing it; swipe down grows the music player, swipe up folds it; music and WaniKani step aside over full-screen apps and come back after.
- **WaniKani**: the drawer grows out of the notch, and the notch shows the current item and progress during reviews and lessons.
- **Buddy**: with an empty right wing, chosen guests step out of the Dock's separator, sit, and go back in when a widget needs the room. Buddies keep their feet on the Dock's bottom line and don't stop on top of each other.
- **Latest**: a new screenshot takes top priority in the wings; once you drag it somewhere, the original goes to the Trash and the widget clears.
- **Music**: clicking the widget opens Spotify or Music itself (the drawer stays Tide's). The Dock widget drops its progress bar; seeking stays in the drawer, the notch and the swipe.
- New app icon.

## Better

- Lower CPU: the screenshot thumbnail is watched by event instead of polled, the Claude mark redraws only when its animation changes, and unchanged Claude session files aren't re-read.
- Wings follow a Dock restart within 0.1 s, keep 12 pt from the Dock's apps, and shrunk widgets grow back as soon as there is room. WaniKani and Claude shrink to their icon when that keeps other widgets on the main page.
- At startup the wings stay hidden until their data is in, then rise in once.

## Fixed

- WaniKani radicals that are only an image now load and draw.
- No volume HUD for AirPods volume swipes (macOS shows its own).
- Buddies could look like they floated, or stay lifted after the music paused.
