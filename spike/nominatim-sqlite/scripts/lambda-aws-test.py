#!/usr/bin/env python3
"""実際の Lambda に載せた SQLite の Nominatim(scripts/lambda-up.sh で作る)を測り、公開サーバーの答えと比べる。

1. cold を何回か: 関数の設定を書き換えて新しい実行環境に替え、/status → /reverse(1 本目)→ /reverse(2 本目)を呼ぶ。
   Init Duration(起動)と、1 本目の時間(イメージからファイルを読むところから)を見る。
2. warm で、public-answers/world-167.jsonl の地点を全部引き、公開サーバーの答えと比べる。
3. 同じ地点を、同じ実行環境で続けてもう一度引く(ファイルの要る部分を読み終えたあとの速さ)。
時間は 2 つ取る。「手元から」は aws lambda invoke の往復、「Lambda の中」は Lambda が出す REPORT の Duration。

使い方: scripts/lambda-aws-test.py [メモリ MB=2048] [cold の回数=5]
"""
import base64
import json
import pathlib
import re
import statistics
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
MEMORY_MB = int(sys.argv[1]) if len(sys.argv) > 1 else 2048
COLDS = int(sys.argv[2]) if len(sys.argv) > 2 else 5
FUNCTION = "spawnwalk-spike-nominatim"
QUERY = "format=jsonv2&lat={lat}&lon={lon}&zoom=12&namedetails=1&extratags=1&addressdetails=1&accept-language=en"
# cold のたびに違う場所を引く(同じ場所だと、イメージの同じ部分しか読まない)
COLD_POINTS = [(35.68, 139.76), (40.713, -74.006), (-23.55, -46.63), (-1.29, 36.82), (59.33, 18.07),
               (-33.87, 151.21), (30.04, 31.24), (55.75, 37.62)]


