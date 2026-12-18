#!/bin/sh
# Builds okiTerm.app next to this script. `./build.sh run` also opens it.
set -e
cd "$(dirname "$0")"
swift build -c release

# bundle <name> <bundle id> [extra Info.plist keys]
bundle() {
  APP="$1.app"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS"
  cp ".build/release/$1" "$APP/Contents/MacOS/"
  cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleExecutable</key><string>$1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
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
