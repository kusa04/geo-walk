import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../motion.dart';
import '../tokens.dart';
import 'street_view_screen.dart';
import 'street_view_session.dart';

/// 地図のカメラを、[origin] へ寄せて描く。index.html の `dive` に当たる。
///
/// できあがった絵を引き伸ばすのではなく、地図の painter に寄った状態で描き直させるので、
/// 寄っても線がぼやけない(ぼかしは、別に [diveBlurAt] でかける)。
/// 現在地の印はここでは描かない。印まで大きくすると、画面が朱で埋まってしまう。
class DivePainter extends CustomPainter {
  DivePainter(this.map, this.origin, this.dive) : super(repaint: dive);

  /// 地図の painter。現在地の印は描かないもの。
  final CustomPainter map;

  /// 寄る先(画面の座標)。現在地。
  final Offset origin;

  /// 寄り具合。0 でふだんの地図、1 で寄りきった状態。
  final Animation<double> dive;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = diveScaleAt(dive.value);
    if (scale == 1) return map.paint(canvas, size);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(origin.dx, origin.dy)
      ..scale(scale)
      ..translate(-origin.dx, -origin.dy);
    map.paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(DivePainter old) =>
      old.origin != origin || old.dive != dive || map.shouldRepaint(old.map);
}

/// 寄っている地図の上に重ねるもの。地面の色と、現在地の印。
///
/// 寄りきるころには、地図は地面の色に溶け、印だけが残る。これは Street View を待つ幕と
/// 同じ絵なので、画面が替わるところで絵が飛ばない。印は地図と一緒には大きくしない。
class DiveOverlayPainter extends CustomPainter {
  DiveOverlayPainter(this.origin, this.dive, this.tokens)
    : super(repaint: dive);

  final Offset origin;
  final Animation<double> dive;
  final MockTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final ground = diveGroundAt(dive.value);
    if (ground > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = tokens.land.withValues(alpha: ground),
      );
    }
    paintDiveDot(canvas, origin, tokens, ground);
  }

  @override
  bool shouldRepaint(DiveOverlayPainter old) =>
      old.origin != origin || old.dive != dive || old.tokens != tokens;
}

/// 現在地の印。[u] が 0 ならふだんの印(朱の点、白い縁、薄い輪)、1 なら Street View を
/// 待つ幕の印(円が開きはじめる大きさの、朱の点だけ)。その間をつなぐ。
void paintDiveDot(
  Canvas canvas,
  Offset p,
  MockTokens tokens,
  double u, {
  double scale = 1,
}) {
  final r = lerpDouble(9, Motion.revealFrom, u)! * scale;
  if (u < 1) {
    canvas.drawCircle(
      p,
      18 * scale,
      Paint()..color = tokens.halo.withValues(alpha: tokens.halo.a * (1 - u)),
    );
  }
  canvas.drawCircle(p, r, Paint()..color = tokens.accent);
  if (u < 1) {
    canvas.drawCircle(
      p,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * scale * (1 - u)
        ..color = Colors.white,
    );
  }
}

/// 寄っている途中の倍率。加速しながら 9 倍まで。
///
/// 倍率そのものではなく、その対数をなめらかに動かす。倍率をまっすぐ動かすと、
/// 終わりぎわにだけ急に大きくなって見える(同じ 1 倍ぶんでも、1 → 2 と 8 → 9 では
/// 見た目の変わり方が違う)。スポーンの飛行と同じ考え方。
double diveScaleAt(double t) =>
    math.exp(math.log(Motion.diveScale) * Motion.dive.transform(t));

/// 寄っている途中のぼかし(px)。
double diveBlurAt(double t) => Motion.diveBlur * Motion.dive.transform(t);

/// 寄っている途中、地図がどれだけ地面の色に溶けているか(0〜1)。後半で溶けきる。
double diveGroundAt(double t) =>
    smoothstep(Motion.diveGroundFrom, 1, Motion.dive.transform(t));

