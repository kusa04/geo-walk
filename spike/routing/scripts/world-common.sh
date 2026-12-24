# world-*.sh が読む、名前の決まり。アカウント ID はここに書かず、実行のたびに取る。
# バケットは本番でも使うので、消すスクリプトは作らない(spike の aws-down.sh の対象でもない)。
set -eu
REGION=$(aws configure get region)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
BUCKET=spawnwalk-tiles-$ACCOUNT-$REGION
BUILDER=spawnwalk-tiles-builder # EC2 の Name タグ、ロール、instance profile に同じ名前を使う
INSTANCE_TYPE="${INSTANCE_TYPE:-r7g.4xlarge}" # 16 vCPU、128 GB、arm64
DISK_GB="${DISK_GB:-800}"

instance_id() {
  aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$BUILDER" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].InstanceId' --output text
}
