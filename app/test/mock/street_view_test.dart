import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spawnwalk/mock/fake_data.dart';
import 'package:spawnwalk/mock/journey.dart';
import 'package:spawnwalk/mock/main.dart';
import 'package:spawnwalk/mock/motion.dart';
import 'package:spawnwalk/mock/streetview/dive.dart';
import 'package:spawnwalk/mock/streetview/street_view_screen.dart';
import 'package:spawnwalk/mock/streetview/street_view_session.dart';

// Street View の繋ぎ込み。WebView そのものはテストでは動かないので、
// 開く地点の計算、iframe の URL、眼のボタンからの画面遷移だけを確かめる。
void main() {
  group('現在地の緯度経度', () {
    test('歩く前はスポーン地点にいて、最初の経由点の方を向く', () {
      final (at, heading) = Journey().hereOnEarth;
      expect(at, spawnPlace.ll);
      // ヨーテボリ (11.97, 57.70) から (12.0, 57.80) へ。ほぼ北で、少し東。
      expect(heading, closeTo(9, 1));
    });

    test('歩くと、いまの leg の線の上を進む', () {
      final j = Journey()..walk(firstLeg.km / 4);
      final ((lon, lat), _) = j.hereOnEarth;
      expect(lat, greaterThan(spawnPlace.ll.$2));
      expect(lat, lessThan(firstLeg.goal.ll.$2));
      expect(lon, inInclusiveRange(11.97, 12.0));
    });
  });

  test('iframe の URL は、緯度・経度の順で、屋外だけに絞る', () {
    final html = embedHtml((11.97, 57.70), 9.4, 'KEY');
    expect(html, contains('https://www.google.com/maps/embed/v1/streetview?'));
    expect(html, contains('location=57.7%2C11.97'));
    expect(html, contains('heading=9'));
    expect(html, contains('source=outdoor'));
    expect(html, contains('key=KEY'));
  });

  group('ダイブ', () {
    test('加速しながら 9 倍まで寄って 5px ぼける', () {
      expect(diveScaleAt(0), 1);
      expect(diveScaleAt(1), closeTo(Motion.diveScale, 1e-9));
      expect(diveBlurAt(1), Motion.diveBlur);
      // ease-in。半分の時刻では、まだ半分も寄っていない。
      expect(diveScaleAt(0.5), lessThan((1 + Motion.diveScale) / 2));
    });

    test('倍率は対数で動く。同じ時間に、同じ割合ずつ大きくなる', () {
      // 進み具合が同じだけ違う 2 組で、倍率の比が等しい。
      double at(double progress) {
        // 曲線の逆を引く代わりに、時刻を細かく刻んで探す。
        var t = 0.0;
        while (Motion.dive.transform(t) < progress) {
          t += 0.0005;
        }
        return diveScaleAt(t);
      }

      expect(at(0.5) / at(0.25), closeTo(at(0.75) / at(0.5), 0.05));
    });

    test('はじめから動き出す。前半で止まって見えない', () {
      // 手本の曲線では、時間の半分を過ぎても 1.2 倍に届かなかった。
      expect(diveScaleAt(0.5), greaterThan(1.3));
    });

    test('地図は後半で地面の色に溶けきり、待ちの幕と同じ絵になる', () {
      expect(diveGroundAt(0), 0);
      expect(diveGroundAt(0.3), 0);
      expect(diveGroundAt(1), 1);
    });
  });

  /// モックの画面を、スポーンを飛ばして出す。
  Future<void> pumpMock(WidgetTester tester, {bool reduced = false}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // テストの書体は幅が広く、上の札の文字がはみ出す。ここで見たいのは遷移なので、はみ出しは無視する。
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      onError?.call(details);
    };
    addTearDown(() => FlutterError.onError = onError);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(reduceMotion: reduced);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const MockApp(skipSpawn: true));
    await tester.pump(const Duration(seconds: 2));
  }

  Finder eye() => find.bySemanticsLabel('Street View を開く');

  testWidgets('眼のボタンを押すと、地図が寄ってから、円が開いて Street View が出る', (tester) async {
    await pumpMock(tester);
    await tester.tap(eye());

    // ダイブ(460ms)の間は、まだ地図の画面。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(StreetViewScreen), findsNothing);

    // 寄り終わると画面が替わる。風景が届くまで、幕は閉じたまま(読み終えてから 300ms)。
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsOneWidget);
    final veil = find.byWidgetPredicate(
      (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_VeilPainter',
    );
    expect(veil, findsOneWidget);
    await tester.pump(Motion.revealSettle);

    // 円が開く(640ms)。開ききると、幕はなくなる。
    await tester.pump(const Duration(milliseconds: 300));
    expect(veil, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(veil, findsNothing);
    // テストではキーを渡していないので、WebView の代わりに案内が出る。
    expect(find.textContaining('Maps Embed API のキーがありません'), findsOneWidget);

    // 閉じるときは、動かさずに地図へ戻る。
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsNothing);
  });

  testWidgets('風景を待っている間(幕が閉じている間)も、閉じて地図へ戻れる', (tester) async {
    await pumpMock(tester);
    await tester.tap(eye());
    await tester.pump();
    await tester.pump(Motion.diveMs + const Duration(milliseconds: 40));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsOneWidget);

    await tester.tap(find.byTooltip('閉じる'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsNothing);
    // 待ちの残りの時間を流しても、何も起きない。
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('動きを減らす設定のときは、寄らずにすぐ開く', (tester) async {
    await pumpMock(tester, reduced: true);
    await tester.tap(eye());
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_VeilPainter',
      ),
      findsNothing,
    );
  });
}
