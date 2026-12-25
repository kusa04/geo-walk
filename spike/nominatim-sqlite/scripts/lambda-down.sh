#!/bin/sh
# lambda-up.sh が作った資源を全部消す。S3 の SQLite は消さない。
cd "$(dirname "$0")/.."
. scripts/lambda-common.sh
set +e
aws lambda delete-function --function-name "$FUNCTION" && echo "消した: Lambda $FUNCTION"
aws logs delete-log-group --log-group-name "/aws/lambda/$FUNCTION" && echo "消した: ログ"
aws iam detach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole
aws iam delete-role --role-name "$ROLE" && echo "消した: ロール $ROLE"
aws ecr delete-repository --repository-name "$REPO" --force >/dev/null && echo "消した: ECR $REPO"
