import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../fake_data.dart';
import '../geo.dart';
import '../journey.dart';
import '../spawn/camera.dart' show focus, streetPxPerM;
import '../spawn/world_painter.dart'
    show paintGoalPin, paintHere, paintSpawnFlag;
import '../streetview/dive_camera.dart';
import '../tokens.dart';
import '../widgets.dart';

Paint _stroke(Color color, double width, [StrokeCap cap = StrokeCap.round]) =>
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = color;

/// 道のりの線。白で縁取ってから色を載せる(隣り合う色とのコントラストを保つため)。
void _paintRoute(
  Canvas canvas,
  Path path,
  Color color,
  double outer,
  double inner,
) {
  canvas
    ..drawPath(path, _stroke(Colors.white, outer))
    ..drawPath(path, _stroke(color, inner));
}

const Map<PoiKind, String> poiIcons = {
  PoiKind.cafe: IconPaths.cafe,
  PoiKind.park: IconPaths.park,
  PoiKind.shop: IconPaths.shop,
  PoiKind.church: IconPaths.church,
};

/// 街路の段。現在地が中心で、縮尺は 200 m。index.html の `streetMap()` に当たる。
class StreetPainter extends CustomPainter {
  StreetPainter(this.journey, this.tokens, {this.camera, this.standing = true})
    : super(repaint: journey);

  final Journey journey;
  final MockTokens tokens;

  /// Street View へ降りていく途中のカメラ。null なら、ふだんの真上からの地図。
  ///
  /// カメラがあるときは、地面(区画、道、道のり)を透視つきで寝かせて描き、
  /// 立っているもの(旗、印)は寝かせずに、その足もとの位置に立てて描く。
  final DiveCamera? camera;

  /// 立っているもの(旗、印)を描くか。流れるぼかしを重ねるときは、地面だけを描く
  /// (旗まで重ねると、ぼけずに何枚にも見えてしまう)。
  final bool standing;

  /// 区画の「上」は、宿場の方角から 4 度だけ左に傾けてある。
  static const double _tilt = -4 * math.pi / 180;

