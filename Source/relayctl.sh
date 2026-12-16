#!/bin/zsh
# Calls the native relay's acknowledged command interface; used directly or by H Chat. — GPT-6.1 Sol
set -euo pipefail
relay_dir=${0:A:h}
if (( $# < 1 )); then
  print -u2 -- 'Usage: relayctl start [--destination usb|bluetooth] [--prepare-source [--dry-run]] [--mute-monitors | --no-mute-monitors] | destination usb|bluetooth | stop | status | verify | monitor-status | gain dB [--dry-run] | mute on|off'
  exit 64
fi
relay_command=$1
shift
if [[ "$relay_command" == start && " ${*} " == *" --prepare-source "* ]]; then
  source_dir="$relay_dir/Scarlett to Headset Relay.app/Contents/Resources"
  [[ -f "$source_dir/prepare-source.py" ]] || source_dir="$relay_dir/Source"
  [[ -f "$source_dir/prepare-source.py" ]] || source_dir="$relay_dir/../Source"
  exec /usr/bin/python3 "$source_dir/prepare-source.py" "$relay_dir" "$@"
fi
exec "$relay_dir/Scarlett to Headset Relay.app/Contents/MacOS/ScarlettEPOSRelay" --command "$relay_command" "$@"
