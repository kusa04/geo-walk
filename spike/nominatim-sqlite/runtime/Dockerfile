# SQLite のファイルだけで Nominatim の逆ジオコーディングを返すコンテナ(arm64)。PostgreSQL は入れない。
# Nominatim の Python フロントエンド(falcon + uvicorn)を起動し、Lambda Web Adapter が呼び出しを HTTP に直す。
FROM ubuntu:24.04 AS build
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 python3-venv python3-dev build-essential pkg-config libicu-dev ca-certificates
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install --no-cache-dir \
      nominatim-api==5.3.3 aiosqlite falcon uvicorn
# SQLite 版だけ「町の点からどこまで離れてよいか」が広いので、PostgreSQL 版(公開サーバー)と同じ値にする。
COPY patch-reverse-distance.py /tmp/patch-reverse-distance.py
RUN /opt/venv/bin/python /tmp/patch-reverse-distance.py

FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 libicu74 libpq5 libsqlite3-mod-spatialite && rm -rf /var/lib/apt/lists/*
COPY --from=build /opt/venv /opt/venv
COPY --from=public.ecr.aws/awsguru/aws-lambda-adapter:1.1.0 /lambda-adapter /opt/extensions/lambda-adapter
ENV AWS_LWA_PORT=8088 AWS_LWA_READINESS_CHECK_PATH=/status \
    PATH=/opt/venv/bin:$PATH PYTHONDONTWRITEBYTECODE=1 \
    NOMINATIM_DATABASE_DSN=sqlite:dbname=/data/nominatim.sqlite \
    NOMINATIM_API_POOL_SIZE=1
COPY entrypoint.sh /entrypoint.sh
CMD ["/entrypoint.sh"]
