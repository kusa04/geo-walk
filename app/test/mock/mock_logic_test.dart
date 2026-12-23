// モックの spike(lib/mock/)のうち、画面を描かずに確かめられる部分。書体が要らないので CI でも走る。
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:spawnwalk/mock/fake_data.dart';
import 'package:spawnwalk/mock/geo.dart';
import 'package:spawnwalk/mock/journey.dart';
import 'package:spawnwalk/mock/motion.dart';
import 'package:spawnwalk/mock/spawn/camera.dart';
import 'package:spawnwalk/mock/spawn/phase.dart';
import 'package:spawnwalk/mock/spawn/spawn_controller.dart';
import 'package:spawnwalk/mock/spawn/title_flags.dart';
import 'package:spawnwalk/mock/spawn/title_plan.dart';

void main() {
  group('モックの JavaScript と同じ値になる', () {
    // 期待値は、docs/mock/index.html の hash と spawn.html の rng を node で動かして出した。
    test('hash(公園の位置を決める)', () {
      expect(jsHash(0, 0), 0);
      expect(jsHash(1, 2), 3792824081);
      expect(jsHash(-3, 4), 3820535480);
      expect(jsHash(-7, -7), 377260156);
      expect(jsHash(26, -11), 2061753059);
      expect(jsHash(100, -100), 847061245);
    });

    test('rng(スポーン地点のまわりの森と道を決める)', () {
      final r = mulberry32(13);
      expect(r(), closeTo(0.5663226493634284, 1e-15));
      expect(r(), closeTo(0.36011716164648533, 1e-15));
      expect(r(), closeTo(0.0705908453091979, 1e-15));
    });
  });

  group('title sequence の ping', () {
    test('場所と順番が、spawn.html の planTitle() と同じになる', () {
      // 比べる相手は、docs/mock/export-flags.sh が spawn.html から書き出した値。
      final plan = planTitle(camX: mercX(68));
      expect(plan.camX, closeTo(jsTitleCamX, 1e-12));
      expect(plan.pings.map((p) => p.cc), jsTitlePlan.map((p) => p.$1));
      for (final (i, ping) in plan.pings.indexed) {
        expect(ping.at.dx, closeTo(jsTitlePlan[i].$2, 1e-6));
        expect(ping.at.dy, closeTo(jsTitlePlan[i].$3, 1e-6));
      }
    });

    test('9 個を、1 か国 1 本ずつ、間隔を詰めながら打つ', () {
      final pings = planTitle(camX: mercX(68)).pings;
      expect(pings, hasLength(Motion.ttN));
      expect(pings.map((p) => p.cc).toSet(), hasLength(Motion.ttN));
      expect(pings.first.t, Motion.ttPing);
      expect(pings[1].t - pings[0].t, Motion.ttGap0);
      expect(pings[8].t - pings[7].t, closeTo(Motion.ttGap1, 1e-9));
    });
  });

  group('旅の状態', () {
    test('歩くと進み、宿場に着くと止まる。次の宿場を選ぶと、道がそのまま続く', () {
      final j = Journey();
      expect(j.leftKm, 21);
      expect(j.day, 1);

      j.walk(2.1);
      expect(j.progress, closeTo(2.1, 1e-9));
      expect(j.todaySteps, 2756);
      expect(j.day, 2);
      expect(j.spawnCardOpen, isFalse);
      expect(j.todayPois.length, 4); // 境の印(ヒーシンゲンに入る)は数えない

      // leg の道のりを超えて歩いても、宿場で止まる。
      j.walk(999);
      expect(j.progress, 21);
      expect(j.arrived, isTrue);
      expect(j.day, 11);

      j.depart(firstCandidates.first);
      expect(j.arrived, isFalse);
      expect(j.passed.single.day, 11);
      expect(j.from.name, 'ボーヒュース城塞');
      expect(j.totalKm, 21);
      expect(j.zoom, MapZoom.leg);
    });
  });

  group('スポーンの一連', () {
    test('title → attract → 待ち → 飛行 → 着地 → 出そろう、の順に進む', () {
      final spawn = SpawnController(
        SpawnSite(spawnPlace, firstLeg),
        responseMs: 1000,
      );
      var now = 0.0;
      void runTo(double ms) {
        while (now < ms) {
          spawn.tick(now += 16);
        }
      }

      runTo(Motion.ttEnd - 20);
      expect(spawn.phase.value, isA<TitlePhase>());
      expect(spawn.blips.length, 9);

      // wipe が終わったら attract mode。「スポーンする」は 1 拍(400ms)おいて出る。
      runTo(Motion.ttEnd + 100);
      expect(spawn.phase.value, isA<AttractPhase>());
      expect(spawn.ctaVisible, isFalse);
      spawn.press(); // まだ出ていないので、押しても効かない
      expect(spawn.phase.value, isA<AttractPhase>());
      runTo(Motion.ttEnd + Motion.ctaBeat + 40);
      expect(spawn.ctaVisible, isTrue);

      // 押すまでは、いつまでも attract mode のまま。
      runTo(20000);
      expect(spawn.phase.value, isA<AttractPhase>());

      spawn.press();
      final pressed = now;
      runTo(pressed + 900);
      expect(spawn.phase.value, isA<WaitingPhase>());
      runTo(pressed + 1040);
      expect(spawn.phase.value, isA<FlyingPhase>());

      // 飛行は 4.5 秒。着地したカメラは、スポーン地点を画面の現在地の位置に置く。
      runTo(pressed + 1040 + Motion.flightEnd + 40);
      expect(spawn.phase.value, isA<LandedPhase>());
      final site = spawn.site, wrap = spawn.plan!.wrap;
      final me = spawn.cam.project(site.mx + wrap, site.my);
      expect((me - focus).distance, lessThan(1e-6));

      runTo(now + Motion.afterDone + 40);
      expect(spawn.phase.value, isA<DonePhase>());
      expect(spawn.landAge.value, double.infinity);
      spawn.dispose();
    });

    test('着地したときの街路は、マップの画面の街路の段と同じ位置に来る', () {
      final site = SpawnSite(spawnPlace, firstLeg), cam = site.streetCam;
      // 街路の段は、区画の「上」を 4 度だけ左に傾け、1 m を 0.56 px で描く。
      // 道のりの最初の角(540 m 先)が、どちらの描き方でも同じ画素に来ること。
      final corner = site.street(streetRoute[1]);
      final byCamera = cam.project(corner.dx, corner.dy);
      const tilt = -4 * math.pi / 180;
      final d = streetRoute[1] * streetPxPerM;
      final byStreetPainter =
          focus +
          Offset(
            d.dx * math.cos(tilt) - d.dy * math.sin(tilt),
            d.dx * math.sin(tilt) + d.dy * math.cos(tilt),
          );
      expect((byCamera - byStreetPainter).distance, lessThan(0.01));
    });
  });
}
