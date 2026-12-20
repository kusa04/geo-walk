import 'dart:math' as math;
import 'dart:ui';

/// 経度と緯度。
typedef LonLat = (double lon, double lat);

// ---------- 折れ線 ----------

double _length(List<Offset> pts) {
  var total = 0.0;
  for (var i = 1; i < pts.length; i++) {
    total += (pts[i] - pts[i - 1]).distance;
  }
  return total;
}

/// 折れ線の、始点から frac(0〜1)の地点。linear referencing。
Offset pointAt(List<Offset> pts, double frac) {
  var left = frac.clamp(0.0, 1.0) * _length(pts);
  for (var i = 1; i < pts.length; i++) {
    final d = (pts[i] - pts[i - 1]).distance;
    if (left <= d) {
      return Offset.lerp(pts[i - 1], pts[i], d == 0 ? 0 : left / d)!;
    }
    left -= d;
  }
  return pts.last;
}

/// 折れ線の、始点から frac までの部分。
List<Offset> partial(List<Offset> pts, double frac) {
  final out = [pts.first];
  var left = frac.clamp(0.0, 1.0) * _length(pts);
  for (var i = 1; i < pts.length; i++) {
    final d = (pts[i] - pts[i - 1]).distance;
    if (left <= d) break;
    out.add(pts[i]);
    left -= d;
  }
  out.add(pointAt(pts, frac));
  return out;
}

/// 点の列を、なめらかな曲線にする(Catmull-Rom を bezier に直す)。
Path smoothPath(List<Offset> pts, {bool closed = false}) {
  final n = pts.length;
  Offset g(int i) => closed ? pts[(i % n + n) % n] : pts[i.clamp(0, n - 1)];
  final path = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (var i = 0; i < (closed ? n : n - 1); i++) {
    final p0 = g(i - 1), p1 = g(i), p2 = g(i + 1), p3 = g(i + 2);
    final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  if (closed) path.close();
  return path;
}

Path polyline(List<Offset> pts) => Path()..addPolygon(pts, false);

// ---------- 街路の段の作り物の街 ----------
// 単位は m。x は右、y は下(画面と同じ向き)。leg の始点が原点。

/// 道のり。区画に沿って、上と左へ折れながら進む。index.html の STREET と同じ。
final List<Offset> streetRoute = () {
  const north = [540.0, 360.0, 720.0, 450.0, 630.0];
  const west = [360.0, 270.0, 450.0, 180.0];
  final pts = [Offset.zero];
  var x = 0.0, y = 0.0, total = 0.0;
  for (var i = 0; total < 42000; i++) {
    final n = north[i % 5], w = west[i % 4];
    y -= n;
    pts.add(Offset(x, y));
    x -= w;
    pts.add(Offset(x, y));
    total += n + w;
  }
  return pts;
}();

/// 道のりの、始点から m メートルの地点。
Offset streetAt(double m) {
  var left = math.max(0.0, m);
  for (var i = 1; i < streetRoute.length; i++) {
    final a = streetRoute[i - 1], b = streetRoute[i];
    final d = (b - a).distance;
    if (left <= d) return Offset.lerp(a, b, left / d)!;
    left -= d;
  }
  return streetRoute.last;
}

/// 道のりの、m0 から m1 までの部分。
List<Offset> streetSlice(double m0, double m1) {
  final out = [streetAt(m0)];
  var acc = 0.0;
  for (var i = 1; i < streetRoute.length; i++) {
    acc += (streetRoute[i] - streetRoute[i - 1]).distance;
    if (acc > m0 && acc < m1) out.add(streetRoute[i]);
    if (acc >= m1) break;
  }
  out.add(streetAt(m1));
  return out;
}

/// 区画の大きさ(m)。
const double block = 90;

/// center のまわり radius メートルにある公園。index.html の街路の段と同じ置き方。
List<Rect> parksAround(Offset center, double radius) {
  final i0 = ((center.dx - radius) / block).floor() ~/ 4 - 1;
  final i1 = ((center.dx + radius) / block).ceil() ~/ 4 + 1;
  final j0 = ((center.dy - radius) / block).floor() ~/ 4 - 1;
  final j1 = ((center.dy + radius) / block).ceil() ~/ 4 + 1;
  final out = <Rect>[];
  for (var i = i0; i <= i1; i++) {
    for (var j = j0; j <= j1; j++) {
      final h = jsHash(i, j);
      if (h % 4 != 0) continue;
      final x = i * 360 + block * ((h >> 3) & 3);
      final y = j * 360 + block * ((h >> 5) & 3);
      final w = block * (1 + ((h >> 7) & 1)), hh = block * (1 + ((h >> 8) & 1));
      out.add(Rect.fromLTWH(x + 8, y + 8, w - 16, hh - 16));
    }
  }
  return out;
}

/// モックの JavaScript の `hash(a, b)` と同じ値を返す。
///
/// 元の式は 32 bit の整数演算のつもりで書かれているが、JavaScript の掛け算は
/// 倍精度の浮動小数で行われ、2^53 を超えた分が丸められる。公園の位置をモックと
/// 同じにするため、その丸めまで含めてなぞっている。
int jsHash(int a, int b) {
  int toInt32(double v) => v.remainder(4294967296.0).toInt().toSigned(32);
  var h = toInt32(a * 374761393.0 + b * 668265263.0);
  h = toInt32((h ^ (h.toUnsigned(32) >> 13)).toSigned(32) * 1274126177.0);
  return (h ^ (h.toUnsigned(32) >> 16)).toUnsigned(32);
}

// ---------- 投影 ----------

/// Web Mercator。世界の幅を 1 とする。
double mercX(double lon) => (lon + 180) / 360;
double mercY(double lat) {
  final p = lat.clamp(-85.05, 85.05) * math.pi / 180;
  return 0.5 - math.log(math.tan(math.pi / 4 + p / 2)) / (2 * math.pi);
}

/// 赤道の長さ(km)。
const double earthKm = 40075;

/// 経度・緯度を km の平面に直す(北緯 58.8 度あたりの近似)。区間の段と全体の段で使う。
Offset kmPlane(LonLat ll) =>
    Offset((ll.$1 - 10.2) * 57.65, (60.0 - ll.$2) * 111.3);

/// seed から決定的に乱数を引く(mulberry32)。spawn.html の `rng` と同じ列になる。
double Function() mulberry32(int seed) {
  const mask = 0xFFFFFFFF;
  int imul(int x, int y) => (x * y) & mask;
  var a = seed & mask;
  return () {
    a = (a + 0x6D2B79F5) & mask;
    var t = imul(a ^ (a >> 15), 1 | a);
    t = ((t + imul(t ^ (t >> 7), 61 | t)) & mask) ^ t;
    return ((t ^ (t >> 14)) & mask) / 4294967296;
  };
}
