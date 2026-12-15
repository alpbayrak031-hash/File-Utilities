#!/bin/zsh
# Builds "File Utilities.app" in this folder.
set -euo pipefail
cd "$(dirname "$0")"

APP="File Utilities.app"

# One universal binary for Apple silicon and Intel.
# SwiftPM's own multi-architecture build needs full Xcode; with only the Command Line Tools
# each architecture is built separately and merged with lipo.
BIN=""
if swift build -c release --arch arm64 --arch x86_64 2>&1 | grep -qE "Build complete"; then
  echo "▸ Compiled universal (release)"
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/FileUtilities"
else
  SLICES=()
  for a in arm64 x86_64; do
    echo "▸ Compiling $a (release)…"
    swift build -c release --arch $a 2>&1 | grep -E "error:|Build complete" || true
    slice="$(swift build -c release --arch $a --show-bin-path 2>/dev/null)/FileUtilities"
    [[ -x "$slice" ]] || { echo "Build failed for $a (no binary at $slice)"; exit 1; }
    cp "$slice" "$TMPDIR/FileUtilities-$a"        # the next arch overwrites the same path
    SLICES+=("$TMPDIR/FileUtilities-$a")
  done
  BIN="$TMPDIR/FileUtilities-universal"
  lipo -create "${SLICES[@]}" -output "$BIN"
fi
[[ -x "$BIN" ]] || { echo "Build failed"; exit 1; }
# A binary left over from an earlier run would silently ship old code.
if [[ -z "$(find "$BIN" -mmin -10 2>/dev/null)" ]]; then
  echo "Warning: the binary wasn't rebuilt just now — check for build errors above"
fi

echo "▸ Assembling app bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/FileUtilities"

if [[ ! -f Resources/AppIcon.icns ]]; then
  echo "▸ Drawing icon…"
  mkdir -p Resources
  TMP=$(mktemp -d)
  swift Scripts/make_icon.swift "$TMP/icon.png"
  ICONSET="$TMP/AppIcon.iconset"
  mkdir "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Bundle ffmpeg and all its libraries so the app works on Macs without Homebrew.
FFMPEG=""
for candidate in Resources/ffmpeg /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg; do
  if [[ -x "$candidate" ]]; then FFMPEG="$candidate"; break; fi
done
if [[ -n "$FFMPEG" ]]; then
  echo "▸ Bundling ffmpeg from $FFMPEG…"
  python3 Scripts/bundle_ffmpeg.py "$FFMPEG" "$APP"
else
  echo "▸ ffmpeg not found — building without it (MKV/WebM/MP3… will be unavailable)"
fi

# Optional Intel ffmpeg: drop a statically linked x86_64 build at Resources/ffmpeg-x86_64 and it
# ships alongside the Apple silicon one. Each slice of the app picks the build matching its own CPU.
if [[ -x Resources/ffmpeg-x86_64 ]]; then
  echo "▸ Bundling Intel ffmpeg…"
  python3 Scripts/bundle_ffmpeg.py Resources/ffmpeg-x86_64 "$APP" ffmpeg-x86_64
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>File Utilities</string>
  <key>CFBundleDisplayName</key><string>File Utilities</string>
  <key>CFBundleIdentifier</key><string>com.alpbayrak.fileutilities</string>
  <key>CFBundleExecutable</key><string>FileUtilities</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Compress with File Utilities</string></dict>
      <key>NSMessage</key><string>compressFiles</string>
      <key>NSPortName</key><string>File Utilities</string>
      <key>NSRequiredContext</key><dict><key>NSTextContent</key><string>FilePath</string></dict>
      <key>NSSendFileTypes</key>
      <array>
        <string>public.image</string><string>public.movie</string><string>com.adobe.pdf</string>
      </array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Convert with File Utilities</string></dict>
      <key>NSMessage</key><string>convertFiles</string>
      <key>NSPortName</key><string>File Utilities</string>
      <key>NSRequiredContext</key><dict><key>NSTextContent</key><string>FilePath</string></dict>
      <key>NSSendFileTypes</key>
      <array>
        <string>public.image</string><string>public.movie</string><string>public.audio</string>
      </array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Edit PDF with File Utilities</string></dict>
      <key>NSMessage</key><string>editPDF</string>
      <key>NSPortName</key><string>File Utilities</string>
      <key>NSRequiredContext</key><dict><key>NSTextContent</key><string>FilePath</string></dict>
      <key>NSSendFileTypes</key><array><string>com.adobe.pdf</string></array>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Files File Utilities can work on</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>public.image</string><string>public.movie</string><string>public.audio</string><string>com.adobe.pdf</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

echo "▸ Signing (ad-hoc)…"
codesign --force --sign - "$APP" >/dev/null
echo "✓ Built $(pwd)/$APP"
