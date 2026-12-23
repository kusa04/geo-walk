#!/usr/bin/env python3
"""Lambda 用のイメージ(lambda/Dockerfile)を、手元で Lambda をまねた環境で動かして測る。

まねるもの: 呼び出しの形(Runtime Interface Emulator と Function URL の event)、
読み取り専用のファイルシステム(書けるのは /tmp だけ)、root でないユーザー、メモリの上限。
まねられないもの: 実際の cold start(イメージの取得と展開)、S3 との距離、CPU の割り当て。

tiles は S3 の代わりに、手元の HTTP サーバーから配る。組ごとにコンテナを起動し直す。

使い方: scripts/lambda-local-test.py [tiles のディレクトリ] [OD pair の JSON] [メモリ MB]
先に: docker build -t spawnwalk-valhalla-lambda lambda と、data/rie/aws-lambda-rie の取得(README)
"""

import http.server
import json
import os
import pathlib
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
TILES = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "data" / "tiles"
PAIRS = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "pairs.json"
MEMORY_MB = int(sys.argv[3]) if len(sys.argv) > 3 else 2048
IMAGE, NAME = "spawnwalk-valhalla-lambda", "spawnwalk-valhalla-lambda-test"
TILE_PORT, RIE_PORT = 8766, 9000
INVOKE = f"http://localhost:{RIE_PORT}/2015-03-31/functions/function/invocations"

fetched = []
lock = threading.Lock()


class TileHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(TILES), **kwargs)

    def do_GET(self):
        path = TILES / self.path.lstrip("/").split("?")[0]
        with lock:
            fetched.append(path.stat().st_size if path.is_file() else -1)
        super().do_GET()

    def log_message(self, *args):
        pass


def invoke(method, path, body=""):
    """Function URL と同じ形の event で呼ぶ。応答の statusCode と body、かかった ms を返す。"""
    event = {
        "version": "2.0", "routeKey": "$default", "rawPath": path, "rawQueryString": "",
        "headers": {"content-type": "application/json", "host": "local"},
        "requestContext": {"http": {"method": method, "path": path, "protocol": "HTTP/1.1", "sourceIp": "127.0.0.1"},
                           "stage": "$default"},
        "body": body, "isBase64Encoded": False,
    }
    req = urllib.request.Request(INVOKE, json.dumps(event).encode(), {"Content-Type": "application/json"})
    start = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            out = json.load(resp)
    except urllib.error.HTTPError as e:
        # 関数そのものが落ちたとき(メモリ不足など)。
        out = {"statusCode": e.code, "body": e.read().decode(errors="replace")}
    return out.get("statusCode"), out.get("body", ""), (time.perf_counter() - start) * 1000


def tile_source():
    """tiles の読み込み元。CONTAINER_ENV(K=V をカンマ区切り)があれば、それをそのまま渡す。

    中継(tileproxy)を通して S3 から読ませるときに使う。なければ、手元の HTTP サーバーを読ませる。
    """
    extra = os.environ.get("CONTAINER_ENV")
    if not extra:
        return ["-e", f"TILE_URL=http://host.docker.internal:{TILE_PORT}/{{tilePath}}"]
    return [arg for kv in extra.split(",") for arg in ("-e", kv)]


def start_container():
    subprocess.run(["docker", "rm", "-f", "-v", NAME], capture_output=True)
    subprocess.run([
        "docker", "run", "-d", "--name", NAME,
        # 書けるのは /tmp だけ。/tmp はディスクに置く(tmpfs にすると、貯めた tile がメモリに数えられてしまう)
        "--read-only", "-v", "/tmp",
        "--user", "993:990",                               # root でないユーザー
        "--memory", f"{MEMORY_MB}m",
        *tile_source(),
        "-e", "AWS_LAMBDA_FUNCTION_TIMEOUT=120",
        "-e", f"AWS_LAMBDA_FUNCTION_MEMORY_SIZE={MEMORY_MB}",
        "-v", f"{ROOT / 'data' / 'rie'}:/aws-lambda:ro",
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


def memory_mb():
    if subprocess.run(["docker", "inspect", "-f", "{{.State.Running}}", NAME], capture_output=True, text=True).stdout.strip() != "true":
        return -1
    out = subprocess.run(["docker", "stats", "--no-stream", "--format", "{{.MemUsage}}", NAME],
                         capture_output=True, text=True).stdout.split("/")[0].strip()
    value = float("".join(c for c in out if c.isdigit() or c == "."))
    return value * 1024 if "GiB" in out else value


def main():
    server = http.server.ThreadingHTTPServer(("0.0.0.0", TILE_PORT), TileHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    pairs = json.loads(PAIRS.read_text())

    print(f"tiles: {TILES}  メモリの上限: {MEMORY_MB} MB")
    print(f"{'組':<18} {'起動 ms':>7} {'cold ms':>8} {'warm ms':>8} {'tile 枚':>7} {'取得 MB':>7} {'メモリ MB':>9} {'応答 KB':>7}")
    rows = []
    try:
        for pair in pairs:
            start_container()
            # 最初の呼び出しで、Valhalla の起動(Init)が走る。かかった時間は、RIE が出す記録から読む。
            invoke("GET", "/status")
            init = init_ms()
            body = json.dumps({
                "locations": [pair["from"], pair["to"]], "costing": "pedestrian",
                "costing_options": {"pedestrian": {"shortest": True}}, "units": "kilometers",
            })
            with lock:
                fetched.clear()
            code, out, cold = invoke("POST", "/route", body)
            with lock:
                got = [n for n in fetched if n >= 0]
            _, _, warm = invoke("POST", "/route", body)
            row = {"id": pair["id"], "status": code, "init_ms": round(init), "cold_ms": round(cold),
                   "warm_ms": round(warm), "tiles": len(got), "fetched_mb": round(sum(got) / 1e6, 1),
                   "memory_mb": round(memory_mb()), "response_kb": round(len(out) / 1000)}
            rows.append(row)
            note = "" if code == 200 else f"  (失敗 {code}: {out[:80]})"
            print(f"{row['id']:<18} {row['init_ms']:>7} {row['cold_ms']:>8} {row['warm_ms']:>8} {row['tiles']:>7} "
                  f"{row['fetched_mb']:>7} {row['memory_mb']:>9} {row['response_kb']:>7}{note}")
    finally:
        subprocess.run(["docker", "rm", "-f", "-v", NAME], capture_output=True)
    out_path = ROOT / "results" / f"lambda-local-{TILES.parent.name}-{MEMORY_MB}mb.json"
    out_path.write_text(json.dumps({"tiles": str(TILES.relative_to(ROOT)), "memory_limit_mb": MEMORY_MB, "rows": rows},
                                   ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
