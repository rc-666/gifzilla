import AVFoundation

/// A finished screen recording in a temporary file.
public struct Recording: Sendable {
    public let url: URL
    public let width: Int, height: Int
    public let duration: Double

    public init(url: URL, width: Int, height: Int, duration: Double) {
        self.url = url; self.width = width; self.height = height; self.duration = duration
    }
}

public struct GifError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

/// Saves captured frames as ProRes, so still areas stay identical from frame to frame.
public final class FrameWriter {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let width: Int, height: Int
    private var start: CMTime?
    private var last = CMTime.invalid

    public init(url: URL, width: Int, height: Int) throws {
        self.width = width
        self.height = height
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.proRes422,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            // Screen frames are sRGB. Saying so keeps colours the same on the way out.
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? GifError("Couldn't start recording.") }
    }

    public var hasFrames: Bool { start != nil }

    public func append(_ buffer: CVPixelBuffer, at time: CMTime) {
        if let start, time <= last || time < start { return }
        guard input.isReadyForMoreMediaData else { return }
        if start == nil {
            writer.startSession(atSourceTime: time)
            start = time
        }
        if adaptor.append(buffer, withPresentationTime: time) { last = time }
    }

    public func finish(at end: CMTime) async throws -> Recording {
        guard let start else {
            writer.cancelWriting()
            throw GifError("Nothing was recorded. Try again.")
        }
        let end = max(end, last + CMTime(value: 1, timescale: 30))
        input.markAsFinished()
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? GifError("Couldn't save the recording.") }
        return Recording(url: writer.outputURL, width: width, height: height, duration: (end - start).seconds)
    }
}
