#!/usr/bin/env python3
"""実際の Lambda に載せた Valhalla(scripts/aws-up.sh で作る)を測る。

組ごとに、関数の設定を書き換えて新しい実行環境に替え(cold)、次の 3 回を呼ぶ。
  1. /status      … 起動だけ。Init Duration(Valhalla と中継の起動)を見る
  2. /route(1 本目)… tile を S3 から読むところから
  3. /route(2 本目)… tile が /tmp にある状態
時間は 2 つ取る。「手元から」は aws lambda invoke の往復(手元の回線と CLI の起動を含む)、
「Lambda の中」は Lambda が出す REPORT の Duration。

使い方: scripts/lambda-aws-test.py [tiles の置き場所: base|kanto|world] [OD pair の JSON] [メモリ MB]
"""

import base64
import json
import pathlib
import re
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREFIX = sys.argv[1] if len(sys.argv) > 1 else "base"
PAIRS = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "pairs.json"
MEMORY_MB = int(sys.argv[3]) if len(sys.argv) > 3 else 2048
FUNCTION = "spawnwalk-spike-valhalla"


def aws(*args):
    out = subprocess.run(["aws", *args], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(f"aws {' '.join(args[:3])} が失敗: {out.stderr.strip()}")
    return out.stdout


def fresh_environment(bucket, run):
    """設定を書き換えて、次の呼び出しを新しい実行環境(cold)にする。"""
    env = json.dumps({"Variables": {"TILE_BUCKET": bucket, "TILE_PREFIX": PREFIX, "RUN": run}})
    aws("lambda", "update-function-configuration", "--function-name", FUNCTION,
        "--memory-size", str(MEMORY_MB), "--environment", env)
    aws("lambda", "wait", "function-updated", "--function-name", FUNCTION)


def invoke(method, path, body=""):
    event = {
        "version": "2.0", "routeKey": "$default", "rawPath": path, "rawQueryString": "",
        "headers": {"content-type": "application/json", "host": "local"},
        "requestContext": {"http": {"method": method, "path": path, "protocol": "HTTP/1.1", "sourceIp": "127.0.0.1"},
                           "stage": "$default"},
        "body": body, "isBase64Encoded": False,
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
        "body": result.get("body", text)[:200] if result.get("statusCode") != 200 else "",
        "response_kb": round(len(result.get("body", "")) / 1000),
        "wall_ms": round(wall),
        "duration_ms": num(r"\tDuration: ([0-9.]+) ms"),
        "init_ms": num(r"Init Duration: ([0-9.]+) ms"),
        "max_memory_mb": num(r"Max Memory Used: ([0-9.]+) MB"),
    }


def main():
    env = json.loads(aws("lambda", "get-function-configuration", "--function-name", FUNCTION,
                         "--query", "Environment.Variables", "--output", "json"))
    bucket = env["TILE_BUCKET"]
    pairs = json.loads(PAIRS.read_text())

    print(f"tiles: {PREFIX}  メモリ: {MEMORY_MB} MB")
    print(f"{'組':<18} {'Init':>6} {'起動(手元)':>9} {'1本目(中)':>9} {'1本目(手元)':>10} {'2本目(中)':>9} {'2本目(手元)':>10} {'メモリ MB':>9}")
    rows = []
    for i, pair in enumerate(pairs):
        fresh_environment(bucket, f"{int(time.time())}-{i}")
        body = json.dumps({
            "locations": [pair["from"], pair["to"]], "costing": "pedestrian",
            "costing_options": {"pedestrian": {"shortest": True}}, "units": "kilometers",
        })
        boot = invoke("GET", "/status")
        cold = invoke("POST", "/route", body)
        warm = invoke("POST", "/route", body)
        rows.append({"id": pair["id"], "boot": boot, "cold": cold, "warm": warm})
        note = "" if cold["status"] == 200 else f"  (失敗 {cold['status']}: {cold['body'][:90]})"
        print(f"{pair['id']:<18} {boot['init_ms'] or -1:>6.0f} {boot['wall_ms']:>9} {cold['duration_ms'] or -1:>9.0f} "
              f"{cold['wall_ms']:>10} {warm['duration_ms'] or -1:>9.0f} {warm['wall_ms']:>10} "
              f"{warm['max_memory_mb'] or cold['max_memory_mb'] or -1:>9.0f}{note}")
    # 全世界の tiles(world)に別の地域の組を流したときは、組の名前も付ける(world-kanto など)
    group = PAIRS.stem.removeprefix("pairs-") if PAIRS.stem != "pairs" else "base"
    name = PREFIX if group == PREFIX else f"{PREFIX}-{group}"
    out = ROOT / "results" / f"lambda-aws-{name}-{MEMORY_MB}mb.json"
    out.write_text(json.dumps({"tiles": PREFIX, "memory_mb": MEMORY_MB, "region": aws("configure", "get", "region").strip(),
                               "rows": rows}, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
