/// Counts colours at 5 bits per channel, then splits them into a small palette.
struct Histogram {
    struct Bin { var n = 0, r = 0, g = 0, b = 0 }
    private(set) var bins = [Bin](repeating: Bin(), count: 32768)

    @inline(__always) static func key(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Int {
        Int(r >> 3) << 10 | Int(g >> 3) << 5 | Int(b >> 3)
    }

    /// `pixels` is tightly packed BGRA.
    mutating func add(_ pixels: UnsafeBufferPointer<UInt8>) {
        bins.withUnsafeMutableBufferPointer { bins in
            var i = 0
            while i + 3 < pixels.count {
                let b = pixels[i], g = pixels[i + 1], r = pixels[i + 2]
                let k = Self.key(r, g, b)
                bins[k].n += 1
                bins[k].r += Int(r)
                bins[k].g += Int(g)
                bins[k].b += Int(b)
                i += 4
            }
        }
    }
}

struct Palette {
    typealias RGB = SIMD3<Float>
    private(set) var colors: [RGB]
    /// Maps a 15-bit colour key to the nearest palette entry.
    private(set) var lookup: [UInt8]

    init(_ histogram: Histogram, maxColors: Int) {
        struct Entry { var color: RGB; var weight: Float }
        struct Box {
            var entries: ArraySlice<Entry>
            var mean = RGB.zero, spread = RGB.zero
            init(_ e: ArraySlice<Entry>) {
                entries = e
                var total: Float = 0
                for x in e { total += x.weight; mean += x.color * x.weight }
                mean /= max(total, 1)
                for x in e { let d = x.color - mean; spread += d * d * x.weight }
            }
        }

        let entries = histogram.bins.filter { $0.n > 0 }.map {
            Entry(color: RGB(Float($0.r), Float($0.g), Float($0.b)) / Float($0.n), weight: Float($0.n))
        }
        var boxes = [Box(entries[...])]
        // Always split the box with the largest total error, at its mean.
        while boxes.count < maxColors,
              let i = boxes.indices.filter({ boxes[$0].entries.count > 1 })
                .max(by: { boxes[$0].spread.sum() < boxes[$1].spread.sum() }) {
            let box = boxes[i]
            let axis = (0..<3).max { box.spread[$0] < box.spread[$1] }!
            let low = box.entries.filter { $0.color[axis] < box.mean[axis] }
            let high = box.entries.filter { $0.color[axis] >= box.mean[axis] }
            if low.isEmpty || high.isEmpty {
                // Rounding put the mean on an edge: split down the middle instead.
                let sorted = box.entries.sorted { $0.color[axis] < $1.color[axis] }
                let mid = sorted.count / 2
                boxes[i] = Box(sorted[..<mid])
                boxes.append(Box(sorted[mid...]))
            } else {
                boxes[i] = Box(low[...])
                boxes.append(Box(high[...]))
            }
        }
        let palette = boxes.map { box in
            RGB(box.mean.x.rounded(), box.mean.y.rounded(), box.mean.z.rounded())
        }
        colors = palette
        lookup = histogram.bins.enumerated().map { key, bin in
            let c = bin.n > 0
                ? RGB(Float(bin.r), Float(bin.g), Float(bin.b)) / Float(bin.n)
                : RGB(Float(key >> 10), Float(key >> 5 & 31), Float(key & 31)) * 8 + 4
            var best = 0, bestDistance = Float.infinity
            for (i, p) in palette.enumerated() {
                let d = p - c
                let distance = (d * d).sum()
                if distance < bestDistance { bestDistance = distance; best = i }
            }
            return UInt8(best)
        }
    }
}
