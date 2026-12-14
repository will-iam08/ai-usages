#!/bin/bash
# Builds "AI Usages.app" from this package and installs it in ~/Applications.
# Needs only the Command Line Tools: no Xcode, no Apple ID. The app is signed
# ad hoc, not notarized. Pass --package-only to stage without installing.
#
# It never quits a running copy: quit AI Usages first, then run this.
set -euo pipefail

PACKAGE_ONLY=false
if [ "${1:-}" = "--package-only" ]; then
    PACKAGE_ONLY=true
    shift
fi
if [ "$#" -ne 0 ]; then
    echo "Usage: $0 [--package-only]" >&2
    exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

NAME="AI Usages"
EXECUTABLE="AIUsage"
BUILD="$ROOT/build"
APP="$BUILD/$NAME.app"
PLIST="$APP/Contents/Info.plist"
EXE="$APP/Contents/MacOS/$EXECUTABLE"
ICONS="$APP/Contents/Resources/ProviderIcons"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/$NAME.app"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "PASS: $*"; }

# 1. Build for this Mac. Do not pass --arch: that switches SwiftPM to the
#    Xcode build system, which the Command Line Tools do not include.
swift build -c release --jobs 2
BIN="$(swift build -c release --show-bin-path)/$EXECUTABLE"
[ -x "$BIN" ] || fail "no executable at $BIN"

# 2. Stage the bundle.
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$ICONS"
cp "$BIN" "$EXE"

# 3. Info.plist. LSUIElement keeps the app out of the Dock; there are no
#    Sparkle (SU*) keys because this fork has no updater.
cat > "$PLIST" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>AIUsage</string>
    <key>CFBundleIdentifier</key>
    <string>local.aiusage.glass</string>
    <key>CFBundleName</key>
    <string>AI Usages</string>
    <key>CFBundleDisplayName</key>
    <string>AI Usages</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.6.3</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

# 4. Provider icons: the app loads Resources/ProviderIcons/<imageset name>.svg.
for imageset in "$ROOT"/AIUsage/Assets.xcassets/Provider*.imageset; do
    set -- "$imageset"/*.svg
    [ -f "$1" ] || fail "no SVG in $imageset"
    cp "$1" "$ICONS/$(basename "$imageset" .imageset).svg"
done

# 5. App icon: draw it, scale it into an iconset, pack it as .icns.
ICONSET="$BUILD/AppIcon.iconset"
swift "$ROOT/scripts/render_app_icon.swift" "$BUILD/icon.png" >/dev/null
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for spec in "16 icon_16x16" "32 icon_16x16@2x" "32 icon_32x32" "64 icon_32x32@2x" \
            "128 icon_128x128" "256 icon_128x128@2x" "256 icon_256x256" \
            "512 icon_256x256@2x" "512 icon_512x512" "1024 icon_512x512@2x"; do
    set -- $spec
    sips -z "$1" "$1" "$BUILD/icon.png" --out "$ICONSET/$2.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$APP/Contents/Resources/"

# 6. Sign ad hoc, without the hardened runtime.
codesign --force --sign - "$APP" >/dev/null 2>&1 || fail "codesign failed"

# 7. Self-check.
plutil -lint "$PLIST" >/dev/null || fail "Info.plist is not valid"
pass "Info.plist is valid"

[ "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$PLIST")" = "true" ] \
    || fail "LSUIElement is not true"
pass "LSUIElement is true (menu bar only, no Dock icon)"

if plutil -p "$PLIST" | grep -q '"SU'; then fail "a Sparkle (SU*) key is present"; fi
pass "no Sparkle keys"

[ "$(lipo -archs "$EXE")" = "arm64" ] || fail "executable is not arm64 only"
pass "executable is arm64"

if otool -L "$EXE" | grep -qi sparkle; then fail "the executable links Sparkle"; fi
pass "no Sparkle linkage"

codesign --verify --strict "$APP" >/dev/null 2>&1 || fail "signature does not verify"
pass "signature verifies"

[ "$(find "$ICONS" -name '*.svg' -size +0 | wc -l | tr -d ' ')" = "11" ] \
    || fail "expected 11 non-empty provider icons"
pass "11 provider icons"

[ -s "$APP/Contents/Resources/AppIcon.icns" ] || fail "AppIcon.icns is missing"
pass "AppIcon.icns present"

if [ "$PACKAGE_ONLY" = "true" ]; then
    echo "OK: $APP"
    exit 0
fi

# 8. Install. A running copy is never quit: the person decides when.
if pgrep -x "$EXECUTABLE" >/dev/null; then
    fail "$NAME is running. Quit it, then run this again."
fi
mkdir -p "$DEST_DIR"
[ "$DEST" = "$HOME/Applications/AI Usages.app" ] || fail "unexpected install path"
rm -rf "$DEST"
ditto "$APP" "$DEST"
echo "OK: $DEST"
