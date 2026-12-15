import AppKit
import Combine
import SwiftUI

@main
struct FileUtilitiesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup("File Utilities") {
            ContentView(app: app)
                .frame(minWidth: 1080, minHeight: 680)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .newItem) {
                Button("Open PDF…") {
                    app.selection = .pdfEditor
                    app.pdfEditor.openPanel()
                }
                .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save PDF") { app.pdfEditor.save() }
                    .keyboardShortcut("s")
                    .disabled(app.selection != .pdfEditor || app.pdfEditor.document == nil)
                Button("Save PDF As…") { app.pdfEditor.saveAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(app.selection != .pdfEditor || app.pdfEditor.document == nil)
            }
        }
    }
}

/// Routes files that arrive from Finder — right-click Services, "Open With", or a drop on the icon.
@MainActor
final class Intake {
    static weak var app: AppState?
    /// Files that arrived before the app finished launching.
    private static var waiting: [(Tool, [URL])] = []

    static func deliver(_ urls: [URL], to tool: Tool) {
        guard !urls.isEmpty else { return }
        guard let app else {
            waiting.append((tool, urls))
            return
        }
        app.selection = tool
        switch tool {
        case .compress: app.compress.add(urls)
        case .convert: app.convert.add(urls)
        case .photos: app.photos.add(urls)
        case .pdfPages: app.pdfPages.add(urls)
        case .pdfEditor: if let first = urls.first(where: { $0.kind == .pdf }) { app.pdfEditor.open(first) }
        default: app.compress.add(urls)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Picks a sensible tool for whatever was handed over.
    static func deliver(_ urls: [URL]) {
        let kinds = Set(urls.map(\.kind))
        deliver(urls, to: kinds == [.pdf] ? .pdfEditor : .compress)
    }

    static func flush(_ app: AppState) {
        self.app = app
        let pending = waiting
        waiting = []
        for (tool, urls) in pending { deliver(urls, to: tool) }
    }
}

/// The Services menu talks to this object; each method matches an entry in Info.plist.
final class ServiceProvider: NSObject {
    private func urls(from pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    @objc func compressFiles(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let files = urls(from: pasteboard)
        Task { @MainActor in Intake.deliver(files, to: .compress) }
    }

    @objc func convertFiles(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let files = urls(from: pasteboard)
        Task { @MainActor in Intake.deliver(files, to: .convert) }
    }

    @objc func editPDF(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let files = urls(from: pasteboard)
        Task { @MainActor in Intake.deliver(files, to: .pdfEditor) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services = ServiceProvider()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Files opened from Finder, dropped on the Dock icon, or passed by a Service.
    func application(_ sender: NSApplication, open urls: [URL]) {
        Task { @MainActor in Intake.deliver(urls) }
    }
}

enum Tool: String, CaseIterable, Identifiable, Hashable {
    case compress, convert, transform, photos, trim, merge, metadata
    case pdfEditor, pdfPages, pdfConvert, pdfPassword
    case settings

    var id: Self { self }

    var title: String {
        switch self {
        case .compress: "Compress"
        case .convert: "Convert"
        case .transform: "Resize & Rotate"
        case .photos: "Photo Tools"
        case .trim: "Trim & Clip"
        case .merge: "Merge Videos"
        case .metadata: "Metadata & Rename"
        case .pdfPassword: "Password"
        case .pdfEditor: "PDF Editor"
        case .pdfPages: "Merge & Split"
        case .pdfConvert: "PDF Convert & OCR"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .compress: "arrow.down.right.and.arrow.up.left"
        case .convert: "arrow.triangle.2.circlepath"
        case .transform: "crop.rotate"
        case .photos: "wand.and.stars"
        case .trim: "timeline.selection"
        case .merge: "film.stack"
        case .metadata: "tag"
        case .pdfPassword: "lock.doc"
        case .pdfEditor: "pencil.and.outline"
        case .pdfPages: "doc.on.doc"
        case .pdfConvert: "doc.text.viewfinder"
        case .settings: "gearshape"
        }
    }

    static let media: [Tool] = [.compress, .convert, .transform, .photos, .trim, .merge, .metadata]
    static let pdf: [Tool] = [.pdfEditor, .pdfPages, .pdfConvert, .pdfPassword]
}

/// Holds every tool's state so switching tabs never loses work.
@MainActor
final class AppState: ObservableObject {
    @Published var selection: Tool? = .compress
    @Published var ffmpegAvailable = FFmpeg.shared.isAvailable

    let compress = BatchModel(accepted: [.image, .video, .pdf])
    @Published var compressOptions = CompressOptions()

    let convert = BatchModel(accepted: [.image, .video, .audio])
    @Published var convertOptions = ConvertOptions()

    let transform = BatchModel(accepted: [.image, .video])
    @Published var transformOptions = TransformOptions()

    let photos = BatchModel(accepted: [.image])
    @Published var photoOptions = PhotoToolOptions()

    let passwords = BatchModel(accepted: [.pdf])
    @Published var passwordOptions = PasswordOptions()

    let trim = TrimModel()

    let merge = BatchModel(accepted: [.video])
    @Published var mergeCodec = VideoCodec.hevc
    @Published var mergeContainer = VideoContainer.mp4

    let audio = BatchModel(accepted: [.audio, .video])
    @Published var audioOptions = AudioOptions()

    let strip = BatchModel(accepted: [.image, .video])
    @Published var stripOptions = StripOptions()
    let rename = RenameModel()

    let pdfEditor = PDFEditorModel()
    let pdfPages = PDFPagesModel()
    let imagesToPDF = BatchModel(accepted: [.image])
    let pdfToImages = BatchModel(accepted: [.pdf])
    let ocr = BatchModel(accepted: [.pdf])

    init() {
        if !ffmpegAvailable { convertOptions.audioFormat = .aac }
        Intake.flush(self)
    }

    func refreshFFmpeg() {
        FFmpeg.shared.refresh()
        ffmpegAvailable = FFmpeg.shared.isAvailable
    }
}

struct ContentView: View {
    @ObservedObject var app: AppState

    var body: some View {
        NavigationSplitView {
            List(selection: $app.selection) {
                Section("Photos & Video") {
                    ForEach(Tool.media) { row($0) }
                }
                Section("PDF") {
                    ForEach(Tool.pdf) { row($0) }
                }
                Section {
                    row(.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            detail
                .navigationTitle(app.selection?.title ?? "File Utilities")
        }
        .onAppear { clearFocus() }
        .onChange(of: app.selection) { _ in clearFocus() }
    }

    /// Stops the first text field grabbing focus, which scrolls the options panel.
    private func clearFocus() {
        DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
    }

    private func row(_ tool: Tool) -> some View {
        NavigationLink(value: tool) {
            Label(tool.title, systemImage: tool.icon)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch app.selection ?? .compress {
        case .compress: CompressView(app: app)
        case .convert: ConvertView(app: app)
        case .transform: TransformView(app: app)
        case .photos: PhotoToolsView(app: app)
        case .pdfPassword: PDFPasswordView(app: app)
        case .trim: TrimView(app: app, model: app.trim)
        case .merge: MergeView(app: app)
        case .metadata: MetadataView(app: app)
        case .pdfEditor: PDFEditorView(model: app.pdfEditor)
        case .pdfPages: PDFPagesView(model: app.pdfPages)
        case .pdfConvert: PDFConvertView(app: app)
        case .settings: SettingsView(app: app)
        }
    }
}
