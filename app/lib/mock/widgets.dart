import 'package:flutter/material.dart';

import 'motion.dart';
import 'tokens.dart';

/// ガラス調の札(CSS の `.glass`)。裏の地図をぼかし、白を 8 割かぶせ、細い縁と影を付ける。
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(20)),
    this.padding = EdgeInsets.zero,
    this.shadow,
  });

  final Widget child;
  final BorderRadius radius;
  final EdgeInsets padding;

  /// 影。省くと tokens の札の影。
  final BoxShadow? shadow;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return CustomPaint(
      painter: _OuterShadow(shadow ?? t.shadow, radius),
      // BackdropFilter は clip の範囲にかかる。clip しないと画面全体がぼける。
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: t.blur,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: radius,
              border: Border.all(color: t.glassLine),
            ),
            // CSS の border は幅 1px ぶん中身を押す。Flutter の border は押さないので、余白に足す。
            child: Padding(
              padding: padding + const EdgeInsets.all(1),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 札の外側にだけ影を描く。
///
/// `BoxDecoration` の影は札の真下にも描かれるので、半透明の札だと透けて暗くなる。
/// CSS の box-shadow は箱の内側を描かない。それに合わせて、箱の形をくり抜いてから描く。
class _OuterShadow extends CustomPainter {
  const _OuterShadow(this.shadow, this.radius);

  final BoxShadow shadow;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final box = radius.toRRect(Offset.zero & size);
    // 影が届く範囲から、箱の形を引いたところだけを描く。
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect((Offset.zero & size).inflate(200)),
      Path()..addRRect(box),
    );
    canvas
      ..save()
      ..clipPath(outside)
      ..drawRRect(box.shift(shadow.offset), shadow.toPaint())
      ..restore();
  }

  @override
  bool shouldRepaint(_OuterShadow old) =>
      old.shadow != shadow || old.radius != radius;
}

/// モックの icon の絵(24 × 24 の SVG path)。
abstract final class IconPaths {
  static const flag = 'M6 21 V4 L18 8 L6 12';
  static const arrow = 'M12 20 V4 M6 10 L12 4 L18 10';
  static const eye =
      'M2 12 C5 6.5 8.5 4.5 12 4.5 S19 6.5 22 12 C19 17.5 15.5 19.5 12 19.5 '
      'S5 17.5 2 12 Z M15 12 A3 3 0 1 1 9 12 A3 3 0 1 1 15 12';
  static const up = 'M5 15 L12 8 L19 15';
  static const right = 'M9 5 L16 12 L9 19';
  static const close = 'M6 6 L18 18 M18 6 L6 18';
  static const check = 'M5 12.5 L10 17.5 L19 7';
  static const star =
      'M12 2 L14.2 9.8 L22 12 L14.2 14.2 L12 22 L9.8 14.2 L2 12 L9.8 9.8 Z';
  static const tabMap =
      'M3 6 L9 4 L15 6 L21 4 V18 L15 20 L9 18 L3 20 Z M9 4 V18 M15 6 V20';
  static const tabProfile =
      'M16 8 A4 4 0 1 1 8 8 A4 4 0 1 1 16 8 M4 21 C4 16.5 7.5 14 12 14 S20 16.5 20 21';
  static const cafe =
      'M5 9 H16 V15 A4 4 0 0 1 12 19 H9 A4 4 0 0 1 5 15 Z '
      'M16 10.5 H18 A2 2 0 0 1 18 14.5 H16 M8 3 V6 M12 3 V6';
  static const park =
      'M12 21 V14 M12 14 C7 14 5 11 7 8 C6 4 10 2 12 4 C14 2 18 4 17 8 C19 11 17 14 12 14 Z';
  static const shop = 'M5 8 H19 L18 21 H6 Z M9 8 V6 A3 3 0 0 1 15 6 V8';
  static const church =
      'M12 2 V7 M10 4.5 H14 M6 21 V12 L12 7 L18 12 V21 Z M10.5 21 V16.5 H13.5 V21';
}

