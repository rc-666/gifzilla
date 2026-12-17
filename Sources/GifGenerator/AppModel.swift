import AppKit
import GifCore
import Observation

@MainActor @Observable final class AppModel {
    static let limit = 15.0
    /// Each running copy of the app has its own folder, so one copy never deletes another's recording.
    static let tempFolder = FileManager.default.temporaryDirectory
        .appending(path: "Gifzilla-\(ProcessInfo.processInfo.processIdentifier)")
    /// Copied GIFs live apart from the recordings, so a paste still works after the app quits.
    static let copiesFolder = FileManager.default.temporaryDirectory.appending(path: "Gifzilla copies")

    private(set) var recording: Recording?
    private(set) var message: String?
    private(set) var needsPermission = false

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var hideWindow: () -> Void = {}
    @ObservationIgnored var showWindow: () -> Void = {}

    @ObservationIgnored private let picker = AreaPicker()
    @ObservationIgnored private let overlay = RecordingOverlay()
    @ObservationIgnored private var recorder: Recorder?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var stopRequested = false

    func record() {
        guard !busy else { return }
        message = nil
        needsPermission = !CGPreflightScreenCaptureAccess()
        if needsPermission {
            CGRequestScreenCaptureAccess()
            return
        }
        busy = true
        hideWindow()
        picker.show { [weak self] choice in
            guard let self else { return }
            guard let choice else { return self.finish() }
            NSApp.hide(nil) // gives focus back to the app being recorded
            Task { await self.start(choice.screen, choice.area) }
        }
    }

    private func start(_ screen: NSScreen, _ area: CGRect) async {
        let recorder = Recorder()
        self.recorder = recorder
        stopRequested = false
        do {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                throw GifError("That display isn't available.")
            }
            try? FileManager.default.createDirectory(at: Self.tempFolder, withIntermediateDirectories: true)
            overlay.show(screen: screen, area: area, limit: Self.limit) { [weak self] in self?.stop() }
            recorder.onInterrupted = { [weak self] in self?.stop() }
            try await recorder.start(display: id, area: area, saveTo: Self.tempFolder.appending(path: "\(UUID()).mov"))
            if stopRequested { return finishRecording() }
            timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.limit))
                if !Task.isCancelled { self?.stop() }
            }
        } catch {
            self.recorder = nil
            message = error.localizedDescription
            finish()
        }
    }

    private func stop() {
        guard recorder != nil, !stopRequested else { return }
        stopRequested = true
        // While macOS is still starting the capture (for example, asking for permission),
        // start() finishes the recording as soon as it has started.
        if timer != nil { finishRecording() }
    }

    private func finishRecording() {
        guard let recorder else { return }
        self.recorder = nil
        timer?.cancel()
        timer = nil
        overlay.close()
        Task {
            do { open(try await recorder.stop()) } catch { message = error.localizedDescription }
            finish()
        }
    }

    func open(_ new: Recording) {
        if let old = recording { try? FileManager.default.removeItem(at: old.url) }
        recording = new
    }

    private func finish() {
        overlay.close()
        busy = false
        onChange()
        showWindow()
    }
}
