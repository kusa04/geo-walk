#!/bin/sh
# 止まっている EC2(Valhalla の tiles を作ったもの)を起こし、その中で world-build.sh を起動する。
# 起動したらすぐ戻る(取り込みは EC2 の中で続く)。ここで EC2 が動き出し、課金が始まる。
#   world-run.sh <prefix> [上限の時間] [keep] [clean-tiles]
# 例: world-run.sh nominatim-world 20 '' clean-tiles
cd "$(dirname "$0")/.."
. scripts/world-common.sh
prefix=$1
max_hours=${2:-20}
keep=${3:-}
clean=${4:-}
pbf=${PBF:-/data/world/pbf/data.osm.pbf}

id=$(instance_id)
[ -n "$id" ] || { echo "EC2 がない" >&2; exit 1; }
state=$(aws ec2 describe-instances --instance-ids "$id" --query 'Reservations[0].Instances[0].State.Name' --output text)
echo "EC2: $id ($state)"
case $state in
  stopped) aws ec2 start-instances --instance-ids "$id" >/dev/null ;;
  running) ;;
  *) echo "この状態からは始めない: $state" >&2; exit 1 ;;
esac
aws ec2 wait instance-running --instance-ids "$id"
echo "SSM につながるのを待つ"
i=0
until [ "$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" \
  --query 'InstanceInformationList[0].PingStatus' --output text)" = Online ]; do
  i=$((i + 1))
  [ "$i" -lt 60 ] || { echo "SSM につながらない" >&2; exit 1; }
  sleep 5
done

tar czf /tmp/nominatim-sqlite-scripts.tgz scripts runtime
aws s3 cp --only-show-errors /tmp/nominatim-sqlite-scripts.tgz "s3://$BUCKET/build/$prefix/scripts.tgz"
rm -f /tmp/nominatim-sqlite-scripts.tgz
unit=nominatim-$prefix-$(date +%s)
cmd="rm -rf /opt/nominatim-sqlite && mkdir -p /opt/nominatim-sqlite && aws s3 cp --only-show-errors s3://$BUCKET/build/$prefix/scripts.tgz /tmp/s.tgz && tar xzf /tmp/s.tgz -C /opt/nominatim-sqlite && systemctl is-active docker && systemd-run --unit=$unit /bin/sh /opt/nominatim-sqlite/scripts/world-build.sh $pbf $prefix $BUCKET $REGION $max_hours '$keep' '$clean'"
cid=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunShellScript \
  --parameters "{\"commands\":[\"$cmd\"]}" --query Command.CommandId --output text)
sleep 8
aws ssm get-command-invocation --command-id "$cid" --instance-id "$id" \
  --query '[Status,StandardOutputContent,StandardErrorContent]' --output text
