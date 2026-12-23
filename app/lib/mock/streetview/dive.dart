import 'package:flutter/material.dart';

import '../journey.dart';
import '../map/map_painters.dart';
import '../motion.dart';
import '../spawn/camera.dart' show focus;
import '../tokens.dart';
import 'dive_camera.dart';
import 'street_view_screen.dart';
import 'street_view_session.dart';

/// 地図を、Street View へ降りていくカメラで描く。
///
/// 動いていないとき([dive] が 0)は、ふだんの地図と同じ絵になる。
/// 動いている間は、街路の段をカメラ([DiveCamera])つきで描き、速いところでは
/// 現在地から外へ流れるぼかしを重ねる。
class DiveScenePainter extends CustomPainter {
  DiveScenePainter({
    required this.journey,
    required this.tokens,
    required this.dive,
    required this.plan,
    required this.turn,
    this.region,
    this.regionHere = focus,
  }) : super(repaint: Listenable.merge([dive, journey, region]));

  final Journey journey;
  final MockTokens tokens;

  /// 降りる動きの進み具合(0〜1)。
  final Animation<double> dive;
  final DivePlan plan;

  /// 降りきるまでに地図を回す量(ラジアン)。
  final double turn;

  /// 区間・全体の段の painter。街路の段なら null。
  final CustomPainter? region;

  /// 区間・全体の段での、現在地の位置。
  final Offset regionHere;

  @override
  void paint(Canvas canvas, Size size) {
    final t = dive.value;
    if (t == 0) {
      return (region ?? StreetPainter(journey, tokens)).paint(canvas, size);
    }
    final cam = DiveCamera.at(plan, t, turn: turn, from: regionHere);
    final bounds = Offset.zero & size;

    void scene({bool standing = true}) {
      StreetPainter(
        journey,
        tokens,
        camera: cam,
        standing: standing,
      ).paint(canvas, size);
      // 区間・全体の段から来たときは、その絵を現在地へ寄せながら、街路の段に替える。
      final region = this.region;
      if (region != null && cam.regionOut < 1) {
        final k = cam.regionScale;
        canvas
          ..saveLayer(
            bounds,
            Paint()..color = Color.fromRGBO(0, 0, 0, 1 - cam.regionOut),
          )
          ..translate(cam.anchor.dx, cam.anchor.dy)
          ..scale(k)
          ..translate(-regionHere.dx, -regionHere.dy);
        region.paint(canvas, size);
        canvas.restore();
      }
    }

    canvas
      ..save()
      ..clipRect(bounds);
    scene();
    // 流れるぼかし(radial blur)。同じ絵を、消失点から少しずつ外へ広げて薄く重ねる。
    // 速いところでだけかけ、止まると消える。全体を一様にぼかすのと違い、真ん中は澄んだまま。
    if (cam.speed > 0.06) {
      final center = Offset(
        cam.anchor.dx,
        cam.horizonY.clamp(size.height * 0.25, cam.anchor.dy).toDouble(),
      );
      const passes = [(0.03, 0.3), (0.065, 0.2), (0.105, 0.12)];
      for (final (spread, alpha) in passes) {
        canvas
          ..saveLayer(
            bounds,
            Paint()..color = Color.fromRGBO(0, 0, 0, alpha * cam.speed),
          )
          ..translate(center.dx, center.dy)
          ..scale(1 + spread * cam.speed)
          ..translate(-center.dx, -center.dy);
        scene(standing: false);
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DiveScenePainter old) =>
      old.journey != journey ||
      old.dive != dive ||
      old.plan != plan ||
      old.turn != turn ||
      old.region != region ||
      old.regionHere != regionHere;
}

/// Street View を開く。
///
/// [held] は、降りきった地図の絵。風景が届くまで、これを出したまま待つ。
/// 届いたら、地図を [haze] の色に溶かし、地図が完全に消えてから風景を出す
/// (Google 以外の地図と Street View を、同じ画面に出せないため)。
/// 風景は、少し寄った状態から引いて落ち着く。
///
/// WebView は、画面に載ってからでないと風景を描かない。それで、画面は降りきった時点で
/// 替えてしまい、WebView の上に [held] をかぶせておく。
/// 閉じるときは動かさずに戻す。[animate] が false なら、何もかぶせずにすぐ見せる。
Route<void> streetViewRoute({
  required StreetViewSession session,
  required Color haze,
  Widget? held,
  bool animate = true,
}) => PageRouteBuilder<void>(
  transitionDuration: Duration.zero,
  reverseTransitionDuration: Duration.zero,
  pageBuilder: (_, _, _) => animate
      ? DiveArrival(session: session, held: held, haze: haze)
      : StreetViewScreen(session: session),
);

/// 降りきったあとの画面。地図の絵をかぶせた Street View。
class DiveArrival extends StatefulWidget {
  const DiveArrival({
    super.key,
    required this.session,
    required this.haze,
    this.held,
  });

  final StreetViewSession session;
  final Widget? held;
  final Color haze;

  @override
  State<DiveArrival> createState() => _DiveArrivalState();
}

class _DiveArrivalState extends State<DiveArrival>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrive = AnimationController(
    vsync: this,
    duration: Motion.arriveMs,
  );

  /// 地図がかすみに溶ける(前半)。
  late final Animation<double> _fog = CurvedAnimation(
    parent: _arrive,
    curve: const Interval(0, Motion.arriveFog, curve: Curves.easeIn),
  );

  /// かすみが晴れて、風景が出る(後半)。
  late final Animation<double> _clear = CurvedAnimation(
    parent: _arrive,
    curve: const Interval(Motion.arriveFog, 1, curve: Motion.arrive),
  );

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    // ページを読み終えてから、風景を描く時間を少し取る。それまでは、降りきった絵のまま。
    await widget.session.ready(limit: Motion.revealLimit);
    await Future<void>.delayed(Motion.revealSettle);
    if (mounted) await _arrive.forward();
  }

  @override
  void dispose() {
    _arrive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreetViewScreen(
    session: widget.session,
    // 少し寄った状態から、引いて落ち着く(z 軸でつなぐ)。
    zoom: Tween(begin: Motion.arriveScale, end: 1.0).animate(_clear),
    cover: AnimatedBuilder(
      animation: _arrive,
      builder: (context, _) => _arrive.isCompleted
          ? const SizedBox.shrink()
          // 出きるまでは、下の風景を触れない。閉じるボタンは上にあるので押せる。
          : AbsorbPointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 地図がかすみに溶けきるまでは、降りきった絵を出しておく。
                  if (_fog.value < 1) ...[
                    ColoredBox(color: widget.haze),
                    ?widget.held,
                  ],
                  // かすみ。濃くなってから、晴れる。
                  ColoredBox(
                    color: widget.haze.withValues(
                      alpha: _fog.value * (1 - _clear.value),
                    ),
                  ),
                ],
              ),
            ),
    ),
  );
}
