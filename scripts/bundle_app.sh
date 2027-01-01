#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="담다"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
LEGACY_APP_BUNDLE="$DIST_DIR/WinUSB Maker.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
HELPERS_DIR="$CONTENTS_DIR/Helpers"
HELPERS_LIB_DIR="$HELPERS_DIR/lib"

TARGET_ARCH="$(uname -m)"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)
            TARGET_ARCH="${2:?Missing value for --arch}"
            shift 2
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

if [[ "$TARGET_ARCH" != "arm64" && "$TARGET_ARCH" != "x86_64" ]]; then
    echo "Unsupported architecture: $TARGET_ARCH (expected arm64 or x86_64)" >&2
    exit 1
fi

echo "==> Building WinUSBMaker (release, arch: $TARGET_ARCH)..."
cd "$ROOT_DIR"
swift build -c release --arch "$TARGET_ARCH"
BIN_PATH="$(swift build -c release --arch "$TARGET_ARCH" --show-bin-path)"
EXECUTABLE="$BIN_PATH/WinUSBMaker"

if [[ ! -x "$EXECUTABLE" ]]; then
    echo "Error: Built executable not found at $EXECUTABLE" >&2
    exit 1
fi

echo "==> Assembling app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE" "$LEGACY_APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$HELPERS_DIR" "$HELPERS_LIB_DIR"

cp "$EXECUTABLE" "$MACOS_DIR/WinUSBMaker"
chmod +x "$MACOS_DIR/WinUSBMaker"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

if [[ -d "$ROOT_DIR/spon" ]]; then
    mkdir -p "$RESOURCES_DIR/spon"
    for spon_asset in spon.svg kakaobank.png paypal.png; do
        if [[ -f "$ROOT_DIR/spon/$spon_asset" ]]; then
            cp -X "$ROOT_DIR/spon/$spon_asset" "$RESOURCES_DIR/spon/$spon_asset"
        fi
    done
fi

echo "==> Generating AppIcon.icns..."
TMP_ICON_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_ICON_DIR"' EXIT

ICONSET_DIR="$TMP_ICON_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for spec in specs {
    let size = CGFloat(spec.px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: spec.px,
        pixelsHigh: spec.px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: size * 0.08, y: size * 0.08, width: size * 0.84, height: size * 0.84)
    let cornerRadius = size * 0.19
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.07, green: 0.45, blue: 0.92, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.03, green: 0.24, blue: 0.62, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -90)

    NSColor.white.withAlphaComponent(0.18).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.015)
    bgPath.stroke()

    // Draw USB + 4-pane window motif
    let bodyW = size * 0.38
    let bodyH = size * 0.42
    let bodyX = (size - bodyW) / 2
    let bodyY = size * 0.22
    let usbBody = NSBezierPath(roundedRect: NSRect(x: bodyX, y: bodyY, width: bodyW, height: bodyH), xRadius: size * 0.06, yRadius: size * 0.06)
    NSColor.white.withAlphaComponent(0.95).setFill()
    usbBody.fill()

    let plugW = size * 0.22
    let plugH = size * 0.14
    let plugX = (size - plugW) / 2
    let plugY = bodyY + bodyH - size * 0.01
    let plugPath = NSBezierPath(roundedRect: NSRect(x: plugX, y: plugY, width: plugW, height: plugH), xRadius: size * 0.025, yRadius: size * 0.025)
    NSColor.white.withAlphaComponent(0.85).setFill()
    plugPath.fill()

    // 4-pane grid inside USB body
    let gridSize = size * 0.20
    let gap = size * 0.024
    let paneSize = (gridSize - gap) / 2
    let gridX = (size - gridSize) / 2
    let gridY = bodyY + (bodyH - gridSize) / 2
    let paneColor = NSColor(calibratedRed: 0.06, green: 0.36, blue: 0.80, alpha: 1.0)
    paneColor.setFill()

    for row in 0..<2 {
        for col in 0..<2 {
            let px = gridX + CGFloat(col) * (paneSize + gap)
            let py = gridY + CGFloat(row) * (paneSize + gap)
            NSBezierPath(roundedRect: NSRect(x: px, y: py, width: paneSize, height: paneSize), xRadius: size * 0.012, yRadius: size * 0.012).fill()
        }
    }

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(spec.name)
    try pngData.write(to: outURL)
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

echo "==> Bundling wimlib-imagex and non-system dylibs ($TARGET_ARCH)..."
if [[ "$TARGET_ARCH" == "x86_64" ]]; then
    "$ROOT_DIR/scripts/build_wimlib_x86_64.sh"
    WIMLIB_SRC="$ROOT_DIR/.build/wimlib-x86_64/bin/wimlib-imagex"
