#!/bin/sh
# Valhalla を実際の Lambda に載せて測るための資源を作る。測り終えたら aws-down.sh で全部消す。
#   ECR のリポジトリ、S3 の非公開のバケット(tiles)、IAM のロール、Lambda の関数
# インターネットから呼べる口(Function URL)は作らない。呼ぶのは aws lambda invoke だけ。
cd "$(dirname "$0")/.."
. scripts/aws-common.sh

echo "== ECR にイメージを置く"
aws ecr describe-repositories --repository-names "$REPO" >/dev/null 2>&1 || aws ecr create-repository --repository-name "$REPO" >/dev/null
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
# Lambda は、複数の構成をまとめた manifest を受け付けない。provenance を付けずに arm64 だけで作る。
docker buildx build --platform linux/arm64 --provenance=false -t "$IMAGE_URI" --push lambda

echo "== S3 に tiles を置く(非公開)"
aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null || aws s3api create-bucket --bucket "$BUCKET" \
  --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3 sync data/tiles "s3://$BUCKET/base" --only-show-errors
[ -d data/kanto/tiles ] && aws s3 sync data/kanto/tiles "s3://$BUCKET/kanto" --only-show-errors

echo "== IAM のロール(ログを書くことと、このバケットを読むことだけ)"
if ! aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  aws iam create-role --role-name "$ROLE" --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole
  aws iam put-role-policy --role-name "$ROLE" --policy-name read-tiles --policy-document \
    "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"s3:GetObject\",\"Resource\":\"arn:aws:s3:::$BUCKET/*\"},{\"Effect\":\"Allow\",\"Action\":\"s3:ListBucket\",\"Resource\":\"arn:aws:s3:::$BUCKET\"}]}"
  sleep 10 # ロールが使えるようになるまで少しかかる
fi

echo "== Lambda の関数"
if aws lambda get-function --function-name "$FUNCTION" >/dev/null 2>&1; then
  aws lambda update-function-code --function-name "$FUNCTION" --image-uri "$IMAGE_URI" >/dev/null
else
  aws lambda create-function --function-name "$FUNCTION" --package-type Image --code ImageUri="$IMAGE_URI" \
    --architectures arm64 --role "arn:aws:iam::$ACCOUNT:role/$ROLE" \
    --memory-size 2048 --timeout 120 --ephemeral-storage Size=2048 \
    --environment "Variables={TILE_BUCKET=$BUCKET,TILE_PREFIX=base}" >/dev/null
fi
aws lambda wait function-updated-v2 --function-name "$FUNCTION" 2>/dev/null || aws lambda wait function-updated --function-name "$FUNCTION"
echo "できた: $FUNCTION"
