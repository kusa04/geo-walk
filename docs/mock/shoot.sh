#!/bin/sh
# index.html の各状態を、390 x 844 の画面を 2 倍にして screens/ に撮る。
# 使い方: docs/mock/shoot.sh   (Google Chrome が要る)
set -eu
here=$(cd "$(dirname "$0")" && pwd)
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
profile=$(mktemp -d)
trap 'rm -rf "$profile"' EXIT

shoot() {
  "$chrome" --headless=new --disable-gpu --hide-scrollbars --no-first-run \
    --user-data-dir="$profile" --window-size=390,844 --force-device-scale-factor=2 \
    --virtual-time-budget=1500 --screenshot="$here/screens/$1.png" \
    "file://$here/index.html?s=$2" >/dev/null 2>&1
  echo "$1.png"
}

mkdir -p "$here/screens"
shoot 00-spawned fresh
shoot 01-map-street street
shoot 02-map-leg leg
shoot 03-map-overworld world
shoot 04-opened gain
shoot 05-places places
shoot 05b-place-open place
shoot 06-trail trail
shoot 07-streetview sv
shoot 08-profile profile
shoot 08b-profile-lower profile2
shoot 09-arrival arrive
shoot 10-next-leg next
