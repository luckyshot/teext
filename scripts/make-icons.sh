#!/bin/sh
# Regenerate the app icons from assets/teext.svg (macOS only: uses AppKit and iconutil).
#   assets/teext.svg  -> source
#   assets/teext.png  -> 512 px PNG (README, Linux fallback)
#   macos/Teext.icns  -> macOS app icon
set -e
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/render.swift" <<'EOF'
import AppKit
let a = CommandLine.arguments
guard let img = NSImage(contentsOfFile: a[1]) else { fatalError("cannot load SVG") }
for spec in a[3...] {
    let p = spec.split(separator: ":"), px = Int(p[0])!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2] + "/" + p[1]))
}
EOF

set=$tmp/Teext.iconset
mkdir -p "$set"
swift "$tmp/render.swift" assets/teext.svg "$set" \
  16:icon_16x16.png 32:icon_16x16@2x.png 32:icon_32x32.png 64:icon_32x32@2x.png \
  128:icon_128x128.png 256:icon_128x128@2x.png 256:icon_256x256.png 512:icon_256x256@2x.png \
  512:icon_512x512.png
# 1024 px (icon_512x512@2x) is left out on purpose: it would double the .icns size
# and macOS scales the 512 px image for the rare places that want it.
iconutil -c icns "$set" -o macos/Teext.icns
cp "$set/icon_512x512.png" assets/teext.png
echo "Wrote macos/Teext.icns and assets/teext.png"
