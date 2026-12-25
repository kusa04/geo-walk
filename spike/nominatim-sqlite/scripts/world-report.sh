#!/bin/sh
# EC2 の中で動く。15 秒おきにメモリとディスクの最大を覚え、5 分おきに S3 へ途中経過を書く。
# world-build.sh の中の同じ仕掛けが落ちたときに、取り込みを止めずに別の unit として起こすためのもの。
#   world-report.sh <prefix> <バケット> <リージョン> <始まった時刻(epoch 秒)>
PREFIX=$1
BUCKET=$2
export AWS_DEFAULT_REGION=$3
began=$4
export HOME=/root
cd "/data/$PREFIX"
META=s3://$BUCKET/build/$PREFIX
n=0
while [ "$(cat out/stage)" != result ]; do
  mem=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{print t-a}' /proc/meminfo)
  [ "$mem" -le "$(cat peak_mem_kb)" ] || echo "$mem" > peak_mem_kb
  disk=$(df -k --output=used / | tail -1 | tr -d ' ')
  [ "$disk" -le "$(cat peak_disk_kb)" ] || echo "$disk" > peak_disk_kb
  n=$((n + 1))
  if [ $((n % 20)) -eq 1 ]; then
    printf '{"state":"running","stage":"%s","elapsed_seconds":%s,"peak_mem_bytes":%s,"peak_disk_bytes":%s,"disk_free_bytes":%s,"at":"%s"}\n' \
      "$(cat out/stage)" "$(($(date +%s) - began))" "$(($(cat peak_mem_kb) * 1024))" "$(($(cat peak_disk_kb) * 1024))" \
      "$(($(df -k --output=avail / | tail -1 | tr -d ' ') * 1024))" "$(date -u +%FT%TZ)" > status-r.json
    aws s3 cp --only-show-errors status-r.json "$META/status.json"
    { tail -n 15 build.log; echo "-- measure"; tail -n 15 out/measure.txt; echo "-- import"; tail -n 15 out/import.log; } > tail-r.log 2>&1
    aws s3 cp --only-show-errors tail-r.log "$META/tail.log"
  fi
  sleep 15
done
