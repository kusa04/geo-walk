// モックの spike(lib/mock/)を、HTML のモックの画像と比べる。
//
// 基準の画像と書体が macOS のものなので、macOS でだけ走る。CI(Linux)では飛ばす。
// 描いた絵と差分は build/mock_golden/ に出る。
@TestOn('vm')
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spawnwalk/mock/fake_data.dart';
import 'package:spawnwalk/mock/journey.dart';
import 'package:spawnwalk/mock/main.dart';
import 'package:spawnwalk/mock/motion.dart';
import 'package:spawnwalk/mock/spawn/camera.dart';
import 'package:spawnwalk/mock/spawn/phase.dart';
import 'package:spawnwalk/mock/spawn/spawn_controller.dart';
import 'package:spawnwalk/mock/spawn/title_flag_atlas.dart';
import 'package:spawnwalk/mock/streetview/dive_camera.dart';
import 'package:spawnwalk/mock/tokens.dart';

import 'screen_compare.dart';

/// 基準の画像の置き場所(このファイルから見た相対)。
const String screens = '../../../docs/mock/screens';

Widget app(Journey journey, {SpawnController? spawn}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    fontFamily: mockSans,
    fontFamilyFallback: const [mockJp],
    extensions: const [MockTokens()],
  ),
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: shotKey,
        child: MockScreen(journey: journey, spawn: spawn),
      ),
    ),
  ),
);

var fonts = false;

