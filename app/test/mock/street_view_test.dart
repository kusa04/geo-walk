import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spawnwalk/mock/fake_data.dart';
import 'package:spawnwalk/mock/journey.dart';
import 'package:spawnwalk/mock/main.dart';
import 'package:spawnwalk/mock/motion.dart';
import 'package:spawnwalk/mock/streetview/dive.dart';
import 'package:spawnwalk/mock/streetview/dive_camera.dart';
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

  group('ダイブの時間割', () {
    test('街路の段からは、溜めのあと降りる。長さは寄る量で決まる', () {
      final plan = DivePlan(fromRegion: false);
      expect(plan.regionMs, 0);
      expect(plan.antMs, Motion.diveAntMs);
      // 7 倍に、溜めで引いた分を足した量を、対数 1 あたり 380ms で降りる。
      expect(plan.descentMs, closeTo(792, 1));
      expect(plan.at(0).descent, 0);
      expect(plan.at(1).descent, 1);
    });

    test('区間・全体の段からは、街路の段まで寄る分だけ長い', () {
      final street = DivePlan(fromRegion: false);
      final region = DivePlan(fromRegion: true);
      expect(region.totalMs - street.totalMs, Motion.diveRegionMs);
      // 寄っている間は、まだ降りはじめない。
      final early = region.at(Motion.diveRegionMs / 2 / region.totalMs);
      expect(early.region, closeTo(0.5, 1e-9));
      expect(early.descent, 0);
    });
  });

  group('ダイブのカメラ', () {
    final plan = DivePlan(fromRegion: false);
    DiveCamera at(double ms) => DiveCamera.at(plan, ms / plan.totalMs);

    test('動いていないときは、ふだんの地図と同じ', () {
      expect(DiveCamera.at(plan, 0).atRest, isTrue);
    });

    test('押した直後は、少しだけ引く(anticipation)', () {
      final pulled = at(Motion.diveAntMs);
      expect(pulled.scale, closeTo(0.87, 0.005));
      expect(pulled.pitch, 0);
    });

    test('降りきると、7 倍に寄って 60 度傾き、足もとが画面の下に来る', () {
      final end = DiveCamera.at(plan, 1, turn: 0.3);
      expect(end.scale, closeTo(Motion.diveScale, 1e-9));
      expect(end.pitch, closeTo(Motion.divePitch, 1e-9));
      expect(end.turn, closeTo(0.3, 1e-9));
      expect(end.anchor, Motion.diveAnchor);
      // 現在地は、足もと(anchor)に写る。
      expect(end.project(end.origin).dy, closeTo(Motion.diveAnchor.dy, 1e-6));
      // 止まっているので、流れるぼかしはかからない。
      expect(end.speed, 0);
    });

    test('寄るにつれて大きくなり続け、途中がいちばん速い', () {
      var last = at(Motion.diveAntMs).scale;
      var top = 0.0;
      for (var ms = Motion.diveAntMs + 20; ms <= plan.totalMs; ms += 20) {
        final cam = at(ms);
        expect(cam.scale, greaterThanOrEqualTo(last));
        expect(cam.speed, inInclusiveRange(0, 1));
        top = top > cam.speed ? top : cam.speed;
        last = cam.scale;
      }
      expect(top, greaterThan(0.9));
    });

    test('奥の地面ほど小さく写り、地平線は画面の中に来る', () {
      final end = DiveCamera.at(plan, 1);
      final near = end.project(end.origin + const Offset(0, -10));
      final far = end.project(end.origin + const Offset(0, -200));
      // 190px ぶん奥へ行っても、画面の上では、真上から 7 倍で見たとき(1330px)より
      // ずっと少ししか進まない。
      expect(near.dy - far.dy, lessThan(190 * 7 * 0.6));
      expect(end.horizonY, inInclusiveRange(0, 844));
      expect(far.dy, greaterThan(end.horizonY));
    });

    test('立っているものは、地面ほどは大きくならない', () {
      final end = DiveCamera.at(plan, 1);
      expect(end.sizeAt(end.origin), lessThanOrEqualTo(Motion.diveStandMax));
      // 奥に立っているものほど小さい。
      expect(
        end.sizeAt(end.origin + const Offset(0, -300)),
        lessThan(end.sizeAt(end.origin + const Offset(0, -30))),
      );
    });

    test('寄ったら地面の細部が出る', () {
      expect(DiveCamera.rest.detail, 0);
      expect(DiveCamera.at(plan, 1).detail, 1);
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

  /// 街路の段から降りるのにかかる時間。
  final diveTime = DivePlan(fromRegion: false).duration;

  testWidgets('眼のボタンを押すと、カメラが降りてから、Street View が出る', (tester) async {
    await pumpMock(tester);
    await tester.tap(eye());

    // 降りている間は、まだ地図の画面。
    await tester.pump();
    await tester.pump(diveTime * 0.7);
    expect(find.byType(StreetViewScreen), findsNothing);

    // 降りきると画面が替わる。風景が届くまで、降りきった地図の絵をかぶせて待つ。
    await tester.pump(diveTime * 0.3 + const Duration(milliseconds: 40));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsOneWidget);
    final held = find.descendant(
      of: find.byType(DiveArrival),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is DiveScenePainter,
      ),
    );
    expect(held, findsOneWidget);
    await tester.pump(Motion.revealSettle);

    // 地図がかすみに溶けてから、風景が出る。地図の絵は、風景が見えはじめる前になくなる。
    await tester.pump(Motion.arriveMs * (Motion.arriveFog + 0.05));
    expect(held, findsNothing);
    await tester.pump(Motion.arriveMs);
    await tester.pump();
    // テストではキーを渡していないので、WebView の代わりに案内が出る。
    expect(find.textContaining('Maps Embed API のキーがありません'), findsOneWidget);

    // 閉じるときは、動かさずに地図へ戻る。
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsNothing);
  });

  testWidgets('風景を待っている間も、閉じて地図へ戻れる', (tester) async {
    await pumpMock(tester);
    await tester.tap(eye());
    await tester.pump();
    await tester.pump(diveTime + const Duration(milliseconds: 40));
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

  testWidgets('区間の段から押すと、街路の段を経由して降りるぶん、長くかかる', (tester) async {
    await pumpMock(tester);
    await tester.tap(find.text('区間'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(eye());
    await tester.pump();
    // 街路の段からなら降りきっている時刻でも、まだ地図の画面。
    await tester.pump(diveTime + const Duration(milliseconds: 40));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsNothing);
    await tester.pump(
      const Duration(milliseconds: Motion.diveRegionMs ~/ 1 + 40),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsOneWidget);
    await tester.pump(Motion.revealSettle);
    await tester.pump(Motion.arriveMs * 1.2);
    await tester.pump();
  });

  testWidgets('動きを減らす設定のときは、降りずにすぐ開く', (tester) async {
    await pumpMock(tester, reduced: true);
    await tester.tap(eye());
    await tester.pump();
    await tester.pump();
    expect(find.byType(StreetViewScreen), findsOneWidget);
    expect(find.byType(DiveArrival), findsNothing);
  });
}
