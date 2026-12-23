#!/bin/sh
# data/pbf/ の extract から Valhalla の graph tiles を作り、かかった時間と大きさを
# results/tiles.json に書く。作り直すたびに、前の tiles は消す。
set -eu
cd "$(dirname "$0")/.."

IMAGE="${VALHALLA_IMAGE:-ghcr.io/valhalla/valhalla:latest}"

ls data/pbf/*.osm.pbf >/dev/null 2>&1 || { echo "data/pbf/ に extract がない。先に make data を実行する" >&2; exit 1; }

rm -rf data/tiles data/admins.sqlite data/valhalla.json

start=$(date +%s)
docker run --rm -v "$PWD/data:/data" "$IMAGE" sh -c '
  set -eu
  valhalla_build_config \
    --mjolnir-tile-dir /data/tiles \
    --mjolnir-admin /data/admins.sqlite \
    --mjolnir-timezone /data/timezones.sqlite \
    > /data/valhalla.json
  # 国ごとの通行の決まり(歩行者が通れる道の既定)に使う、行政界のデータ
  valhalla_build_admins -c /data/valhalla.json /data/pbf/*.osm.pbf
  valhalla_build_tiles -c /data/valhalla.json /data/pbf/*.osm.pbf
'
end=$(date +%s)

image_id=$(docker image inspect "$IMAGE" --format '{{.Id}}')
version=$(docker run --rm "$IMAGE" valhalla_build_tiles --version 2>/dev/null | head -1 || true)

{
  printf '{\n'
  printf '  "image": "%s",\n' "$IMAGE"
  printf '  "image_id": "%s",\n' "$image_id"
  printf '  "valhalla_version": "%s",\n' "$version"
  printf '  "built_at": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '  "build_seconds": %s,\n' "$((end - start))"
  printf '  "tiles_bytes": %s,\n' "$(($(du -sk data/tiles | cut -f1) * 1024))"
  printf '  "tile_files": %s,\n' "$(find data/tiles -name '*.gph' | wc -l | tr -d ' ')"
  printf '  "extracts": [\n'
  first=1
  for f in data/pbf/*.osm.pbf; do
    [ "$first" = 1 ] || printf ',\n'
    first=0
    printf '    { "file": "%s", "bytes": %s }' "$(basename "$f")" "$(wc -c < "$f" | tr -d ' ')"
  done
  printf '\n  ]\n}\n'
} > results/tiles.json

cat results/tiles.json
