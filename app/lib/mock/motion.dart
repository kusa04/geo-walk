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

  // ---- Street View へのダイブ ----
  // 手本(index.html)のダイブは、地図の層を 460ms で 9 倍に拡大するだけ(zoom)。
  // ここでは、カメラが現在地へ降りていく動き(dolly)として作り直した。値は手本にはない。

  /// 降下の進み方。加速して降り、地面の手前で減速して止まる。
  static const Cubic dive = Cubic(0.55, 0, 0.3, 1);

  /// [dive] の、いちばん急なところの傾き。速さを 0〜1 にそろえるのに使う。
  static const double diveTopSlope = 2.77;

  /// 降りきったときの、地面の倍率。
  static const double diveScale = 7;

  /// 溜めで引く量。2 の -0.2 乗(0.87 倍)まで引く。スポーンの飛行と同じ。
  static const double divePull = 0.2;
  static const double diveAntMs = 140;

  /// 降下の長さ(ms)。寄る量(倍率の自然対数)1 あたり。街路の段からなら 0.8 秒ほどになる。
  static const double diveMsPerLog = 380;

  /// 区間・全体の段から押したとき、街路の段まで寄るのにかける時間と、その間の倍率。
  static const double diveRegionMs = 560;
  static const double diveRegionScale = 2.6;

  /// 降りきったときのカメラの傾き(60 度)。
  static const double divePitch = 60 * 3.141592653589793 / 180;

  /// 透視の強さ。視点から画面までの距離(px)。
  static const double diveFocal = 900;

  /// 降りきったとき、現在地を画面のどこに置くか。足もとなので、下の縁あたり。
  static const Offset diveAnchor = Offset(195, 800);

  /// 立っているもの(旗、印)を、どこまで大きくするか。
  static const double diveStandMax = 3.2;

  /// 札やボタンを、外へ押し出すときの倍率。
  static const double diveHudScale = 4.6;

  /// 降りきったあと、地図をかすみに溶かしてから、風景を出す。
  static const Duration arriveMs = Duration(milliseconds: 620);

  /// [arriveMs] のうち、地図をかすみに溶かすのに使う割合。残りで風景を出す。
  static const double arriveFog = 0.32;

  /// 風景を出すときの、はじめの倍率。少し寄った状態から、引いて落ち着く。
  static const double arriveScale = 1.12;
  static const Cubic arrive = Cubic(0.22, 1, 0.36, 1);

  /// ページを読み終えてから、風景を出しはじめるまでの待ち。
  /// WebView は画面に載ってからでないと風景を描かない。シミュレータで測ると、読み終えた
  /// 合図は風景が出そろうのとほぼ同時に来るので、そのあと 1 拍だけ置く。
  static const Duration revealSettle = Duration(milliseconds: 300);

  /// 読み終えるのを待つ上限。これを過ぎたら、届いていなくても出す。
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
