#!/bin/bash
# Builds GlassMac.app and opens it.
# Usage: open Terminal, drag this folder in after typing "cd ", press Enter, then run:  bash build.sh
set -e
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Apple's free developer tools are needed. A window will pop up: click Install."
  echo "When it finishes, run this script again."
  xcode-select --install
  exit 1
fi

echo "Building GlassMac (the first time takes a minute)..."
xattr -cr . 2>/dev/null || true
swift build -c release

APP="GlassMac.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/GlassMac "$APP/Contents/MacOS/GlassMac"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

# Put it in your Applications folder so it is easy to find.
rm -rf "/Applications/$APP" 2>/dev/null || true
if cp -R "$APP" /Applications/ 2>/dev/null; then
  echo "Installed to /Applications/GlassMac.app"
  open "/Applications/$APP"
else
  echo "Built ./GlassMac.app (couldn't copy to Applications, opening it from here)"
  open "$APP"
fi
echo "Done! Look for the ✨ sparkles icon in your menu bar."
