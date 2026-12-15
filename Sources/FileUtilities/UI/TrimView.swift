import AVFoundation
import AVKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class TrimModel: ObservableObject {
    enum ClipMode: String, CaseIterable, Identifiable {
        case fast = "Fast (no quality loss)"
        case hevc = "Re-encode HEVC"
        case h264 = "Re-encode H.264"
        var id: Self { self }
    }

    @Published var url: URL?
    @Published var player: AVPlayer?
    @Published var duration = 0.0
    @Published var start = 0.0
    @Published var end = 0.0
    @Published var hasAudio = false
    @Published var clipMode = ClipMode.fast
    @Published var audioFormat = AudioFormat.aac
    @Published var gifFPS = 12.0
    @Published var gifWidth = 480.0
    @Published var speed = 1.0
    @Published var silence = VideoProcessor.SilenceSettings()
    @Published var isWorking = false
    @Published var progress = 0.0
    @Published var status = ""
    @Published var lastOutput: URL?
    private var task: Task<Void, Never>?

    var range: CMTimeRange {
        CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                    end: CMTime(seconds: max(end, start + 0.05), preferredTimescale: 600))
    }

    func load(_ url: URL) {
        Task {
            guard await VideoProcessor.canReadNatively(url) else {
                status = "\(url.lastPathComponent) can't be opened here. Convert it to MP4 first (Convert tab)."
                return
            }
            let asset = AVURLAsset(url: url)
            duration = (try? await asset.load(.duration).seconds) ?? 0
            hasAudio = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
            self.url = url
            start = 0
            end = duration
            player = AVPlayer(url: url)
            status = ""
            lastOutput = nil
        }
    }

    var playhead: Double { player?.currentTime().seconds ?? 0 }

    func seek(_ seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setStartToPlayhead() { start = min(playhead, end - 0.1) }
    func setEndToPlayhead() { end = max(playhead, start + 0.1) }

    func cancel() { task?.cancel() }

    private func run(_ label: String, output: URL, _ work: @escaping @Sendable (@escaping ProgressHandler) async throws -> Void) {
        isWorking = true
        progress = 0
        status = label
        try? FileManager.default.removeItem(at: output)
        task = Task {
            do {
                try await cleaningUp(output) {
                    try await work { value in Task { @MainActor in self.progress = value } }
                }
                lastOutput = output
                let detail = status.hasPrefix("Cut ") ? status + " · " : ""
                status = detail + "Saved \(output.lastPathComponent) (\(formatBytes(output.fileSize)))"
            } catch is CancellationError {
                status = "Cancelled"
            } catch {
                status = "Failed: \(error.localizedDescription)"
            }
            isWorking = false
        }
    }

    private func savePanel(_ suffix: String, ext: String) -> URL? {
        guard let url else { return nil }
        return Panels.save(name: "\(url.baseName) \(suffix).\(ext)", directory: url.deletingLastPathComponent())
    }

    func exportClip() {
        guard let src = url else { return }
        let ext = ["mov", "mp4", "m4v"].contains(src.ext) ? src.ext : "mp4"
        guard let dst = savePanel("clip", ext: ext) else { return }
        let range = range, mode = clipMode
        let fileType = VideoContainer.fileType(forExtension: dst.ext) ?? .mp4
        run("Exporting clip…", output: dst) { progress in
            let asset = AVURLAsset(url: src)
            if mode == .fast, await VideoProcessor.canPassthrough(asset, to: fileType) {
                try await VideoProcessor.export(asset: asset, preset: AVAssetExportPresetPassthrough, to: dst,
                                                fileType: fileType, timeRange: range, progress: progress)
            } else {
                var settings = VideoEncodeSettings()
                settings.codec = mode == .h264 ? .h264 : .hevc
                settings.fileType = fileType
                settings.timeRange = range
                try await VideoProcessor.transcode(src, to: dst, settings: settings, progress: progress)
            }
        }
    }

    func extractAudio() {
        guard let src = url, let dst = savePanel("audio", ext: audioFormat.ext) else { return }
        let settings = AudioSettings(format: audioFormat, bitrateKbps: 192, timeRange: range)
        run("Extracting audio…", output: dst) { progress in
            try await AudioProcessor.convert(src, to: dst, settings: settings, progress: progress)
        }
    }

    func makeGIF() {
        guard let src = url, let dst = savePanel("animation", ext: "gif") else { return }
        let range = range, fps = gifFPS, width = Int(gifWidth)
        run("Creating GIF…", output: dst) { progress in
            try await VideoProcessor.makeGIF(src, to: dst, range: range, fps: fps, maxWidth: width, progress: progress)
        }
    }

    func exportSpeed() {
        guard let src = url else { return }
        let ext = ["mov", "mp4", "m4v"].contains(src.ext) ? src.ext : "mp4"
        guard let dst = savePanel(String(format: "%.2gx", speed), ext: ext) else { return }
        let rate = speed, fileType = VideoContainer.fileType(forExtension: dst.ext) ?? .mp4
        run("Changing speed…", output: dst) { progress in
            try await VideoProcessor.changeSpeed(src, to: dst, rate: rate, fileType: fileType, progress: progress)
        }
    }

    func exportWithoutSilence() {
        guard let src = url else { return }
        let ext = ["mov", "mp4", "m4v"].contains(src.ext) ? src.ext : "mp4"
        guard let dst = savePanel("tightened", ext: ext) else { return }
        let settings = silence, fileType = VideoContainer.fileType(forExtension: dst.ext) ?? .mp4
        run("Looking for silent gaps…", output: dst) { progress in
            let result = try await VideoProcessor.removeSilence(src, to: dst, settings: settings, fileType: fileType, progress: progress)
            await MainActor.run {
                self.status = "Cut \(result.cuts) silent gap\(result.cuts == 1 ? "" : "s"), \(formatDuration(result.removed)) shorter"
            }
        }
    }

    func saveFrame() {
        guard let src = url else { return }
        let time = CMTime(seconds: playhead, preferredTimescale: 600)
        guard let dst = savePanel(String(format: "frame %.2fs", time.seconds), ext: "png") else { return }
        run("Saving frame…", output: dst) { progress in
            let image = try await VideoProcessor.frame(src, at: time)
            let type = UTType(filenameExtension: dst.ext) ?? .png
            try ImageProcessor.writeCGImage(image, to: dst, type: ImageFormats.canWrite(type) ? type : .png, quality: 0.95)
            progress(1)
        }
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFrameSteppingButtons = true
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

struct TrimView: View {
    @ObservedObject var app: AppState
    @ObservedObject var model: TrimModel
    @State private var targeted = false

    var body: some View {
        ToolLayout(title: "Trim & Clip", subtitle: "Cut a part of a video, extract its audio, make a GIF or grab a frame.",
                   icon: Tool.trim.icon) {
            VStack(spacing: 0) {
                if model.url != nil {
                    PlayerView(player: model.player)
                    Divider()
                    rangeControls.padding(16)
                } else {
                    DropZone(hint: "Drop a video here", detail: model.status.isEmpty ? "MP4, MOV, M4V and other formats macOS can play." : model.status,
                             targeted: targeted) {
                        if let url = Panels.openFiles(folders: false, multiple: false).first { model.load(url) }
                    }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first, !model.isWorking else { return false }
                model.load(url)
                return true
            } isTargeted: { targeted = $0 }
        } side: {
            Form {
                Section("Clip") {
                    Picker("Mode", selection: $model.clipMode) {
                        ForEach(TrimModel.ClipMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Button("Export Clip…") { model.exportClip() }
                }
                Section("Audio") {
                    Picker("Format", selection: $model.audioFormat) {
                        ForEach(AudioFormat.allCases.filter { $0.isNative || app.ffmpegAvailable }) { Text($0.title).tag($0) }
                    }
                    Button("Extract Audio…") { model.extractAudio() }.disabled(!model.hasAudio)
                }
                Section("GIF") {
                    LabeledContent("Frame rate") {
                        Stepper("\(Int(model.gifFPS)) fps", value: $model.gifFPS, in: 5...30, step: 1)
                    }
                    LabeledContent("Width") {
                        Stepper("\(Int(model.gifWidth)) px", value: $model.gifWidth, in: 160...1280, step: 40)
                    }
                    Button("Create GIF…") { model.makeGIF() }
                    Caption("Keep GIFs short — they get large quickly.")
                }
                Section("Speed") {
                    LabeledContent("Playback") {
                        HStack {
                            Slider(value: $model.speed, in: 0.25...4, step: 0.25)
                            Text(String(format: "%.2g×", model.speed)).monospacedDigit().frame(width: 42)
                        }
                    }
                    Button("Export at This Speed…") { model.exportSpeed() }
                        .disabled(abs(model.speed - 1) < 0.01)
                    Caption("Voices keep their normal pitch — they don't go squeaky or deep.")
                }
                Section("Silent gaps") {
                    LabeledContent("Counts as silence below") {
                        HStack {
                            Slider(value: $model.silence.thresholdDB, in: -60...(-20), step: 5)
                            Text("\(Int(model.silence.thresholdDB)) dB").monospacedDigit().frame(width: 54)
                        }
                    }
                    LabeledContent("Only gaps longer than") {
                        HStack {
                            Slider(value: $model.silence.minimumGap, in: 0.2...3, step: 0.1)
                            Text(String(format: "%.1fs", model.silence.minimumGap)).monospacedDigit().frame(width: 42)
                        }
                    }
                    Button("Remove Silent Gaps…") { model.exportWithoutSilence() }
                    Caption("Cuts out the quiet stretches and joins the rest back together — handy for long screen recordings.")
                }
                Section("Frame") {
                    Button("Save Current Frame…") { model.saveFrame() }
                    Caption("Saves the frame at the playhead as PNG (type .jpg or .heic in the name to change it).")
                }
            }
            .formStyle(.grouped)
            .disabled(model.url == nil || model.isWorking)
            statusBar
        }
    }

    private var rangeControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Selection").font(.headline)
                Spacer()
                Text("\(formatDuration(model.start)) – \(formatDuration(model.end))  ·  \(formatDuration(model.end - model.start)) long")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            timeRow("Start", value: $model.start, range: 0...max(0.1, model.duration), set: model.setStartToPlayhead)
            timeRow("End", value: $model.end, range: 0...max(0.1, model.duration), set: model.setEndToPlayhead)
            HStack {
                Button("Play Selection") {
                    model.seek(model.start)
                    model.player?.play()
                }
                Button("Reset") { model.start = 0; model.end = model.duration }
                Spacer()
                Button("Open Another Video…") {
                    if let url = Panels.openFiles(folders: false, multiple: false).first { model.load(url) }
                }
            }
            .disabled(model.isWorking)
        }
    }

    private func timeRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, set: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(label).frame(width: 40, alignment: .leading)
            Slider(value: value, in: range) { editing in
                if !editing { model.seek(value.wrappedValue) }
            }
            Text(formatDuration(value.wrappedValue)).monospacedDigit().frame(width: 70, alignment: .trailing)
            Button("Use Playhead", action: set).controlSize(.small)
        }
        .onChange(of: value.wrappedValue) { _ in
            if model.start > model.end - 0.05 {
                if label == "Start" { model.start = max(0, model.end - 0.05) } else { model.end = min(model.duration, model.start + 0.05) }
            }
        }
    }

    private var statusBar: some View {
        VStack(spacing: 8) {
            Divider()
            if model.isWorking {
                ProgressView(value: model.progress).padding(.horizontal, 16)
            }
            HStack {
                Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                if model.isWorking {
                    Button("Cancel") { model.cancel() }
                } else if let output = model.lastOutput {
                    Button("Show in Finder") { Panels.reveal([output]) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }
}
