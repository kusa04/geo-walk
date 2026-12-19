# geo-walk

現実で歩いた距離のぶんだけ、世界のどこかの知らない道を歩き進める散歩アプリ。

普通の散歩アプリは自分が歩いた道を地図に表示する。geo-walk は使い始めると世界中のどこかへランダムに飛ばされ、そこから歩き始める。現実で歩けば歩くほど、行ったことのない国の道が開拓されていく。

> 現在は設計と環境構築の段階で、機能はまだ実装されていない。

## コンセプト

- **入力は歩数だけ**: 位置情報は取得しない。アカウントも要らない。
- **スポーン**: 世界中の Street View がある屋外の地点から、ランダムに1か所が選ばれる。
- **歩行**: 歩いた距離を現地の道路網の上の移動に変換する。交差点では、まだ歩いていない道を優先して進む。
- **確認**: その日歩いた場所を Google Street View で開いて眺められる。
- **run**: 昨日の続きから歩いてもいいし、新しい場所に飛び直してもいい。
- **実績**: 歩いた道は地図上で霧が晴れるように表示され、訪れた国と地域が記録として貯まる。

## 仕組み

| 機能 | 方法 |
|---|---|
| スポーン地点の選定 | 球面一様サンプリングで候補点を引き、Street View metadata で屋外カバレッジを検証する |
| 道路網 | OpenStreetMap の歩行者ネットワークをグラフ(交差点がノード、道がエッジ)として持つ |
| 距離から位置への変換 | linear referencing(線に沿った「始点から何 m」で位置を表す) |
| 交差点での分岐 | 未踏エッジを優先する random walk。行き止まりでは引き返す |
| Street View での確認 | Maps URLs(`map_action=pano`)に進行方位を `heading` として渡して開く |
| 踏破の表示 | 踏破済みエッジを fog of war として地図に描く |
| 国・地域の実績 | 通過点を逆ジオコーディングし、ISO 3166-1(国)/ ISO 3166-2(地域)コードで蓄積する |

## 構成

クライアントサーバー型。サーバーは外部 API の窓口に徹し、歩行のロジックと進捗の正本は端末に置く。圏外でも歩けて、サーバーはステートレスで済む。

```
┌──────────────────────────┐        ┌───────────────────────────┐
│ app (Flutter)            │        │ server (Go / AWS Lambda)  │
│                          │  HTTP  │                           │
│ ・歩数の取得             │ ─────▶ │ POST /spawn   スポーン地点 │──▶ Street View metadata
│ ・距離 → 位置の変換      │        │ GET  /graph   道路グラフ   │──▶ Overpass API (OSM)
│ ・交差点の分岐           │        │ GET  /region  国・地域     │──▶ Natural Earth (同梱)
│ ・run / 踏破 / 実績の保存│        └───────────────────────────┘
│ ・地図の描画             │
└──────────────────────────┘
        │
        └──▶ Google Maps (Maps URLs で Street View を開く)
```

### API

| エンドポイント | 役割 |
|---|---|
| `POST /spawn` | seed を受け取り、検証済みのスポーン地点を返す |
| `GET /graph` | 地点と半径を受け取り、歩行者ネットワークを返す |
| `GET /region` | 座標を受け取り、ISO 3166-1 / 3166-2 コードを返す |
| `GET /healthz` | 死活確認 |

## 技術スタック

| 層 | 採用 |
|---|---|
| クライアント | Flutter(iOS から始め、Android に展開する) |
| 歩数 | [health](https://pub.dev/packages/health)(HealthKit / Health Connect) |
| 地図 | [maplibre_gl](https://pub.dev/packages/maplibre_gl) |
| 端末内の保存 | [drift](https://pub.dev/packages/drift)(SQLite) |
| サーバー | Go、AWS Lambda(`provided.al2023`、arm64、Function URL) |
| 地理計算 | [paulmach/orb](https://github.com/paulmach/orb)、[paulmach/osm](https://github.com/paulmach/osm) |
| キャッシュ | S3(道路グラフ)、DynamoDB(スポーン候補) |

## 外部サービス

| 用途 | サービス | 料金 |
|---|---|---|
| スポーン検証 | Google Street View Static API の metadata | 無料(API キーの取得には課金を有効にした Cloud プロジェクトが必要) |
| Street View の表示 | Google Maps URLs | 無料、キー不要 |
| 道路データ | Overpass API の公開インスタンス | 無料(1日約 10,000 リクエスト・1 GB が目安) |
| 境界データ | Natural Earth | 無料、パブリックドメイン |

料金と条件は 2026-12 時点の各公式ページの記載による。

## ディレクトリ

```
.
├── app/      Flutter アプリ
└── server/   Go の API サーバー
```

## 開発環境

必要なもの:

- Go 1.26 以上(古い Go でも toolchain が自動で取得される)
- Flutter 3.47 以上([mise](https://mise.jdx.dev/) を使う場合は `mise install` で揃う)
- Xcode と CocoaPods(iOS ビルド用)

### サーバー

```sh
cd server
make run     # http://localhost:8080 で起動
make test    # テスト
make build   # Lambda 用の bootstrap を dist/ に出力
```

### アプリ

```sh
cd app
flutter pub get
flutter run
```

## ロードマップ

- [ ] `/spawn`: サンプリングと Street View metadata による検証
- [ ] `/graph`: Overpass からの取得と歩行グラフへの変換
- [ ] `/region`: Natural Earth による国・地域の判定
- [ ] アプリ: 歩数の取得と距離への換算
- [ ] アプリ: グラフ上の歩行と踏破の保存
- [ ] アプリ: 地図と fog of war の描画
- [ ] アプリ: Street View への遷移
- [ ] アプリ: 国・地域の実績
- [ ] AWS へのデプロイ

## データの出典

- 道路データ: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors(ODbL)
- 境界データ: [Natural Earth](https://www.naturalearthdata.com/)(パブリックドメイン)
