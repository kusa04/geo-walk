#!/bin/sh
# zoom=12 に要らない行(rank_address も rank_search も 18 を超える行)を SQLite から消して詰める。
# rank_address だけで消すと、rank_search が 18 以下の行政区域(検索はこちらも見る)まで消えて、答えが粗くなる。使い方: prune.sh <元> <先>
# VACUUM は行番号を振り直すので、空間索引(行番号で表を指す)は消してから詰め、作り直す。
set -eu
cp "$1" "$2"
sqlite3 "$2" <<SQL
.load mod_spatialite
select DisableSpatialIndex('placex', 'geometry'), DisableSpatialIndex('placex_place_node_areas', 'geometry'), DisableSpatialIndex('country_osm_grid', 'geometry');
drop table idx_placex_geometry; drop table idx_placex_place_node_areas_geometry; drop table idx_country_osm_grid_geometry;
delete from placex_place_node_areas where place_id in (select place_id from placex where rank_address > 18 and rank_search > 18);
delete from place_addressline where place_id in (select place_id from placex where rank_address > 18 and rank_search > 18);
delete from placex where rank_address > 18 and rank_search > 18;
vacuum;
select CreateSpatialIndex('placex', 'geometry'), CreateSpatialIndex('placex_place_node_areas', 'geometry'), CreateSpatialIndex('country_osm_grid', 'geometry');
select 'placex rows', count(*) from placex;
select name, round(sum(pgsize)/1048576.0,1) mb from dbstat group by name order by 2 desc limit 8;
SQL
ls -l "$2"
