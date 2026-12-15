import AVFoundation
import Accelerate

public enum Compression: String, CaseIterable, Sendable {
    case low = "Low", medium = "Medium", high = "High"

    var maxSide: Int { switch self { case .low: 1280; case .medium: 960; case .high: 640 } }
    var colorBits: Int { switch self { case .low: 8; case .medium: 7; case .high: 6 } }
    var tolerance: Int { switch self { case .low: 2; case .medium: 6; case .high: 12 } }
}

public struct GifSettings: Equatable, Sendable {
    public var start: Double, end: Double
    public var fps: Int
    public var compression: Compression
    public init(start: Double, end: Double, fps: Int = 15, compression: Compression = .medium) {
        self.start = start; self.end = end; self.fps = fps; self.compression = compression
    }
}

public struct Gif: Sendable {
    public let data: Data
    public let width: Int, height: Int
}

public enum GifExport {
    public static func make(from recording: Recording, settings: GifSettings) async throws -> Gif {
        let compression = settings.compression
        let scale = min(1, Double(compression.maxSide) / Double(max(recording.width, recording.height)))
        let width = max(1, Int((Double(recording.width) * scale).rounded()))
        let height = max(1, Int((Double(recording.height) * scale).rounded()))
        let count = max(1, Int(((settings.end - settings.start) * Double(settings.fps)).rounded()))
        let times = (0..<count).map { settings.start + Double($0) / Double(settings.fps) }

        // First pass picks the colours from a sample of frames, second pass encodes.
        var histogram = Histogram()
        let step = max(1, count / 20)
        let sample = stride(from: 0, to: count, by: step).map { times[$0] }
        try await forEachFrame(of: recording, at: sample, width: width, height: height) { _, pixels in
            histogram.add(pixels)
        }
        var encoder = GIFEncoder(width: width, height: height, histogram: histogram,
                                 colorBits: compression.colorBits, tolerance: compression.tolerance)
        // GIF time is in 1/100 s, so spread the rounding to keep the real speed.
        func tick(_ i: Int) -> Int { Int((Double(i) * 100 / Double(settings.fps)).rounded()) }
        try await forEachFrame(of: recording, at: times, width: width, height: height) { i, pixels in
            encoder.add(pixels, delay: tick(i + 1) - tick(i))
        }
        return Gif(data: encoder.finish(), width: width, height: height)
    }

    /// Calls `body` once per requested time (ascending) with the frame on screen at that moment.
    private static func forEachFrame(of recording: Recording, at times: [Double], width: Int, height: Int,
                                     _ body: (Int, UnsafeBufferPointer<UInt8>) -> Void) async throws {
        let asset = AVURLAsset(url: recording.url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw GifError("The recording can't be read.")
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? GifError("The recording can't be read.") }
        defer { reader.cancelReading() }

        func nextFrame() -> (buffer: CVPixelBuffer, time: Double)? {
            while let sample = output.copyNextSampleBuffer() {
                if let buffer = CMSampleBufferGetImageBuffer(sample) {
                    return (buffer, CMSampleBufferGetPresentationTimeStamp(sample).seconds)
                }
            }
            return nil
        }

        guard var current = nextFrame() else { throw reader.error ?? GifError("The recording is empty.") }
        var upcoming = nextFrame()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var needsScaling = true
        for (i, time) in times.enumerated() {
            try Task.checkCancellation()
            while let next = upcoming, next.time <= time + 0.001 {
                current = next
                upcoming = nextFrame()
                needsScaling = true
            }
            if needsScaling {
                try scale(current.buffer, into: &pixels, width: width, height: height)
                needsScaling = false
            }
            pixels.withUnsafeBufferPointer { body(i, $0) }
        }
        if reader.status == .failed { throw reader.error ?? GifError("The recording can't be read.") }
    }

    private static func scale(_ buffer: CVPixelBuffer, into pixels: inout [UInt8], width: Int, height: Int) throws {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        var source = vImage_Buffer(data: CVPixelBufferGetBaseAddress(buffer),
                                   height: vImagePixelCount(CVPixelBufferGetHeight(buffer)),
                                   width: vImagePixelCount(CVPixelBufferGetWidth(buffer)),
                                   rowBytes: CVPixelBufferGetBytesPerRow(buffer))
        let error = pixels.withUnsafeMutableBytes { raw -> vImage_Error in
            var target = vImage_Buffer(data: raw.baseAddress, height: vImagePixelCount(height),
                                       width: vImagePixelCount(width), rowBytes: width * 4)
            return vImageScale_ARGB8888(&source, &target, nil, vImage_Flags(kvImageHighQualityResampling))
        }
        guard error == kvImageNoError else { throw GifError("Couldn't resize the recording.") }
    }
}
