import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../spawn/camera.dart' show focus, screen;

/// Street View へ降りる動きの時間割。
///
/// 3 つの区切りを続けて流す。寄る量が多いほど、長くなる。
///
/// 1. 区間や全体の段から押したときだけ: 街路の段まで寄る
/// 2. 溜め(anticipation): 少しだけ引く
/// 3. 降下: 加速して降り、地面の手前で減速して止まる
class DivePlan {
  DivePlan({required bool fromRegion})
    : regionMs = fromRegion ? Motion.diveRegionMs : 0,
      antMs = Motion.diveAntMs,
      // 降下の長さは、寄る量(倍率の対数)に比例させる。
      descentMs =
          Motion.diveMsPerLog *
          math.log(Motion.diveScale * math.pow(2, Motion.divePull));

  final double regionMs, antMs, descentMs;

  double get totalMs => regionMs + antMs + descentMs;
  Duration get duration => Duration(milliseconds: totalMs.round());

  /// 全体の進み具合 t(0〜1)を、区切りごとの進み具合(それぞれ 0〜1)に分ける。
  ({double region, double ant, double descent}) at(double t) {
    final ms = t.clamp(0.0, 1.0) * totalMs;
    double part(double from, double length) =>
        length == 0 ? 1 : ((ms - from) / length).clamp(0.0, 1.0);
    return (
      region: part(0, regionMs),
      ant: part(regionMs, antMs),
      descent: part(regionMs + antMs, descentMs),
    );
  }
}

/// 降りていく途中の、ある瞬間のカメラ。
///
/// 地図を拡大するだけ(zoom)ではなく、カメラが地面へ近づいて(dolly)、前へ傾く(pitch)。
/// 真上から見た地図が、降りきったときには、進行方向を向いて地面に立った眺めになる。
class DiveCamera {
  DiveCamera._({
    required this.origin,
    required this.anchor,
    required this.scale,
    required this.pitch,
    required this.turn,
    required this.speed,
    required this.regionOut,
    required this.hud,
  });

  /// 動いていないときのカメラ。ふだんの地図と同じ絵になる。
  static final DiveCamera rest = DiveCamera._(
    origin: focus,
    anchor: focus,
    scale: 1,
    pitch: 0,
    turn: 0,
    speed: 0,
    regionOut: 1,
    hud: 1,
  );

  /// 時間割 [plan] の、進み具合 [t](0〜1)でのカメラ。
  ///
  /// [turn] は、降りきるまでに地図を回す量(ラジアン)。進行方向が画面の上を向くように回す。
  /// [from] は、区間・全体の段での現在地の位置。そこから、街路の段での位置(画面の中央)へ運ぶ。
  factory DiveCamera.at(
    DivePlan plan,
    double t, {
    double turn = 0,
    Offset from = focus,
  }) {
    if (t <= 0 && plan.regionMs == 0) return rest;
    final p = plan.at(t);
    final region = Motion.inOut.transform(p.region);
    final pull = Motion.antCurve.transform(p.ant);
    final down = Motion.dive.transform(p.descent);
    // 溜めで 2^-0.2(0.87 倍)まで引き、そこから降りきる倍率まで。対数でつなぐ。
    final pulled = math.pow(2, -Motion.divePull * pull).toDouble();
    final gain = Motion.diveScale * math.pow(2, Motion.divePull);
    final scale =
        // 区間・全体の段から来るときは、街路の段を引いた絵から始める。
        math.exp(math.log(Motion.diveRegionScale) * (region - 1)) *
        pulled *
        math.exp(math.log(gain) * down);
    // 傾きと向きは、降下の中ほどから効かせる(はじめは真上からの絵のまま、すっと沈む)。
    final lean = smoothstep(0.08, 1, down);
    // 速さ。曲線の傾きを数えて、いちばん速いところを 1 にする。
    double curve(double x) => Motion.dive.transform(x.clamp(0.0, 1.0));
    final slope = (curve(p.descent + 0.02) - curve(p.descent - 0.02)) / 0.04;
    return DiveCamera._(
      origin: focus,
      // 立つ位置は、降りるにつれて画面の下へ。降りきると、足もとは画面の下の縁あたり。
      anchor: Offset.lerp(
        Offset.lerp(from, focus, region),
        Motion.diveAnchor,
        lean,
      )!,
      scale: scale,
      pitch: Motion.divePitch * lean,
      turn: turn * smoothstep(0, 0.85, down),
      speed: p.descent >= 1 ? 0 : (slope / Motion.diveTopSlope).clamp(0.0, 1.0),
      regionOut: smoothstep(0.25, 0.9, region),
      // 札やボタンは、カメラが突き抜けていくように、外へ押し出す。
      hud: pulled * lerpDouble(1, Motion.diveHudScale, down)!,
    );
  }

