#!/bin/sh
# Builds okiTerm.app next to this script. `./build.sh run` also opens it.
set -e
cd "$(dirname "$0")"
swift build -c release
Checks/run.sh

# Version = latest git tag (v1.2.0 -> 1.2.0), build number = commit count. Tag a release: git tag v0.2.0
VERSION=$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')
VERSION=${VERSION:-0.1.0}
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)

# bundle <name> <bundle id> [extra Info.plist keys]
bundle() {
  APP="$1.app"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp ".build/release/$1" "$APP/Contents/MacOS/"
  cp Icon/AppIcon.icns "$APP/Contents/Resources/" # regenerate: swift Icon/make-icon.swift
  cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleExecutable</key><string>$1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  $3
</dict></plist>
PLIST
  # Ad-hoc sign the bundle so macOS lets it post notifications.
  codesign --force --sign - "$APP" >/dev/null
  echo "built $PWD/$APP"
}

bundle okiTerm dev.oktay.okiterm

[ "$1" = run ] && open okiTerm.app
exit 0