/// Street View を開く。[origin](画面全体の座標)から円が開いて、風景が出る。
///
/// WebView は platform view なので、切り抜かない。上に地の色の幕をかぶせ、その幕に
/// 円の穴を広げる。穴の外には地図を見せない(Google 以外の地図と同じ画面に出せないため)。
///
/// 画面はすぐ替えるが、幕は風景が届くまで閉じたままにする。WebView は画面に載ってから
/// でないと風景を描かないので、幕の下で描かせてから開く。
/// 閉じるときは動かさずに戻す。[animate] が false なら、幕を出さずにすぐ見せる。
Route<void> streetViewRoute({
  required StreetViewSession session,
  required Offset origin,
  required Color veil,
  required Color dot,
  double scale = 1,
  bool animate = true,
}) => PageRouteBuilder<void>(
  transitionDuration: Duration.zero,
  reverseTransitionDuration: Duration.zero,
  pageBuilder: (_, _, _) => animate
      ? _Reveal(
          session: session,
          origin: origin,
          veil: veil,
          dot: dot,
          scale: scale,
        )
      : StreetViewScreen(session: session),
);

/// 幕をかぶせた Street View。風景が届いたら、幕に円の穴を広げて外す。
class _Reveal extends StatefulWidget {
  const _Reveal({
    required this.session,
    required this.origin,
    required this.veil,
    required this.dot,
    required this.scale,
  });

  final StreetViewSession session;
  final Offset origin;
  final Color veil, dot;
  final double scale;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: Motion.revealMs,
  );

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    // ページを読み終えてから、風景を描く時間を少し取る。
    await widget.session.ready(limit: Motion.revealLimit);
    await Future<void>.delayed(Motion.revealSettle);
    if (mounted) await _reveal.forward();
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreetViewScreen(
    session: widget.session,
    cover: AnimatedBuilder(
      animation: _reveal,
      builder: (context, _) => _reveal.isCompleted
          ? const SizedBox.shrink()
          // 開ききるまでは、下の風景を触れない。閉じるボタンは幕の上にあるので押せる。
          : AbsorbPointer(
              child: CustomPaint(
                painter: _VeilPainter(
                  _reveal,
                  widget.origin,
                  widget.veil,
                  widget.dot,
                  widget.scale,
                ),
              ),
            ),
    ),
  );
}

/// 円の穴があいた幕。index.html の `hero` の clip-path に当たる。
///
/// 穴が開く前は、現在地の印を穴と同じ大きさで描いておく。寄りきった地図の真ん中にあった
/// 印が、そのまま残って見える。待っている間は動かさない(幕を毎フレーム描き直すと、
/// 下の WebView の読み込みが遅くなった)。
class _VeilPainter extends CustomPainter {
  _VeilPainter(this.reveal, this.origin, this.color, this.dot, this.scale)
    : super(repaint: reveal);

  final Animation<double> reveal;
  final Offset origin;
  final Color color, dot;

  /// モックの 1px が、画面の何 px か。
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final from = Motion.revealFrom * scale;
    if (reveal.value == 0) {
      // 寄りきった地図([DiveOverlayPainter] の終わりの絵)と同じ。
      canvas
        ..drawRect(Offset.zero & size, Paint()..color = color)
        ..drawCircle(origin, from, Paint()..color = dot);
      return;
    }
    // 半径 20px から、画面のいちばん遠い角を越えるまで。
    final far = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((c) => (c - origin).distance).reduce(math.max);
    final radius = lerpDouble(
      from,
      math.max(Motion.revealTo * scale, far),
      Motion.reveal.transform(reveal.value),
    )!;
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addOval(Rect.fromCircle(center: origin, radius: radius)),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_VeilPainter old) =>
      old.origin != origin ||
      old.color != color ||
      old.dot != dot ||
      old.scale != scale;
}
