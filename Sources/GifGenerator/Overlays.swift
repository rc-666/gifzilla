import AppKit
import SwiftUI

/// A see-through panel that stays on screen while the app itself is hidden.
final class OverlayPanel: NSPanel {
    private let takesKeys: Bool

    /// `activatesApp`: clicking it brings Gifzilla to the front. macOS lets an app come to the front
    /// only after a click like that, so the editor opens on top when Stop is pressed.
    init(frame: CGRect, level: NSWindow.Level, takesKeys: Bool, activatesApp: Bool = false, view: NSView) {
        self.takesKeys = takesKeys
        super.init(contentRect: frame, styleMask: activatesApp ? [.borderless] : [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        self.level = level
        canHide = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = view
        setFrame(frame, display: true)
    }

    override var canBecomeKey: Bool { takesKeys }
}

// MARK: Choosing the area

/// Dims every display and waits for a drag (an area), a click (the full screen) or Esc.
@MainActor final class AreaPicker {
    private var panels: [OverlayPanel] = []

    /// `done` gets the display and the area in points from its top left corner, or nil if cancelled.
    func show(done: @escaping ((screen: NSScreen, area: CGRect)?) -> Void) {
        panels = NSScreen.screens.map { screen in
            let view = AreaView()
            view.onFinish = { [weak self] area in
                self?.close()
                done(area.map { (screen, $0) })
            }
            return OverlayPanel(frame: screen.frame, level: .screenSaver, takesKeys: true, view: view)
        }
        panels.forEach { $0.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        (panels.first { $0.frame.contains(mouse) } ?? panels.first)?.makeKey()
    }

    private func close() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

private final class AreaView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    private var origin: CGPoint?
    private var selection = CGRect.zero

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cancelOperation(_ sender: Any?) { onFinish?(nil) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) } // Esc
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        origin = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let p = convert(event.locationInWindow, from: nil)
        selection = CGRect(x: min(p.x, origin.x), y: min(p.y, origin.y),
                           width: abs(p.x - origin.x), height: abs(p.y - origin.y))
            .intersection(bounds).integral
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard origin != nil else { return }
        origin = nil
        // A click, or a drag too small to mean anything, records the whole screen.
        onFinish?(min(selection.width, selection.height) < 16 ? bounds : selection)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        guard selection.isEmpty else {
            NSColor.clear.setFill()
            selection.fill(using: .copy)
            NSColor.white.setStroke()
            NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
            return
        }
        let text = NSAttributedString(string: "Drag to choose an area, or click for the full screen", attributes: [
            .font: NSFont.systemFont(ofSize: 20, weight: .medium), .foregroundColor: NSColor.white,
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

// MARK: While recording

/// An outline around the area and a small stop button. Neither appears in the GIF.
@MainActor final class RecordingOverlay {
    private var panels: [OverlayPanel] = []

    func show(screen: NSScreen, area: CGRect, limit: Double, stop: @escaping () -> Void) {
        let rect = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY,
                          width: area.width, height: area.height)
        if area.size != screen.frame.size {
            let border = OverlayPanel(frame: rect.insetBy(dx: -3, dy: -3), level: .statusBar, takesKeys: false,
                                      view: NSHostingView(rootView: Rectangle().strokeBorder(.red, lineWidth: 2)))
            border.ignoresMouseEvents = true
            panels.append(border)
        }
        let size = CGSize(width: 108, height: 40)
        let visible = screen.visibleFrame
        let below = rect.minY - size.height - 12
        let origin = CGPoint(
            x: min(max(rect.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8),
            y: below >= visible.minY + 8 ? below : max(rect.minY, visible.minY) + 16)
        panels.append(OverlayPanel(frame: CGRect(origin: origin, size: size), level: .statusBar, takesKeys: false, activatesApp: true,
                                   view: ClickThroughHost(rootView: StopPill(limit: limit, stop: stop))))
        panels.forEach { $0.orderFrontRegardless() }
    }

    func close() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

/// Lets the first click press Stop even though another app is active.
private final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct StopPill: View {
    let limit: Double
    let stop: () -> Void
    @State private var start = Date()

    var body: some View {
        Button(action: stop) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3).fill(.red).frame(width: 13, height: 13)
                TimelineView(.periodic(from: start, by: 0.25)) { context in
                    Text("Stop \(max(0, Int((limit - context.date.timeIntervalSince(start)).rounded(.up))))")
                        .monospacedDigit()
                }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.85), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop recording")
    }
}
