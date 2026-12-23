import 'package:flutter/widgets.dart';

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

  /// ping の数。
  static const int ttN = 9;

  /// ping が出てから、その国の国旗が立ちはじめるまで。
  static const double ttFlag = 120;

  /// 国旗が立つのにかける時間。
  static const double ttPop = 240;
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

  /// 1 回だけ行き過ぎて戻る(overshoot)。国旗が立つとき。
  static const Cubic back = Cubic(0.175, 0.885, 0.32, 1.275);

  /// 加速して去る。wipe の縁が通って、国旗が消えるとき。
  static const Cubic exit = Cubic(0.4, 0, 1, 1);

  // ---- Street View へのダイブ(index.html の dive と hero) ----
  /// 地図が現在地へ寄る。加速しながら 9 倍まで寄り、5px ぼける。
  ///
  /// 曲線だけ、手本(cubic-bezier(0.6, 0, 0.85, 0.3))から変えてある。手本の曲線は
  /// 終わりの 1 割に動きが集まっていて、300ms ほど止まって見えたあと、急に寄る。
  /// はじめから少しずつ加速する曲線にした。時間、倍率、ぼかしは手本のまま。
  static const Duration diveMs = Duration(milliseconds: 460);
  static const Cubic dive = Cubic(0.4, 0, 1, 1);
  static const double diveScale = 9;
  static const double diveBlur = 5;

  /// 寄りの進み具合がここを越えたら、地図を地面の色に溶かしはじめる(手本にはない)。
  /// 寄りきったときに、Street View を待つ幕と同じ絵になるようにする。
  static const double diveGroundFrom = 0.35;

  /// 現在地から円が開いて、風景が出る。半径 20px から、画面を覆うまで。
  static const Duration revealMs = Duration(milliseconds: 640);
  static const Cubic reveal = Cubic(0.22, 1, 0.36, 1);
  static const double revealFrom = 20;
  static const double revealTo = 1100;

  /// ページを読み終えてから、円を開きはじめるまでの待ち。
  /// 手本にはない(手本の風景は絵なので、待たずに出せる)。WebView は画面に載ってからで
  /// ないと風景を描かない。シミュレータで測ると、読み終えた合図は風景が出そろうのと
  /// ほぼ同時に来るので、そのあと 1 拍だけ置く。
  static const Duration revealSettle = Duration(milliseconds: 300);

  /// 読み終えるのを待つ上限。これを過ぎたら、届いていなくても開く。
  /// シミュレータでは、読み終えるまでに 5〜9 秒かかった(実機では未計測)。
  static const Duration revealLimit = Duration(seconds: 12);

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

/// 動きを減らす設定か。Android の「アニメーションを削除」と、iOS の「視差効果を減らす」。
bool reducedMotionOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;
