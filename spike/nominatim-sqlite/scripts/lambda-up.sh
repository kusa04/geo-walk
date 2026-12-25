#!/bin/sh
# SQLite の Nominatim を実際の Lambda に載せて測るための資源を作る。測り終えたら lambda-down.sh で全部消す。
#   ECR のリポジトリ、IAM のロール(ログを書くことだけ)、Lambda の関数
# インターネットから呼べる口(Function URL)は作らない。呼ぶのは aws lambda invoke だけ。
#   lambda-up.sh <sqlite のファイル(spike/nominatim-sqlite からの相対パス)> [メモリ MB=2048]
cd "$(dirname "$0")/.."
. scripts/lambda-common.sh
DB=$1
MEMORY=${2:-2048}
[ -f "$DB" ] || { echo "ファイルがない: $DB" >&2; exit 1; }

echo "== イメージを作って ECR に置く"
aws ecr describe-repositories --repository-names "$REPO" >/dev/null 2>&1 || aws ecr create-repository --repository-name "$REPO" >/dev/null
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
docker build -q --platform linux/arm64 -t nomsqlite-runtime runtime
# Lambda は、複数の構成をまとめた manifest を受け付けない。provenance を付けずに arm64 だけで作る。
docker buildx build --platform linux/arm64 --provenance=false -f runtime/Dockerfile.lambda --build-arg DB="$DB" -t "$IMAGE_URI" --push .

echo "== IAM のロール(ログを書くことだけ)"
if ! aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  aws iam create-role --role-name "$ROLE" --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole
  sleep 10 # ロールが使えるようになるまで少しかかる
fi

echo "== Lambda の関数"
if aws lambda get-function --function-name "$FUNCTION" >/dev/null 2>&1; then
  aws lambda update-function-code --function-name "$FUNCTION" --image-uri "$IMAGE_URI" >/dev/null
else
  aws lambda create-function --function-name "$FUNCTION" --package-type Image --code ImageUri="$IMAGE_URI" \
    --architectures arm64 --role "arn:aws:iam::$ACCOUNT:role/$ROLE" \
    --memory-size "$MEMORY" --timeout 120 >/dev/null
fi
aws lambda wait function-active-v2 --function-name "$FUNCTION"
aws lambda wait function-updated-v2 --function-name "$FUNCTION"
echo "できた: $FUNCTION"
