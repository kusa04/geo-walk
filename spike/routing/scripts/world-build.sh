#!/bin/sh
# EC2 の中で動く。OpenStreetMap の extract を取ってきて Valhalla の tiles に変換し、S3 に置く。
# 手元からは world-run.sh が SSM で起動する。途中経過は 5 分おきに S3 の build/<prefix>/ に書く。
#   world-build.sh <pbf の URL> <prefix> <バケット> <リージョン> [keep]
# 終わったら(失敗しても)EC2 を止める。keep を付けたときは止めない。
set -eu
PBF_URL=$1
PREFIX=$2
BUCKET=$3
export AWS_DEFAULT_REGION=$4
KEEP=${5:-}
export HOME=/root

IMAGE=ghcr.io/valhalla/valhalla:latest
WORK=/data/$PREFIX
META=s3://$BUCKET/build/$PREFIX
mkdir -p "$WORK/pbf"
cd "$WORK"
exec >>build.log 2>&1
echo "== $(date -u +%FT%TZ) start $PBF_URL"

: > stages.tsv
echo start > stage
echo 0 > peak_mem_kb
echo 0 > peak_disk_kb
began=$(date +%s)

status() { # $1: running / done / failed
  printf '{"state":"%s","stage":"%s","elapsed_seconds":%s,"peak_mem_bytes":%s,"peak_disk_bytes":%s,"disk_used_bytes":%s,"at":"%s"}\n' \
    "$1" "$(cat stage)" "$(($(date +%s) - began))" "$(($(cat peak_mem_kb) * 1024))" "$(($(cat peak_disk_kb) * 1024))" \
    "$(($(du -sk "$WORK" 2>/dev/null | cut -f1) * 1024))" "$(date -u +%FT%TZ)" > status.json
  aws s3 cp --only-show-errors status.json "$META/status.json" || true
  tail -n 40 build.log > tail.log
  aws s3 cp --only-show-errors tail.log "$META/tail.log" || true
}

# 15 秒おきにメモリとディスクの最大を覚え、5 分おきに S3 へ途中経過を書く。
(
  n=0
  while :; do
    mem=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{print t-a}' /proc/meminfo)
    [ "$mem" -le "$(cat peak_mem_kb)" ] || echo "$mem" > peak_mem_kb
    disk=$(df -k --output=used / | tail -1 | tr -d ' ')
    [ "$disk" -le "$(cat peak_disk_kb)" ] || echo "$disk" > peak_disk_kb
    n=$((n + 1))
    [ $((n % 20)) -ne 1 ] || status running
    sleep 15
  done
) &
reporter=$!

finish() {
  code=$?
  kill "$reporter" 2>/dev/null || true
  if [ "$code" = 0 ]; then status done; else status failed; fi
  aws s3 cp --only-show-errors build.log "$META/build.log" || true
  [ "$KEEP" = keep ] || shutdown -h now
}
trap finish EXIT

stage() { # $1: 名前、残り: コマンド
  name=$1
  shift
  echo "$name" > stage
  echo "== $(date -u +%FT%TZ) $name"
  t=$(date +%s)
  "$@"
  printf '%s\t%s\n' "$name" "$(($(date +%s) - t))" >> stages.tsv
}

download() {
  curl -fL --retry 10 --retry-delay 30 -C - -sS -o pbf/data.osm.pbf "$PBF_URL"
  # 同じ場所に md5 があれば照らす(planet と Geofabrik にはある)
  if want=$(curl -fsSL "$PBF_URL.md5" | cut -d' ' -f1) && [ -n "$want" ]; then
    got=$(md5sum pbf/data.osm.pbf | cut -d' ' -f1)
    [ "$want" = "$got" ] || { echo "md5 が合わない: $want != $got"; return 1; }
    echo "md5 ok"
  fi
}
valhalla() { docker run --rm -u 0 -v "$WORK:/data" "$IMAGE" "$@"; }
config() {
  docker pull -q "$IMAGE"
  valhalla sh -c 'valhalla_build_config --mjolnir-tile-dir /data/tiles --mjolnir-admin /data/admins.sqlite \
    --mjolnir-timezone /data/timezones.sqlite > /data/valhalla.json'
}
upload() {
  aws configure set default.s3.max_concurrent_requests 100
  aws s3 sync tiles "s3://$BUCKET/$PREFIX/" --only-show-errors --delete --exclude '*' --include '*.gph'
}

stage download download
stage config config
# 国ごとの通行の決まり(歩行者が通れる道の既定)に使う、行政界のデータ
stage admins valhalla valhalla_build_admins -c /data/valhalla.json /data/pbf/data.osm.pbf
stage tiles valhalla valhalla_build_tiles -c /data/valhalla.json /data/pbf/data.osm.pbf
stage upload upload

echo result > stage
largest=$(find tiles -name '*.gph' -printf '%s %p\n' | sort -n | tail -1)
{
  printf '{\n'
  printf '  "pbf_url": "%s",\n' "$PBF_URL"
  printf '  "pbf_bytes": %s,\n' "$(stat -c %s pbf/data.osm.pbf)"
  printf '  "image": "%s",\n' "$(docker image inspect "$IMAGE" --format '{{index .RepoDigests 0}}')"
  printf '  "valhalla_version": "%s",\n' "$(valhalla valhalla_build_tiles --version 2>/dev/null | head -1)"
  printf '  "instance_type": "%s",\n' "$(curl -s -H "X-aws-ec2-metadata-token: $(curl -s -X PUT -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' http://169.254.169.254/latest/api/token)" http://169.254.169.254/latest/meta-data/instance-type)"
  printf '  "built_at": "%s",\n' "$(date -u +%FT%TZ)"
  printf '  "tiles_bytes": %s,\n' "$(find tiles -name '*.gph' -printf '%s\n' | awk '{s+=$1}END{printf "%d", s}')"
  printf '  "tile_files": %s,\n' "$(find tiles -name '*.gph' | wc -l)"
  printf '  "largest_tile_bytes": %s,\n' "${largest%% *}"
  printf '  "largest_tile": "%s",\n' "${largest#* tiles/}"
  printf '  "peak_mem_bytes": %s,\n' "$(($(cat peak_mem_kb) * 1024))"
  printf '  "peak_disk_bytes": %s,\n' "$(($(cat peak_disk_kb) * 1024))"
  printf '  "stage_seconds": {'
  awk -F'\t' '{printf "%s\"%s\": %s", (NR>1?", ":""), $1, $2}' stages.tsv
  printf '}\n}\n'
} > result.json
aws s3 cp --only-show-errors result.json "$META/result.json"
cat result.json
