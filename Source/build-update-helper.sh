#!/bin/zsh
# Reproducible, single-owner native installer; no audio or app restart during build.
set -euo pipefail
source_dir=${0:A:h}
output=${source_dir:h}/outputs
helper="$output/Tools/Relay Update Helper.app"
executable="$helper/Contents/MacOS/ScarlettRelayUpdater"
if [[ -f "$executable" ]] && /usr/sbin/lsof -t "$executable" >/dev/null 2>&1; then
  print -u2 -- 'The update owner is running; preserve it until its transaction finishes.'
  exit 1
fi
mkdir -p "$helper/Contents/MacOS"
swiftc "$source_dir/UpdatePolicy.swift" "$source_dir/UpdateFiles.swift" "$source_dir/apply-update.swift" -o "$executable"
cat > "$helper/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.ethansk.ScarlettEPOSRelay.Updater</string><key>CFBundleName</key><string>Scarlett Relay Updater</string><key>CFBundleExecutable</key><string>ScarlettRelayUpdater</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>LSUIElement</key><true/>
</dict></plist>
PLIST
identity=${RELAY_CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/{print $2; exit}')}
codesign --force --sign "${identity:--}" --timestamp=none "$helper"
codesign --verify --deep --strict "$helper"
print -r -- "$helper"
