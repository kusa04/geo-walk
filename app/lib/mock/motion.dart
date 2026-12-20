import 'package:flutter/animation.dart';

/// 動きの時間割と easing。値は docs/mock/spawn.html と index.html のまま。
///
/// ここの数字は、モックで決めた「間」。前後に相を足すときも変えない。
abstract final class Motion {
  // ---- スポーンの飛行(spawn.html の T)。単位は ms ----
  /// 見つかった印が出てから、流れが止まるまで。
  static const double ping = 420;

  /// 溜め(anticipation)。少しだけ引く。
  static const double ant = 260;

  /// 世界 → 区間。
  static const double seg1 = 2000;

  /// 一拍。
  static const double gap = 120;

  /// 区間 → 街路。
  static const double seg2 = 1700;
  static const double flightEnd = ping + ant + seg1 + gap + seg2;

  // ---- 着地のあと(spawn.html の AFTER)。着地からの ms ----
  static const double afterName = 120;
  static const double afterTop = 1400;
  static const double afterCard = 1560;
  static const double afterTools = 1900;
  static const double afterBottom = 2060;
  static const double afterDone = 2500;

  // ---- 待ちの相 ----
  /// 10 秒で文言を変える。
  static const double waitLong = 10000;

  /// 世界が流れる速さ(px/秒)。
  static const double drift = 9;

  /// POST /spawn の応答までの時間(作り物)。spawn.html の NET.normal。
  static const double netNormal = 4200;

  // ---- title sequence(spawn.html の TT) ----
  static const double ttPing = 200;
  static const double ttGap0 = 140;
  static const double ttGap1 = 80;
  static const double ttWord = 1400;
  static const double ttChar = 30;
  static const double ttCharIn = 360;
  static const double ttWipe = 2300;
  static const double ttEnd = 2800;

  /// wipe が終わってから「スポーンする」を出すまでの 1 拍。
  static const double ctaBeat = 400;

  // ---- easing(spawn.html の E と、CSS の cubic-bezier) ----
  static const Cubic inOut = Cubic(0.65, 0, 0.35, 1);
  static const Cubic pan = Cubic(0.3, 0.6, 0.2, 1);
  static const Cubic land = Cubic(0.3, 0.2, 0.1, 1);
  static const Cubic antCurve = Cubic(0.4, 0, 0.2, 1);

  /// 下から 12px 上がって出る(rise)。320ms。
  static const Cubic rise = Cubic(0.32, 0.72, 0, 1);

  /// 少し小さいところから出る(pop)。240ms。
  static const Cubic pop = Cubic(0.23, 1, 0.32, 1);

  static const Duration riseMs = Duration(milliseconds: 320);
  static const Duration fadeMs = Duration(milliseconds: 200);
  static const Duration popMs = Duration(milliseconds: 240);
  static const Duration exitMs = Duration(milliseconds: 160);
}

/// 0〜1 に切りそろえてから曲線に通す。時刻から進み具合を出すときに使う。
double ease(Curve curve, double t) => curve.transform(t.clamp(0.0, 1.0));

/// GLSL の smoothstep。
double smoothstep(double a, double b, double v) {
  final t = ((v - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
