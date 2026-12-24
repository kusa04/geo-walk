#!/bin/sh
# 全世界の tiles を作るための資源を用意する。ここで EC2 が起動し、課金が始まる。
#   既定の VPC(なければ)、S3 の非公開のバケット、EC2 に渡すロール、EC2(オンデマンド)
# EC2 に SSH の口は開けない。コマンドは SSM で送る(world-run.sh)。終わったら world-down.sh で消す。
cd "$(dirname "$0")/.."
. scripts/world-common.sh

echo "== 既定の VPC"
vpc=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
if [ "$vpc" = None ]; then
  vpc=$(aws ec2 create-default-vpc --query Vpc.VpcId --output text)
  echo "作った: $vpc"
fi

echo "== S3 のバケット(非公開)"
aws s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1 || aws s3api create-bucket --bucket "$BUCKET" \
  --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

echo "== EC2 に渡すロール(SSM でコマンドを受けることと、このバケットを読み書きすることだけ)"
if ! aws iam get-role --role-name "$BUILDER" >/dev/null 2>&1; then
  aws iam create-role --role-name "$BUILDER" --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  aws iam attach-role-policy --role-name "$BUILDER" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  aws iam put-role-policy --role-name "$BUILDER" --policy-name tiles-bucket --policy-document \
    "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"s3:GetObject\",\"s3:PutObject\",\"s3:DeleteObject\",\"s3:AbortMultipartUpload\"],\"Resource\":\"arn:aws:s3:::$BUCKET/*\"},{\"Effect\":\"Allow\",\"Action\":\"s3:ListBucket\",\"Resource\":\"arn:aws:s3:::$BUCKET\"}]}"
  aws iam create-instance-profile --instance-profile-name "$BUILDER" >/dev/null
  aws iam add-role-to-instance-profile --instance-profile-name "$BUILDER" --role-name "$BUILDER"
  sleep 15 # instance profile が使えるようになるまで少しかかる
fi

echo "== EC2"
id=$(instance_id)
if [ -n "$id" ]; then
  echo "すでにある: $id"
  exit 0
fi
ami=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64 \
  --query Parameter.Value --output text)
# 止め忘れても課金が続かないように、起動から 48 時間で自分で止まる。
# 止まったあとに残るのはディスクの料金だけ。world-down.sh で消す。
userdata=$(mktemp)
cat > "$userdata" <<'USERDATA'
#!/bin/sh
shutdown -h +2880
dnf install -y docker
systemctl enable --now docker
USERDATA
id=$(aws ec2 run-instances --image-id "$ami" --instance-type "$INSTANCE_TYPE" \
  --iam-instance-profile Name="$BUILDER" \
  --instance-initiated-shutdown-behavior stop \
  --metadata-options HttpTokens=required \
  --block-device-mappings "[{\"DeviceName\":\"/dev/xvda\",\"Ebs\":{\"VolumeSize\":$DISK_GB,\"VolumeType\":\"gp3\",\"Iops\":6000,\"Throughput\":500,\"DeleteOnTermination\":true,\"Encrypted\":true}}]" \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$BUILDER}]" "ResourceType=volume,Tags=[{Key=Name,Value=$BUILDER}]" \
  --user-data "file://$userdata" \
  --query 'Instances[0].InstanceId' --output text)
rm -f "$userdata"
echo "起動した: $id ($INSTANCE_TYPE, $DISK_GB GB)"
aws ec2 wait instance-running --instance-ids "$id"
echo "SSM につながるのを待つ"
i=0
until [ "$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" \
  --query 'InstanceInformationList[0].PingStatus' --output text)" = Online ]; do
  i=$((i + 1))
  [ "$i" -lt 60 ] || { echo "SSM につながらない" >&2; exit 1; }
  sleep 5
done
echo "つながった"
