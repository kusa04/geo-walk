#!/bin/sh
# 全世界の tiles(world-up.sh のバケット)を、実際の Lambda から読めるかを確かめるための資源を作る。
#   ECR のリポジトリ、IAM のロール、Lambda の関数。名前は aws-up.sh と同じなので、消すのは aws-down.sh。
# aws-up.sh との違いは 2 つ。tiles を置かない(もうある)ことと、tiles を作ったのと同じ版の Valhalla で
# イメージを作ること。インターネットから呼べる口(Function URL)は作らない。
cd "$(dirname "$0")/.."
. scripts/aws-common.sh
SPIKE_BUCKET=$BUCKET
. scripts/world-common.sh # BUCKET を全世界の tiles のバケットに替える
[ "$BUCKET" != "$SPIKE_BUCKET" ] || exit 1
valhalla=$(sed -n 's/.*"image": "\(.*\)",/\1/p' results/world-tiles.json)
[ -n "$valhalla" ] || { echo "results/world-tiles.json に image がない" >&2; exit 1; }

echo "== ECR にイメージを置く($valhalla)"
aws ecr describe-repositories --repository-names "$REPO" >/dev/null 2>&1 || aws ecr create-repository --repository-name "$REPO" >/dev/null
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
docker buildx build --platform linux/arm64 --provenance=false --build-arg VALHALLA_IMAGE="$valhalla" -t "$IMAGE_URI" --push lambda

echo "== IAM のロール(ログを書くことと、全世界の tiles のバケットを読むことだけ)"
if ! aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  aws iam create-role --role-name "$ROLE" --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole
  aws iam put-role-policy --role-name "$ROLE" --policy-name read-tiles --policy-document \
    "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"s3:GetObject\",\"Resource\":\"arn:aws:s3:::$BUCKET/world/*\"},{\"Effect\":\"Allow\",\"Action\":\"s3:ListBucket\",\"Resource\":\"arn:aws:s3:::$BUCKET\"}]}"
  sleep 10 # ロールが使えるようになるまで少しかかる
fi

echo "== Lambda の関数"
if aws lambda get-function --function-name "$FUNCTION" >/dev/null 2>&1; then
  aws lambda update-function-code --function-name "$FUNCTION" --image-uri "$IMAGE_URI" >/dev/null
else
  aws lambda create-function --function-name "$FUNCTION" --package-type Image --code ImageUri="$IMAGE_URI" \
    --architectures arm64 --role "arn:aws:iam::$ACCOUNT:role/$ROLE" \
    --memory-size 2048 --timeout 120 --ephemeral-storage Size=2048 \
    --environment "Variables={TILE_BUCKET=$BUCKET,TILE_PREFIX=world}" >/dev/null
fi
aws lambda wait function-updated-v2 --function-name "$FUNCTION" 2>/dev/null || aws lambda wait function-updated --function-name "$FUNCTION"
echo "できた: $FUNCTION"
