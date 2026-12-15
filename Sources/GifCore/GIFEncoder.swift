import Foundation

/// Writes a looping GIF. Each frame stores only the area that changed since the last one.
struct GIFEncoder {
    let width: Int, height: Int
    private let palette: Palette
    private let tolerance: Int
    private let bits: Int
    private let clearIndex: UInt8
    private var data = Data()
    private var shownIndex: [UInt8]
    private var shownPixels: [UInt8]
    private var frameCount = 0
    private var lastDelay = 0
    private var lastDelayOffset = 0

    /// `colorBits` 2...8. One palette slot is kept for "unchanged".
    /// `tolerance` is how far a channel may drift before a pixel is redrawn.
    init(width: Int, height: Int, histogram: Histogram, colorBits: Int, tolerance: Int) {
        self.width = width
        self.height = height
        self.tolerance = tolerance
        bits = colorBits
        let slots = 1 << colorBits
        palette = Palette(histogram, maxColors: slots - 1)
        clearIndex = UInt8(slots - 1)
        shownIndex = Array(repeating: 0, count: width * height)
        shownPixels = Array(repeating: 0, count: width * height * 4)

        data.append(contentsOf: Array("GIF89a".utf8))
        append16(width)
        append16(height)
        data.append(contentsOf: [0xF0 | UInt8(colorBits - 1), 0, 0])
        for i in 0..<slots {
            let c = i < palette.colors.count ? palette.colors[i] : .zero
            data.append(contentsOf: [UInt8(c.x), UInt8(c.y), UInt8(c.z)])
        }
        data.append(contentsOf: [0x21, 0xFF, 11])
        data.append(contentsOf: Array("NETSCAPE2.0".utf8))
        data.append(contentsOf: [3, 1, 0, 0, 0])
    }

    /// `pixels` is tightly packed BGRA, `delay` is in hundredths of a second.
    mutating func add(_ pixels: UnsafeBufferPointer<UInt8>, delay: Int) {
        precondition(pixels.count == width * height * 4)
        let first = frameCount == 0
        var output = [UInt8](repeating: clearIndex, count: width * height)
        var minX = width, maxX = -1, minY = height, maxY = -1

        palette.lookup.withUnsafeBufferPointer { lookup in
        shownIndex.withUnsafeMutableBufferPointer { shownIndex in
        shownPixels.withUnsafeMutableBufferPointer { shown in
        output.withUnsafeMutableBufferPointer { output in
            for y in 0..<height {
                for x in 0..<width {
                    let p = y * width + x, i = p * 4
                    let b = pixels[i], g = pixels[i + 1], r = pixels[i + 2]
                    if !first,
                       abs(Int(b) - Int(shown[i])) <= tolerance,
                       abs(Int(g) - Int(shown[i + 1])) <= tolerance,
                       abs(Int(r) - Int(shown[i + 2])) <= tolerance { continue }
                    shown[i] = b; shown[i + 1] = g; shown[i + 2] = r
                    let index = lookup[Histogram.key(r, g, b)]
                    if !first, index == shownIndex[p] { continue }
                    shownIndex[p] = index
                    output[p] = index
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }}}}

        frameCount += 1
        if maxX < 0 {
            // Nothing moved: hold the previous frame for longer.
            lastDelay = min(lastDelay + delay, 65535)
            data[lastDelayOffset] = UInt8(lastDelay & 255)
            data[lastDelayOffset + 1] = UInt8(lastDelay >> 8)
            return
        }

        data.append(contentsOf: [0x21, 0xF9, 4, 0b0000_0101]) // keep previous frame, use transparency
        lastDelay = delay
        lastDelayOffset = data.count
        append16(delay)
        data.append(contentsOf: [clearIndex, 0])

        let w = maxX - minX + 1, h = maxY - minY + 1
        data.append(0x2C)
        append16(minX); append16(minY); append16(w); append16(h)
        data.append(0)
        var crop = [UInt8]()
        crop.reserveCapacity(w * h)
        for y in minY...maxY { crop += output[(y * width + minX)..<(y * width + maxX + 1)] }
        LZW.encode(crop, bits: bits, into: &data)
    }

    mutating func finish() -> Data {
        data.append(0x3B)
        return data
    }

    private mutating func append16(_ v: Int) {
        data.append(UInt8(v & 255))
        data.append(UInt8(v >> 8 & 255))
    }
}

enum LZW {
    static func encode(_ input: [UInt8], bits: Int, into data: inout Data) {
        let clear = 1 << bits, end = clear + 1
        let mask = 8191
        var keys = [Int32](repeating: -1, count: mask + 1)
        var codes = [UInt16](repeating: 0, count: mask + 1)
        var next = end + 1, size = bits + 1
        var buffer = 0, filled = 0
        var out = [UInt8]()

        func emit(_ code: Int) {
            buffer |= code << filled
            filled += size
            while filled >= 8 {
                out.append(UInt8(buffer & 255))
                buffer >>= 8
                filled -= 8
            }
        }

        emit(clear)
        var prefix = Int(input[0])
        for value in input.dropFirst() {
            let key = Int32(prefix << 8 | Int(value))
            var slot = (prefix << 4 ^ Int(value) &* 31) & mask
            while keys[slot] != -1, keys[slot] != key { slot = (slot + 1) & mask }
            if keys[slot] == key { prefix = Int(codes[slot]); continue }
            emit(prefix)
            if next < 4096 {
                keys[slot] = key
                codes[slot] = UInt16(next)
                if next == 1 << size { size += 1 }
                next += 1
            } else {
                emit(clear)
                for i in keys.indices { keys[i] = -1 }
                next = end + 1
                size = bits + 1
            }
            prefix = Int(value)
        }
        emit(prefix)
        // The decoder adds one more entry after that code, which can widen the last one.
        if next == 1 << size, size < 12 { size += 1 }
        emit(end)
        if filled > 0 { out.append(UInt8(buffer & 255)) }

        data.append(UInt8(bits))
        var i = 0
        while i < out.count {
            let n = min(255, out.count - i)
            data.append(UInt8(n))
            data.append(contentsOf: out[i..<(i + n)])
            i += n
        }
        data.append(0)
    }
}
