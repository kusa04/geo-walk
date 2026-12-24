#!/bin/sh
# tiles を作るための EC2 と、そのロールを消す。ディスクは EC2 と一緒に消える。
# バケット(できた tiles)と既定の VPC は残す。
cd "$(dirname "$0")/.."
. scripts/world-common.sh

id=$(instance_id)
if [ -n "$id" ]; then
  # shellcheck disable=SC2086 # 複数あれば、まとめて消す
  aws ec2 terminate-instances --instance-ids $id >/dev/null
  # shellcheck disable=SC2086
  aws ec2 wait instance-terminated --instance-ids $id
  echo "消した: $id"
fi
if aws iam get-role --role-name "$BUILDER" >/dev/null 2>&1; then
  aws iam remove-role-from-instance-profile --instance-profile-name "$BUILDER" --role-name "$BUILDER" 2>/dev/null || true
  aws iam delete-instance-profile --instance-profile-name "$BUILDER" 2>/dev/null || true
  aws iam detach-role-policy --role-name "$BUILDER" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  aws iam delete-role-policy --role-name "$BUILDER" --policy-name tiles-bucket
  aws iam delete-role --role-name "$BUILDER"
  echo "消した: ロール $BUILDER"
fi
echo "残っているディスク(0 件のはず):"
aws ec2 describe-volumes --filters "Name=tag:Name,Values=$BUILDER" --query 'Volumes[].[VolumeId,State,Size]' --output text
