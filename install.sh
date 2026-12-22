#!/bin/sh
# Installs (or updates) okiTerm from the latest GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/oktaytopraksoy-dev/okiTerm/main/install.sh | sh
# Everything is in main(), so a download cut half way runs nothing.
set -eu

main() {
  base="${OKITERM_URL:-https://github.com/oktaytopraksoy-dev/okiTerm/releases/latest/download}"
  apps="${OKITERM_DIR:-/Applications}"
  [ "$(uname)" = Darwin ] || fail "okiTerm runs on macOS only"
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "okiTerm needs macOS 14 or later"
  [ -w "$apps" ] || { apps="$HOME/Applications"; mkdir -p "$apps"; }

  tmp="$(mktemp -d)"
  trap 'hdiutil detach -quiet "$tmp/mnt" 2>/dev/null || true; rm -rf "$tmp"' EXIT
  echo "Downloading okiTerm…"
  curl -fsSL "$base/okiTerm.dmg" -o "$tmp/okiTerm.dmg" || fail "download failed"
  curl -fsSL "$base/okiTerm.dmg.sha256" -o "$tmp/okiTerm.dmg.sha256" || fail "download failed"
  (cd "$tmp" && shasum -a 256 -c okiTerm.dmg.sha256 >/dev/null) || fail "checksum does not match, nothing installed"

  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$tmp/mnt" "$tmp/okiTerm.dmg"
  codesign --verify --deep --strict "$tmp/mnt/okiTerm.app" || fail "the app is damaged, nothing installed"
  # Copy next to the old one first: a full disk must not leave you without either.
  rm -rf "$apps/.okiTerm.new"
  ditto "$tmp/mnt/okiTerm.app" "$apps/.okiTerm.new"
  rm -rf "$apps/okiTerm.app"
  mv "$apps/.okiTerm.new" "$apps/okiTerm.app"
  echo "Installed $apps/okiTerm.app"
  if pgrep -xq okiTerm; then echo "okiTerm is open: quit it (⌘Q) and open it again to use the new version."; fi
}

fail() { echo "okiTerm: $1" >&2; exit 1; }

main