  /// いまの進行方向を、画面の真上に向けるために地図を回す量(ラジアン)。
  /// Street View は進行方向を向いて開くので、降りきるまでにこれだけ回しておく。
  static double turnToFace(Journey journey) {
    final m = journey.progress * 1000;
    final d = streetAt(m + 40) - streetAt(m);
    if (d.distance == 0) return 0;
    // 街の座標での向きに、区画の傾きを足したものが、画面での向き。
    final onScreen = math.atan2(d.dx, -d.dy) + _tilt;
    return -onScreen;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = journey.progress * 1000, me = streetAt(m);
    final c = math.cos(_tilt), s = math.sin(_tilt);
    // 街の座標(m)を、画面の座標に直す。
    Offset at(Offset p) {
      final d = (p - me) * streetPxPerM;
      return Offset(
        focus.dx + d.dx * c - d.dy * s,
        focus.dy + d.dx * s + d.dy * c,
      );
    }

    Path line(List<Offset> pts) => polyline(pts.map(at).toList());

    canvas.drawRect(Offset.zero & size, Paint()..color = tokens.land);

    final cam = camera == null || camera!.atRest ? null : camera;
    if (cam != null) {
      canvas
        ..save()
        ..transform(cam.ground.storage)
        ..clipRect(cam.groundClip);
    }

    // 引いているときは、画面の端まで足りるように、描く範囲を広げる。
    final reach = cam == null || cam.scale >= 1
        ? 1200.0
        : math.min(3200.0, 1200 / cam.scale);
    for (final r in parksAround(me, reach)) {
      canvas.drawPath(
        Path()..addPolygon(
          [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft].map(at).toList(),
          true,
        ),
        Paint()..color = tokens.park,
      );
    }
    // 川は leg の 13.6 km 地点の少し先を横切る。
    final rv = streetAt(13600);
    canvas.drawPath(
      line([rv + const Offset(-3000, 1100), rv + const Offset(3000, -1100)]),
      _stroke(tokens.water, 60 * streetPxPerM, StrokeCap.butt),
    );
    // 区画。4 本に 1 本は太い通り。
    final minor = Path(), major = Path();
    for (
      var i = ((me.dx - reach) / block).floor();
      i <= ((me.dx + reach) / block).ceil();
      i++
    ) {
      (i % 4 == 0 ? major : minor).addPath(
        line([
          Offset(i * block, me.dy - reach),
          Offset(i * block, me.dy + reach),
        ]),
        Offset.zero,
      );
    }
    for (
      var j = ((me.dy - reach) / block).floor();
      j <= ((me.dy + reach) / block).ceil();
      j++
    ) {
      (j % 4 == 0 ? major : minor).addPath(
        line([
          Offset(me.dx - reach, j * block),
          Offset(me.dx + reach, j * block),
        ]),
        Offset.zero,
      );
    }
    canvas
      ..drawPath(minor, _stroke(tokens.road, 5, StrokeCap.butt))
      ..drawPath(major, _stroke(tokens.road, 9, StrokeCap.butt));

    // 道のり。残りは灰色、進んだ分は朱。
    _paintRoute(canvas, line(streetSlice(m, m + 2200)), tokens.rest, 11, 6);
    _paintRoute(
      canvas,
      line(streetSlice(math.max(0, m - 2200), m)),
      tokens.accent,
      11,
      6,
    );

    // 寄ったら、地面の細部を出す(semantic zoom)。
    if (cam != null && cam.detail > 0) _paintDetail(canvas, at, me, cam.detail);

    if (cam != null) {
      canvas.restore();
      _paintHaze(canvas, size, cam);
    }

    if (!standing) return;
    // ここから先は、地面に立っているもの。カメラがあるときは、寝かせずに立てて描く。
    void stand(Offset foot, void Function() draw) {
      if (cam == null) return draw();
      final k = cam.sizeAt(foot);
      final p = cam.project(foot);
      // カメラの後ろか、地平線より上に出てしまうものは描かない。
      if (k <= 0 || p.dy < cam.horizonY || p.dy > size.height + 200) return;
      canvas
        ..save()
        ..translate(p.dx - foot.dx * k, p.dy - foot.dy * k)
        ..scale(k);
      draw();
      canvas.restore();
    }

    // leg の始点の輪。最初の leg では、そこがスポーン地点なので、挿した旗も立てる。
    if (m < 1500) {
      final p = at(streetAt(0));
      stand(p, () {
        canvas
          ..drawCircle(p, 6, Paint()..color = Colors.white)
          ..drawCircle(p, 6, _stroke(tokens.start, 3));
        if (journey.passed.isEmpty) paintSpawnFlag(canvas, p);
      });
    }
    // 次の宿場が近ければ、その印。
    final goalM = journey.leg.km * 1000;
    if ((goalM - m).abs() < 1400) {
      final p = at(streetAt(goalM));
      stand(p, () => paintGoalPin(canvas, p, tokens));
    }

    for (final poi in journey.todayPois) {
      final p = _poiAt(poi, at);
      stand(p, () => _paintPoi(canvas, poi, p));
    }
    // 現在地の印。降りていくと、足もとへ沈んで画面の下へ出ていく。
    stand(focus, () => paintHere(canvas, focus, tokens));
  }

