# world-*.sh が読む、名前の決まり。Valhalla の tiles を作るスクリプト(spike/routing/scripts/world-common.sh)と同じ
# バケットと EC2 を使う。アカウント ID はここに書かず、実行のたびに取る。
set -eu
REGION=$(aws configure get region)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
BUCKET=spawnwalk-tiles-$ACCOUNT-$REGION
BUILDER=spawnwalk-tiles-builder # EC2 の Name タグ

instance_id() {
  aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$BUILDER" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].InstanceId' --output text
}
