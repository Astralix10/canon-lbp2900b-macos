#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift script/artwork.swift
mkdir -p .build/Icon.iconset
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Assets/Icon.png --out ".build/Icon.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" Assets/Icon.png --out ".build/Icon.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns .build/Icon.iconset -o Assets/AppIcon.icns