  /// 地図の上の、寄る先(ふだんの地図での画面の座標)。現在地。
  final Offset origin;

  /// [origin] を画面のどこに置くか。
  final Offset anchor;

  /// 地面の倍率。
  final double scale;

  /// カメラの傾き(ラジアン)。0 で真下、大きいほど地平線の方を向く。
  final double pitch;

  /// 地図を回す量(ラジアン)。
  final double turn;

  /// 降りる速さ(0〜1)。流れるぼかしの強さに使う。
  final double speed;

  /// 区間・全体の段の絵を、どれだけ街路の段に替えたか(0〜1)。
  final double regionOut;

  /// 区間・全体の段の絵の倍率。街路の段に替わるまでに、[Motion.diveRegionScale] 倍になる。
  double get regionScale => scale * Motion.diveRegionScale;

  /// 札やボタンの倍率。
  final double hud;

  bool get atRest => scale == 1 && pitch == 0 && turn == 0;

  /// 地面の細部(車線、横断歩道)をどれだけ出すか(0〜1)。寄るほど出る。
  double get detail => smoothstep(2.2, 4.2, scale);

  /// 遠くのかすみ(0〜1)。傾くほど濃くなる。
  double get haze => smoothstep(0.12, 0.6, pitch);

  /// 地面を画面に写す変換。透視つき。
  ///
  /// 透視の中心は、足もと([anchor])に置く。そこから見て、奥(画面の上)ほど小さくなる。
  Matrix4 get ground => Matrix4.identity()
    ..translateByDouble(anchor.dx, anchor.dy, 0, 1)
    ..multiply(Matrix4.identity()..setEntry(3, 2, 1 / Motion.diveFocal))
    ..rotateX(-pitch)
    ..rotateZ(turn)
    ..scaleByDouble(scale, scale, 1, 1)
    ..translateByDouble(-origin.dx, -origin.dy, 0, 1);

  /// 地平線の高さ(画面の y)。傾いていないときは、画面のはるか上。
  double get horizonY => pitch < 0.01
      ? double.negativeInfinity
      : anchor.dy - Motion.diveFocal / math.tan(pitch);

  /// 地面の上の点が、画面のどこに写るか。
  Offset project(Offset p) => MatrixUtils.transformPoint(ground, p);

  /// 地面の上の点に立っているもの(旗、印)の倍率。奥ほど小さい。
  ///
  /// 立っているものは地面のように寝かせないので、地面とは違う動き方をする(parallax)。
  double sizeAt(Offset p) {
    final c = math.cos(turn), s = math.sin(turn);
    final d = (p - origin) * scale;
    final y = d.dx * s + d.dy * c; // 回したあとの、手前(+)と奥(-)
    final w = 1 - y * math.sin(pitch) / Motion.diveFocal;
    return w <= 0.05 ? 0 : (scale / w).clamp(0.0, Motion.diveStandMax);
  }

  /// 地面を描いてよい範囲(ふだんの地図の座標)。カメラの後ろへ回りこむ分を切る。
  Rect get groundClip {
    final reach = screen.height * 4 / scale;
    final behind = pitch < 0.01
        ? reach
        : math.min(reach, 0.7 * Motion.diveFocal / math.sin(pitch) / scale);
    // 回していても足りるよう、後ろ以外は広く取る。
    return Rect.fromLTRB(
      origin.dx - reach,
      origin.dy - reach * 3,
      origin.dx + reach,
      origin.dy + behind,
    );
  }
}