def aws(*args):
    out = subprocess.run(["aws", *args], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(f"aws {' '.join(args[:3])} が失敗: {out.stderr.strip()}")
    return out.stdout


def fresh_environment(run):
    """設定を書き換えて、次の呼び出しを新しい実行環境(cold)にする。"""
    aws("lambda", "update-function-configuration", "--function-name", FUNCTION,
        "--memory-size", str(MEMORY_MB), "--environment", json.dumps({"Variables": {"RUN": run}}))
    aws("lambda", "wait", "function-updated-v2", "--function-name", FUNCTION)


def invoke(path, query=""):
    event = {
        "version": "2.0", "routeKey": "$default", "rawPath": path, "rawQueryString": query,
        "headers": {"host": "local"},
        "requestContext": {"http": {"method": "GET", "path": path, "protocol": "HTTP/1.1", "sourceIp": "127.0.0.1"},
                           "stage": "$default"},
        "isBase64Encoded": False,
    }
    with tempfile.TemporaryDirectory() as tmp:
        payload, out = pathlib.Path(tmp) / "in.json", pathlib.Path(tmp) / "out.json"
        payload.write_text(json.dumps(event))
        start = time.perf_counter()
        meta = json.loads(aws("lambda", "invoke", "--function-name", FUNCTION, "--log-type", "Tail",
                              "--cli-binary-format", "raw-in-base64-out", "--payload", f"file://{payload}", str(out)))
        wall = (time.perf_counter() - start) * 1000
        text = out.read_text()
    try:
        result = json.loads(text)
    except json.JSONDecodeError:
        result = {}
    log = base64.b64decode(meta.get("LogResult", "")).decode(errors="replace")

    def num(pattern):
        m = re.search(pattern, log)
        return float(m.group(1)) if m else None

    return {
        "status": result.get("statusCode") or meta.get("FunctionError") or "?",
        "body": result.get("body", text),
        "wall_ms": round(wall),
        "duration_ms": num(r"\tDuration: ([0-9.]+) ms"),
        "init_ms": num(r"Init Duration: ([0-9.]+) ms"),
        "max_memory_mb": num(r"Max Memory Used: ([0-9.]+) MB"),
    }


def summary(row):
    """world-check.sh と同じ形に、答えの要点を抜き出す。"""
    try:
        d = json.loads(row["body"])
    except (json.JSONDecodeError, TypeError):
        d = {"error": str(row["body"])[:200]}
    a = d.get("address") or {}
    return [d.get("osm_type"), d.get("osm_id"), d.get("addresstype"), d.get("name"),
            (d.get("namedetails") or {}).get("name:ja"), (d.get("namedetails") or {}).get("name:en"),
            (d.get("extratags") or {}).get("wikidata"), a.get("country_code")]


def slim(row):
    return {k: v for k, v in row.items() if k != "body"}


def main():
    print(f"メモリ: {MEMORY_MB} MB")
    print(f"{'cold':<5} {'Init':>7} {'起動(中)':>8} {'起動(手元)':>9} {'1本目(中)':>9} {'1本目(手元)':>10} {'2本目(中)':>9} {'メモリ MB':>9}")
    colds = []
    for i in range(COLDS):
        fresh_environment(f"{int(time.time())}-{i}")
        lat, lon = COLD_POINTS[i % len(COLD_POINTS)]
        q = QUERY.format(lat=lat, lon=lon)
        boot, first, second = invoke("/status"), invoke("/reverse", q), invoke("/reverse", q)
        colds.append({"point": [lat, lon], "boot": slim(boot), "first": slim(first), "second": slim(second),
                      "first_status": first["status"], "name": summary(first)[3]})
        print(f"{i:<5} {boot['init_ms'] or -1:>7.0f} {boot['duration_ms'] or -1:>8.0f} {boot['wall_ms']:>9} "
              f"{first['duration_ms'] or -1:>9.0f} {first['wall_ms']:>10} {second['duration_ms'] or -1:>9.0f} "
              f"{second['max_memory_mb'] or -1:>9.0f}  {first['status']} {summary(first)[3]}")

    public = [json.loads(line) for line in (ROOT / "public-answers" / "world-167.jsonl").open()]
    durations, same_place, same_names, same_cc, diffs, peak = [], 0, 0, 0, [], 0
    for p in public:
        name, lat, lon = p[:3]
        row = invoke("/reverse", QUERY.format(lat=lat, lon=lon))
        mine, pub = summary(row), p[3:11]
        if row["duration_ms"] is not None:
            durations.append(row["duration_ms"])
        peak = max(peak, row["max_memory_mb"] or 0)
        same_place += mine[:2] == pub[:2]
        same_names += mine[3:7] == pub[3:7]
        same_cc += mine[7] == pub[7]
        if mine[:2] != pub[:2]:
            diffs.append({"point": name, "lambda": mine, "public": pub, "status": row["status"],
                          "duration_ms": row["duration_ms"], "body": str(row["body"])[:200] if row["status"] != 200 else ""})
    durations.sort()
    # 同じ地点をもう一度(同じ実行環境で、ファイルの要る部分を読み終えたあとの速さ)
    again = sorted(d for d in (invoke("/reverse", QUERY.format(lat=p[1], lon=p[2]))["duration_ms"] for p in public) if d is not None)
    warm = {"points": len(public), "same_place": same_place, "same_name_ja_en_wikidata": same_names, "same_country_code": same_cc,
            "median_ms": statistics.median(durations), "p95_ms": durations[int(len(durations) * 0.95)], "max_ms": durations[-1],
            "max_memory_mb": peak,
            "again_median_ms": statistics.median(again), "again_p95_ms": again[int(len(again) * 0.95)], "again_max_ms": again[-1],
            "different": diffs}
    print(json.dumps({k: v for k, v in warm.items() if k != "different"}, ensure_ascii=False))
    for d in diffs:
        print("  違い:", json.dumps(d, ensure_ascii=False))
    out = ROOT / "results" / f"lambda-aws-world-{MEMORY_MB}mb.json"
    out.write_text(json.dumps({"memory_mb": MEMORY_MB, "region": aws("configure", "get", "region").strip(),
                               "cold": colds, "warm": warm}, ensure_ascii=False, indent=2) + "\n")
    print("書いた:", out)


if __name__ == "__main__":
    main()
