#!/bin/bash
# 取り込み用のコンテナの中で動く。全世界の planet を Nominatim に取り込み(行政区域と街だけ、逆ジオコーディング専用)、
# 行政区域の索引を作り直し、固めてから、SQLite のファイルに書き出す。
#   /pbf/data.osm.pbf(読むだけ)、/pg(PostgreSQL のデータ)、/aux(flatnode)、/out(できたものと記録)
# 2 か国で試した import-local.sh を、128 GB の機械に合わせたもの。途中の段の名前は /out/stage に書く。
set -euo pipefail
THREADS=${THREADS:-16}
M=/out/measure.txt
: > "$M"
stage() { echo "$1" > /out/stage; echo "== $(date -u +%FT%TZ) $1" | tee -a "$M"; }

stage initdb
chown postgres /pg
if [ ! -f /pg/PG_VERSION ]; then
  sudo -u postgres /usr/lib/postgresql/16/bin/initdb -D /pg >/dev/null
  # Nominatim の文書が、取り込みのときに薦めている値(メモリが大きい機械向け)。
  # fsync と full_page_writes は、落ちたらやり直す前提で切る。
  cat >> /pg/postgresql.conf <<CONF
shared_buffers = 2GB
maintenance_work_mem = 10GB
autovacuum_work_mem = 2GB
work_mem = 50MB
synchronous_commit = off
max_wal_size = 1GB
checkpoint_timeout = 60min
checkpoint_completion_target = 0.9
random_page_cost = 1.0
wal_level = minimal
max_wal_senders = 0
fsync = off
full_page_writes = off
CONF
fi
sudo -u postgres /usr/lib/postgresql/16/bin/pg_ctl -D /pg -l /pg/log -w start >/dev/null
sudo -u postgres createuser -s nominatim 2>/dev/null || true
sudo -u postgres createuser www-data 2>/dev/null || true
mkdir -p /proj && chown nominatim /proj /out /aux
cd /proj
export NOMINATIM_IMPORT_STYLE=admin
# ノードの座標を、PostgreSQL の表ではなく 1 つのファイルに置くための指定。
# 2026-12-25 に全世界で通したときは、このファイルは作られなかった(理由は調べていない。ディスクは最大 630 GB で足りた)。
export NOMINATIM_FLATNODE_FILE=/aux/flatnode.file
N() { sudo -u nominatim -E env PATH="$PATH" "$@"; }
psql() { sudo -u nominatim psql -d nominatim -At "$@"; }
dbsize() { psql -c "select pg_size_pretty(pg_database_size('nominatim'))"; }

stage import
s=$SECONDS
N nominatim import --osm-file /pbf/data.osm.pbf --reverse-only --threads "$THREADS" > /out/import.log 2>&1
echo "import: $((SECONDS - s)) s" | tee -a "$M"
echo "pg_database_size before freeze: $(dbsize)" | tee -a "$M"

# 取り込み直後は、行政区域の address に街の点(place=city など)が入らない(索引を作る順が、行政区域 → ほか、のため)。
stage reindex
s=$SECONDS
echo "reindex rows: $(psql -c "update placex set indexed_status = 2 where class = 'boundary' and type = 'administrative' and rank_address between 5 and 25")" | tee -a "$M"
N nominatim index --threads "$THREADS" >> /out/import.log 2>&1
echo "reindex boundaries: $((SECONDS - s)) s" | tee -a "$M"

stage freeze
N nominatim freeze >> /out/import.log 2>&1
echo "pg_database_size after freeze: $(dbsize)" | tee -a "$M"

stage convert
rm -f /out/nominatim.sqlite
s=$SECONDS
N nominatim convert -o /out/nominatim.sqlite --without-search --without-details > /out/convert.log 2>&1
echo "convert: $((SECONDS - s)) s" | tee -a "$M"
ls -l /out/nominatim.sqlite | tee -a "$M"

sudo -u postgres /usr/lib/postgresql/16/bin/pg_ctl -D /pg -m fast -w stop >/dev/null
stage converted
