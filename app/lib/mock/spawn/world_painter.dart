import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../geo.dart';
import '../motion.dart';
import '../tokens.dart';
import '../world_land.dart';
import 'camera.dart';
import 'spawn_controller.dart';
import 'title_flag_atlas.dart';
import 'title_flags.dart';

/// 世界地図から街路までを、1 つのカメラで描く。spawn.html の `draw()` に当たる。
///
/// 寄るにつれて、出すものが 世界 → 区間(森、川、道、leg) → 街路(区画、公園、道のり)
/// と入れ替わる(semantic zoom)。着地したフレームの絵は、マップの画面の街路の段と同じになる。
class WorldPainter extends CustomPainter {
  WorldPainter(this.spawn, this.tokens, this.textStyle) : super(repaint: spawn);

  final SpawnController spawn;
  final MockTokens tokens;

  /// wordmark に使う書体。
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final cam = spawn.cam, site = spawn.site, plan = spawn.plan;
    final tf = spawn.flightMs, known = tf != null;
    final ppk = known ? site.pxPerKm(cam) : 0.0;
    final wrap = plan?.wrap ?? 0;
    Offset at(Offset m) => cam.project(m.dx + wrap, m.dy);
    final full = Offset.zero & size;

    canvas.drawRect(full, Paint()..color = tokens.water);
    // 街路まで寄ったら、画面は全部陸。海岸線は描かない。
    final land = ppk > 150 ? null : _landPath(cam);
    if (land == null) {
      canvas.drawRect(full, Paint()..color = tokens.land);
    } else {
      canvas.drawPath(land, Paint()..color = tokens.land);
    }

    final tt = spawn.titleMs;
    if (tt >= 0) _paintTitleCover(canvas, size, tt);
    _paintBlips(canvas, cam, known ? 1 - smoothstep(0, 400, tf) : 1);
    if (tt >= 0) _paintTitleFlags(canvas, size, tt);
    if (tt >= 0) _paintWordmark(canvas, size, tt);
    if (!known) return;

    // 区間の段と街路の段を、縮尺に応じて入れ替える。
    final streetAlpha = smoothstep(110, 260, ppk);
    final legAlpha = smoothstep(0.8, 5, ppk) * (1 - streetAlpha);
    if (legAlpha > 0.003) _paintLegStage(canvas, at, ppk, legAlpha, land);
    if (streetAlpha > 0.003) _paintStreetStage(canvas, at, ppk, streetAlpha);

