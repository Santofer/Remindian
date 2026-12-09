#!/bin/sh
# usage: ./render.sh [01 02 ...]  (default: all)
cd "$(dirname "$0")"; D="$(pwd)"
for f in ${@:-01 02 03 04 05 06}; do
  h=$(ls $f-*.html 2>/dev/null | head -1); [ -z "$h" ] && continue
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --force-device-scale-factor=2 --window-size=1440,900 --screenshot="$D/out/$f.png" "file://$D/$h" >/dev/null 2>&1
done
