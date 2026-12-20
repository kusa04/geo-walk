import 'geo.dart';

/// 作り物のデータ。docs/mock/index.html と同じ値。
///
/// 通信も保存もしない。本物にするときは、ここを `POST /spawn` と `POST /legs` の
/// 応答に差し替える。

/// 名所や街。スポーン地点と宿場に使う。
class Place {
  const Place(this.name, this.town, this.country, this.ll);

  final String name;
  final String town;
  final String country;
  final LonLat ll;
}

enum PoiKind { cafe, park, shop, church, border }

/// 沿道の場所。
class Poi {
  const Poi(this.at, this.kind, this.name, this.side);

  /// leg の始点からの km。
  final double at;
  final PoiKind kind;
  final String name;

  /// 道のどちら側に印を置くか(-1 か 1。境の印は 0)。
  final int side;
}

/// 宿場から次の宿場までの 1 区間。
class Leg {
  const Leg({
    required this.goal,
    required this.km,
    required this.via,
    this.pois = const [],
    this.dir = '',
  });

  /// 終点の宿場。
  final Place goal;

  /// 道のり(km)。
  final double km;

  /// 途中で通る点。区間の段と全体の段の線に使う。
  final List<LonLat> via;
  final List<Poi> pois;

  /// 候補として出すときの方角。
  final String dir;
}

const Place spawnPlace = Place('ヨーテボリ', 'ヨーテボリ', 'スウェーデン', (11.97, 57.70));

/// 最初の leg。スポーン地点からボーヒュース城塞まで。
const Leg firstLeg = Leg(
  goal: Place('ボーヒュース城塞', 'クングエルヴ', 'スウェーデン', (11.98, 57.87)),
  km: 21,
  via: [(12.0, 57.80)],
  pois: [
    Poi(0.4, PoiKind.cafe, 'カフェ・ハーガ', -1),
    Poi(0.9, PoiKind.park, 'クングス公園', 1),
    Poi(1.3, PoiKind.border, 'ヒーシンゲンに入る', 0),
    Poi(1.7, PoiKind.church, 'バッカ教会', 1),
    Poi(2.0, PoiKind.shop, 'ブレッケの食料品店', -1),
  ],
);

/// 最初の宿場に着いたときに出す、次の宿場の候補。
const List<Leg> firstCandidates = [
  Leg(
    goal: Place('ショーン橋', 'ステヌングスンド', 'スウェーデン', (11.82, 58.07)),
    km: 28,
    via: [(11.9, 57.97)],
    dir: '北西',
  ),
  Leg(
    goal: Place('ストレム閘門', 'リッラ・エデット', 'スウェーデン', (12.12, 58.13)),
    km: 34,
    via: [(12.03, 57.95), (12.08, 58.05)],
    dir: '北',
  ),
  Leg(
    goal: Place('ハーランダ教会', 'スケップランダ', 'スウェーデン', (12.20, 57.99)),
    km: 22,
    via: [(12.08, 57.91)],
    dir: '北東',
  ),
];

/// 来た道の方角。候補に入れない。
const String firstBackDir = '南';

/// 1 km あたりの歩数と、1 日あたりの km(これまでの平均)。
const double stepsPerKm = 1312.5;
const double pacePerDay = 2.05;

// ---------- 区間の段と全体の段に描く地形。手で置いた大まかな形 ----------
// dart format off
const List<LonLat> terrainSea = [(9.0, 57.0), (11.95, 57.0), (11.92, 57.6), (11.86, 57.72), (11.72, 57.9), (11.79, 58.05), (11.62, 58.2), (11.45, 58.32), (11.28, 58.6), (11.16, 58.9), (11.1, 59.06), (10.97, 59.16), (10.78, 59.28), (10.62, 59.42), (10.6, 59.62), (10.72, 59.88), (10.52, 59.86), (10.44, 59.62), (10.5, 59.42), (10.4, 59.25), (10.22, 59.05), (9.0, 58.9)];
const List<LonLat> terrainLake = [(12.3, 58.38), (12.5, 58.42), (13.2, 58.5), (13.2, 59.3), (12.75, 59.3), (12.55, 59.05), (12.4, 58.75), (12.28, 58.5)];

/// 島と森は楕円。(経度, 緯度, 横の半径 km, 縦の半径 km)。
const List<(double, double, double, double)> terrainIslands = [(11.48, 58.17, 5, 8), (11.58, 58.0, 4.5, 5), (10.9, 59.07, 3, 3)];
const List<(double, double, double, double)> terrainForests = [(11.6, 58.75, 6, 9), (12.0, 58.6, 8, 7), (11.55, 59.3, 7, 10), (11.0, 59.5, 5, 8), (12.1, 58.0, 6, 8), (11.45, 59.19, 3, 2.5), (11.26, 59.3, 2.5, 3)];
const List<List<LonLat>> terrainRivers = [
  [(12.3, 58.38), (12.15, 58.15), (12.03, 57.95), (11.98, 57.80), (11.93, 57.69), (11.88, 57.66)],
  [(11.2, 59.75), (11.12, 59.5), (11.13, 59.33), (11.1, 59.28), (11.0, 59.24), (10.95, 59.19), (10.93, 59.15)],
];
const List<LonLat> terrainBorder = [(11.13, 59.0), (11.2, 59.08), (11.27, 59.10), (11.42, 59.07), (11.6, 58.92), (11.75, 59.1), (11.82, 59.4), (11.85, 59.65), (12.0, 59.88), (12.4, 60.1)];
const List<List<LonLat>> terrainRoads = [
  [(11.11, 59.28), (10.95, 59.33), (10.8, 59.38), (10.66, 59.43), (10.72, 59.6), (10.8, 59.75), (10.75, 59.91)],
  [(11.11, 59.28), (11.02, 59.25), (10.93, 59.22)],
  [(11.11, 59.28), (11.2, 59.36), (11.34, 59.43), (11.4, 59.6)],
  [(11.39, 59.12), (11.42, 59.28), (11.34, 59.43)],
  [(11.94, 58.35), (12.3, 58.38)],
  [(11.97, 57.70), (12.3, 57.72), (12.9, 57.72)],
  [(11.97, 57.70), (12.05, 57.5), (12.1, 57.0)],
  [(11.68, 58.47), (12.0, 58.6), (12.3, 58.7)],
  [(11.39, 59.12), (11.7, 59.15), (12.1, 59.3)],
  [(10.93, 59.22), (10.8, 59.3), (10.66, 59.43)],
];
// dart format on
