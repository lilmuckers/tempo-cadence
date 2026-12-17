#!/bin/bash
# Regenerates the app icons in App/CadenceTempo/Assets.xcassets/AppIcon.appiconset from
# Design/AppIcon.svg. Needs a logged-in session (WebKit renders the SVG).
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swiftc -O scripts/render-svg.swift -o "$TMP/render-svg"
SET=App/CadenceTempo/Assets.xcassets/AppIcon.appiconset

# macOS: the tile with its margin and shadow, at every size the asset catalog lists.
"$TMP/render-svg" Design/AppIcon.svg "$TMP/1024.png" 1024
for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/1024.png" --out "$SET/mac-${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d "$TMP/1024.png" --out "$SET/mac-${s}@2x.png" >/dev/null
done

# iOS: the same drawing full-bleed and opaque, square-cornered (iOS rounds the corners itself).
# The 824pt tile is blown up to fill 1024 and its rounding and shadow dropped.
sed -e 's/rx="185"/rx="0"/g' -e 's/ filter="url(#tile)"//' \
    -e 's|<!-- background -->|<g transform="translate(512 512) scale(1.2427) translate(-512 -512)"><!-- background -->|' \
    -e 's|</svg>|</g></svg>|' Design/AppIcon.svg > "$TMP/ios.svg"
"$TMP/render-svg" "$TMP/ios.svg" "$SET/ios-1024.png" 1024 --opaque
echo "Icons updated"