else
    WIMLIB_SRC="$(command -v wimlib-imagex || true)"
    if [[ -z "$WIMLIB_SRC" && -x "/opt/homebrew/bin/wimlib-imagex" ]]; then
        WIMLIB_SRC="/opt/homebrew/bin/wimlib-imagex"
    elif [[ -z "$WIMLIB_SRC" && -x "/usr/local/bin/wimlib-imagex" ]]; then
        WIMLIB_SRC="/usr/local/bin/wimlib-imagex"
    fi
fi

if [[ -z "${WIMLIB_SRC:-}" || ! -x "$WIMLIB_SRC" ]]; then
    echo "Error: wimlib-imagex not found for $TARGET_ARCH." >&2
    exit 1
fi

WIMLIB_DEST="$HELPERS_DIR/wimlib-imagex"
cp -L "$WIMLIB_SRC" "$WIMLIB_DEST"
chmod 755 "$WIMLIB_DEST"

# Recursively discover and copy non-system dylibs using python3 for clean graph traversal.
python3 - "$WIMLIB_DEST" "$HELPERS_LIB_DIR" <<'PY'
import os
import shutil
import subprocess
import sys

binary_path = os.path.abspath(sys.argv[1])
lib_dir = os.path.abspath(sys.argv[2])

def otool_deps(macho_path):
    out = subprocess.check_output(["otool", "-L", macho_path], text=True)
    deps = []
    for line in out.splitlines()[1:]:
        line = line.strip()
        if not line:
            continue
        dep = line.split(" (compatibility version")[0].strip()
        deps.append(dep)
    return deps

def is_system_lib(path):
    return path.startswith("/usr/lib/") or path.startswith("/System/Library/")

copied = {}  # basename -> original_path
queue = [binary_path]
visited_machos = set()

while queue:
    current = queue.pop(0)
    if current in visited_machos:
        continue
    visited_machos.add(current)

    for dep in otool_deps(current):
        if is_system_lib(dep):
            continue
        if dep.startswith("@executable_path/") or dep.startswith("@loader_path/") or dep.startswith("@rpath/"):
            continue
        base = os.path.basename(dep)
        dest_dylib = os.path.join(lib_dir, base)
        if base not in copied:
            real_dep = os.path.realpath(dep)
            shutil.copy2(real_dep, dest_dylib)
            os.chmod(dest_dylib, 0o755)
            copied[base] = dep
            queue.append(dest_dylib)

# Rewrite install names in wimlib-imagex
for dep in otool_deps(binary_path):
    if is_system_lib(dep):
        continue
    base = os.path.basename(dep)
    if base in copied:
        subprocess.check_call([
            "install_name_tool",
            "-change", dep, f"@executable_path/lib/{base}",
            binary_path
        ])

# Rewrite id & dependencies in every copied dylib
for base in sorted(copied.keys()):
    dylib_path = os.path.join(lib_dir, base)
    subprocess.check_call([
        "install_name_tool",
        "-id", f"@loader_path/{base}",
        dylib_path
    ])
    for dep in otool_deps(dylib_path):
        if is_system_lib(dep):
            continue
        dep_base = os.path.basename(dep)
        if dep_base == base:
            continue
        if dep_base in copied:
            subprocess.check_call([
                "install_name_tool",
                "-change", dep, f"@loader_path/{dep_base}",
                dylib_path
            ])
PY

if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$CODESIGN_IDENTITY"
else
    AUTO_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
    if [[ -n "$AUTO_IDENTITY" ]]; then
        SIGN_IDENTITY="$AUTO_IDENTITY"
    else
        SIGN_IDENTITY="-"
    fi
fi
SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    echo "==> Code signing bundled helpers and app with Developer ID ($SIGN_IDENTITY)..."
    SIGN_ARGS=(--force --options runtime --timestamp --sign "$SIGN_IDENTITY")
else
    echo "==> Ad-hoc code signing bundled helpers and app..."
fi
xattr -cr "$APP_BUNDLE"
for dylib in "$HELPERS_LIB_DIR"/*.dylib; do
    [[ -e "$dylib" ]] && codesign "${SIGN_ARGS[@]}" "$dylib"
done
codesign "${SIGN_ARGS[@]}" "$WIMLIB_DEST"
codesign "${SIGN_ARGS[@]}" "$APP_BUNDLE"

echo "==> Verifying bundled app ($TARGET_ARCH)..."
codesign --verify --deep --strict "$APP_BUNDLE"
[[ "$(lipo -archs "$MACOS_DIR/WinUSBMaker")" == "$TARGET_ARCH" ]]
[[ "$(lipo -archs "$WIMLIB_DEST")" == "$TARGET_ARCH" ]]
if otool -L "$WIMLIB_DEST" | grep -qE '(/opt/homebrew|/usr/local|\.build/)'; then
    echo "Error: Unrelocated dylib reference in $WIMLIB_DEST" >&2
    otool -L "$WIMLIB_DEST" >&2
    exit 1
fi
"$WIMLIB_DEST" --version
echo "==> Done ($TARGET_ARCH): $APP_BUNDLE"
