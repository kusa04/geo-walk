#!/bin/sh
# 取り込みの途中経過を見る(EC2 が 5 分おきに S3 へ書いたもの)。
#   world-status.sh <prefix>
cd "$(dirname "$0")/.."
. scripts/world-common.sh
aws s3 cp --only-show-errors "s3://$BUCKET/build/$1/status.json" -
aws s3 cp --only-show-errors "s3://$BUCKET/build/$1/tail.log" - | tr '\r' '\n' | tail -n "${LINES_SHOWN:-50}"
