import AVFoundation
import GifCore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    let model: AppModel

    var body: some View {
        Group {
            if let recording = model.recording {
                EditorView(recording: recording, model: model).id(recording.url)
            } else {
                StartView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct StartView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Button(action: model.record) {
                Circle().fill(.red).padding(6)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 2))
                    .frame(width: 72, height: 72)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel("Record")

            if model.needsPermission {
                Text("Allow screen recording for Gifzilla, then reopen the app.")
                    .multilineTextAlignment(.center)
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
            } else {
                Text(model.message ?? "Record up to 15 seconds")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
    }
}

struct EditorView: View {
    let recording: Recording
    let model: AppModel

    @State private var settings: GifSettings
    @State private var scrub: Double?
    @State private var still: CGImage?
    @State private var gif: Gif?
    @State private var working = true
    @State private var problem: String?
    @State private var note: String?

    private struct Job: Equatable { var settings: GifSettings; var scrubbing: Bool }

    init(recording: Recording, model: AppModel) {
        self.recording = recording
        self.model = model
        _settings = State(initialValue: GifSettings(start: 0, end: min(recording.duration, AppModel.limit)))
    }

    var body: some View {
        VStack(spacing: 16) {
            preview
            TrimBar(recording: recording, settings: $settings, scrub: $scrub)
            HStack {
                Picker("FPS", selection: $settings.fps) {
                    ForEach([10, 15, 20, 30], id: \.self) { Text("\($0)").tag($0) }
                }
                Spacer()
                Picker("Compression", selection: $settings.compression) {
                    ForEach(Compression.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            .pickerStyle(.segmented)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("New", action: model.record).keyboardShortcut("n")
                Spacer()
                Text(status).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                Spacer()
                Button("Copy", action: copy).keyboardShortcut("c").disabled(!ready)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }
        .padding(20)
        .task(id: Job(settings: settings, scrubbing: scrub != nil)) { await convert() }
        .task(id: scrub) { await loadStill() }
    }

    private var ready: Bool { gif != nil && !working }

    private var status: String {
        if model.needsPermission { return "Allow screen recording in System Settings" }
        if let text = problem ?? note ?? model.message { return text }
        guard let gif, !working else { return "Converting…" }
        let size = ByteCountFormatter.string(fromByteCount: Int64(gif.data.count), countStyle: .file)
        return "\(gif.width) × \(gif.height)  ·  \(String(format: "%.1f", settings.end - settings.start)) s  ·  \(size)"
    }

    private var preview: some View {
        ZStack {
            if scrub != nil, let still {
                Image(decorative: still, scale: 1).resizable().scaledToFit()
            } else if let gif {
                GifView(data: gif.data).opacity(working ? 0.5 : 1)
            } else if problem == nil {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("GIF preview")
    }

    private func convert() async {
        working = true
        guard scrub == nil else { return }
        problem = nil
        note = nil
        do {
            try await Task.sleep(for: .milliseconds(150)) // wait for quick changes to settle
            let result = try await GifExport.make(from: recording, settings: settings)
            try Task.checkCancellation()
            gif = result
            working = false
        } catch {
            // A newer change replaced this one.
            if Task.isCancelled { return }
            problem = error.localizedDescription
        }
    }

    private func loadStill() async {
        guard let scrub else { still = nil; return }
        if let image = await Frames.image(of: recording, at: scrub, maxSide: 1280), !Task.isCancelled { still = image }
    }

    private var fileName: String {
        "Recording \(Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", locale: .init(identifier: "en_US_POSIX"), timeZone: .current, calendar: .init(identifier: .gregorian)))).gif"
    }

    private func copy() {
        guard let gif else { return }
        do {
            // Chat apps paste the file, editors paste the image data.
            let folder = AppModel.copiesFolder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Copies older than a day have long been pasted.
            let old = Date().addingTimeInterval(-86400)
            for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
            where ((try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? old) <= old {
                try? FileManager.default.removeItem(at: file)
            }
            let url = folder.appending(path: fileName)
            try gif.data.write(to: url)
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            item.setData(gif.data, forType: .init(UTType.gif.identifier))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([item])
            flash("Copied")
        } catch { problem = error.localizedDescription }
    }

    private func save() {
        guard let gif else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = fileName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try gif.data.write(to: url, options: .atomic)
            flash("Saved")
        } catch { problem = error.localizedDescription }
    }

    private func flash(_ text: String) {
        note = text
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if note == text { note = nil }
        }
    }
}

struct GifView: NSViewRepresentable {
    let data: Data

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var data: Data? }

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            view.setContentCompressionResistancePriority(.init(1), for: axis)
            view.setContentHuggingPriority(.init(1), for: axis)
        }
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        guard context.coordinator.data != data else { return }
        context.coordinator.data = data
        view.image = NSImage(data: data)
    }
}