    // 現在地の印。見つかった瞬間に出て、飛んでいる間ずっと目印になる。
    final me = at(Offset(site.mx, site.my));
    final grow = ease(Motion.pan, tf / 240);
    // 見つかった合図。
    _ring(
      canvas,
      me,
      9 + 34 * ease(Motion.pan, tf / 620),
      0.5 * (1 - (tf / 620).clamp(0, 1)),
    );
    // 着地の合図(haptic と同じフレーム)。
    final landAge = spawn.landAge.value;
    if (landAge >= 0 && landAge.isFinite) {
      _ring(
        canvas,
        me,
        18 + 28 * ease(Motion.pan, landAge / 520),
        0.4 * (1 - (landAge / 520).clamp(0, 1)),
      );
      paintSpawnFlag(canvas, me, landAge);
    }
    paintHere(canvas, me, tokens, scale: grow);
  }

  // ---------- 世界 ----------

  Path _landPath(Cam cam) {
    final path = Path(), r = 480 / cam.w;
    for (final land in _lands) {
      for (var k = -1; k <= 1; k++) {
        final b = land.bounds;
        if (b.right + k < cam.x - r ||
            b.left + k > cam.x + r ||
            b.bottom < cam.y - r ||
            b.top > cam.y + r) {
          continue;
        }
        Offset p(Offset m) => cam.project(m.dx + k, m.dy);
        final first = p(land.segments.first.$1);
        path.moveTo(first.dx, first.dy);
        for (final (_, c1, c2, end) in land.segments) {
          final a = p(c1), b = p(c2), c = p(end);
          path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
        }
        path.close();
      }
    }
    return path;
  }

  /// 輪が広がって消え、小さな点が残る。飛びはじめたら全部消す。
  void _paintBlips(Canvas canvas, Cam cam, double fade) {
    if (fade <= 0) return;
    for (final b in spawn.blips) {
      final age = spawn.now - b.born;
      if (age < 0) continue;
      final p = cam.project(b.x + (cam.x - b.x).round(), b.y);
      final ring = fade * 0.6 * (1 - (age / 600).clamp(0, 1));
      if (ring > 0) {
        canvas.drawCircle(
          p,
          4 + 11 * ease(Motion.pan, age / 600),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = tokens.ink.withValues(alpha: ring),
        );
      }
      final dot = fade * (0.8 + (0.3 - 0.8) * (age / 900).clamp(0, 1));
      canvas.drawCircle(
        p,
        2.5,
        Paint()..color = tokens.ink.withValues(alpha: dot),
      );
    }
  }

  // ---------- title sequence ----------

  /// wipe の縁の x。少し傾いた線が左から右へ抜ける。縁の右が、まだ白い側。
  double _wipeEdge(Size size, double tt, double y) {
    final u = ease(
      Motion.inOut,
      (tt - Motion.ttWipe) / (Motion.ttEnd - Motion.ttWipe),
    );
    return -90 + (size.width + 180) * u + (y - size.height / 2) * -0.2;
  }

  Path? _wipeClip(Size size, double tt) {
    if (tt <= Motion.ttWipe) return null;
    return Path()..addPolygon([
      Offset(_wipeEdge(size, tt, 0), 0),
      Offset(size.width + 1, 0),
      Offset(size.width + 1, size.height),
      Offset(_wipeEdge(size, tt, size.height), size.height),
    ], true);
  }

  /// ping に立てる国旗。丸くくり抜いた旗を、点の少し上に下端を合わせて立てる。
  /// ping の 120ms あとに、行き過ぎて戻りながら出る。wipe の縁が通ると縮んで消え、点だけが残る。
  void _paintTitleFlags(Canvas canvas, Size size, double tt) {
    final atlas = TitleFlagAtlas.image;
    if (atlas == null) return;
    for (final ping in spawn.title.pings) {
      final a = (tt - ping.t - Motion.ttFlag) / Motion.ttPop;
      if (a <= 0) continue;
      final p = ping.at;
      final gone = ((_wipeEdge(size, tt, p.dy) - p.dx + 24) / 48).clamp(
        0.0,
        1.0,
      );
      // 動きを減らす設定のときは、大きさを変えずに出して、縁が通ったら消す。
      final s = spawn.reducedMotion
          ? (gone < 0.5 ? 1.0 : 0.0)
          : ease(Motion.back, a) * (1 - ease(Motion.exit, gone));
      if (s <= 0.01) continue;
      canvas
        ..save()
        ..translate(p.dx, p.dy - titleFlagUp)
        ..scale(s);
      const center = Offset(0, -titleFlagR);
      canvas
        ..drawImageRect(
          atlas,
          TitleFlagAtlas.cell(ping.flag),
          Rect.fromCircle(center: center, radius: titleFlagR),
          Paint()..filterQuality = FilterQuality.medium,
        )
        ..drawCircle(
          center,
          titleFlagR + 0.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color.fromRGBO(27, 25, 22, 0.45),
        )
        ..restore();
    }
  }

  void _paintTitleCover(Canvas canvas, Size size, double tt) {
    canvas.save();
    final clip = _wipeClip(size, tt);
    if (clip != null) canvas.clipPath(clip);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    canvas.restore();
  }

  /// wordmark。1 文字ずつ、行の中を下から上がる。wipe では、白い覆いと同じ縁で切り取る。
  void _paintWordmark(Canvas canvas, Size size, double tt) {
    const word = 'spawnwalk', pad = 8.0;
    TextStyle style(double fontSize) => textStyle.copyWith(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.04 * fontSize,
      height: 1.2,
      color: tokens.ink,
    );
    TextPainter layout(String text, double fontSize) => TextPainter(
      text: TextSpan(text: text, style: style(fontSize)),
      textDirection: TextDirection.ltr,
    )..layout();

    // 画面の幅(左右 20 px の余白)に収まる大きさを決める。
    final fontSize = 100 * (size.width - 40) / layout(word, 100).width;
    final line = layout(word, fontSize);
    final left = (size.width - line.width) / 2,
        top = focus.dy - line.height / 2;

    canvas.save();
    final clip = _wipeClip(size, tt);
    if (clip != null) canvas.clipPath(clip);
    canvas.clipRect(
      Rect.fromLTWH(left - pad, top, line.width + pad * 2, line.height),
    );
    for (var i = 0; i < word.length; i++) {
      // 1 続きの文字として組んだときの位置に置く(kerning 込み)。
      final x = line.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dx;
      final rise = ease(
        Motion.rise,
        (tt - Motion.ttWord - i * Motion.ttChar) / Motion.ttCharIn,
      );
      layout(
        word[i],
        fontSize,
      ).paint(canvas, Offset(left + x, top + line.height * 1.05 * (1 - rise)));
    }
    canvas.restore();
  }

  // ---------- 区間の段: 森、川、主な道、leg、宿場の印 ----------

  void _paintLegStage(
    Canvas canvas,
    Offset Function(Offset) at,
    double ppk,
    double alpha,
    Path? land,
  ) {
    final site = spawn.site, thin = (ppk / 12).clamp(0.3, 1.0);
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = color.withValues(alpha: color.a * alpha);

    canvas.save();
    if (land != null) canvas.clipPath(land);
    final park = Paint()..color = tokens.park.withValues(alpha: alpha);
    for (final (center, rx, ry) in site.forests) {
      final p = at(center);
      canvas
        ..save()
        ..translate(p.dx, p.dy)
        ..rotate(-spawn.cam.b)
        ..drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: rx * ppk * 2,
            height: ry * ppk * 2,
          ),
          park,
        )
        ..restore();
    }
    canvas.drawPath(
      smoothPath(site.river.map(at).toList()),
      stroke(tokens.water, 5 * thin),
    );
    for (final road in site.roads) {
      canvas.drawPath(
        smoothPath(road.map(at).toList()),
        stroke(tokens.road, 5 * thin),
      );
    }
    canvas.restore();

    final leg = smoothPath(site.legLine.map(at).toList());
    canvas
      ..drawPath(leg, stroke(Colors.white, 11 * thin))
      ..drawPath(leg, stroke(tokens.rest, 6 * thin));
    paintGoalPin(
      canvas,
      at(site.goal),
      tokens,
      scale: smoothstep(0.8, 6, ppk),
      alpha: alpha,
    );
  }

  // ---------- 街路の段: 区画、公園、道のり ----------

  void _paintStreetStage(
    Canvas canvas,
    Offset Function(Offset) at,
    double ppk,
    double alpha,
  ) {
    final site = spawn.site;
    final f = (ppk / 1000 / streetPxPerM).clamp(0.3, 1.0);
    Offset street(Offset m) => at(site.street(m));
    Paint stroke(
      Color color,
      double width, [
      StrokeCap cap = StrokeCap.round,
    ]) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = color.withValues(alpha: alpha);

    const reach = 26 * block;
    final park = Paint()..color = tokens.park.withValues(alpha: alpha);
    for (final r in parksAround(Offset.zero, reach)) {
      canvas.drawPath(
        Path()..addPolygon(
          [
            r.topLeft,
            r.topRight,
            r.bottomRight,
            r.bottomLeft,
          ].map(street).toList(),
          true,
        ),
        park,
      );
    }
    final minor = Path(), major = Path();
    for (var i = -26; i <= 26; i++) {
      final path = i % 4 == 0 ? major : minor;
      path
        ..addPolygon([
          street(Offset(i * block, -reach)),
          street(Offset(i * block, reach)),
        ], false)
        ..addPolygon([
          street(Offset(-reach, i * block)),
          street(Offset(reach, i * block)),
        ], false);
    }
    canvas
      ..drawPath(minor, stroke(tokens.road, 5 * f, StrokeCap.butt))
      ..drawPath(major, stroke(tokens.road, 9 * f, StrokeCap.butt));
    final route = polyline(streetSlice(0, 2200).map(street).toList());
    canvas
      ..drawPath(route, stroke(Colors.white, 11 * f))
      ..drawPath(route, stroke(tokens.rest, 6 * f));
  }

  void _ring(Canvas canvas, Offset p, double radius, double alpha) {
    if (alpha <= 0) return;
    canvas.drawCircle(
      p,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = tokens.accent.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(WorldPainter old) => old.spawn != spawn;
}

// ---------- 地図の painter で共有する印 ----------

/// 現在地の印。朱の点と、まわりの薄い輪。
void paintHere(Canvas canvas, Offset p, MockTokens tokens, {double scale = 1}) {
  canvas
    ..drawCircle(p, 18 * scale, Paint()..color = tokens.halo)
    ..drawCircle(p, 9 * scale, Paint()..color = tokens.accent)
    ..drawCircle(
      p,
      9 * scale,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * scale
        ..color = Colors.white,
    );
}

/// 次の宿場の印。黒い丸に白い旗。
void paintGoalPin(
  Canvas canvas,
  Offset p,
  MockTokens tokens, {
  double scale = 1,
  double alpha = 1,
}) {
  final white = Colors.white.withValues(alpha: alpha);
  final flag = Path()
    ..addPolygon(const [
      Offset(-4, 7),
      Offset(-4, -7),
      Offset(6, -3.5),
      Offset(-4, 0),
    ], false);
  canvas
    ..save()
    ..translate(p.dx, p.dy)
    ..scale(scale)
    ..drawCircle(
      Offset.zero,
      15,
      Paint()..color = tokens.pin.withValues(alpha: alpha),
    )
    ..drawCircle(
      Offset.zero,
      15,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = white,
    )
    ..drawPath(flag, Paint()..color = white)
    ..drawPath(
      flag,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = white,
    )
    ..restore();
}

/// スポーン地点に挿した旗(スウェーデン)。p は地点。
///
/// age は着地からの ms。竿が伸び(140ms)、少し遅れて旗が上がる(240ms)。
/// 揚がりきった姿を描くときは、age を省く。
void paintSpawnFlag(Canvas canvas, Offset p, [double age = double.infinity]) {
  final pole = ease(Curves.easeOut, age / 140);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTRB(p.dx - 1, p.dy - 9 - 54 * pole, p.dx + 1, p.dy - 9),
      const Radius.circular(1),
    ),
    Paint()..color = const Color(0xFF1B1916),
  );
  final opacity = ((age - 100) / 80).clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final dy = 26 * (1 - ease(Motion.pop, (age - 100) / 240));
  final cloth = Rect.fromLTWH(p.dx + 1, p.dy - 63 + dy, 42, 28);
  Paint fill(Color c) => Paint()..color = c.withValues(alpha: opacity);
  const blue = Color(0xFF006AA7), yellow = Color(0xFFFECC00);
  canvas
    ..drawRect(cloth, fill(blue))
    ..drawRect(
      Rect.fromLTWH(
        cloth.left + cloth.width * 9 / 30,
        cloth.top,
        cloth.width * 4 / 30,
        cloth.height,
      ),
      fill(yellow),
    )
    ..drawRect(
      Rect.fromLTWH(
        cloth.left,
        cloth.top + cloth.height * 0.4,
        cloth.width,
        cloth.height / 5,
      ),
      fill(yellow),
    )
    ..drawRect(
      cloth,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Color.fromRGBO(27, 25, 22, 0.45 * opacity),
    );
}

// ---------- 陸地の形。起動時に 1 度だけ、なめらかな曲線にしておく ----------

typedef _Segment = (Offset start, Offset c1, Offset c2, Offset end);

class _Land {
  _Land(this.segments, this.bounds);

  final List<_Segment> segments;
  final Rect bounds;
}

final List<_Land> _lands = [
  for (final outline in worldLand) _smoothLand(outline),
];

_Land _smoothLand(LandOutline outline) {
  final pts = [
    for (var i = 0; i < outline.points.length; i += 2)
      Offset(mercX(outline.points[i]), mercY(outline.points[i + 1])),
  ];
  final n = pts.length, segments = <_Segment>[];
  var minX = 9.0, maxX = -9.0, minY = 9.0, maxY = -9.0;
  for (var i = 0; i < n; i++) {
    final p0 = pts[(i - 1 + n) % n], p1 = pts[i];
    final p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
    final c1 = outline.straight ? p1 : p1 + (p2 - p0) / 6;
    final c2 = outline.straight ? p2 : p2 - (p3 - p1) / 6;
    segments.add((p1, c1, c2, p2));
    for (final p in [p1, c1, c2]) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
  }
  return _Land(segments, Rect.fromLTRB(minX, minY, maxX, maxY));
}