  /// 車線の破線と、横断歩道。現在地のまわり 220 m だけ描く。
  void _paintDetail(
    Canvas canvas,
    Offset Function(Offset) at,
    Offset me,
    double alpha,
  ) {
    const near = 220.0, lane = Color(0xFFD8D2C4);
    final marks = Path();
    void seg(Offset a, Offset b) {
      final p = at(a), q = at(b);
      marks
        ..moveTo(p.dx, p.dy)
        ..lineTo(q.dx, q.dy);
    }

    final i0 = ((me.dx - near) / block).ceil(),
        i1 = ((me.dx + near) / block).floor();
    final j0 = ((me.dy - near) / block).ceil(),
        j1 = ((me.dy + near) / block).floor();
    // 道の幅(m)。4 本に 1 本は太い通り。
    double width(int n) => (n % 4 == 0 ? 9 : 5) / streetPxPerM;

    // 車線の破線。3 m 描いて 5 m あける。交差点の中は描かない。
    for (var i = i0; i <= i1; i++) {
      for (var y = me.dy - near; y < me.dy + near; y += 8) {
        final j = (y / block).round();
        if ((y + 1.5 - j * block).abs() < width(j) / 2 + 6) continue;
        seg(Offset(i * block, y), Offset(i * block, y + 3));
      }
    }
    for (var j = j0; j <= j1; j++) {
      for (var x = me.dx - near; x < me.dx + near; x += 8) {
        final i = (x / block).round();
        if ((x + 1.5 - i * block).abs() < width(i) / 2 + 6) continue;
        seg(Offset(x, j * block), Offset(x + 3, j * block));
      }
    }
    // 横断歩道。交差点の 4 つの口に、道と同じ向きの縞を並べる。
    for (var i = i0; i <= i1; i++) {
      for (var j = j0; j <= j1; j++) {
        final c = Offset(i * block, j * block);
        final wi = width(i), wj = width(j);
        for (final side in const [-1.0, 1.0]) {
          // 縦の道を渡る口(交差点の上下)。縞は縦向きで、横に並ぶ。
          for (var x = -wi * 0.38; x <= wi * 0.38; x += 1.3) {
            final y = side * (wj / 2 + 2.5);
            seg(c + Offset(x, y), c + Offset(x, y + side * 3));
          }
          // 横の道を渡る口(交差点の左右)。
          for (var y = -wj * 0.38; y <= wj * 0.38; y += 1.3) {
            final x = side * (wi / 2 + 2.5);
            seg(c + Offset(x, y), c + Offset(x + side * 3, y));
          }
        }
      }
    }
    canvas.drawPath(
      marks,
      _stroke(
        lane.withValues(alpha: alpha),
        0.45 * streetPxPerM,
        StrokeCap.butt,
      ),
    );
  }

  /// 地平線より上の空と、遠くのかすみ。傾いたときだけ出る。
  void _paintHaze(Canvas canvas, Size size, DiveCamera cam) {
    final horizon = cam.horizonY, haze = cam.haze;
    if (haze <= 0 || horizon < -200) return;
    final sky = Rect.fromLTRB(0, 0, size.width, math.max(0, horizon));
    if (!sky.isEmpty) canvas.drawRect(sky, Paint()..color = tokens.land);
    // 地平線から下へ、かすみを薄くしていく。遠くの地面の切れ目を隠す。
    final fog = Rect.fromLTRB(0, horizon, size.width, horizon + 220);
    canvas.drawRect(
      fog,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.land.withValues(alpha: haze),
            tokens.land.withValues(alpha: 0),
          ],
        ).createShader(fog),
    );
  }

  /// 沿道の場所の印の位置。道から 22px 離して置く。
  Offset _poiAt(Poi poi, Offset Function(Offset) at) {
    final a = at(streetAt(poi.at * 1000)), b = at(streetAt(poi.at * 1000 + 30));
    final d = b - a, n = d.distance == 0 ? 1.0 : d.distance;
    return Offset(
      a.dx - d.dy / n * 22 * poi.side,
      a.dy + d.dx / n * 22 * poi.side,
    );
  }

  /// 沿道の場所の印。
  void _paintPoi(Canvas canvas, Poi poi, Offset p) {
    canvas
      ..drawCircle(p, 14, Paint()..color = tokens.surface)
      ..drawCircle(p, 13.25, _stroke(tokens.ink, 1.5));
    paintIcon(
      canvas,
      poiIcons[poi.kind]!,
      p - const Offset(8, 8),
      16,
      tokens.ink,
    );
  }

  @override
  bool shouldRepaint(StreetPainter old) =>
      old.journey != journey || old.camera != camera;
}

/// 次の宿場が街路の段の画面の外にあるとき、札を出す位置と、矢印の向き(ラジアン)。
///
/// 宿場が画面に入っていれば null。
({Offset position, double angle})? offscreenGoal(Journey j) {
  if ((j.leg.km - j.progress).abs() < 1.4) return null;
  final d = kmPlane(j.leg.goal.ll) - j.here;
  final lim = math.min(
    127 / (d.dx.abs() == 0 ? 1 : d.dx.abs()),
    (d.dy > 0 ? 250 : 205) / (d.dy.abs() == 0 ? 1 : d.dy.abs()),
  );
  return (position: focus + d * lim, angle: math.atan2(d.dx, -d.dy));
}