enum Frames {
    static func image(of recording: Recording, at time: Double, maxSide: CGFloat) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: recording.url))
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: min(time, recording.duration - 0.04), preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }
}

struct TrimBar: View {
    let recording: Recording
    @Binding var settings: GifSettings
    @Binding var scrub: Double?
    @State private var thumbnails: [CGImage] = []

    private let handle: CGFloat = 12
    private let shortest = 0.2
    private var length: Double { min(recording.duration, AppModel.limit) }

    var body: some View {
        GeometryReader { geo in
            let track = geo.size.width - handle * 2
            let left = settings.start / length * track
            let right = settings.end / length * track
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(thumbnails.indices, id: \.self) { i in
                        Image(decorative: thumbnails[i], scale: 1).resizable().scaledToFill()
                            .frame(width: track / CGFloat(thumbnails.count), height: geo.size.height).clipped()
                    }
                }
                .frame(width: track, height: geo.size.height, alignment: .leading)
                .background(.quaternary)
                .overlay(alignment: .leading) { shade.frame(width: left) }
                .overlay(alignment: .trailing) { shade.frame(width: track - right) }
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .offset(x: handle)

                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2)
                    .frame(width: right - left + handle * 2)
                    .offset(x: left)
                    .allowsHitTesting(false)

                grip("Trim start", value: settings.start, x: left) { x in setStart(x / track * length) }
                grip("Trim end", value: settings.end, x: right + handle) { x in setEnd((x - handle) / track * length) }
            }
            .coordinateSpace(.named("trim"))
        }
        .frame(height: 44)
        .task {
            for i in 0..<10 {
                if let image = await Frames.image(of: recording, at: length * (Double(i) + 0.5) / 10, maxSide: 160) {
                    thumbnails.append(image)
                }
            }
        }
    }

    private var shade: some View { Rectangle().fill(.background.opacity(0.75)) }

    private func setStart(_ t: Double) { settings.start = max(0, min(t, settings.end - shortest)) }
    private func setEnd(_ t: Double) { settings.end = min(length, max(t, settings.start + shortest)) }

    private func grip(_ label: String, value: Double, x: CGFloat, move: @escaping (CGFloat) -> Void) -> some View {
        let isStart = label == "Trim start"
        return UnevenRoundedRectangle(topLeadingRadius: isStart ? 6 : 0, bottomLeadingRadius: isStart ? 6 : 0,
                                      bottomTrailingRadius: isStart ? 0 : 6, topTrailingRadius: isStart ? 0 : 6)
            .fill(Color.accentColor)
            .overlay(Capsule().fill(.white).frame(width: 2, height: 14))
            .frame(width: handle)
            .contentShape(Rectangle().inset(by: -5))
            .offset(x: x)
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trim"))
                .onChanged { drag in
                    move(drag.location.x - handle / 2)
                    scrub = isStart ? settings.start : settings.end
                }
                .onEnded { _ in scrub = nil })
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(String(format: "%.1f seconds", value))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.1 : -0.1
                if isStart { setStart(value + step) } else { setEnd(value + step) }
            }
    }
}
