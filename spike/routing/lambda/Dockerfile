# Valhalla を Lambda で動かすためのコンテナイメージ(arm64)。
# Valhalla の HTTP サーバーをそのまま起動し、Lambda Web Adapter が Lambda の呼び出しを HTTP に直して渡す。

# tiles を作ったときと同じ版の Valhalla で読む。作った版は results/world-tiles.json の image にある。
ARG VALHALLA_IMAGE=ghcr.io/valhalla/valhalla:latest

# 非公開の S3 から tile を読むための中継(tileproxy/)
FROM golang:1.27-alpine AS tileproxy
WORKDIR /src
COPY tileproxy/go.mod tileproxy/go.sum ./
RUN go mod download
COPY tileproxy/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /tileproxy .

FROM ${VALHALLA_IMAGE}

# Lambda の拡張として動く adapter。Lambda の外(手元の docker run)では何もしない。
COPY --from=public.ecr.aws/awsguru/aws-lambda-adapter:1.1.0 /lambda-adapter /opt/extensions/lambda-adapter
ENV AWS_LWA_PORT=8002 \
    AWS_LWA_READINESS_CHECK_PATH=/status

COPY --from=tileproxy /tileproxy /usr/local/bin/tileproxy

# 設定はビルドのときに作っておく(起動のたびに Python を動かさない)。
# tiles の読み込み元だけは、起動のときに差し替える(entrypoint.sh)。
#  - tile_dir: Lambda で書けるのは /tmp だけなので、取ってきた tile は /tmp に貯める
#  - use_connectivity: tile を持たずに起動するので、切る(切らないと、どの経路も断られる)
RUN valhalla_build_config \
      --mjolnir-tile-dir /tmp/tiles \
      --mjolnir-tile-url '__TILE_URL__' \
      --loki-use-connectivity False \
      > /etc/valhalla.json

COPY entrypoint.sh /entrypoint.sh
CMD ["/entrypoint.sh"]
