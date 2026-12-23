#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
INFO_PLIST="$ROOT_DIR/Resources/Info.plist"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST")"
MODE="${1:-$(uname -m)}"

package_arch() {
    local TARGET_ARCH="$1"
    local ARCH_LABEL
    case "$TARGET_ARCH" in
        arm64) ARCH_LABEL="Apple Silicon" ;;
        x86_64) ARCH_LABEL="Intel Mac" ;;
        *)
            echo "Unsupported arch: $TARGET_ARCH (expected arm64, x86_64, or all)" >&2
            exit 1
            ;;
    esac

    "$ROOT_DIR/scripts/bundle_app.sh" --arch "$TARGET_ARCH"

    local APP_BUNDLE="$DIST_DIR/담다.app"
    local DMG_NAME="damda-${VERSION}-${TARGET_ARCH}.dmg"
    local DMG_PATH="$DIST_DIR/$DMG_NAME"
    local VOL_NAME="담다 ${VERSION}"

    rm -f "$DMG_PATH"

    echo "==> Generating Retina DMG background artwork ($ARCH_LABEL)..."
    local WORK_DIR
    WORK_DIR="$(mktemp -d)"
    local MOUNT_DIR=""
    local ATTACHED_DEV=""

    cleanup_arch() {
        if [[ -n "$ATTACHED_DEV" ]]; then
            hdiutil detach "$ATTACHED_DEV" -quiet || hdiutil detach "$ATTACHED_DEV" -force -quiet || true
        fi
        rm -rf "$WORK_DIR"
    }
    trap cleanup_arch RETURN

    local BG_1X="$WORK_DIR/bg_1x.png"
    local BG_2X="$WORK_DIR/bg_2x.png"
    local BG_TIFF="$WORK_DIR/background.tiff"

    swift "$ROOT_DIR/scripts/generate_dmg_bg.swift" "$VERSION" "$BG_1X" "$BG_2X" "$ARCH_LABEL"
    tiffutil -cathidpicheck "$BG_1X" "$BG_2X" -out "$BG_TIFF"

    local STAGE_DIR="$WORK_DIR/stage"
    mkdir -p "$STAGE_DIR/.background"
    cp -R "$APP_BUNDLE" "$STAGE_DIR/담다.app"
    ln -s /Applications "$STAGE_DIR/Applications"
    cp "$BG_TIFF" "$STAGE_DIR/.background/background.tiff"

    local RW_DMG="$WORK_DIR/damda_rw.dmg"

    echo "==> Creating writable staging DMG ($TARGET_ARCH)..."
    hdiutil create \
        -volname "$VOL_NAME" \
        -srcfolder "$STAGE_DIR" \
        -fs HFS+ \
        -fsargs "-c c=64,a=16,e=16" \
        -format UDRW \
        -size 48m \
        "$RW_DMG"

    echo "==> Mounting writable DMG and applying Finder window layout..."
    local ATTACH_PLIST="$WORK_DIR/attach.plist"
    hdiutil attach -readwrite -noverify -noautoopen -plist "$RW_DMG" > "$ATTACH_PLIST"

    read -r ATTACHED_DEV MOUNT_DIR < <(
        python3 - "$ATTACH_PLIST" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    data = plistlib.load(f)
for ent in data.get("system-entities", []):
    mp = ent.get("mount-point")
    dev = ent.get("dev-entry")
    if mp and dev:
        print(dev, mp)
        break
PY
    )

    if [[ -z "$MOUNT_DIR" || ! -d "$MOUNT_DIR" ]]; then
        echo "Error: Failed to locate mounted DMG path." >&2
        exit 1
    fi

    cp "$APP_BUNDLE/Contents/Resources/AppIcon.icns" "$MOUNT_DIR/.VolumeIcon.icns"
    SetFile -a C "$MOUNT_DIR"
    local VOL_DISK_NAME
    VOL_DISK_NAME="$(basename "$MOUNT_DIR")"
    local APP_ITEM_NAME
    APP_ITEM_NAME="$(ls "$MOUNT_DIR" | grep '\.app$' | head -n 1)"

    osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$VOL_DISK_NAME"
        open
        delay 0.5
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set pathbar visible of container window to false
        set the bounds of container window to {200, 140, 860, 608}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 112
        set text size of viewOptions to 13
        set background picture of viewOptions to (POSIX file "$MOUNT_DIR/.background/background.tiff" as alias)
        set position of item "$APP_ITEM_NAME" of container window to {175, 218}
        set position of item "Applications" of container window to {485, 218}
        close
        open
        update without registering applications
        delay 2
        close
    end tell
end tell
APPLESCRIPT

    SetFile -a V "$MOUNT_DIR/.background"
    chflags hidden "$MOUNT_DIR/.background"

    if [[ ! -f "$MOUNT_DIR/.DS_Store" ]]; then
        echo "Error: Finder did not generate .DS_Store inside DMG." >&2
        exit 1
    fi

    sync
    hdiutil detach "$ATTACHED_DEV"
    ATTACHED_DEV=""

    echo "==> Compressing final DMG ($DMG_NAME)..."
    hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"

    if [[ -n "${CODESIGN_IDENTITY:-}" && "${CODESIGN_IDENTITY}" != "-" ]]; then
        echo "==> Signing DMG ($DMG_NAME) with $CODESIGN_IDENTITY..."
        codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$DMG_PATH"
    fi

    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        echo "==> Submitting DMG ($DMG_NAME) for notarization (profile: $NOTARY_PROFILE)..."
        xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
        echo "==> Stapling notarization ticket to DMG ($DMG_NAME)..."
        xcrun stapler staple "$DMG_PATH"
        xcrun stapler validate "$DMG_PATH"
    fi

    cleanup_arch
    trap - RETURN
}

case "$MODE" in
    all)
        package_arch x86_64
        package_arch arm64
        ;;
    arm64|x86_64)
        package_arch "$MODE"
        ;;
    *)
        echo "Usage: $0 [arm64|x86_64|all]" >&2
        exit 1
        ;;
esac

echo "==> Generating SHA256SUMS.txt..."
(
    cd "$DIST_DIR"
    rm -f SHA256SUMS.txt
    shopt -s nullglob
    FILES=(damda-"${VERSION}"-*.dmg)
    shasum -a 256 "${FILES[@]}" > SHA256SUMS.txt
)

echo "==> Release artifacts ready in $DIST_DIR:"
ls -lh "$DIST_DIR"/damda-"${VERSION}"-*.dmg "$DIST_DIR/SHA256SUMS.txt"
cat "$DIST_DIR/SHA256SUMS.txt"
