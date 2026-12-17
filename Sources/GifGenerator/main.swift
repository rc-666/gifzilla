import AppKit
import AVFoundation
import GifCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()

        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Gifzilla"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingView(rootView: RootView(model: model))
        host.sizingOptions = []
        window.contentView = host

        model.hideWindow = { [weak self] in self?.window.orderOut(nil) }
        model.showWindow = { [weak self] in self?.show() }
        model.onChange = { [weak self] in self?.fitWindow() }
        fitWindow()
        window.center()
        show()
        openFromCommandLine()
    }

    private func show() {
        NSApp.unhide(nil)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // When the recording stops by itself, macOS may keep the other app active. Show the editor on top anyway.
        window.orderFrontRegardless()
    }

    private func fitWindow() {
        let size = model.recording == nil ? CGSize(width: 320, height: 240) : CGSize(width: 620, height: 560)
        guard window.contentLayoutRect.width != size.width else { return }
        let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
        window.setContentSize(size)
        window.setFrameOrigin(CGPoint(x: center.x - window.frame.width / 2, y: center.y - window.frame.height / 2))
    }

    /// `--open clip.mov` goes straight to the editor, for checking it without recording.
    private func openFromCommandLine() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--open"), i + 1 < args.count else { return }
        _ = Task {
            let source = URL(filePath: args[i + 1])
            let copy = AppModel.tempFolder.appending(path: "opened.mov") // the editor deletes its file when done
            try FileManager.default.createDirectory(at: AppModel.tempFolder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: copy)
            let asset = AVURLAsset(url: copy)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { return }
            let (size, duration) = (try await track.load(.naturalSize), try await asset.load(.duration))
            model.open(Recording(url: copy, width: Int(size.width), height: Int(size.height), duration: duration.seconds))
            fitWindow()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: AppModel.tempFolder)
    }

    private func makeMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Hide Gifzilla", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Gifzilla", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // Needed for typing in the save dialog. Copy is the editor's own button.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let menu = NSMenu()
        for submenu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { NSApplication.shared.run() }
}
