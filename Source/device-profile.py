"""Use the same local EPOS outputs for the native app and optional command adapter."""
import json
import re
import sys
from pathlib import Path

def parse(profile):
    if set(profile) != {"bluetooth", "usb"}:
        raise ValueError("Expected just bluetooth and usb")
    bt, usb = profile["bluetooth"], profile["usb"]
    if not bt and not usb:
        raise ValueError("No headset output configured")
    if bt and not re.fullmatch(r"(?:[A-Fa-f0-9]{2}-){5}[A-Fa-f0-9]{2}:output", bt):
        raise ValueError("Invalid headset Bluetooth ID")
    if usb and not re.fullmatch(r"AppleUSBAudioEngine:DSEA A/S:EPOS BTD 900c:[A-Za-z0-9_.-]+:1", usb):
        raise ValueError("Invalid USB dongle ID")
    return {"bluetooth": bt, "usb": usb}

if __name__ == "__main__":
    source, header, resource = map(Path, sys.argv[1:])
    profile = parse(json.loads(source.read_text()))
    # A missing transport must not match an unreadable Core Audio UID.
    header.write_text("".join(
        f'inline constexpr char relay{name}[]={json.dumps(profile[key] or "unconfigured-"+key)};\n'
        for name, key in [("Bluetooth", "bluetooth"), ("USB", "usb")]))
    resource.write_text(json.dumps(profile))
    print("Configured outputs:", ", ".join(key for key in profile if profile[key]))