/// 区間の段と全体の段の、地図の収め方。km の平面を、画面の座標に直す。
class RegionView {
  RegionView(Journey j, {required this.world}) {
    final box = world ? [...j.trail, ...j.legLine] : [...j.legLine, j.here];
    final xs = box.map((p) => p.dx), ys = box.map((p) => p.dy);
    final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max);
    final y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
    // 上の札、左下の数字、右のレールに隠れない範囲に収める。
    final (l, r, t, b) = world
        ? (104.0, 170.0, 235.0, 240.0)
        : (50.0, 140.0, 250.0, 330.0);
    final w = 390 - l - r, h = 844 - t - b;
    scale = [
      w / math.max(1, x1 - x0),
      h / math.max(1, y1 - y0),
      world ? 6.0 : 14.0,
    ].reduce(math.min);
    _shift = Offset(
      l + w / 2 - scale * (x0 + x1) / 2,
      t + h / 2 - scale * (y0 + y1) / 2,
    );
  }

  final bool world;

  /// 1 km が何 px か。
  late final double scale;
  late final Offset _shift;

  Offset at(Offset km) => _shift + km * scale;
  Offset atLL(LonLat ll) => at(kmPlane(ll));

  /// 縮尺の物差しに出す、切りのいい km。
  int get niceKm => const [
    1,
    2,
    5,
    10,
    20,
    50,
    100,
  ].lastWhere((n) => n * scale <= 110, orElse: () => 1);
}

/// 区間の段と全体の段。同じ地形を、出すものを変えて描く。index.html の `regionMap()` に当たる。
class RegionPainter extends CustomPainter {
  RegionPainter(
    this.journey,
    this.tokens,
    this.textStyle, {
    required this.world,
    required this.draw,
  }) : super(repaint: Listenable.merge([journey, draw]));

  final Journey journey;
  final MockTokens tokens;
  final TextStyle textStyle;

  /// 全体の段か(false なら区間の段)。
  final bool world;

  /// 出発した直後、次の宿場への道を、いまいる宿場から伸ばして描く(0〜1)。
  final Animation<double> draw;

