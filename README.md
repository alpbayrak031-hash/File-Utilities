<div align="center">

<img src="docs/icon.png" width="140" alt="File Utilities icon">

# File Utilities

**A native macOS app for compressing, converting and editing your photos, videos, audio and PDFs.**

No accounts, no uploads, no subscriptions — everything runs on your Mac.

[**⬇ Download the latest release**](../../releases/latest) · macOS 13 Ventura or newer · Apple silicon & Intel

<img src="docs/compress.png" width="820" alt="The Compress tool">

</div>

---

## What it does

### Photos & video

| Tool | What it's for |
|---|---|
| **Compress** | Makes photos, videos **and PDFs** take less space while keeping the same resolution, frame rate and page size. Keeps the original if the result isn't actually smaller, and skips files it already compressed, so you can re-run it on a folder safely. |
| **Convert** | Photos, videos **and audio** in one place. Photos: JPEG, PNG, HEIC, AVIF, TIFF, GIF, BMP, JPEG 2000, TGA, PSD, OpenEXR. Videos: MP4, MOV, M4V, MKV, WebM, AVI, WMV, FLV, MPEG, TS, OGV, 3GP, animated GIF — or straight to a sound file. Audio: MP3, AAC, Apple Lossless, FLAC, WAV, AIFF, CAF, Ogg Vorbis, Opus. When only the container changes, streams are copied with no quality loss. Optionally moves the originals to the Trash once their new file is written. |
| **Resize & Rotate** | Batch resize, crop to an aspect ratio or custom edges, rotate and flip — with a live before/after preview. |
| **Photo Tools** | Remove a photo's background and save it as a transparent PNG (macOS 14+); clean up a photographed document — straighten the page, boost contrast, convert to black & white; enlarge photos 2–4× with sharpening. |
| **Trim & Clip** | Cut a section out of a video (lossless fast mode), extract the audio, make a GIF, save a frame, change playback speed without making voices squeaky, and cut out silent gaps automatically. |
| **Merge Videos** | Join clips into one video, in the order you arrange them. |
| **Metadata & Rename** | Remove EXIF data and GPS location without re-compressing photos, inspect what a file contains, and batch rename with patterns like `{date}-{n}` (with undo). |

### PDF

| Tool | What it's for |
|---|---|
| **PDF Editor** | **Rewrite the text that's already in the document** — click a line and type over it, matching its font, size, colour and background. Plus your own text, sticky notes, rectangles, ellipses, lines, arrows and freehand pen strokes, and highlight/underline/strikethrough on existing text. Text is typed **directly on the page** in a live box, never in a dialog. Items can be resized by dragging their handles, nudged with arrow keys, and right-clicked for edit/duplicate/delete; single-key shortcuts switch tools (V, T, E, R, O, L, A, P, H, X). Grouped toolbar with per-tool options, a properties inspector, find-in-document, page navigation and zoom, undo/redo. Save in place, save a copy, or export a flattened copy whose markup can't be edited. |
| **Merge & Split** | Combine PDFs and images into one document, drag pages to reorder, rotate, duplicate, delete, extract a selection or split into parts. |
| **PDF Convert & OCR** | Images → PDF, PDF → images at any DPI, and OCR that makes scanned PDFs searchable. Text recognition runs on-device. |
| **Password** | Lock a PDF with a password, or remove one you already know. |
| **Compress PDF** | In the **Compress** tool: re-compresses the photos inside a PDF and scales them to 110–200 dpi, typically cutting an image-heavy PDF to a quarter of its size. Text and vector graphics stay sharp and selectable, comments and form fields stay editable, and page rotation is preserved. Skipped files say why (no photos inside, already compressed…), and a **Re-encode pages** option can force stubborn PDFs to shrink by redrawing their pages as images. |

<div align="center">

**Typing straight onto the page — no dialogs**

<img src="docs/pdf-editor.png" width="820" alt="The PDF editor with a text box open on the page">

<img src="docs/edit-text.png" width="410" alt="Rewriting the document's own text"> <img src="docs/photo-tools.png" width="410" alt="Photo tools">

</div>

---

## Right-click in Finder

With the app in your **Applications** folder, Finder's right-click **Services** menu (also **Quick Actions**) gains:

- **Compress with File Utilities** — photos, videos, PDFs
- **Convert with File Utilities** — photos, videos, audio
- **Edit PDF with File Utilities**

The chosen files open in the matching tool, ready to run. New entries can take a moment to appear; log out and back in, or run `/System/Library/CoreServices/pbs -flush`, if they don't show up straight away.

## Which download do I need?

One download covers every supported Mac — there's no separate file to pick.

| Your macOS (Apple menu → About This Mac) | Download |
|---|---|
| macOS 26 Tahoe | **File-Utilities.zip** from the [latest release](../../releases/latest) |
| macOS 15 Sequoia | **File-Utilities.zip** from the [latest release](../../releases/latest) |
| macOS 14 Sonoma | **File-Utilities.zip** from the [latest release](../../releases/latest) |
| macOS 13 Ventura | **File-Utilities.zip** from the [latest release](../../releases/latest) — supported since v1.1 |
| macOS 12 Monterey or older | Not supported |

