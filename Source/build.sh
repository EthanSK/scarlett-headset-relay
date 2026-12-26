#!/bin/zsh
# Builds this standalone native prototype and its fixture tests; no install, launch or audio changes. — GPT-6.1 Sol
set -euo pipefail
source_dir=${0:A:h}
task_dir=${source_dir:h}
build_dir="$task_dir/work/artifacts.noindex"
# A staged build can target an existing installation outside the checkout.
canonical_app="${RELAY_INSTALL_DIR:-$task_dir/outputs}/Scarlett to Headset Relay.app"
if [[ "${1:-}" == "--staged" ]]; then
  deliverable_dir="$task_dir/outputs/Next Build"
else
  deliverable_dir="$task_dir/outputs"
fi
app="$deliverable_dir/Scarlett to Headset Relay.app"
if [[ -f "$app/Contents/MacOS/ScarlettEPOSRelay" ]] && /usr/sbin/lsof -t "$app/Contents/MacOS/ScarlettEPOSRelay" >/dev/null 2>&1; then
  print -u2 -- "This app is in use. Use --staged; the active app must remain untouched."
  exit 1
fi
version=$(sed -n 's/^#define RELAY_VERSION "\(.*\)"/\1/p' "$source_dir/Version.hpp")
build_number=$(sed -n 's/^#define RELAY_BUILD "\(.*\)"/\1/p' "$source_dir/Version.hpp")
mkdir -p "$build_dir" "$app/Contents/MacOS" "$app/Contents/Resources"
prior_umask=$(umask)
umask 077
profile="$task_dir/DeviceIDs.local.json"
if [[ ! -f "$profile" ]]; then
  xcrun clang++ -std=c++20 -Wall -Wextra -Werror -fobjc-arc "$source_dir/discover.mm" -framework Foundation -framework CoreAudio -o "$build_dir/discover"
  "$build_dir/discover" "$profile"
fi
python3 "$source_dir/device-profile.py" "$profile" "$build_dir/LocalDevices.hpp" "$app/Contents/Resources/Devices.json"
umask "$prior_umask"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc -mmacosx-version-min=14.0 -DRELAY_LOCAL_DEVICES -I"$build_dir" \
  "$source_dir/App.mm" "$source_dir/AudioRelay.mm" "$source_dir/MonitorMute.mm" "$source_dir/FocusriteMonitorControl.mm" "$source_dir/Control.mm" \
  -framework AppKit -framework QuartzCore -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework ApplicationServices -framework ServiceManagement \
  -o "$build_dir/ScarlettEPOSRelay"
cp "$build_dir/ScarlettEPOSRelay" "$app/Contents/MacOS/ScarlettEPOSRelay"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ScarlettEPOSRelay</string>
<key>CFBundleIdentifier</key><string>com.ethansk.ScarlettEPOSRelay</string>
<key>CFBundleName</key><string>Scarlett to Headset Relay</string>
<key>CFBundleDisplayName</key><string>Scarlett to Headset Relay</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build_number</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>RelayCanonicalPath</key><string>$canonical_app</string>
<key>NSMicrophoneUsageDescription</key><string>Read Scarlett Loopback 1–2 and send a copy to EPOS. No audio is saved.</string>
</dict></plist>
PLIST
swift "$source_dir/draw-icon.swift" "$build_dir/AppIcon.iconset"
iconutil --convert icns "$build_dir/AppIcon.iconset" --output "$app/Contents/Resources/AppIcon.icns"
cp "$task_dir/LICENSE" "$task_dir/LICENSING.md" "$app/Contents/Resources/"
cp "$source_dir/prepare-source.py" "$app/Contents/Resources/"
cp "$source_dir/relayctl.sh" "$deliverable_dir/relayctl"
chmod +x "$deliverable_dir/relayctl"
signing_identity=${RELAY_CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/{print $2; exit}')}
signing_identity=${signing_identity:--}
codesign --force --sign "$signing_identity" --timestamp=none "$app"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror "$source_dir/destination-tests.cpp" -o "$build_dir/destination-tests"
"$build_dir/destination-tests"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror "$source_dir/tests.cpp" -o "$build_dir/relay-tests"
"$build_dir/relay-tests"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc "$source_dir/monitor-tests.mm" \
  -framework AppKit -framework ApplicationServices -o "$build_dir/monitor-tests"
"$build_dir/monitor-tests"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc "$source_dir/usb-volume-tests.mm" \
  -framework AppKit -framework CoreAudio -o "$build_dir/usb-volume-tests"
"$build_dir/usb-volume-tests"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc "$source_dir/status-tests.mm" \
  -framework Foundation -framework CoreAudio -o "$build_dir/status-tests"
"$build_dir/status-tests"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc "$source_dir/route-tests.mm" \
  -framework Foundation -framework CoreAudio -o "$build_dir/route-tests"
"$build_dir/route-tests"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc "$source_dir/preferences-tests.mm" \
  -framework Foundation -o "$build_dir/preferences-tests"
for action in write read off read-off invalid; do
  "$build_dir/preferences-tests" "$action" com.ethansk.ScarlettEPOSRelay.fixture.preference-tests
done
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc -mmacosx-version-min=14.0 -DRELAY_CONTROL_TEST \
  "$source_dir/App.mm" "$source_dir/AudioRelay.mm" "$source_dir/MonitorMute.mm" "$source_dir/FocusriteMonitorControl.mm" "$source_dir/Control.mm" \
  -framework AppKit -framework QuartzCore -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework ApplicationServices -framework ServiceManagement \
  -o "$build_dir/relay-command-test"
python3 "$source_dir/command-tests.py" "$build_dir/relay-command-test" "$build_dir/preferences-tests"
python3 "$source_dir/prepare-source-tests.py"
xcrun clang++ -std=c++20 -O2 -Wall -Wextra -Werror -fobjc-arc -DRELAY_CONTROL_TEST \
  "$source_dir/notification-tests.mm" "$source_dir/Control.mm" \
  -framework AppKit -framework CoreAudio -o "$build_dir/notification-tests"
python3 - "$build_dir/notification-tests" <<'PY'
import os, subprocess, sys, tempfile
with tempfile.TemporaryDirectory(prefix='sr-', dir='/tmp') as directory:
    subprocess.run([sys.argv[1]], env={**os.environ, 'RELAY_TEST_CONTROL_DIRECTORY':directory}, check=True, timeout=6)
PY
swiftc "$source_dir/UpdatePolicy.swift" "$source_dir/UpdateFiles.swift" "$source_dir/UpdateTests.swift" -o "$build_dir/update-tests"
"$build_dir/update-tests" "$build_dir"
"$source_dir/build-update-helper.sh"
codesign --verify --deep --strict "$app"
print -r -- "$app"
