#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="$ROOT_DIR/build/ezy3D.app"

if [[ "${1:-}" == "--rebuild" || ! -d "$APP_PATH" ]]; then
  "$ROOT_DIR/scripts/build-app.sh" release
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist" 2>/dev/null || echo "1.8.3")"
ARCH="$(uname -m)"
VOL_NAME="ezy3D ${VERSION}"
DMG_FINAL="$ROOT_DIR/build/ezy3D-${VERSION}-macOS-${ARCH}.dmg"
STAGE_DIR="$(mktemp -d /tmp/ezy3d-dmg-stage.XXXXXX)"
RW_DMG="$(mktemp -u /tmp/ezy3d-rw.XXXXXX).dmg"
MOUNT_DIR=""

cleanup() {
  if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
  fi
  rm -rf "$STAGE_DIR" "$RW_DMG"
}
trap cleanup EXIT

echo "Staging ezy3D v${VERSION} (${ARCH})..."
ditto "$APP_PATH" "$STAGE_DIR/ezy3D.app"
ln -s /Applications "$STAGE_DIR/Applications"

# Estimate required size in MB with generous headroom for HFS+ metadata
APP_SIZE_MB="$(du -sm "$STAGE_DIR" | awk '{print $1}')"
DMG_SIZE_MB="$((APP_SIZE_MB + 24))"

echo "Creating temporary read-write disk image (${DMG_SIZE_MB} MB)..."
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${DMG_SIZE_MB}m" \
  "$RW_DMG" >/dev/null

echo "Mounting image to configure volume icon and layout..."
MOUNT_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_DIR="$(echo "$MOUNT_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "$MOUNT_DIR" && -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$MOUNT_DIR/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
  fi
fi

# Best-effort Finder window styling (cleanly skipped if running headless/without Automation permission)
if [[ -n "$MOUNT_DIR" ]]; then
  osascript <<EOF 2>/dev/null || true
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {180, 140, 740, 480}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set position of item "ezy3D.app" of container window to {155, 160}
    set position of item "Applications" of container window to {405, 160}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
fi

sync
hdiutil detach "$MOUNT_DIR" -quiet
MOUNT_DIR=""

rm -f "$DMG_FINAL"
echo "Compressing final DMG..."
hdiutil convert "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DMG_FINAL" >/dev/null

echo "Verifying DMG integrity..."
hdiutil verify "$DMG_FINAL" >/dev/null

SIZE_HR="$(du -sh "$DMG_FINAL" | awk '{print $1}')"
SHA256="$(shasum -a 256 "$DMG_FINAL" | awk '{print $1}')"

echo ""
echo "Built DMG: $DMG_FINAL ($SIZE_HR)"
echo "SHA-256:   $SHA256"
