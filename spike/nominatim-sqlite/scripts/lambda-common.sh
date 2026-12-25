# lambda-up.sh と lambda-down.sh が読む、名前の決まり。アカウント ID はここに書かず、実行のたびに取る。
set -eu
NAME=spawnwalk-spike-nominatim
REGION=$(aws configure get region)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REPO=$NAME
FUNCTION=$NAME
ROLE=$NAME-role
REGISTRY=$ACCOUNT.dkr.ecr.$REGION.amazonaws.com
IMAGE_URI=$REGISTRY/$REPO:latest
