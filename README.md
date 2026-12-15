# Gifzilla: free GIF maker for Mac

**Record your Mac's screen and save it as an animated GIF. Free, open source, and tiny.**

Gifzilla is a minimal screen-to-GIF recorder for macOS. Press record, drag over any part of the screen, and you get a GIF you can trim, save or paste straight into Slack, GitHub, Notion or an email. There's no account, no watermark, no ads and no upload. Everything happens on your Mac.

[**Download Gifzilla for Mac**](https://github.com/rc-666/gifzilla/releases/latest) · macOS 15 or later · Apple silicon and Intel

<!-- Add a short demo here, e.g. docs/demo.gif made with Gifzilla itself. A README with a GIF at the top gets clicked far more. -->

## Screenshots

One button to record. One window to trim, pick the FPS and compression, and save.

<p align="center">
  <img src="docs/start.png" width="320" alt="Gifzilla start window on a Mac: a single red record button and the text Record up to 15 seconds">
</p>
<p align="center">
  <img src="docs/editor.png" width="574" alt="Gifzilla GIF editor on a Mac with a preview, trim handles, FPS and compression options, and Copy and Save buttons">
</p>

## Why Gifzilla

- **Free and open source.** MIT licensed. No trial, no paid tier, no sign-up.
- **Minimal on purpose.** One window, one red button. Record, trim, save.
- **Native and small.** Written in Swift with Apple's own frameworks. No Electron, no ffmpeg, nothing else to install.
- **Private.** Works offline. Your recordings never leave your Mac.
- **Small GIFs.** Built-in compression keeps files light enough for chat apps, bug reports and docs.
- **Universal app.** Runs on Apple silicon (M1, M2, M3, M4) and Intel Macs.

Great for bug reports, pull requests, product demos, tutorials and quick "here's how you do it" clips.

## Install

1. Download `Gifzilla.dmg` from the [latest release](https://github.com/rc-666/gifzilla/releases/latest).
2. Open it and drag Gifzilla into your Applications folder.
3. Open Gifzilla. It isn't notarized by Apple yet, so the first time macOS will block it. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
4. Press the red button and allow screen recording when macOS asks. Then quit and reopen Gifzilla.

That's it. You only do steps 3 and 4 once.

## How to make a GIF on your Mac

1. Press the red button.
2. Drag to choose an area, or click to record the full screen. Press Esc to cancel.
3. Press **Stop**, or let it run to 15 seconds.
4. Trim the start and end, pick the frame rate (10, 15, 20 or 30 FPS) and the compression.
5. Press **Save**, or **Copy** to paste the GIF anywhere.

| Compression | Longest side | Colours | Good for |
|---|---|---|---|
| Low | 1280 px | 255 | Sharp demos, docs |
| Medium | 960 px | 127 | Most uses |
| High | 640 px | 63 | Chat apps, smallest files |

## FAQ

**Is Gifzilla really free?**
Yes. It's free and open source under the MIT License. No ads, no watermark, no paid version.

**Does it upload my recordings?**
No. Gifzilla has no network code. Recording, converting and saving all happen on your Mac.

**Does it work on Apple silicon and Intel Macs?**
Yes. The download is a universal app for both. It needs macOS 15 (Sequoia) or later.

**Why is the limit 15 seconds?**
GIFs get big fast. 15 seconds covers most demos and bug reports and keeps files small enough to share. If you need longer clips, record a video instead.

**Why does macOS say the app can't be opened?**
Gifzilla isn't notarized by Apple yet. Open it once through **System Settings → Privacy & Security → Open Anyway**, as in the install steps. You can also build it yourself from source (below).

**Can I record video or turn an existing video into a GIF?**
Not in Gifzilla. It does one thing: screen to GIF. For converting videos to GIFs, [Gifski](https://github.com/sindresorhus/Gifski) is excellent. For video recording and more export options, try [Kap](https://github.com/wulkano/Kap).

## Build from source

Needs Xcode.

```bash
git clone https://github.com/rc-666/gifzilla.git
cd gifzilla
./build.sh      # builds build/Gifzilla.app
./package.sh    # builds build/Gifzilla.dmg for Apple silicon and Intel
swift test -c release -Xswiftc -enable-testing   # runs the tests
```

## Contributing

Bug reports and pull requests are welcome. Please keep it minimal: Gifzilla aims to stay a small, single-purpose app.

## License

[MIT](LICENSE). Free to use, change and share.
