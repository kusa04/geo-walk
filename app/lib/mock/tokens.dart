import 'dart:ui';

import 'package:flutter/material.dart';

/// ガラス調の design tokens。docs/mock/index.html の `.t-glass` と同じ値。
///
/// 色と寸法は widget に直書きせず、`MockTokens.of(context)` から引く。
@immutable
class MockTokens extends ThemeExtension<MockTokens> {
  const MockTokens();

  static MockTokens of(BuildContext context) =>
      Theme.of(context).extension<MockTokens>()!;

  // 地図
  Color get land => const Color(0xFFF2EFE7);
  Color get water => const Color(0xFFBCD8D4);
  Color get park => const Color(0xFFD5DFC1);
  Color get road => const Color(0xFFFFFFFF);

  /// 道のりの、まだ歩いていない部分。
  Color get rest => const Color(0xFF857F76);

  /// leg の始点の輪。
  Color get start => const Color(0xFF6E6A64);

  // 文字と差し色
  Color get ink => const Color(0xFF1B1916);
  Color get sec => const Color.fromRGBO(70, 64, 56, 0.84);
  Color get accent => const Color(0xFFE0492B);
  Color get accentInk => const Color(0xFFB5361B);
  Color get halo => const Color.fromRGBO(224, 73, 43, 0.2);
  Color get star => const Color(0xFFF5A623);

  // 面
  Color get surface => const Color(0xFFFFFFFF);
  Color get card => const Color.fromRGBO(255, 255, 255, 0.8);
  Color get glassLine => const Color.fromRGBO(255, 255, 255, 0.6);
  Color get trackBg => const Color.fromRGBO(120, 120, 128, 0.2);
  Color get groupBg => const Color.fromRGBO(120, 120, 128, 0.1);
  Color get mapOff => const Color.fromRGBO(60, 60, 67, 0.18);
  Color get rule => const Color.fromRGBO(60, 60, 67, 0.14);
  Color get scrim => const Color.fromRGBO(0, 0, 0, 0.32);

  // ボタンとナビ
  Color get pin => const Color(0xFF1B1916);
  Color get pinFg => const Color(0xFFFFFFFF);
  Color get navLine => const Color.fromRGBO(60, 60, 67, 0.12);
  Color get navOn => const Color(0xFFB5361B);
  Color get navOff => const Color(0xFF6E6A64);

  // 文字の大きさ
  double get fsS => 13;
  double get fsM => 17;
  double get fsL => 22;
  double get fsXl => 34;

  /// 札の影。CSS の `0 12px 40px rgba(60,50,30,0.18)`。
  BoxShadow get shadow => const BoxShadow(
    color: Color.fromRGBO(60, 50, 30, 0.18),
    offset: Offset(0, 12),
    blurRadius: 40,
  );

  /// モーダルの影。CSS の `0 24px 60px rgba(0,0,0,0.28)`。
  BoxShadow get modalShadow => const BoxShadow(
    color: Color.fromRGBO(0, 0, 0, 0.28),
    offset: Offset(0, 24),
    blurRadius: 60,
  );

  /// 札の裏のぼかし。CSS の `blur(24px) saturate(180%)`。
  ImageFilter get blur => ImageFilter.compose(
    outer: const ColorFilter.matrix(_saturate180),
    inner: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
  );

  /// 数字(`.d`)。太さ 600、字間 -0.02em。
  TextStyle display(double size) => TextStyle(
    fontSize: size,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.02 * size,
    height: 1,
    color: ink,
  );

  /// 補助の文字(`.sec`)。
  TextStyle get secondary => TextStyle(fontSize: fsS, color: sec);

  /// 地図の上にじかに置く文字の縁取り(`.hud` の text-shadow)。
  List<Shadow> get hudHalo => [
    Shadow(color: land, blurRadius: 3),
    for (final o in const [
      Offset(2, 0),
      Offset(-2, 0),
      Offset(0, 2),
      Offset(0, -2),
      Offset(1.5, 1.5),
      Offset(-1.5, 1.5),
      Offset(1.5, -1.5),
      Offset(-1.5, -1.5),
    ])
      Shadow(color: land, offset: o),
  ];

  // spike なので、テーマの切り替えは作らない。値は 1 組だけ。
  @override
  MockTokens copyWith() => this;

  @override
  MockTokens lerp(MockTokens? other, double t) => this;
}

// saturate(180%) の行列(CSS Filter Effects の式で s = 1.8)。
const List<double> _saturate180 = [
  1.6296, -0.5720, -0.0576, 0, 0, //
  -0.1704, 1.2280, -0.0576, 0, 0, //
  -0.1704, -0.5720, 1.7424, 0, 0, //
  0, 0, 0, 1, 0,
];
