import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/animation.dart';

import '../fake_data.dart';
import '../geo.dart';
import '../motion.dart';

/// 画面の大きさ(モックは 390 × 844 の固定)と、現在地を置く位置。
const Size screen = Size(390, 844);
const Offset focus = Offset(195, 417);

/// 待ちの相: 世界を縦に収め、横は流して見せる。
const double worldWidthPx = 1040;
const double worldLat = 24;

/// 街路の段の縮尺。1 m が 0.56 px。
const double streetPxPerM = 0.56;

/// カメラ。Mercator の (x, y) を画面の [focus] に置き、世界の幅を w px にして、
/// 画面の上を方角 b(北から時計回り、ラジアン)に向ける。
class Cam {
  const Cam(this.x, this.y, this.w, this.b);

  /// 待ちの相のカメラ。経度だけが動く。
  Cam.world(double x) : this(x, mercY(worldLat), worldWidthPx, 0);

  final double x, y, w, b;

  Cam copyWith({double? x, double? w}) => Cam(x ?? this.x, y, w ?? this.w, b);

  /// Mercator の点を、画面の座標に直す。
  Offset project(double mx, double my) {
    final dx = (mx - x) * w, dy = (my - y) * w;
    final c = math.cos(b), s = math.sin(b);
    return Offset(focus.dx + dx * c + dy * s, focus.dy - dx * s + dy * c);
  }
}

/// A から B へ。u は 0〜1。
///
/// zoom は対数で補間する。center は線形に補間せず、B の中心が画面の上を
/// 「A での位置 → 中央」へまっすぐ動くように決める。center を線形に補間すると、
/// 寄るにつれて目標が画面の外へ飛んでしまう。
Cam tweenCam(
  Cam a,
  Cam b,
  double u,
  double Function(double) easeZoom,
  double Function(double) easePan,
  double Function(double) easeBearing,
) {
  final w = math.exp(lerpDouble(math.log(a.w), math.log(b.w), easeZoom(u))!);
  var db = (b.b - a.b).remainder(2 * math.pi);
  if (db > math.pi) db -= 2 * math.pi;
  if (db < -math.pi) db += 2 * math.pi;
  final bearing = a.b + db * easeBearing(u);
  final from = a.project(b.x, b.y), p = easePan(u);
  final ox = (from.dx - focus.dx) * (1 - p),
      oy = (from.dy - focus.dy) * (1 - p);
  final c = math.cos(bearing), s = math.sin(bearing);
  return Cam(
    b.x - (ox * c - oy * s) / w,
    b.y - (ox * s + oy * c) / w,
    w,
    bearing,
  );
}

/// スポーン地点のまわりの作り物の地形と、そこへ飛ぶためのカメラ。
///
/// 座標はどれも Mercator(世界の幅が 1)。spawn.html の `SPAWNS` の 1 件ぶん。
class SpawnSite {
  SpawnSite(this.spawn, this.leg)
    : cosLat = math.cos(spawn.ll.$2 * math.pi / 180),
      mx = mercX(spawn.ll.$1),
      my = mercY(spawn.ll.$2) {
    final east = (leg.goal.ll.$1 - spawn.ll.$1) * cosLat * 111.32;
    final north = (leg.goal.ll.$2 - spawn.ll.$2) * 111.32;
    lenKm = math.sqrt(east * east + north * north);
    theta = math.atan2(east, north);

    final r = mulberry32(13);
    double rr(double a, double b) => a + (b - a) * r();
    legLine = [
      along(0, 0),
      along(lenKm * 0.32, lenKm * 0.08),
      along(lenKm * 0.68, -lenKm * 0.06),
      along(lenKm, 0),
    ];
    roads = [
      legLine,
      [
        along(lenKm, 0),
        along(lenKm + 14, rr(-6, 6)),
        along(lenKm + 34, rr(-14, 14)),
      ],
    ];
    for (var i = 0; i < 4; i++) {
      final a = theta + (70 + i * 62 + rr(-14, 14)) * math.pi / 180;
      final w = rr(-5, 5);
      roads.add([
        for (final p in [(0.0, 0.0), (16.0, w), (34.0, -w), (60.0, w * 2)])
          km(
            math.sin(a) * p.$1 + math.cos(a) * p.$2,
            math.cos(a) * p.$1 - math.sin(a) * p.$2,
          ),
      ]);
    }
    river = [
      along(lenKm * 0.55, -44),
      along(lenKm * 0.5, -16),
      along(lenKm * 0.58, -4),
      along(lenKm * 0.52, 6),
      along(lenKm * 0.6, 19),
      along(lenKm * 0.5, 44),
    ];
    forests = List.generate(10, (_) {
      final off = rr(4, 20) * (r() < 0.5 ? -1 : 1);
      final c = along(rr(-0.4, 1.4) * lenKm, off);
      return (c, rr(2, 6), rr(2, 6));
    });
  }

