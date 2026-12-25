#!/usr/bin/env python3
"""SQLite だけの Nominatim を、Lambda をまねた環境で動かして測り、公開サーバーの答えと比べる。

まねるもの: Runtime Interface Emulator と Function URL の event、読み取り専用(書けるのは /tmp だけ)、
root でないユーザー、メモリの上限。SQLite のファイルは読み取り専用で /data に付ける。

使い方: lambda-local-test.py <sqlite のファイル> [メモリ MB]
"""
import json
import pathlib
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
DB = pathlib.Path(sys.argv[1]).resolve()
MEMORY_MB = int(sys.argv[2]) if len(sys.argv) > 2 else 2048
IMAGE, NAME, RIE_PORT = "nomsqlite-runtime", "nomsqlite-runtime-test", 9000
INVOKE = f"http://localhost:{RIE_PORT}/2015-03-31/functions/function/invocations"
QUERY = "format=jsonv2&lat={lat}&lon={lon}&zoom=12&namedetails=1&extratags=1&addressdetails=1&accept-language=en"


def invoke(path, query):
    event = {
        "version": "2.0", "routeKey": "$default", "rawPath": path, "rawQueryString": query,
        "headers": {"host": "local"},
        "requestContext": {"http": {"method": "GET", "path": path, "protocol": "HTTP/1.1", "sourceIp": "127.0.0.1"},
                           "stage": "$default"},
        "isBase64Encoded": False,
    }
    req = urllib.request.Request(INVOKE, json.dumps(event).encode(), {"Content-Type": "application/json"})
    start = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            out = json.load(resp)
    except urllib.error.HTTPError as e:
        out = {"statusCode": e.code, "body": e.read().decode(errors="replace")}
    return out.get("statusCode"), out.get("body", ""), (time.perf_counter() - start) * 1000


def start_container():
    subprocess.run(["docker", "rm", "-f", "-v", NAME], capture_output=True)
    subprocess.run([
        "docker", "run", "-d", "--name", NAME,
        "--read-only", "-v", "/tmp", "--user", "993:990", "--memory", f"{MEMORY_MB}m",
        "-e", "AWS_LAMBDA_FUNCTION_TIMEOUT=120", "-e", f"AWS_LAMBDA_FUNCTION_MEMORY_SIZE={MEMORY_MB}",
        "-v", f"{ROOT / 'rie'}:/aws-lambda:ro", "-v", f"{DB}:/data/nominatim.sqlite:ro",
        "-p", f"127.0.0.1:{RIE_PORT}:8080",
        "--entrypoint", "/aws-lambda/aws-lambda-rie", IMAGE, "/entrypoint.sh",
    ], check=True, capture_output=True)
    for _ in range(50):
        try:
            urllib.request.urlopen(f"http://localhost:{RIE_PORT}/", timeout=1)
        except urllib.error.HTTPError:
            return
        except Exception:
            time.sleep(0.1)


def init_ms():
    logs = subprocess.run(["docker", "logs", NAME], capture_output=True, text=True)
    m = re.search(r"INIT REPORT\(durationMs: ([0-9.]+)", logs.stdout + logs.stderr)
    return float(m.group(1)) if m else -1


def memory():
    return subprocess.run(["docker", "stats", "--no-stream", "--format", "{{.MemUsage}}", NAME],
                          capture_output=True, text=True).stdout.split("/")[0].strip()


def summary(d):
    nd, et, a = d.get("namedetails") or {}, d.get("extratags") or {}, d.get("address") or {}
    return {
        "osm": f"{d.get('osm_type')}/{d.get('osm_id')}", "rank": d.get("place_rank"), "name": d.get("name"),
        "name:ja": nd.get("name:ja"), "name:en": nd.get("name:en"), "wikidata": et.get("wikidata"),
        "cc": a.get("country_code"), "error": d.get("error"),
        "address": {k: v for k, v in a.items() if not k.startswith("ISO")},
    }


def main():
    points = [line.split("\t") for line in (ROOT / "scripts" / "points.tsv").read_text().splitlines() if line]
    start_container()
    rows, same = [], 0
    for i, (name, lon, lat) in enumerate(points):
        status, body, ms = invoke("/reverse", QUERY.format(lat=lat, lon=lon))
        if i == 0:
            print(f"init {init_ms():.0f} ms / 1 回目 {ms:.0f} ms / 1 回目のあとのメモリ {memory()}")
        try:
            local = summary(json.loads(body))
        except Exception:
            local = {"error": f"{status} {body[:200]}"}
        public = summary(json.loads((ROOT / "out" / "public" / f"{name}.json").read_text()))
        ok = local == public
        same += ok
        rows.append((name, ms, ok, local, public))
    for name, ms, ok, local, public in rows:
        print(f"\n{name}: {ms:.0f} ms / {'同じ' if ok else '違う'}")
        print("  sqlite:", json.dumps({k: v for k, v in local.items() if k != 'address'}, ensure_ascii=False))
        if not ok:
            print("  public:", json.dumps({k: v for k, v in public.items() if k != 'address'}, ensure_ascii=False))
            if local.get("address") != public.get("address"):
                print("  sqlite address:", json.dumps(local.get("address"), ensure_ascii=False))
                print("  public address:", json.dumps(public.get("address"), ensure_ascii=False))
    # 2 回目からの時間: 同じ地点をもう 1 周と、ばらばらの地点
    times = sorted(invoke("/reverse", QUERY.format(lat=lat, lon=lon))[2] for _, lon, lat in points)
    print(f"\n一致 {same}/{len(points)}")
    print(f"2 周目: 中央 {times[len(times) // 2]:.0f} ms / 最大 {times[-1]:.0f} ms / メモリ {memory()}")
    import random
    rnd = random.Random(1)
    t2, hits = [], 0
    for _ in range(200):
        status, body, ms = invoke("/reverse", QUERY.format(lat=rnd.uniform(55.5, 69.5), lon=rnd.uniform(11.5, 31)))
        t2.append(ms)
        hits += '"osm_id"' in body
    t2.sort()
    print(f"乱数 200 地点: 中央 {t2[100]:.0f} ms / 95% {t2[190]:.0f} ms / 最大 {t2[-1]:.0f} ms / 答えあり {hits} / メモリ {memory()}")
    if "--keep" not in sys.argv:
        subprocess.run(["docker", "rm", "-f", "-v", NAME], capture_output=True)


if __name__ == "__main__":
    main()
