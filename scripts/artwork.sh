#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work
swift Source/draw-icon.swift work/artwork.iconset
cp work/artwork.iconset/icon_256x256.png docs/icon.png
swift scripts/card.swift
python3 scripts/metadata.py
