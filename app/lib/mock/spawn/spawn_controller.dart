import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../geo.dart';
import '../motion.dart';
import 'camera.dart';
import 'phase.dart';

/// 地図の上で瞬く点。title sequence の ping と、待ちの相で捨てた候補点。
class Blip {
  const Blip(this.x, this.y, this.born);

  /// Mercator の位置。
  final double x, y;

  /// 出た時刻(ms)。
  final double born;
}

/// title sequence で ping を打つ場所(経度, 緯度)。
///
/// モックは 42 か国の代表点から、画面に散るように選んで国旗も立てる。
/// spike では、wordmark の帯に重ならない 9 点を手で置き、国旗は立てない。
const List<LonLat> _titlePings = [
  (19.5, 52),
  (100, 62),
  (38, -2.5),
  (67, 48),
  (125, -25),
  (26, 63),
  (24, -29),
  (104, 47),
  (31.5, 49),
];

/// 初回起動の一連を進める。spawn.html の `frame()` と、相の切り替えに当たる。
///
/// 毎フレーム [tick] を呼ぶと、時刻から相・カメラ・点を決め直して知らせる。
/// 相が替わったときだけ知りたい側は [phase] を聞く。
class SpawnController extends ChangeNotifier {
  SpawnController(
    this.site, {
    this.responseMs = Motion.netNormal,
    bool skipTitle = false,
  }) {
    phase.value = skipTitle
        ? const AttractPhase(ctaAt: 0)
        : const TitlePhase(0);
  }

  final SpawnSite site;

  /// 「スポーンする」を押してから応答が来るまでの時間(作り物)。
  final double responseMs;

  final ValueNotifier<SpawnPhase> phase = ValueNotifier(const TitlePhase(0));

  /// 着地からの ms。着地の前は負の無限大、出そろったあとは正の無限大。
  /// 着地後に画面の部品を順に出す(staggered animation)ための時計。
  final ValueNotifier<double> landAge = ValueNotifier(double.negativeInfinity);

  /// いまの時刻(ms)。
  double now = 0;
  Cam cam = Cam.world(mercX(68));
  final List<Blip> blips = [];

  final math.Random _random = math.Random(4);
  int _pingsShown = 0;
  double _nextBlipAt = 0;

  /// title sequence の時刻。流れていないときは -1。
  double get titleMs => switch (phase.value) {
    TitlePhase(:final startedAt) => now - startedAt,
    _ => -1,
  };

  /// 飛行の時刻。場所が決まる前は null。着地したあとは、飛行の終わりの時刻。
  double? get flightMs => switch (phase.value) {
    FlyingPhase(:final startedAt) => now - startedAt,
    LandedPhase() || DonePhase() => Motion.flightEnd,
    _ => null,
  };

  FlightPlan? get plan => switch (phase.value) {
    FlyingPhase(:final plan) || LandedPhase(:final plan) => plan,
    _ => null,
  };

  bool get ctaVisible => switch (phase.value) {
    AttractPhase(:final ctaAt) => now >= ctaAt,
    _ => false,
  };

  bool get waiting => phase.value is WaitingPhase;

  /// 10 秒を超えて待っているか。文言を変える。
  bool get waitingLong => switch (phase.value) {
    WaitingPhase(:final startedAt) => now - startedAt > Motion.waitLong,
    _ => false,
  };

  /// 1 フレームぶん進める。elapsedMs は起動してからの ms。
  void tick(double elapsedMs) {
    final dt = math.min(50.0, elapsedMs - now);
    now = elapsedMs;
    switch (phase.value) {
      case TitlePhase(:final startedAt):
        final tt = now - startedAt;
        // ping。出た点は、白い覆いが消えたあとも同じ場所に残る。
        while (_pingsShown < _titlePings.length && tt >= _pingAt(_pingsShown)) {
          final (lon, lat) = _titlePings[_pingsShown++];
          blips.add(Blip(mercX(lon), mercY(lat), now));
        }
        if (tt >= Motion.ttEnd) {
          phase.value = AttractPhase(ctaAt: now + Motion.ctaBeat);
        }
      case AttractPhase():
        _drift(dt);
      case WaitingPhase(:final startedAt):
        _drift(dt);
        // 候補点を球面一様に引く。海の上か、風景のない場所として捨てられた点。
        if (now >= _nextBlipAt) {
          final lon = _random.nextDouble() * 360 - 180;
          final lat = math.asin(2 * _random.nextDouble() - 1) * 180 / math.pi;
          blips.add(Blip(mercX(lon), mercY(lat), now));
          _nextBlipAt = now + 260 + _random.nextDouble() * 200;
        }
        // 応答が来た。場所が決まり、飛びはじめる。
        if (now - startedAt > responseMs) {
          phase.value = FlyingPhase(now, FlightPlan(cam, site));
        }
      case FlyingPhase(:final startedAt, :final plan):
        final tf = now - startedAt;
        cam = plan.at(tf);
        if (tf >= Motion.flightEnd) {
          cam = plan.end;
          phase.value = LandedPhase(now, plan);
          landAge.value = 0;
        }
      case LandedPhase(:final landedAt):
        landAge.value = now - landedAt;
        if (landAge.value >= Motion.afterDone) {
          phase.value = const DonePhase();
          landAge.value = double.infinity;
        }
      case DonePhase():
        break;
    }
    notifyListeners();
  }

  /// 「スポーンする」が押された。ここで POST /spawn を送る想定。待ちの長さはここから数える。
  void press() {
    if (!ctaVisible) return;
    phase.value = WaitingPhase(now);
    _nextBlipAt = now + 300;
    notifyListeners();
  }

  /// 世界がゆっくり流れる。
  void _drift(double dt) {
    cam = cam.copyWith(x: (cam.x + Motion.drift * dt / 1000 / cam.w) % 1);
  }

  /// i 番目の ping を打つ時刻。間隔は、だんだん詰まっていく。
  double _pingAt(int i) {
    var t = Motion.ttPing;
    for (var k = 0; k < i; k++) {
      final u = k / (_titlePings.length - 2);
      t += Motion.ttGap0 + (Motion.ttGap1 - Motion.ttGap0) * u;
    }
    return t;
  }

  @override
  void dispose() {
    phase.dispose();
    landAge.dispose();
    super.dispose();
  }
}
