#!/bin/sh
# usage: page-fonts.sh <a folder with the files of FiraCode.tar.xz from Nerd Fonts>
# Makes the small fonts for web pages: letters, lines, arrows and what's in a prompt.
set -e
to="$(cd "$(dirname "$0")/.." && pwd)/Resources/PageFonts"
from="$(cd "$1" && pwd)"
cd "$(mktemp -d)"
for name in Retina SemiBold; do
  uv run -q --no-project --with fonttools --with brotli \
    pyftsubset "$from/FiraCodeNerdFont-$name.ttf" \
    --unicodes="U+0020-007E,U+00A0-024F,U+0300-045F,U+2000-20BF,U+2100-23FF,U+2500-27BF,U+E0A0-E0A3,U+E0B0-E0BF,U+FFFD" \
    --layout-features='*' --flavor=woff2 --output-file="$to/FiraCodeNerdFont-$name.woff2"
done
