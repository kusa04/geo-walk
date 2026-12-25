#!/usr/bin/env python3
"""SQLite のファイルで乱数の地点を引き、答えの要点を 1 行ずつ書き出す。使い方: dump-random.py <sqlite> <出力> [件数]"""
import json, pathlib, random, subprocess, sys, time, urllib.request

db, out, n = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 1000
NAME = "nomsqlite-dump"
subprocess.run(["docker", "rm", "-f", NAME], capture_output=True)
subprocess.run(["docker", "run", "-d", "--name", NAME, "--read-only", "-v", "/tmp", "--user", "993:990",
                "-v", f"{db}:/data/nominatim.sqlite:ro", "-p", "127.0.0.1:8089:8088",
                "nomsqlite-runtime", "sh", "-c",
                "cd /tmp && exec uvicorn --factory nominatim_api.server.falcon.server:run_wsgi --host 0.0.0.0 --port 8088 --log-level warning"],
               check=True, capture_output=True)
for _ in range(100):
    try:
        urllib.request.urlopen("http://127.0.0.1:8089/status", timeout=1); break
    except Exception:
        time.sleep(0.1)
rnd = random.Random(7)
with open(out, "w") as f:
    for _ in range(n):
        lat, lon = round(rnd.uniform(55.5, 69.5), 5), round(rnd.uniform(11.5, 31), 5)
        url = f"http://127.0.0.1:8089/reverse?format=jsonv2&lat={lat}&lon={lon}&zoom=12&namedetails=1&extratags=1&addressdetails=1&accept-language=en"
        d = json.load(urllib.request.urlopen(url, timeout=60))
        a = d.get("address") or {}
        f.write(json.dumps([lat, lon, d.get("osm_type"), d.get("osm_id"), d.get("name"), (d.get("namedetails") or {}).get("name:ja"),
                            (d.get("extratags") or {}).get("wikidata"), a.get("country_code"), a, d.get("error")], ensure_ascii=False, sort_keys=True) + "\n")
subprocess.run(["docker", "rm", "-f", NAME], capture_output=True)
