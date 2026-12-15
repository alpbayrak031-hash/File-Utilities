import SwiftUI

struct PhotoToolsView: View {
    @ObservedObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $app.photoOptions.mode) {
                ForEach(PhotoToolOptions.Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 440)
            .padding(.vertical, 8)
            Divider()
            ToolLayout(title: title, subtitle: subtitle, icon: icon) {
                BatchListView(model: app.photos, hint: hint, detail: "JPEG, HEIC, PNG, TIFF and more. Folders work too.")
            } side: {
                Form {
                    switch app.photoOptions.mode {
                    case .background: backgroundOptions
                    case .scan: scanOptions
                    case .upscale: upscaleOptions
                    }
                    OutputSection(model: app.photos, suffix: Binding(
                        get: { app.photoOptions.suffix.isEmpty ? app.photoOptions.mode.suffix : app.photoOptions.suffix },
                        set: { app.photoOptions.suffix = $0 == app.photoOptions.mode.suffix ? "" : $0 }))
                }
                .formStyle(.grouped)
                RunBar(model: app.photos, label: buttonLabel, disabled: app.photoOptions.mode == .background && !PhotoTools.canRemoveBackground) {
                    let options = app.photoOptions, folder = app.photos.outputFolder
                    app.photos.run { url, progress in try await Jobs.photoTool(url, options, folder: folder, progress: progress) }
                }
            }
        }
    }

    // MARK: Per-mode wording

    private var title: String { app.photoOptions.mode.rawValue }

    private var subtitle: String {
        switch app.photoOptions.mode {
        case .background: "Cut the subject out of a photo and leave the rest see-through."
        case .scan: "Straighten a photographed page and clean it up so it reads like a scan."
        case .upscale: "Enlarge photos and sharpen them a little."
        }
    }

    private var icon: String {
        switch app.photoOptions.mode {
        case .background: "person.and.background.dotted"
        case .scan: "doc.viewfinder"
        case .upscale: "arrow.up.left.and.arrow.down.right"
        }
    }

    private var hint: String {
        switch app.photoOptions.mode {
        case .background: "Drop photos with a clear subject"
        case .scan: "Drop photos of documents"
        case .upscale: "Drop photos to enlarge"
        }
    }

    private var buttonLabel: String {
        switch app.photoOptions.mode {
        case .background: "Remove Background"
        case .scan: "Clean Up"
        case .upscale: "Upscale"
        }
    }

    // MARK: Option groups

    @ViewBuilder
    private var backgroundOptions: some View {
        Section("Cut-out") {
            if PhotoTools.canRemoveBackground {
                Caption("The subject is found on this Mac — nothing is uploaded. Results are saved as PNG so the background stays see-through.")
            } else {
                Label("Needs macOS 14 or newer. Every other tool in the app works on this Mac.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var scanOptions: some View {
        Section("Page") {
            Toggle("Straighten the page", isOn: $app.photoOptions.scan.straighten)
            Caption("Finds the page in the photo and flattens it, as if it had been scanned straight.")
        }
        Section("Look") {
            Picker("Colours", selection: $app.photoOptions.scan.look) {
                ForEach(PhotoTools.ScanSettings.Look.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.radioGroup)
            if app.photoOptions.scan.look == .blackWhite {
                Caption("Picks the ink/paper split for each photo, so shadowed corners stay readable.")
            }
        }
        if app.photoOptions.scan.look != .blackWhite {
            Section("Adjust") {
                LabeledContent("Brightness") {
                    Slider(value: $app.photoOptions.scan.brighten, in: -0.2...0.4)
                }
                LabeledContent("Contrast") {
                    Slider(value: $app.photoOptions.scan.contrast, in: 0.8...2.0)
                }
            }
        }
    }

    @ViewBuilder
    private var upscaleOptions: some View {
        Section("Size") {
            Picker("Enlarge by", selection: $app.photoOptions.upscale.factor) {
                Text("2×").tag(2.0)
                Text("3×").tag(3.0)
                Text("4×").tag(4.0)
            }
            .pickerStyle(.segmented)
            Caption("A 1000 × 800 photo becomes \(Int(1000 * app.photoOptions.upscale.factor)) × \(Int(800 * app.photoOptions.upscale.factor)).")
        }
        Section("Sharpening") {
            LabeledContent("Amount") {
                HStack {
                    Slider(value: $app.photoOptions.upscale.sharpen, in: 0...1)
                    Text("\(Int(app.photoOptions.upscale.sharpen * 100))%").monospacedDigit().frame(width: 44)
                }
            }
            Caption("Enlarging softens detail; a little sharpening brings the edges back. Too much looks crunchy.")
        }
    }
}

// MARK: - PDF passwords

struct PDFPasswordView: View {
    @ObservedObject var app: AppState
    @State private var confirmation = ""

    private var mismatch: Bool {
        app.passwordOptions.mode == .protect && !confirmation.isEmpty && confirmation != app.passwordOptions.password
    }

    private var defaultSuffix: String { app.passwordOptions.mode == .protect ? "-protected" : "-unlocked" }

    private var ready: Bool {
        guard !app.passwordOptions.password.isEmpty else { return false }
        return app.passwordOptions.mode == .unlock || confirmation == app.passwordOptions.password
    }

    var body: some View {
        ToolLayout(title: "Password", subtitle: "Lock a PDF with a password, or remove one you know.", icon: "lock.doc") {
            BatchListView(model: app.passwords, hint: "Drop PDFs here",
                          detail: app.passwordOptions.mode == .protect
                              ? "Each PDF is saved again, locked with your password."
                              : "Each PDF is saved again without its password.")
        } side: {
            Form {
                Section("What to do") {
                    Picker("Mode", selection: $app.passwordOptions.mode) {
                        ForEach(PasswordOptions.Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                }
                Section(app.passwordOptions.mode == .protect ? "New password" : "Current password") {
                    SecureField("Password", text: $app.passwordOptions.password)
                    if app.passwordOptions.mode == .protect {
                        SecureField("Type it again", text: $confirmation)
                        if mismatch {
                            Label("The two don't match", systemImage: "exclamationmark.circle").foregroundStyle(.red).font(.callout)
                        }
                        Toggle("Allow printing and copying", isOn: $app.passwordOptions.allowPrinting)
                        Caption("Keep this password somewhere safe. Without it the PDF can't be opened again — not even by this app.")
                    } else {
                        Caption("This only removes a password you already know; it can't guess one.")
                    }
                }
                OutputSection(model: app.passwords, suffix: Binding(
                    get: { app.passwordOptions.suffix.isEmpty ? defaultSuffix : app.passwordOptions.suffix },
                    set: { app.passwordOptions.suffix = $0 == defaultSuffix ? "" : $0 }))
            }
            .formStyle(.grouped)
            RunBar(model: app.passwords,
                   label: app.passwordOptions.mode == .protect ? "Add Password" : "Remove Password",
                   disabled: !ready) {
                let options = app.passwordOptions, folder = app.passwords.outputFolder
                app.passwords.run { url, progress in try await Jobs.password(url, options, folder: folder, progress: progress) }
            }
        }
    }
}