  @override
  void paint(Canvas canvas, Size size) {
    final j = journey, view = RegionView(j, world: world), k = view.scale;
    List<Offset> ll(List<LonLat> pts) => pts.map(view.atLL).toList();
    void oval((double, double, double, double) e, Color color) =>
        canvas.drawOval(
          Rect.fromCenter(
            center: view.atLL((e.$1, e.$2)),
            width: e.$3 * k * 2,
            height: e.$4 * k * 2,
          ),
          Paint()..color = color,
        );

    // 地形
    canvas.drawRect(Offset.zero & size, Paint()..color = tokens.land);
    for (final f in terrainForests) {
      oval(f, tokens.park);
    }
    canvas
      ..drawPath(
        smoothPath(ll(terrainSea), closed: true),
        Paint()..color = tokens.water,
      )
      ..drawPath(
        smoothPath(ll(terrainLake), closed: true),
        Paint()..color = tokens.water,
      );
    for (final island in terrainIslands) {
      oval(island, tokens.land);
    }
    final thin = world ? 2.0 : 5.0;
    for (final river in terrainRivers) {
      canvas.drawPath(smoothPath(ll(river)), _stroke(tokens.water, thin));
    }
    for (final road in terrainRoads) {
      canvas.drawPath(smoothPath(ll(road)), _stroke(tokens.road, thin));
    }
    _paintDashed(canvas, smoothPath(ll(terrainBorder)));

    // 道のり。残りは灰色、進んだ分は朱。
    final legPts = j.legLine, donePts = partial(legPts, j.fraction);
    final here = view.at(j.here);
    var rest = polyline([
      here,
      ...legPts.skip(donePts.length - 1).map(view.at),
    ]);
    if (draw.value < 1) {
      final metric = rest.computeMetrics().first;
      rest = metric.extractPath(0, metric.length * draw.value);
    }
    _paintRoute(canvas, rest, tokens.rest, world ? 7 : 11, world ? 4 : 6);
    final done = polyline(
      [...j.trail, ...donePts.skip(1)].map(view.at).toList(),
    );
    _paintRoute(canvas, done, tokens.accent, world ? 7 : 10, world ? 4 : 6);

    // 宿場。全体の段では名前も出す。スポーン地点は灰色の輪。
    final stations = [spawnPlace, ...j.passed.map((p) => p.leg.goal)];
    for (final (i, station) in stations.indexed) {
      final p = view.atLL(station.ll);
      canvas
        ..drawCircle(p, world ? 5 : 6, Paint()..color = Colors.white)
        ..drawCircle(
          p,
          world ? 5 : 6,
          _stroke(i == 0 ? tokens.start : tokens.accent, i == 0 ? 3 : 2.5),
        );
      if (world || i == stations.length - 1) {
        _label(canvas, station.town, p + const Offset(12, 4.5));
      }
    }
    if (world) {
      final minor = TextStyle(
        fontWeight: FontWeight.w400,
        color: const Color.fromRGBO(60, 60, 67, 0.8),
      );
      _label(
        canvas,
        'スウェーデン',
        view.atLL((12.2, 58.82)),
        align: 0.5,
        halo: 3,
        style: const TextStyle(
          letterSpacing: 0.08 * 13,
          color: Color.fromRGBO(60, 60, 67, 0.55),
        ),
      );
      _label(
        canvas,
        'スカゲラク海峡',
        view.atLL((10.72, 58.45)),
        align: 0.5,
        halo: 0,
        style: const TextStyle(
          fontWeight: FontWeight.w400,
          letterSpacing: 0.08 * 13,
          color: Color(0xFF2F625E),
        ),
      );
      final oslo = view.atLL((10.75, 59.91));
      canvas.drawCircle(
        oslo,
        3,
        Paint()..color = const Color.fromRGBO(60, 60, 67, 0.6),
      );
      _label(canvas, 'オスロ', oslo + const Offset(9, 4.5), style: minor);
      _label(
        canvas,
        '国境',
        view.atLL((11.82, 59.4)) + const Offset(8, 4.5),
        style: minor,
      );
    }

    // 次の宿場と、現在地。
    final goal = view.atLL(j.leg.goal.ll);
    paintGoalPin(canvas, goal, tokens);
    if (!world) {
      _label(canvas, j.leg.goal.name, goal + const Offset(0, -24), align: 0.5);
    } else if (goal.dx - 22 - j.leg.goal.town.length * 13 < 8) {
      // 左にはみ出すときは、画面の左端から書く。
      _label(canvas, j.leg.goal.town, Offset(8, goal.dy - 24));
    } else {
      _label(canvas, j.leg.goal.town, goal + const Offset(-22, 4.5), align: 1);
    }
    paintHere(canvas, here, tokens);
  }

  /// 国境。点線。
  void _paintDashed(Canvas canvas, Path path) {
    final paint = _stroke(const Color.fromRGBO(60, 60, 67, 0.5), 1.5);
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(metric.extractPath(d, d + 2), paint);
      }
    }
  }

  /// 地図の上の文字。陸の色で縁取ってから書く(SVG の paint-order: stroke)。
  ///
  /// anchor は文字の基線上の点。align は 0 で左、0.5 で中央、1 で右をそこに合わせる。
  void _label(
    Canvas canvas,
    String text,
    Offset anchor, {
    double align = 0,
    double halo = 4,
    TextStyle? style,
  }) {
    final base = textStyle
        .copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: tokens.ink)
        .merge(style);
    TextPainter layout(TextStyle s) => TextPainter(
      text: TextSpan(text: text, style: s),
      textDirection: TextDirection.ltr,
    )..layout();
    final fill = layout(base);
    final origin =
        anchor -
        Offset(
          fill.width * align,
          fill.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        );
    if (halo > 0) {
      final outline = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = halo
        ..strokeJoin = StrokeJoin.round
        ..color = tokens.land;
      // foreground を使うときは color を一緒に指定できないので、外しておく。
      layout(
        TextStyle(
          fontSize: base.fontSize,
          fontWeight: base.fontWeight,
          fontFamily: base.fontFamily,
          fontFamilyFallback: base.fontFamilyFallback,
          letterSpacing: base.letterSpacing,
          foreground: outline,
        ),
      ).paint(canvas, origin);
    }
    fill.paint(canvas, origin);
  }

  @override
  bool shouldRepaint(RegionPainter old) =>
      old.journey != journey || old.world != world;
}
