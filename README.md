# Gifzilla

Records up to 15 seconds of the screen and turns it into a GIF. macOS 15 or later, no other software needed.

## Install

1. Download `Gifzilla.dmg` from Releases, open it and drag Gifzilla into Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time: go to System Settings → Privacy & Security and click Open Anyway.
3. Press the red button, allow screen recording when asked, then quit and reopen the app.

## Use

1. Press the red button, then drag an area or click for the full screen. Esc cancels.
2. Press Stop, or let it run to 15 seconds.
3. Trim, pick FPS and compression, then Save or Copy.

| Compression | Longest side | Colours |
|---|---|---|
| Low | 1280 px | 255 |
| Medium | 960 px | 127 |
| High | 640 px | 63 |

## Build

Needs Xcode. `./build.sh` builds the app into `build/`, `./package.sh` makes the installer. `swift test -c release -Xswiftc -enable-testing` runs the tests.
