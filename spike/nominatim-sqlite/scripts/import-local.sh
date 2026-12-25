#!/bin/bash
# 取り込み用のコンテナの中で動く(2 か国の試し)。--no-updates を付けずに取り込み、行政区域だけ索引を作り直してから freeze し、書き出す。
# 取り込み直後は、行政区域の address に街の点(place=city など)が入らない(索引を作る順が行政区域 → ほか、のため)。
set -euo pipefail
M=/out/measure2.txt
: > "$M"
chown postgres /pg
sudo -u postgres /usr/lib/postgresql/16/bin/initdb -D /pg >/dev/null
cat >> /pg/postgresql.conf <<CONF
shared_buffers = 1GB
maintenance_work_mem = 1GB
work_mem = 50MB
synchronous_commit = off
max_wal_size = 2GB
fsync = off
full_page_writes = off
CONF
sudo -u postgres /usr/lib/postgresql/16/bin/pg_ctl -D /pg -l /pg/log -w start >/dev/null
sudo -u postgres createuser -s nominatim
sudo -u postgres createuser www-data
mkdir -p /proj && chown nominatim /proj /out
cd /proj
export NOMINATIM_IMPORT_STYLE=admin
N() { sudo -u nominatim -E env PATH="$PATH" "$@"; }
psql() { sudo -u nominatim psql -d nominatim -At "$@"; }
s=$SECONDS
N nominatim import --osm-file /data/merged.osm.pbf --reverse-only --threads 6 > /out/import2.log 2>&1
echo "import (no freeze): $((SECONDS - s)) s" | tee -a "$M"
echo "pg_database_size before freeze: $(psql -c "select pg_size_pretty(pg_database_size('nominatim'))")" | tee -a "$M"
s=$SECONDS
echo "reindex rows: $(psql -c "update placex set indexed_status = 2 where class = 'boundary' and type = 'administrative' and rank_address between 5 and 25")" | tee -a "$M"
N nominatim index --threads 6 >> /out/import2.log 2>&1
echo "reindex boundaries: $((SECONDS - s)) s" | tee -a "$M"
N nominatim freeze >> /out/import2.log 2>&1
psql -c "vacuum full" >/dev/null
echo "pg_database_size after freeze: $(psql -c "select pg_size_pretty(pg_database_size('nominatim'))")" | tee -a "$M"
rm -f /out/nominatim2.sqlite
s=$SECONDS
N nominatim convert -o /out/nominatim2.sqlite --without-search --without-details > /out/convert2.log 2>&1
echo "convert: $((SECONDS - s)) s" | tee -a "$M"
ls -l /out/nominatim2.sqlite | tee -a "$M"
sudo -u postgres /usr/lib/postgresql/16/bin/pg_ctl -D /pg -m fast -w stop >/dev/null
echo done | tee -a "$M"
