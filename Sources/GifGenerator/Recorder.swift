import AppKit
import GifCore
import ScreenCaptureKit

/// Records one area of one display. The app's own windows are left out.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue = DispatchQueue(label: "recorder")
    private var stream: SCStream?
    private var writer: FrameWriter?
    /// Called if macOS ends the capture, for example from the menu bar or when a display is unplugged.
    var onInterrupted: (() -> Void)?

    /// `area` is in points from the display's top left corner.
    func start(display id: CGDirectDisplayID, area: CGRect, saveTo url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw GifError("That display isn't available.")
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])

        let native = CGFloat(filter.pointPixelScale)
        let scale = min(native, 1280 / max(area.width, area.height)) // the largest GIF we make is 1280
        let config = SCStreamConfiguration()
        config.sourceRect = area
        config.width = max(2, Int(area.width * scale) / 2 * 2)
        config.height = max(2, Int(area.height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = true
        config.queueDepth = 6

        writer = try FrameWriter(url: url, width: config.width, height: config.height)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async throws -> Recording {
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        onInterrupted = nil
        try? await stream?.stopCapture() // already stopped if macOS interrupted it
        stream = nil
        let writer = queue.sync { () -> FrameWriter? in defer { self.writer = nil }; return self.writer }
        guard let writer else { throw GifError("Nothing was recorded. Try again.") }
        return try await writer.finish(at: end)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let buffer = sample.imageBuffer,
              let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let status = info.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue else { return }
        writer?.append(buffer, at: sample.presentationTimeStamp)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onInterrupted?() }
    }
}
