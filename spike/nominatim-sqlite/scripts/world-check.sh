#!/bin/bash
# 取り込み用のコンテナの中で動く。SQLite のファイルだけで逆ジオコーディングを引き、答えの要点を 1 行ずつ書き出す。
#   world-check.sh <sqlite> <出力の jsonl> [乱数の地点の数]
# 決まった地点(points.tsv と world-points.tsv)と、乱数の地点を引く。PostgreSQL は動かさない。
set -euo pipefail
DB=$1
OUT=$2
N=${3:-1000}
export NOMINATIM_DATABASE_DSN="sqlite:dbname=$DB" NOMINATIM_API_POOL_SIZE=1
cd /tmp
uvicorn --factory nominatim_api.server.falcon.server:run_wsgi --host 127.0.0.1 --port 8088 --log-level warning &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT
python3 - "$OUT" "$N" <<'PY'
import json, random, sys, time, urllib.request
out, n = sys.argv[1], int(sys.argv[2])
base = "http://127.0.0.1:8088"
for _ in range(600):
    try:
        urllib.request.urlopen(base + "/status", timeout=1); break
    except Exception:
        time.sleep(0.1)
points = []
for path in ("/scripts/points.tsv", "/scripts/world-points.tsv"):
    for line in open(path):
        name, lon, lat = line.split()
        points.append((name, float(lat), float(lon)))
rnd = random.Random(7)
for i in range(n):  # 球面で一様。海の点は「見つからない」が返る
    lat = round(__import__("math").degrees(__import__("math").asin(rnd.uniform(-1, 1))), 5)
    points.append((f"random{i}", lat, round(rnd.uniform(-180, 180), 5)))
times = []
with open(out, "w") as f:
    for name, lat, lon in points:
        url = f"{base}/reverse?format=jsonv2&lat={lat}&lon={lon}&zoom=12&namedetails=1&extratags=1&addressdetails=1&accept-language=en"
        t = time.time()
        try:
            d = json.load(urllib.request.urlopen(url, timeout=120))
        except Exception as e:
            d = {"error": repr(e)}
        times.append(time.time() - t)
        a = d.get("address") or {}
        f.write(json.dumps([name, lat, lon, d.get("osm_type"), d.get("osm_id"), d.get("addresstype"), d.get("name"),
                            (d.get("namedetails") or {}).get("name:ja"), (d.get("namedetails") or {}).get("name:en"),
                            (d.get("extratags") or {}).get("wikidata"), a.get("country_code"), a, d.get("error")],
                           ensure_ascii=False, sort_keys=True) + "\n")
times.sort()
print(json.dumps({"queries": len(times), "first_s": round(times and times[0] or 0, 4), "median_s": round(times[len(times) // 2], 4),
                  "p95_s": round(times[int(len(times) * 0.95)], 4), "max_s": round(times[-1], 4)}))
PY
