#!/bin/sh
# spawn.html の title sequence の国旗を、Flutter のモック用に書き出す。
#   app/assets/mock/title_flags.png        42 か国の旗を、丸くくり抜いて 7 列に並べた 1 枚(1 枚は 48 px の正方形)
#   app/lib/mock/spawn/title_flags.dart    国コードと代表点(旗の並び順)。手本と比べるための値も入る
#   docs/mock/screens/00a-title-flags.png  title sequence の途中(1380ms)の画像
# 使い方: docs/mock/export-flags.sh   (Google Chrome と python3 が要る)
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Flutter のモックは、世界地図を東経 68 度から始める。同じ位置で撮る。
X=0.6888888888888889
MS=1380

# spawn.html の末尾に、中の値を書き出す script を足した写しを作る。
cat "$here/spawn.html" - > "$tmp/dump.html" <<'JS'
<script>
window.addEventListener('load', async () => {
  // 旗 1 枚は 48 px の正方形。真ん中の正方形を、丸くくり抜いて置く(まわりは透明)。
  const CELL = 48, COLS = 7, cv = document.createElement('canvas');
  cv.width = CELL * COLS; cv.height = CELL * Math.ceil(TFLAGS.length / COLS);
  const c = cv.getContext('2d');
  await Promise.all(TFLAGS.map((f) => TFLAG_IMG[f.cc].decode()));
  TFLAGS.forEach((f, i) => {
    const img = TFLAG_IMG[f.cc], sq = Math.min(img.naturalWidth, img.naturalHeight);
    const x = (i % COLS) * CELL, y = Math.floor(i / COLS) * CELL;
    c.save(); c.beginPath(); c.arc(x + CELL / 2, y + CELL / 2, CELL / 2, 0, Math.PI * 2); c.clip();
    c.drawImage(img, (img.naturalWidth - sq) / 2, (img.naturalHeight - sq) / 2, sq, sq, x, y, CELL, CELL); c.restore();
  });
  const pre = document.createElement('pre'); pre.id = 'dump';
  pre.textContent = JSON.stringify({
    png: cv.toDataURL('image/png'), cell: CELL, cols: COLS, r: FLAG_R, up: FLAG_UP,
    flags: TFLAGS.map((f) => ({ cc: f.cc, ll: f.ll })),
    band: WM.band, camX: R.cam.x,
    plan: R.title.map((p) => ({ cc: p.cc, x: p.x, y: p.y, px: p.p[0], py: p.p[1], t: p.t })),
  });
  document.body.appendChild(pre);
});
</script>
JS

shot() {
  "$chrome" --headless=new --disable-gpu --hide-scrollbars --no-first-run \
    --user-data-dir="$tmp/profile" --window-size=390,844 --force-device-scale-factor=2 \
    --virtual-time-budget=3000 "$@" 2>/dev/null
}

shot --dump-dom "file://$tmp/dump.html?embed=1&seed=0&x=$X&s=t$MS" > "$tmp/dom.html"
shot --screenshot="$here/screens/00a-title-flags.png" "file://$here/spawn.html?embed=1&seed=0&x=$X&s=t$MS" >/dev/null
echo "00a-title-flags.png"

python3 -I - "$tmp/dom.html" "$root/app/assets/mock/title_flags.png" "$root/app/lib/mock/spawn/title_flags.dart" <<'PY'
import base64, html, json, re, sys
dom, png, dart = sys.argv[1:]
m = re.search(r'<pre id="dump">(.*?)</pre>', open(dom, encoding="utf-8").read(), re.S)
d = json.loads(html.unescape(m.group(1)))
open(png, "wb").write(base64.b64decode(d["png"].split(",", 1)[1]))
num = lambda v: repr(float(v)) if isinstance(v, float) and v != int(v) else str(int(v))
out = [
    "// docs/mock/export-flags.sh が spawn.html から書き出したもの。手で直さない。",
    "import '../geo.dart';",
    "",
    "/// title sequence の ping に立てる国旗。国コードと、その国の陸の中の代表点。",
    "/// 並び順は、画像(assets/mock/title_flags.png)の中の並び順と同じ。",
    "const List<(String cc, LonLat ll)> titleFlags = [",
]
out += [f"  ('{f['cc']}', ({num(f['ll'][0])}, {num(f['ll'][1])}))," for f in d["flags"]]
out += [
    "];",
    "",
    "/// 画像の中の旗 1 枚の大きさ(px。正方形で、丸くくり抜いてある)と、1 行に並ぶ枚数。",
    f"const double titleFlagCell = {d['cell']};",
    f"const int titleFlagCols = {d['cols']};",
    "",
    "/// 画面に出すときの半径と、点から旗の下端までの距離(px)。",
    f"const double titleFlagR = {d['r']}, titleFlagUp = {d['up']};",
    "",
    "/// spawn.html を seed 0、東経 68 度から始めたときの値。Dart へ移した計算が同じになるかを確かめるのに使う。",
    f"const double jsWordmarkBand = {d['band']!r};",
    f"const double jsTitleCamX = {d['camX']!r};",
    "const List<(String cc, double px, double py)> jsTitlePlan = [",
]
out += [f"  ('{p['cc']}', {p['px']!r}, {p['py']!r})," for p in d["plan"]]
out += ["];", ""]
open(dart, "w", encoding="utf-8").write("\n".join(out))
print(f"title_flags.png ({len(d['flags'])} 枚)  title_flags.dart  band={d['band']:.3f} camX={d['camX']:.4f} plan={' '.join(p['cc'] for p in d['plan'])}")
PY