/// SVG の path の文字列を [Path] にする。
///
/// Flutter には SVG の path を読む道具がない。モックの icon が使っている
/// 絶対座標の命令(M L H V C S A Z)だけを読む。
Path parseSvgPath(String d) {
  final tokens = RegExp(r'[MLHVCSAZ]|-?\d*\.?\d+')
      .allMatches(d)
      .map((m) => m[0]!)
      .toList();
  final path = Path();
  var i = 0, x = 0.0, y = 0.0;
  // S(なめらかにつなぐ bezier)のために、直前の制御点を覚えておく。
  var lastControl = Offset.zero;
  double next() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    switch (tokens[i++]) {
      case 'M':
        x = next();
        y = next();
        path.moveTo(x, y);
      case 'L':
        x = next();
        y = next();
        path.lineTo(x, y);
      case 'H':
        x = next();
        path.lineTo(x, y);
      case 'V':
        y = next();
        path.lineTo(x, y);
      case 'C':
        final x1 = next(), y1 = next(), x2 = next(), y2 = next();
        x = next();
        y = next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastControl = Offset(x2, y2);
      case 'S':
        // 1 つ目の制御点は、直前の制御点を現在地で折り返した点。
        final x1 = 2 * x - lastControl.dx, y1 = 2 * y - lastControl.dy;
        final x2 = next(), y2 = next();
        x = next();
        y = next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastControl = Offset(x2, y2);
      case 'A':
        final rx = next(), ry = next(), rotation = next();
        final large = next() == 1, sweep = next() == 1;
        x = next();
        y = next();
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: large,
          clockwise: sweep,
        );
      case 'Z':
        path.close();
    }
  }
  return path;
}

final Map<String, Path> _pathCache = {};
Path iconPath(String d) => _pathCache.putIfAbsent(d, () => parseSvgPath(d));

/// icon を canvas に描く。地図の painter からも使う。
void paintIcon(
  Canvas canvas,
  String d,
  Offset topLeft,
  double size,
  Color color, {
  double strokeWidth = 2.2,
  bool filled = false,
}) {
  final paint = Paint()
    ..color = color
    ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  canvas
    ..save()
    ..translate(topLeft.dx, topLeft.dy)
    ..scale(size / 24)
    ..drawPath(iconPath(d), paint)
    ..restore();
}

/// 線で描いた icon。
class PathIcon extends StatelessWidget {
  const PathIcon(
    this.d, {
    super.key,
    this.size = 24,
    this.strokeWidth = 2.2,
    this.color,
    this.filled = false,
  });

  final String d;
  final double size;
  final double strokeWidth;
  final Color? color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DefaultTextStyle.of(context).style.color!;
    return CustomPaint(
      size: Size.square(size),
      painter: _IconPainter(d, size, strokeWidth, c, filled),
    );
  }
}

class _IconPainter extends CustomPainter {
  const _IconPainter(
    this.d,
    this.size,
    this.strokeWidth,
    this.color,
    this.filled,
  );

  final String d;
  final double size;
  final double strokeWidth;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size _) => paintIcon(
    canvas,
    d,
    Offset.zero,
    size,
    color,
    strokeWidth: strokeWidth,
    filled: filled,
  );

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.d != d || old.color != color || old.size != size;
}

/// 下から 12px 上がりながら出る(rise)。消えるときは、その場でフェードする。
///
/// 待ちの札と「スポーンする」に使う。CSS の
/// `opacity 200ms ease-out, transform 320ms cubic-bezier(0.32,0.72,0,1)` と同じ。
class RiseIn extends StatelessWidget {
  const RiseIn({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: Motion.fadeMs,
        curve: Curves.easeOut,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: visible ? 0 : 12),
          duration: Motion.riseMs,
          curve: Motion.rise,
          builder: (context, dy, child) =>
              Transform.translate(offset: Offset(0, dy), child: child),
          child: child,
        ),
      ),
    );
  }
}