The same file runs on both Apple silicon and Intel Macs. Releases **v1.0.3 and earlier need macOS 14 or newer**, so on Ventura use v1.1 or later.

## Install

1. Download `File-Utilities.zip` from the [latest release](../../releases/latest) and unzip it.
2. Drag **File Utilities.app** into your **Applications** folder.
3. The app isn't signed with a paid Apple Developer certificate, so macOS blocks it the first time. Remove the download quarantine flag by pasting this into Terminal:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/File Utilities.app"
   ```

   Then open the app normally. (Alternative without Terminal: double-click the app, then go to **System Settings → Privacy & Security** and click **Open Anyway**.)

**Dependencies: none.** ffmpeg and every library it needs are already inside the app. You don't need Homebrew, Python or Xcode to run it.

**Intel Macs:** the app is a universal binary and runs natively, but the bundled ffmpeg is Apple silicon only, so the formats that rely on it (MKV, WebM, AVI, WMV, FLV, MPEG, TS, OGV, MP3, Ogg, Opus) aren't available. Everything else — all photo formats, MP4/MOV/M4V video, AAC/Apple Lossless/FLAC/WAV/AIFF audio, and every PDF tool — works exactly the same. If you have an Intel ffmpeg binary, point the app at it in **Settings → Choose ffmpeg File…** and those formats light up.

---

## Build from source

You only need Apple's **Xcode Command Line Tools**:

```bash
xcode-select --install
```

Then:

```bash
git clone https://github.com/alpbayrak031-hash/File-Utilities.git
cd File-Utilities
./build.sh
```

This produces `File Utilities.app` in the project folder. The script compiles the Swift sources, draws the app icon, copies in ffmpeg with all of its libraries, and ad-hoc signs the bundle.

`build.sh` compiles each architecture separately and merges them with `lipo`, producing a universal app for Apple silicon and Intel. (SwiftPM's own multi-architecture mode needs full Xcode; this way the Command Line Tools are enough.)

**ffmpeg while building:** `build.sh` looks for ffmpeg at `Resources/ffmpeg`, then `/opt/homebrew/bin/ffmpeg`, then `/usr/local/bin/ffmpeg`. Install it with `brew install ffmpeg` to get a complete build. Without it, the app still builds and runs — the extra formats (MKV, WebM, AVI, WMV, MP3, Ogg, Opus…) are simply unavailable, and the app says so in Settings. You can also point the app at an ffmpeg binary yourself in **Settings → Choose ffmpeg File…**

To update the bundled ffmpeg later: `brew upgrade ffmpeg && ./build.sh`.

**Intel ffmpeg (optional):** put a statically linked x86_64 ffmpeg at `Resources/ffmpeg-x86_64` and `build.sh` bundles it too. The app then carries both builds and each architecture picks its own automatically — it verifies a binary by running it, so a build for the wrong CPU is ignored rather than reported as working.

### Project layout

```
Sources/FileUtilities/
  App.swift            App entry point, sidebar, shared app state
  Core/                Processing: images, video, audio, ffmpeg, batch queue, jobs
  PDF/                 PDF editor view, page organiser, conversion and OCR
  UI/                  SwiftUI screens and shared components
Scripts/
  make_icon.swift      Draws the app icon
  bundle_ffmpeg.py     Copies ffmpeg + its libraries into the bundle and rewires them
build.sh               Builds the .app
```

Built with SwiftUI, AVFoundation, Core Image, ImageIO, PDFKit and Vision. No third-party Swift packages.

---

## Notes and limitations

- **macOS 13 Ventura or newer**, on Apple silicon and Intel, from one universal download.
- **Universal binary.** Runs natively on Apple silicon and Intel. The bundled ffmpeg is Apple silicon only (Homebrew no longer publishes Intel builds of ffmpeg 9), so ffmpeg-only formats are unavailable on Intel unless you supply your own binary.
- **WebP output isn't available.** Homebrew's ffmpeg is built without a WebP encoder, and macOS can't write WebP either. Reading WebP files works.
- **Removing photo backgrounds needs macOS 14 or newer** — Apple's subject-detection isn't available on Ventura. Every other tool works on macOS 13.
- **Rewriting existing PDF text** lays a matching text box over the original and hides what's underneath. The hidden words still exist in the file's text layer, so this is for correcting documents, not for redacting secrets.
- **Files still in the Trash** are refused with a note: results would be written into the Trash next to them, where Finder hides them. Drag the file out first, or choose a folder under **Save to**.
- **HDR videos** are converted to standard range when you crop, rotate or resize them. Plain compression keeps HDR.
- The app is **ad-hoc signed**, not notarized, hence the quarantine step above.

## Licenses

This project's source code is MIT licensed — see [LICENSE](LICENSE).

The released app bundles **ffmpeg**, which is licensed under the **GPL v3**, along with several supporting libraries. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for the full list, their licenses and where to get their source code.