/// モックと比べるテスト。端末の画面の大きさにし、影のぼかしを入れてから body を走らせる。
void mockTest(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, (tester) async {
    if (!fonts) return markTestSkipped('モックと同じ書体がない(macOS ではない)');
    useMockSurface(tester);
    // テストでは影のぼかしが既定で切られている。モックと比べるので入れ、終わったら戻す。
    debugDisableShadows = false;
    try {
      await body(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

void main() {
  setUpAll(() async {
    fonts = await loadMockFonts();
    goldenFileComparator = MockScreenComparator(
      Uri.file('${Directory.current.path}/test/mock/mock_golden_test.dart'),
      tolerance: 0.06,
    );
  });

  mockTest('スポーンした直後の画面が、モックの 00-spawned.png と合う', (tester) async {
    await tester.pumpWidget(app(Journey()));
    final image = await shoot(tester);
    await expectLater(image, matchesGoldenFile('$screens/00-spawned.png'));
  });

  mockTest('スポーンから着地までが流れ、着地後の画面がモックと合う', (tester) async {
    // 応答までの待ちは、テストでは 0.6 秒に縮める。飛行と着地後の間は、モックのまま。
    final spawn = SpawnController(
      SpawnSite(spawnPlace, firstLeg),
      responseMs: 600,
    );
    final journey = Journey();
    // 国旗の画像は、先に読んでおく(テストの時計は、画像の読み込みを待たない)。
    await tester.runAsync(TitleFlagAtlas.load);
    await tester.pumpWidget(app(journey, spawn: spawn));

    // 決めた時刻(起動からの ms)まで、1 フレーム(16ms)ずつ進める。
    Future<void> runUntil(double ms) async {
      // 出そろうと時計(ticker)が止まるので、そこで打ち切る。
      while (spawn.now < ms && spawn.phase.value is! DonePhase) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    // title sequence。ping と国旗 → wordmark → wipe。
    // 9 本の国旗が立ちきる手前(1380ms。wordmark はまだ出ない)を、モックの同じ時刻の画像と比べる。
    while (spawn.now + 16 <= 1380) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(
      Duration(microseconds: ((1380 - spawn.now) * 1000).round()),
    );
    expect(spawn.titleMs, closeTo(1380, 0.01));
    await saveFrame(tester, 'flow-1-title-flags');
    // ほとんどが白い画面なので、上限を 0.1% まで絞る(国旗を 1 本も描かないと 0.4% ほど違う)。
    final loose = goldenFileComparator;
    goldenFileComparator = MockScreenComparator(
      Uri.file('${Directory.current.path}/test/mock/mock_golden_test.dart'),
      tolerance: 0.001,
    );
    try {
      await expectLater(
        await shoot(tester),
        matchesGoldenFile('$screens/00a-title-flags.png'),
      );
    } finally {
      goldenFileComparator = loose;
    }
    await runUntil(2100);
    expect(spawn.phase.value, isA<TitlePhase>());
    await saveFrame(tester, 'flow-2-title-wordmark');
    await runUntil(2550);
    await saveFrame(tester, 'flow-3-title-wipe');

    // attract mode。「スポーンする」は、wipe のあと 1 拍おいて出る。
    await runUntil(2900);
    expect(spawn.phase.value, isA<AttractPhase>());
    expect(spawn.ctaVisible, isFalse);
    await runUntil(3800);
    expect(spawn.ctaVisible, isTrue);
    await saveFrame(tester, 'flow-4-attract');

    // 押すと待ちの相。応答が来たら飛ぶ。
    await tester.tap(find.text('スポーンする'));
    final pressed = spawn.now;
    await runUntil(pressed + 500);
    expect(spawn.phase.value, isA<WaitingPhase>());
    await saveFrame(tester, 'flow-5-wait');
    final takeoff = pressed + 620;
    await runUntil(takeoff);
    expect(spawn.phase.value, isA<FlyingPhase>());

    // 飛行。世界 → 区間 → 街路。
    await runUntil(takeoff + 1700);
    await saveFrame(tester, 'flow-6-fly-world');
    await runUntil(takeoff + 2750);
    await saveFrame(tester, 'flow-7-fly-leg');
    await runUntil(takeoff + 3900);
    await saveFrame(tester, 'flow-8-fly-street');

    // 着地。地名 → 上の札 → スポーン地点の札 → 道具 → タブバーの順に出る。
    final landing = takeoff + 4500 + 16;
    await runUntil(landing + 600);
    expect(spawn.phase.value, isA<LandedPhase>());
    await saveFrame(tester, 'flow-9-landed-name');
    await runUntil(landing + 1800);
    await saveFrame(tester, 'flow-10-landed-card');
    await runUntil(landing + 2600);
    expect(spawn.phase.value, isA<DonePhase>());
    await tester.pump(const Duration(milliseconds: 400));

    // 出そろった画面は、スポーンを飛ばして開いた 1 日目の画面と同じ。
    final image = await shoot(tester);
    await expectLater(image, matchesGoldenFile('$screens/00-spawned.png'));
  });

  mockTest('歩いて宿場に着き、次の宿場を選ぶと、道がそのまま続く', (tester) async {
    final journey = Journey();
    await tester.pumpWidget(app(journey));

    // スポーン地点の札を閉じると、宿場の方角と残りが出る。
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();
    // 上の札の「あと 21.0 km」と、画面の端の札の 2 つ。
    expect(find.text('21.0 km'), findsNWidgets(2));

    // 1 日ぶん歩く。
    journey.walk(2.1);
    await tester.pumpAndSettle();
    expect(find.text('今日の道 · 4 か所'), findsOneWidget);
    expect(find.text('この調子で約 9 日'), findsOneWidget);
    await saveFrame(tester, 'walk-1-day2');

    // 宿場まで歩くと、到着のモーダルが出る。
    journey.walk(999);
    await tester.pumpAndSettle();
    expect(find.text('ボーヒュース城塞に到着'), findsOneWidget);
    expect(find.text('1 つ目の宿場 · 通算 21 km · 11 日目'), findsOneWidget);
    await saveFrame(tester, 'walk-2-arrival');

    // 候補を選ぶと、区間の段で次の leg が始まる。スポーンはし直さない。
    await tester.tap(find.text('ショーン橋'));
    await tester.pumpAndSettle();
    expect(journey.zoom, MapZoom.leg);
    expect(journey.passed.single.leg.goal.name, 'ボーヒュース城塞');
    expect(find.text('次の宿場 · ステヌングスンド'), findsOneWidget);
    await saveFrame(tester, 'walk-3-next-leg');

    journey.setZoom(MapZoom.world);
    await tester.pumpAndSettle();
    await saveFrame(tester, 'walk-4-world');
  });

  mockTest('眼のボタンを押すと、地図が現在地へ寄り、円が開く', (tester) async {
    // Street View は別の画面(route)として開くので、アプリ全体を撮る。
    final whole = GlobalKey();
    Future<void> save(String name) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(whole),
      );
      final image = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: 2),
      ))!;
      final data = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      );
      File('build/mock_golden/$name.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
    }

    await tester.pumpWidget(RepaintBoundary(key: whole, child: app(Journey())));
    await tester.tap(find.bySemanticsLabel('Street View を開く'));
    await tester.pump();

    // 溜め(少し引く)→ 加速して降りる → 前へ傾く → 地面の手前で止まる。
    final total = DivePlan(fromRegion: false).totalMs;
    var now = 0;
    for (final ms in [140, 380, 560, 700, 820, total.floor()]) {
      await tester.pump(Duration(milliseconds: ms - now));
      now = ms;
      await save('dive-${ms.toString().padLeft(4, '0')}ms');
    }

    // 降りきると画面が替わる。風景が届くまでは、降りきった絵のまま。
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump();
    await tester.pump();
    await save('dive-held');
    await tester.pump(Motion.revealSettle);

    // 地図がかすみに溶け、そのあと風景が出る。
    await tester.pump(Motion.arriveMs * Motion.arriveFog);
    await save('dive-fog');
    await tester.pump(Motion.arriveMs);
    await tester.pump();
    await save('dive-open');
  });

  mockTest('区間の段で眼のボタンを押すと、街路の段を経由して降りる', (tester) async {
    final whole = GlobalKey();
    final journey = Journey()..walk(2.1);
    journey.setZoom(MapZoom.leg);
    await tester.pumpWidget(RepaintBoundary(key: whole, child: app(journey)));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Street View を開く'));
    await tester.pump();
    var now = 0;
    for (final ms in [200, 400, 560, 900]) {
      await tester.pump(Duration(milliseconds: ms - now));
      now = ms;
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(whole),
      );
      final image = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: 2),
      ))!;
      final data = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      );
      File(
        'build/mock_golden/dive-region-${ms.toString().padLeft(4, '0')}ms.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(Motion.revealSettle);
    await tester.pump(Motion.arriveMs * 1.2);
    await tester.pump();
  });
}
