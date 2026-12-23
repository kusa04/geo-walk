#!/bin/sh
# tiles の読み込み元を設定に入れて、Valhalla を起動する。読み込み元は、どちらかで渡す。
#   TILE_BUCKET(と TILE_PREFIX): 非公開の S3 のバケット。同じコンテナの中の中継(tileproxy)を通して読む
#   TILE_URL: そのまま読める HTTP の場所。例: http://example.com/tiles/{tilePath}
set -eu
if [ -n "${TILE_BUCKET:-}" ]; then
  tileproxy &
  TILE_URL='http://127.0.0.1:8765/{tilePath}'
fi
: "${TILE_URL:?TILE_BUCKET か TILE_URL が要る}"
mkdir -p /tmp/tiles
sed "s|__TILE_URL__|${TILE_URL}|" /etc/valhalla.json > /tmp/valhalla.json
exec valhalla_service /tmp/valhalla.json 1
