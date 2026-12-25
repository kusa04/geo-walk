#!/bin/sh
# EC2 の中で動く。EC2 のディスクにある planet を Nominatim に取り込み、SQLite のファイルに書き出して、S3 に置く。
# 手元からは world-run.sh が SSM で起動する。途中経過は 5 分おきに S3 の build/<prefix>/ に書く。
#   world-build.sh <planet のパス> <prefix> <バケット> <リージョン> <上限の時間> [keep] [clean-tiles]
# 終わったら(失敗しても)EC2 を止める。keep を付けたときは止めない。上限の時間を過ぎたら、途中でも止まる。
# clean-tiles を付けると、始める前に /data/world/tiles(Valhalla の tiles の作業用。S3 に置いたあとは要らない)を消す。
# 止まるだけで、ディスクは消えない。失敗したら、起こして /data/<prefix> を調べられる。
set -eu
PBF=$1
PREFIX=$2
BUCKET=$3
export AWS_DEFAULT_REGION=$4
MAX_HOURS=$5
KEEP=${6:-}
CLEAN=${7:-}
export HOME=/root

HERE=/opt/nominatim-sqlite
WORK=/data/$PREFIX
META=s3://$BUCKET/build/$PREFIX
IMAGE=nomsqlite-import
mkdir -p "$WORK/pg" "$WORK/aux" "$WORK/out"
cd "$WORK"
exec >>build.log 2>&1
echo "== $(date -u +%FT%TZ) start $PBF"
[ -f "$PBF" ] || { echo "planet がない: $PBF"; exit 1; }

# 止め忘れても課金が続かないように、上限の時間で自分で止まる(起こし直した EC2 では、user-data の仕掛けは働かない)。
shutdown -h "+$((MAX_HOURS * 60))"

: > stages.tsv
echo start > out/stage
echo 0 > peak_mem_kb
echo 0 > peak_disk_kb
began=$(date +%s)

status() { # $1: running / done / failed
  printf '{"state":"%s","stage":"%s","elapsed_seconds":%s,"peak_mem_bytes":%s,"peak_disk_bytes":%s,"disk_free_bytes":%s,"at":"%s"}\n' \
    "$1" "$(cat out/stage)" "$(($(date +%s) - began))" "$(($(cat peak_mem_kb) * 1024))" "$(($(cat peak_disk_kb) * 1024))" \
    "$(($(df -k --output=avail / | tail -1 | tr -d ' ') * 1024))" "$(date -u +%FT%TZ)" > status.json
  aws s3 cp --only-show-errors status.json "$META/status.json" || true
  # まだない記録があっても落ちないようにする(set -e のもとで、ここで落ちると途中経過が止まる)。
  { tail -n 15 build.log; echo "-- measure"; tail -n 15 out/measure.txt; echo "-- import"; tail -c 2000 out/import.log; } > tail.log 2>&1 || true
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
  for f in build.log out/measure.txt out/import.log out/convert.log out/prune.log; do
    [ ! -f "$f" ] || aws s3 cp --only-show-errors "$f" "$META/$(basename "$f")" || true
  done
  [ "$KEEP" = keep ] || shutdown -h now
}
trap finish EXIT

stage() { # $1: 名前、残り: コマンド
  name=$1
  shift
  echo "$name" > out/stage
  echo "== $(date -u +%FT%TZ) $name"
  t=$(date +%s)
  "$@"
  printf '%s\t%s\n' "$name" "$(($(date +%s) - t))" >> stages.tsv
}

clean() {
  df -h /
  if [ "$CLEAN" = clean-tiles ]; then
    rm -rf /data/world/tiles
    df -h /
  fi
}
image() { docker build -q -t "$IMAGE" -f "$HERE/scripts/Dockerfile.import" "$HERE/scripts"; }
run() { # 取り込み用のコンテナで、コマンドを動かす
  docker run --rm --shm-size 16g -e THREADS="$(nproc)" \
    -v "$(dirname "$PBF"):/pbf:ro" -v "$WORK/pg:/pg" -v "$WORK/aux:/aux" -v "$WORK/out:/out" -v "$HERE/scripts:/scripts:ro" \
    "$IMAGE" "$@"
}
import() {
  [ "$(basename "$PBF")" = data.osm.pbf ] || { echo "planet の名前は data.osm.pbf にする"; return 1; }
  run /scripts/world-import.sh
}
prune() { run sh -c '/scripts/prune.sh /out/nominatim.sqlite /out/nominatim-r18.sqlite > /out/prune.log 2>&1'; }
check() {
  run /scripts/world-check.sh /out/nominatim.sqlite /out/check-full.jsonl 1000 > out/check-full.json
  run /scripts/world-check.sh /out/nominatim-r18.sqlite /out/check-r18.jsonl 1000 > out/check-r18.json
  # 要らない行を消す前と後で、答えが同じか
  if cmp -s out/check-full.jsonl out/check-r18.jsonl; then echo same > out/check-same; else echo differ > out/check-same; fi
  cat out/check-same
}
upload() {
  aws configure set default.s3.max_concurrent_requests 20
  for f in nominatim.sqlite nominatim-r18.sqlite; do
    aws s3 cp --only-show-errors "out/$f" "s3://$BUCKET/nominatim/$PREFIX/$f"
  done
  for f in check-full.jsonl check-r18.jsonl check-full.json check-r18.json; do
    aws s3 cp --only-show-errors "out/$f" "$META/$f"
  done
}

stage clean clean
stage image image
stage import import
stage prune prune
stage check check
stage upload upload

echo result > out/stage
{
  printf '{\n'
  printf '  "pbf": "%s",\n' "$PBF"
  printf '  "pbf_bytes": %s,\n' "$(stat -c %s "$PBF")"
  printf '  "built_at": "%s",\n' "$(date -u +%FT%TZ)"
  printf '  "sqlite_bytes": %s,\n' "$(stat -c %s out/nominatim.sqlite)"
  printf '  "sqlite_r18_bytes": %s,\n' "$(stat -c %s out/nominatim-r18.sqlite)"
  printf '  "pg_bytes": %s,\n' "$(($(du -sk pg | cut -f1) * 1024))"
  printf '  "flatnode_bytes": %s,\n' "$(stat -c %s aux/flatnode.file 2>/dev/null || echo 0)"
  printf '  "check_full": %s,\n' "$(cat out/check-full.json)"
  printf '  "check_r18": %s,\n' "$(cat out/check-r18.json)"
  printf '  "check_same_after_prune": "%s",\n' "$(cat out/check-same)"
  printf '  "peak_mem_bytes": %s,\n' "$(($(cat peak_mem_kb) * 1024))"
  printf '  "peak_disk_bytes": %s,\n' "$(($(cat peak_disk_kb) * 1024))"
  printf '  "stage_seconds": {'
  awk -F'\t' '{printf "%s\"%s\": %s", (NR>1?", ":""), $1, $2}' stages.tsv
  printf '}\n}\n'
} > result.json
aws s3 cp --only-show-errors result.json "$META/result.json"
cat result.json
