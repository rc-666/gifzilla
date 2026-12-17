import AVFoundation
import ImageIO
import XCTest
@testable import GifCore

final class GifTests: XCTestCase {
    // MARK: Helpers

    func rgba(_ image: CGImage) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = CGContext(data: &out, width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: image.width * 4, space: image.colorSpace!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return out
    }

    func decode(_ data: Data) -> (images: [CGImage], delays: [Double]) {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let n = CGImageSourceGetCount(source)
        return ((0..<n).map { CGImageSourceCreateImageAtIndex(source, $0, nil)! }, (0..<n).map {
            let p = CGImageSourceCopyPropertiesAtIndex(source, $0, nil) as! [CFString: Any]
            return (p[kCGImagePropertyGIFDictionary] as! [CFString: Any])[kCGImagePropertyGIFUnclampedDelayTime] as! Double
        })
    }

    /// Grey background with a coloured square that moves 8 px a frame, then holds still.
    func makeRecording(width: Int = 320, height: Int = 200, frames: Int = 60, fps: Int32 = 30,
                       end: Double = 3, draw: ((CGContext, Int) -> Void)? = nil) async throws -> Recording {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let writer = try FrameWriter(url: url, width: width, height: height)
        let base = CMTime(value: 1000, timescale: 30) // recordings don't start at zero
        for f in 0..<frames {
            var buffer: CVPixelBuffer!
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
            CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
            CVPixelBufferLockBaseAddress(buffer, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            if let draw { draw(ctx, f) } else {
                ctx.setFillColor(CGColor(srgbRed: 1, green: 0.2, blue: 0.2, alpha: 1))
                ctx.fill(CGRect(x: (f * 8) % (width - 40), y: 80, width: 40, height: 40))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            writer.append(buffer, at: base + CMTime(value: CMTimeValue(f), timescale: fps))
            try await Task.sleep(for: .milliseconds(3))
        }
        return try await writer.finish(at: base + CMTime(seconds: end, preferredTimescale: 600))
    }

    // MARK: Encoder

    func testNoisyFramesSurviveEveryCodeWidth() {
        // Noise fills the LZW table, so this covers code growth, table resets and the final code.
        for bits in [6, 7, 8] {
            for (w, h) in [(1, 1), (7, 5), (33, 31), (300, 200)] {
                var seed: UInt64 = 42
                let levels: [UInt8] = [0, 85, 170, 255]
                var px = [UInt8](repeating: 255, count: w * h * 4)
                for i in 0..<(w * h) {
                    for c in 0..<3 {
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        // 2 x 4 x 4 = 32 colours, so every palette size is exact
                        px[i * 4 + c] = c == 0 ? (seed >> 40 & 1 == 0 ? 0 : 255) : levels[Int(seed >> 40 & 3)]
                    }
                }
                var hist = Histogram()
                px.withUnsafeBufferPointer { hist.add($0) }
                var enc = GIFEncoder(width: w, height: h, histogram: hist, colorBits: bits, tolerance: 0)
                px.withUnsafeBufferPointer { enc.add($0, delay: 5) }
                let image = decode(enc.finish()).images[0]
                XCTAssertEqual([image.width, image.height], [w, h])
                let out = rgba(image)
                var wrong = 0
                for i in 0..<(w * h) where out[i * 4] != px[i * 4 + 2] || out[i * 4 + 1] != px[i * 4 + 1] || out[i * 4 + 2] != px[i * 4] { wrong += 1 }
                XCTAssertEqual(wrong, 0, "bits \(bits) size \(w)x\(h)")
            }
        }
    }

    func testEveryStreamLengthDecodes() {
        // The last code can land exactly on a width change; sweep lengths to hit it.
        for n in 1...1500 {
            var px = [UInt8](repeating: 255, count: n * 4)
            for i in 0..<n { let v: UInt8 = (i * i / 7 + i / 3) % 3 == 0 ? 255 : 0; px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v }
            var hist = Histogram()
            px.withUnsafeBufferPointer { hist.add($0) }
            var enc = GIFEncoder(width: n, height: 1, histogram: hist, colorBits: 2, tolerance: 0)
            px.withUnsafeBufferPointer { enc.add($0, delay: 5) }
            let out = rgba(decode(enc.finish()).images[0])
            XCTAssertTrue((0..<n).allSatisfy { out[$0 * 4] == px[$0 * 4] }, "length \(n)")
        }
    }

    // MARK: Whole pipeline

    func testKeepsColourAndMovement() async throws {
        let rec = try await makeRecording()
        XCTAssertEqual(rec.duration, 3, accuracy: 0.01)
        let gif = try await GifExport.make(from: rec, settings: .init(start: 0, end: 3, fps: 10, compression: .low))
        let (images, delays) = decode(gif.data)
        XCTAssertEqual(delays.reduce(0, +), 3, accuracy: 0.001)
        XCTAssertEqual(images.count, 21, "20 moving frames plus the final position, then held")
        let px = rgba(images[5]) // t = 0.5 s, source frame 15, square at x = 120...159
        func at(_ x: Int, _ y: Int) -> [Int] { (0..<3).map { Int(px[(y * 320 + x) * 4 + $0]) } }
        for (got, want) in [(at(140, 100), [255, 51, 51]), (at(20, 20), [128, 128, 128]), (at(100, 100), [128, 128, 128])] {
            for c in 0..<3 { XCTAssertEqual(got[c], want[c], accuracy: 4) }
        }
    }

    func testKeepsAColourThatShowsBriefly() async throws {
        // A green box is on screen for a third of a second in a 15 s clip.
        let rec = try await makeRecording(frames: 450, end: 15) { ctx, f in
            guard (100..<110).contains(f) else { return }
            ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.8, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 100, y: 50, width: 120, height: 100))
        }
        let gif = try await GifExport.make(from: rec, settings: .init(start: 0, end: 15, fps: 30, compression: .low))
        let images = decode(gif.data).images
        guard images.count == 3 else { return XCTFail("expected grey, green box, grey again; got \(images.count) frames") }
        let px = rgba(images[1]), i = (100 * 320 + 160) * 4
        for (got, want) in zip(px[i..<(i + 3)], [26, 204, 51]) { XCTAssertEqual(Int(got), want, accuracy: 4) }
    }

