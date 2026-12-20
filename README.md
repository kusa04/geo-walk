# spawnwalk(スポーンウォーク)

現実で移動した距離のぶんだけ、世界のどこかの知らない街をゴールまで歩き進める散歩アプリ。

普通の散歩アプリは自分が歩いた道を地図に表示する。spawnwalk は世界中のどこかへランダムに飛ばされ、そこから少し先の名所がゴールに決まる。現実で動けば動くほど、行ったことのない街の道をゴールへ向かって進んでいく。

> 現在は設計と環境構築の段階で、機能はまだ実装されていない。
> 画面のモック: [docs/mock/](docs/mock/README.md)(画像と要点)。正本のアーティファクトは https://claude.ai/artifact/X875AxYMcEWHZVtkncovXb (作者のみ閲覧可)

このファイルが仕様の正本。段取りは [PROGRESS.md](PROGRESS.md)、設計を変えた経緯は [docs/decisions.md](docs/decisions.md) にある。

## コンセプト

- **journey**: スポーン地点から、道のり N km 先の名所までの旅。N は 10 / 50 / 100 / 1,500 から選ぶ。ゴールしたら次の journey を選ぶ。
- **スポーン**: 世界中の Street View がある屋外の地点から、ランダムに 1 か所が選ばれる。
- **session**: walk ボタンを押してから止めるまでの 1 回。その間に現実で移動した距離だけ、journey の道のりを進む。徒歩に限らず、自転車や電車での移動も対象にする。
- **地図**: 現在地を中央に置いた、寄せた表示。ボタンで道のり全体の表示に切り替えられる。
- **沿道の場所**: 通り過ぎた公園・教会・店・カフェを、通った順に一覧で見られる。
- **Street View**: いまいる地点の風景を、アプリの中で 1 枚見られる。
- **実績**: session を止めたときに、進んだ距離に応じて XP が加算され、level が上がる。歩いた国は、国旗と世界地図で見られる。

## 約束

- 位置情報は walk 中だけ使う。
- 現実の座標は端末の外に出さない。サーバーに送るのは、現地(旅先)の座標だけ。
- アカウントは要らない。

## 仕組み

| 機能 | 方法 |
|---|---|
| スポーン地点の選定 | 球面一様サンプリングで候補点を引き、Street View metadata で屋外カバレッジを検証する |
| ゴールの選定 | スポーン地点から直線で N km より少し手前の帯にある名所(OpenStreetMap の POI)を候補にし、道のりが N km に近いものを選ぶ |
| 経路 | routing engine が返す、徒歩の最短の道のり。1 本の折れ線として持つ |
| 移動距離 | walk 中に端末の位置情報から測る。座標そのものは保存せず、距離だけを使う |
| 距離から位置への変換 | linear referencing(経路に沿った「始点から何 m」で位置を表す) |
| 沿道の場所 | 経路の線から一定の距離内にある POI を、種類を絞って取り出す |
| Street View | Street View Static API の画像を、サーバー経由で取得して表示する |
| 国・地域 | 経路上の点を逆ジオコーディングし、ISO 3166-1(国)/ ISO 3166-2(地域)コードで蓄積する |
| XP と level | session で進んだ距離を XP に換算し、しきい値ごとに level を上げる |

## 構成

クライアントサーバー型。サーバーは外部 API の窓口に徹し、進捗の正本は端末に置く。journey を作ったあとは圏外でも進められ、サーバーはステートレスで済む。

```
┌──────────────────────────┐        ┌────────────────────────────┐
│ app (Flutter)            │        │ server (Go / AWS Lambda)   │
│                          │  HTTP  │                            │
│ ・walk 中の移動距離の計測│ ─────▶ │ POST /journey    旅を作る  │──▶ Street View metadata
│ ・距離 → 位置の変換      │        │                            │──▶ OpenStreetMap (POI)
│ ・journey / session /    │        │                            │──▶ routing engine
│   実績の保存             │        │ POST /pois       沿道の場所│──▶ OpenStreetMap (POI)
│ ・地図の描画             │        │ GET  /streetview 風景の画像│──▶ Street View Static API
│                          │        │ GET  /region     国・地域  │──▶ Natural Earth (同梱)
└──────────────────────────┘        └────────────────────────────┘
```

### API

| エンドポイント | 役割 |
|---|---|
| `POST /journey` | 長さ(km)と seed を受け取り、スポーン地点・ゴール・経路を返す |
| `POST /pois` | 経路を受け取り、沿道の場所を返す |
| `GET /streetview` | 現地の座標と向きを受け取り、Street View の画像を返す |
| `GET /region` | 現地の座標を受け取り、ISO 3166-1 / 3166-2 コードを返す |
| `GET /healthz` | 死活確認 |

入出力の細かい形は未定。PROGRESS.md の段 1 で OpenAPI として決める。

## 技術スタック

| 層 | 採用 |
|---|---|
| クライアント | Flutter(iOS から始め、Android に展開する) |
| 位置情報 | [geolocator](https://pub.dev/packages/geolocator)(未導入。雛形には以前の設計の `health` が入っている) |
| 地図 | [maplibre_gl](https://pub.dev/packages/maplibre_gl) |
| 端末内の保存 | [drift](https://pub.dev/packages/drift)(SQLite) |
| サーバー | Go、AWS Lambda(`provided.al2023`、arm64、Function URL) |
| 地理計算 | [paulmach/orb](https://github.com/paulmach/orb)、[paulmach/osm](https://github.com/paulmach/osm) |
| 経路探索 | 未定(自前の routing engine か、外部の経路 API か) |
| キャッシュ | S3(経路と沿道の場所)、DynamoDB(スポーン候補) |

## 外部サービス

| 用途 | サービス | 料金 |
|---|---|---|
| スポーン検証 | Google Street View Static API の metadata | 無料(API キーの取得には課金を有効にした Cloud プロジェクトが必要) |
| Street View の画像 | Google Street View Static API | $7 / 1,000 枚(月 10,000 枚まで無料) |
| ゴールと沿道の場所 | Overpass API の公開インスタンス | 無料(1 日約 10,000 リクエスト・1 GB が目安) |
| 経路 | 未定 | 未定 |
| 境界データ | Natural Earth | 無料、パブリックドメイン |

料金と条件は 2026-12 時点の各公式ページの記載による。Street View の画像を保存・再利用してよい範囲は、Google の規約をまだ確認していない。

## ディレクトリ

```
.
├── app/              Flutter アプリ
├── server/           Go の API サーバー
├── docs/             設計を変えた経緯、画面のモック(docs/mock/)
├── .github/          CI
└── PROGRESS.md       ロードマップ
```

## 開発環境

必要なもの:

- Go、golangci-lint、Flutter(バージョンは `mise.toml` で決めている。[mise](https://mise.jdx.dev/) があれば `mise install` で揃う)
- Xcode と CocoaPods(iOS ビルド用)

### サーバー

```sh
cd server
make run     # http://localhost:8080 で起動
make test    # テスト
make check   # 整形・vet・lint・テスト
make build   # Lambda 用の bootstrap を dist/ に出力
```

### アプリ

```sh
cd app
flutter pub get
flutter run
```

### まとめて確認

```sh
make check   # サーバーとアプリの確認をまとめて(CI と同じ)
```

## ロードマップ

進み具合と細かい作業項目は [PROGRESS.md](PROGRESS.md) で管理している。

## データの出典

- 道路・場所のデータ: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors(ODbL)
- 境界データ: [Natural Earth](https://www.naturalearthdata.com/)(パブリックドメイン)
- 風景の画像: Google Street View
