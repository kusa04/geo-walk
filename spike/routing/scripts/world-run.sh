#!/bin/sh
# EC2 の中で world-build.sh を起動する。起動したらすぐ戻る(変換は EC2 の中で続く)。
#   world-run.sh <pbf の URL> <prefix> [keep]
# 例: world-run.sh https://planet.openstreetmap.org/pbf/planet-latest.osm.pbf world
cd "$(dirname "$0")/.."
. scripts/world-common.sh
url=$1
prefix=$2
keep=${3:-}

id=$(instance_id)
[ -n "$id" ] || { echo "EC2 がない。先に world-up.sh を実行する" >&2; exit 1; }
aws s3 cp --only-show-errors scripts/world-build.sh "s3://$BUCKET/build/world-build.sh"
cmd="aws s3 cp --only-show-errors s3://$BUCKET/build/world-build.sh /opt/world-build.sh && systemd-run --unit=tiles-$prefix /bin/sh /opt/world-build.sh $url $prefix $BUCKET $REGION $keep"
cid=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunShellScript \
  --parameters "{\"commands\":[\"$cmd\"]}" --query Command.CommandId --output text)
sleep 5
aws ssm get-command-invocation --command-id "$cid" --instance-id "$id" \
  --query '[Status,StandardOutputContent,StandardErrorContent]' --output text