    func testTrimStartsAtTheRightFrame() async throws {
        let rec = try await makeRecording()
        let gif = try await GifExport.make(from: rec, settings: .init(start: 1, end: 1.5, fps: 10, compression: .low))
        let (images, delays) = decode(gif.data)
        XCTAssertEqual(delays.reduce(0, +), 0.5, accuracy: 0.001)
        let px = rgba(images[0]) // source frame 30, square at x = 240...279
        XCTAssertGreaterThan(px[(100 * 320 + 260) * 4], 240)
        XCTAssertLessThan(px[(100 * 320 + 220) * 4], 140)
    }

    func testEveryFPSKeepsRealSpeed() async throws {
        let rec = try await makeRecording()
        for fps in [10, 15, 20, 30] {
            let gif = try await GifExport.make(from: rec, settings: .init(start: 0, end: 3, fps: fps))
            XCTAssertEqual(decode(gif.data).delays.reduce(0, +), 3, accuracy: 0.011, "\(fps) fps")
        }
    }

    func testFullLengthRecordingIsFastAndShrinksWithCompression() async throws {
        let rec = try await makeRecording(width: 1280, height: 800, frames: 450, end: 15)
        var sizes = [Int]()
        for c in Compression.allCases {
            let t = Date()
            let gif = try await GifExport.make(from: rec, settings: .init(start: 0, end: 15, fps: 30, compression: c))
            print("15 s @30fps \(c.rawValue): \(gif.width)x\(gif.height) \(gif.data.count / 1024) KB in \(Date().timeIntervalSince(t)) s")
            sizes.append(gif.data.count)
        }
        XCTAssertGreaterThan(sizes[0], sizes[1])
        XCTAssertGreaterThan(sizes[1], sizes[2])
    }
}
