# aws-up.sh と aws-down.sh が読む、名前の決まり。アカウント ID はここに書かず、実行のたびに取る。
set -eu
PREFIX=spawnwalk-spike
REGION=$(aws configure get region)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REPO=$PREFIX-valhalla
FUNCTION=$PREFIX-valhalla
ROLE=$PREFIX-valhalla-role
BUCKET=$PREFIX-tiles-$ACCOUNT-$REGION
REGISTRY=$ACCOUNT.dkr.ecr.$REGION.amazonaws.com
IMAGE_URI=$REGISTRY/$REPO:latest
