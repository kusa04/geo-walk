import 'dart:math' as math;
import 'dart:ui';

import '../geo.dart';
import '../motion.dart';
import '../world_land.dart';
import 'camera.dart';
import 'title_flags.dart';

/// title sequence で打つ ping の 1 つ。
class TitlePing {
  const TitlePing(this.flag, this.x, this.y, this.at, this.t);

  /// [titleFlags] の中の番号。旗の画像の中の位置もこれで決まる。
  final int flag;

  /// Mercator の位置。
  final double x, y;

  /// 画面の上の位置。title sequence の間、カメラは動かない。
  final Offset at;

  /// 打つ時刻(title sequence が始まってからの ms)。
  final double t;

  String get cc => titleFlags[flag].$1;
}

/// title sequence の計画。世界地図の横の位置と、ping の並び。
class TitlePlan {
  const TitlePlan(this.camX, this.pings);

  final double camX;
  final List<TitlePing> pings;
}

/// ping を打つ場所と時刻を決める。spawn.html の `planTitle()` と同じ計算。
///
/// まず [camX] の位置で 9 個取れるか試す。取れなければ横の位置を選び直し、
/// それでも足りなければ間隔を詰める。[band] は wordmark の帯の高さの半分。
TitlePlan planTitle({
  required double camX,
  double band = jsWordmarkBand,
  int seed = 0,
}) {
  final r = mulberry32(seed * 31 + 7);
  final xs = [camX, for (var i = 0; i < 11; i++) r()];
  List<_Candidate>? best;
  var bestX = camX;
  for (final d in const [72.0, 60.0, 48.0]) {
    for (final x in xs) {
      final pts = _scatter(Cam.world(x), d, band, mulberry32(seed * 31 + 11));
      if (best == null || pts.length > best.length) {
        best = pts;
        bestX = x;
      }
      if (pts.length >= Motion.ttN) break;
    }
    if (best!.length >= Motion.ttN) break;
  }
  var t = Motion.ttPing;
  final pings = <TitlePing>[];
  for (final (i, c) in best!.indexed) {
    pings.add(TitlePing(c.flag, c.x, c.y, c.at, t));
    final u = i / math.max(1, Motion.ttN - 2);
    t += Motion.ttGap0 + (Motion.ttGap1 - Motion.ttGap0) * u;
  }
  return TitlePlan(bestX, pings);
}

class _Candidate {
  const _Candidate(this.flag, this.x, this.y, this.at);

  final int flag;
  final double x, y;
  final Offset at;
}

/// 国ごとに 1 点(代表点から少しずらす)を候補にし、すでに選んだ点からいちばん遠い候補を
/// 順に取る(farthest-first traversal)。同じ国の旗は並ばず、点は画面にまばらに散る。
/// 互いに [minGap] px より近い点は取らない。
List<_Candidate> _scatter(
  Cam cam,
  double minGap,
  double band,
  double Function() rand,
) {
  final candidates = <_Candidate>[];
  for (final (flag, (_, ll)) in titleFlags.indexed) {
    // 代表点のまわり ±2 度でずらす。陸から外れたら引き直す。
    for (var k = 0; k < 6; k++) {
      final x = mercX(ll.$1 + (rand() - 0.5) * 4);
      final y = mercY(ll.$2 + (rand() - 0.5) * 4);
      if (!inLand(x, y)) continue;
      final p = cam.project(x + (cam.x - x).round(), y);
      // 画面の外か、wordmark とその下に立つ旗に重なる。
      final hidden =
          p.dx < 24 ||
          p.dx > screen.width - 24 ||
          p.dy < 64 ||
          p.dy > screen.height - 64 ||
          (p.dy > focus.dy - band && p.dy < focus.dy + band + 22);
      if (!hidden) candidates.add(_Candidate(flag, x, y, p));
      break;
    }
  }
  final out = <_Candidate>[];
  if (candidates.isEmpty) return out;
  out.add(candidates.removeAt((rand() * candidates.length).floor()));
  while (out.length < Motion.ttN && candidates.isNotEmpty) {
    var bestIndex = -1;
    var bestGap = minGap;
    for (final (i, c) in candidates.indexed) {
      final gap = out.map((o) => (o.at - c.at).distance).reduce(math.min);
      if (gap >= bestGap) {
        bestGap = gap;
        bestIndex = i;
      }
    }
    if (bestIndex < 0) break;
    out.add(candidates.removeAt(bestIndex));
  }
  return out;
}

// ---------- 陸の内外判定。spawn.html の `inLand()` と同じ ----------

/// なめらかにした輪郭を、細かい多角形にしたもの。
class _DenseLand {
  _DenseLand(this.points)
    : x0 = points.map((p) => p.dx).reduce(math.min),
      x1 = points.map((p) => p.dx).reduce(math.max),
      y0 = points.map((p) => p.dy).reduce(math.min),
      y1 = points.map((p) => p.dy).reduce(math.max);

  final List<Offset> points;
  final double x0, x1, y0, y1;
}

final List<_DenseLand> _denseLands = [
  for (final outline in worldLand) _dense(outline),
];

_DenseLand _dense(LandOutline outline) {
  final pts = [
    for (var i = 0; i < outline.points.length; i += 2)
      Offset(mercX(outline.points[i]), mercY(outline.points[i + 1])),
  ];
  final n = pts.length, dense = <Offset>[];
  for (var i = 0; i < n; i++) {
    final p0 = pts[(i - 1 + n) % n], p1 = pts[i];
    final p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
    final c1 = outline.straight ? p1 : p1 + (p2 - p0) / 6;
    final c2 = outline.straight ? p2 : p2 - (p3 - p1) / 6;
    for (var k = 0; k < 6; k++) {
      final t = k / 6, u = 1 - t;
      dense.add(
        p1 * (u * u * u) +
            c1 * (3 * u * u * t) +
            c2 * (3 * u * t * t) +
            p2 * (t * t * t),
      );
    }
  }
  return _DenseLand(dense);
}

/// Mercator の点が、モックの陸の中にあるか。
bool inLand(double x, double y) {
  for (final land in _denseLands) {
    if (x < land.x0 || x > land.x1 || y < land.y0 || y > land.y1) continue;
    var inside = false;
    final d = land.points;
    for (var i = 0, j = d.length - 1; i < d.length; j = i++) {
      if ((d[i].dy > y) != (d[j].dy > y) &&
          x <
              (d[j].dx - d[i].dx) * (y - d[i].dy) / (d[j].dy - d[i].dy) +
                  d[i].dx) {
        inside = !inside;
      }
    }
    if (inside) return true;
  }
  return false;
}
