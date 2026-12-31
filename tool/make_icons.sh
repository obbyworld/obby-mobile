#!/bin/sh
# Draws every icon file from design/. Needs rsvg-convert and ImageMagick.
set -eu
cd "$(dirname "$0")/.."
res=android/app/src/main/res

mkdir -p "$res/drawable-xxxhdpi"
rsvg-convert -w 432 design/icon_foreground.svg -o "$res/drawable-xxxhdpi/ic_launcher_foreground.png"
rsvg-convert -w 432 -b black design/icon_monochrome.svg |
  magick - -background white -alpha shape "$res/drawable-xxxhdpi/ic_launcher_monochrome.png"

for density in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  size=${density#*:}
  rsvg-convert -w "$size" design/icon.svg | magick - \
    \( -size "${size}x$size" xc:black -fill white -draw "circle $((size / 2)),$((size / 2)) $((size / 2)),0" \) \
    -alpha off -compose CopyOpacity -composite "$res/mipmap-${density%:*}/ic_launcher.png"
done

rsvg-convert -w 1024 -b '#5A66F1' design/icon.svg |
  magick - -alpha off ios/Runner/Assets.xcassets/AppIcon.appiconset/icon.png

# A Mac icon has round corners and room around it.
rsvg-convert -w 824 design/icon.svg | magick - \
  \( -size 824x824 xc:black -fill white -draw 'roundrectangle 0,0 823,823 185,185' \) \
  -alpha off -compose CopyOpacity -composite \
  -compose Over -background none -gravity center -extent 1024x1024 /tmp/obby-mac-icon.png
for size in 16 32 64 128 256 512 1024; do
  magick /tmp/obby-mac-icon.png -resize "$size" "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png"
done
rm /tmp/obby-mac-icon.png