  final Place spawn;
  final Leg leg;
  final double cosLat, mx, my;

  /// 最初の宿場までの直線距離(km)と、その方角(北から時計回り)。
  late final double lenKm, theta;

  late final List<Offset> legLine, river;
  late final List<List<Offset>> roads;

  /// 森。中心と、横・縦の半径(km)。
  late final List<(Offset, double, double)> forests;

  Offset get goal => legLine.last;

  /// スポーン地点から、東へ east km、北へ north km の点。
  Offset km(double east, double north) =>
      Offset(mx + east / (earthKm * cosLat), my - north / (earthKm * cosLat));

  /// 宿場の方へ d km、右へ off km の点。
  Offset along(double d, double off) => km(
    math.sin(theta) * d + math.cos(theta) * off,
    math.cos(theta) * d - math.sin(theta) * off,
  );

  /// 街路の段の座標(m。x は右、y は下)の点。
  ///
  /// 区画の「上」は、宿場の方角から 4 度だけ左。index.html の街路の段の傾きと同じ。
  Offset street(Offset m) {
    final g = theta - 4 * math.pi / 180, u = m.dx, v = -m.dy;
    return km(
      (u * math.cos(g) + v * math.sin(g)) / 1000,
      (-u * math.sin(g) + v * math.cos(g)) / 1000,
    );
  }

  /// 区間の段: 宿場を上に、leg を縦に収める。
  Cam get legCam {
    final mid = along(lenKm / 2, 0);
    return Cam(
      mid.dx,
      mid.dy,
      math.min(14, 264 / lenKm) * earthKm * cosLat,
      theta,
    );
  }

  /// 街路の段: スポーン地点を中央に。
  Cam get streetCam =>
      Cam(mx, my, streetPxPerM * 1000 * earthKm * cosLat, theta);

  /// 1 km が何 px か。これで出すものを切り替える(semantic zoom)。
  double pxPerKm(Cam cam) => cam.w / (earthKm * cosLat);
}

/// 飛行の計画。応答が来た瞬間のカメラから、区間の段を経て、街路の段へ。
class FlightPlan {
  FlightPlan(Cam cam0, SpawnSite site)
    : _cam0 = cam0,
      _v = Motion.drift / 1000 / cam0.w {
    _c1 = cam0.copyWith(x: cam0.x + _v * Motion.ping / 2);
    _a1 = _c1.copyWith(w: _c1.w * math.pow(2, -0.2));
    // 経度は近い側へ回る。世界は横につながっているので、何周ぶんずらすかを決める。
    final leg = site.legCam, st = site.streetCam;
    wrap = (_a1.x - leg.x).round();
    _leg = leg.copyWith(x: leg.x + wrap);
    end = st.copyWith(x: st.x + wrap);
  }

  final Cam _cam0;

  /// 世界が流れる速さ(世界の幅 / ms)。
  final double _v;
  late final Cam _c1, _a1, _leg;

  /// 着地したときのカメラ。
  late final Cam end;

  /// スポーン地点の地形を描くとき、経度に足す周の数。
  late final int wrap;

  /// 飛びはじめてから tf ms のカメラ。
  Cam at(double tf) {
    var t = tf;
    // 流れをゆるめて止める。
    if (t < Motion.ping) {
      return _cam0.copyWith(x: _cam0.x + _v * (t - t * t / (2 * Motion.ping)));
    }
    t -= Motion.ping;
    // 溜め: 少しだけ引く。
    if (t < Motion.ant) {
      final back = math.pow(
        2,
        -0.2 * Motion.antCurve.transform(t / Motion.ant),
      );
      return _c1.copyWith(w: _c1.w * back);
    }
    t -= Motion.ant;
    // 世界 → 区間。宿場の方角へ向きを変える。
    if (t < Motion.seg1) {
      return tweenCam(
        _a1,
        _leg,
        t / Motion.seg1,
        Motion.inOut.transform,
        Motion.pan.transform,
        (u) => smoothstep(0.3, 0.95, u),
      );
    }
    t -= Motion.seg1;
    if (t < Motion.gap) return _leg;
    t -= Motion.gap;
    // 区間 → 街路。ease-out で減速する。
    if (t < Motion.seg2) {
      final Curve e = Motion.land;
      return tweenCam(
        _leg,
        end,
        t / Motion.seg2,
        e.transform,
        e.transform,
        e.transform,
      );
    }
    return end;
  }
}
