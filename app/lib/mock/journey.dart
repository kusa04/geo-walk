import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'fake_data.dart';
import 'geo.dart';

/// 地図の 3 段。
enum MapZoom { street, leg, world }

/// 通った宿場。
class PassedStation {
  const PassedStation(this.leg, this.day);

  final Leg leg;

  /// 着いた日。
  final int day;
}

/// 旅の状態。index.html の `S` と `derived()` に当たる。
///
/// スポーンした直後(1 日目、0 km)から始まる。歩数は読まないので、
/// 操作盤から [walk] を呼んで「歩いたこと」にする。
class Journey extends ChangeNotifier {
  List<PassedStation> passed = [];
  Leg leg = firstLeg;

  /// いまの leg を進んだ km。
  double progress = 0;

  /// きょう進んだ km。
  double today = 0;
  int day = 1;
  MapZoom zoom = MapZoom.street;

  /// スポーン地点の札が出ているか。
  bool spawnCardOpen = true;

  /// 宿場に着いて、次の宿場を選ぶモーダルが出ているか。
  bool arrived = false;

  /// 到着の画面は 1 回ぶんだけ作ってある。次の leg では着かない。
  bool _canArrive = true;

  // ---------- 状態から出す値 ----------

  /// 通算の km のうち、通り終えた leg の分。
  double get passedKm => passed.fold(0, (sum, p) => sum + p.leg.km);
  double get totalKm => passedKm + progress;
  double get leftKm => leg.km - progress;
  double get fraction => progress / leg.km;
  int get daysLeft => math.max(1, (leftKm / pacePerDay).round());
  int get todaySteps => (today * stepsPerKm).round();

  /// いまの leg の始点。
  Place get from => passed.isEmpty ? spawnPlace : passed.last.leg.goal;

  /// いまの leg の折れ線(km の平面)。
  List<Offset> get legLine => [
    kmPlane(from.ll),
    ...leg.via.map(kmPlane),
    kmPlane(leg.goal.ll),
  ];

  /// スポーン地点から、いまの leg の始点までの折れ線(km の平面)。
  List<Offset> get trail {
    final out = [kmPlane(spawnPlace.ll)];
    for (final p in passed) {
      out
        ..addAll(p.leg.via.map(kmPlane))
        ..add(kmPlane(p.leg.goal.ll));
    }
    return out;
  }

  /// 現在地(km の平面)。
  Offset get here => pointAt(legLine, fraction);

  /// 現在地の経度・緯度と、進んでいる向き(北を 0 とした度)。Street View を開くのに使う。
  (LonLat at, double heading) get hereOnEarth {
    final pts = [from.ll, ...leg.via, leg.goal.ll];
    final plane = legLine;
    var total = 0.0;
    for (var i = 1; i < plane.length; i++) {
      total += (plane[i] - plane[i - 1]).distance;
    }
    var left = fraction.clamp(0.0, 1.0) * total;
    var i = 1;
    for (; i < plane.length - 1; i++) {
      final d = (plane[i] - plane[i - 1]).distance;
      if (left <= d) break;
      left -= d;
    }
    final d = (plane[i] - plane[i - 1]).distance;
    final f = d == 0 ? 0.0 : (left / d).clamp(0.0, 1.0);
    final (lon0, lat0) = pts[i - 1];
    final (lon1, lat1) = pts[i];
    final east = (lon1 - lon0) * math.cos((lat0 + lat1) / 2 * math.pi / 180);
    final heading = (math.atan2(east, lat1 - lat0) * 180 / math.pi + 360) % 360;
    return ((lon0 + (lon1 - lon0) * f, lat0 + (lat1 - lat0) * f), heading);
  }

  /// きょう通った沿道の場所(境の印を除く)。
  List<Poi> get todayPois => leg.pois
      .where(
        (p) =>
            p.kind != PoiKind.border &&
            p.at <= progress + 1e-6 &&
            p.at >= progress - today - 1e-6,
      )
      .toList();

  // ---------- 操作 ----------

  /// km だけ歩いたことにする。
  void walk(double km) {
    if (arrived) return;
    final cap = _canArrive ? leg.km : leg.km - 0.1;
    final to = math.min(cap, progress + km), d = to - progress;
    if (d <= 0) return;
    progress = to;
    today += d;
    day += math.max(1, (d / pacePerDay).round());
    spawnCardOpen = false;
    if (progress >= leg.km) {
      arrived = true;
      zoom = MapZoom.street;
    }
    notifyListeners();
  }

  /// 宿場を出る。着いた宿場を「通った宿場」に足し、そこを始点に次の leg を始める。
  void depart(Leg next) {
    passed = [...passed, PassedStation(leg, day)];
    leg = next;
    progress = 0;
    today = 0;
    arrived = false;
    _canArrive = false;
    zoom = MapZoom.leg;
    notifyListeners();
  }

  void setZoom(MapZoom z) {
    zoom = z;
    notifyListeners();
  }

  void closeSpawnCard() {
    spawnCardOpen = false;
    notifyListeners();
  }
}
