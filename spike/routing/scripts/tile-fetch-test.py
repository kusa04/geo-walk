#!/usr/bin/env python3
"""tiles を HTTP で読む構成(tile_url)で、経路 1 本が何枚・何 MB の tile を取りに行くかを測る。

S3 に tiles を置いて Lambda から読む構成の下調べ。手元では S3 の代わりに、data/tiles を
配る HTTP サーバーを立てる。組ごとに、tile を 1 枚も持たない Valhalla を起動し直して
(cold)、最初の 1 回と、続けてもう 1 回(warm)を測る。

使い方: scripts/tile-fetch-test.py [1 リクエストあたりに足す遅延の ms]
"""

import http.server
import json
import pathlib
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
IMAGE = "ghcr.io/valhalla/valhalla:latest"
NAME = "spawnwalk-valhalla-tileurl"
TILE_PORT, API_PORT = 8766, 8003
DELAY_S = (float(sys.argv[1]) if len(sys.argv) > 1 else 0) / 1000

fetched = []  # (パス, バイト数, ステータス)
lock = threading.Lock()


class TileHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT / "data" / "tiles"), **kwargs)

    def do_GET(self):
        time.sleep(DELAY_S)
        path = pathlib.Path(self.directory) / self.path.lstrip("/").split("?")[0]
        size = path.stat().st_size if path.is_file() else 0
        with lock:
            fetched.append((self.path, size, 200 if path.is_file() else 404))
        super().do_GET()

    def log_message(self, *args):
        pass


def post_route(pair):
    body = json.dumps({
        "locations": [pair["from"], pair["to"]],
        "costing": "pedestrian",
        "costing_options": {"pedestrian": {"shortest": True}},
        "units": "kilometers",
    }).encode()
    req = urllib.request.Request(f"http://localhost:{API_PORT}/route", body, {"Content-Type": "application/json"})
    start = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            ok, why = "trip" in json.load(resp), ""
    except urllib.error.HTTPError as e:
        ok, why = False, json.load(e).get("error", "")
    return (time.perf_counter() - start) * 1000, ok, why


def start_valhalla():
    subprocess.run(["docker", "rm", "-f", NAME], capture_output=True)
    # tile を置く場所は、コンテナの中の空のディレクトリ。取ってきた tile はここに貯まる。
    script = (
        "mkdir -p /cache && valhalla_build_config --mjolnir-tile-dir /cache "
        f"--mjolnir-tile-url 'http://host.docker.internal:{TILE_PORT}/{{tilePath}}' "
        # 始点と終点がつながっているかの事前の検査は、起動時に手元にある tile から作る表を使う。
        # tile を持たずに起動すると表が空になり、どの経路も「つながっていない」と断られるので、切る。
        "--loki-use-connectivity False > /cache.json "
        "&& exec valhalla_service /cache.json 1"
    )
    subprocess.run(["docker", "run", "-d", "--name", NAME, "-p", f"127.0.0.1:{API_PORT}:8002", IMAGE, "sh", "-c", script],
                   check=True, capture_output=True)
    for _ in range(100):
        try:
            urllib.request.urlopen(f"http://localhost:{API_PORT}/status", timeout=1)
            return
        except Exception:
            time.sleep(0.2)
    raise SystemExit("Valhalla が起動しなかった")


def main():
    server = http.server.ThreadingHTTPServer(("0.0.0.0", TILE_PORT), TileHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    pairs = json.loads((ROOT / "pairs.json").read_text())
    only = sys.argv[2:]
    pairs = [p for p in pairs if not only or p["id"] in only]

    print(f"遅延 {DELAY_S * 1000:.0f} ms/リクエスト")
    print(f"{'組':<16} {'cold ms':>8} {'warm ms':>8} {'tile 枚':>7} {'MB':>7} {'最大 MB':>7} {'404':>4}")
    rows = []
    try:
        for pair in pairs:
            start_valhalla()
            with lock:
                fetched.clear()
            cold, ok, why = post_route(pair)
            with lock:
                got = [f for f in fetched if f[2] == 200]
                missing = sum(1 for f in fetched if f[2] == 404)
            warm, _, _ = post_route(pair)
            mb = sum(f[1] for f in got) / 1e6
            biggest = max((f[1] for f in got), default=0) / 1e6
            rows.append({"id": pair["id"], "ok": ok, "cold_ms": round(cold), "warm_ms": round(warm),
                         "tiles": len(got), "mb": round(mb, 1), "max_mb": round(biggest, 1), "missing": missing})
            print(f"{pair['id']:<16} {cold:>8.0f} {warm:>8.0f} {len(got):>7} {mb:>7.1f} {biggest:>7.1f} {missing:>4}"
                  + ("" if ok else f"  (失敗: {why})"))
    finally:
        subprocess.run(["docker", "rm", "-f", NAME], capture_output=True)
    out = ROOT / "results" / f"tile-fetch-delay{DELAY_S * 1000:.0f}ms.json"
    out.write_text(json.dumps({"delay_ms": DELAY_S * 1000, "rows": rows}, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
