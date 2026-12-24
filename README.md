# spawnwalk(スポーンウォーク)

現実で歩いたぶんだけ、世界のどこかから始まる 1 本の長い道を、宿場から宿場へ歩きつないでいく散歩アプリ。

普通の散歩アプリは自分が歩いた道を地図に表示する。spawnwalk は最初に一度だけ、世界中のどこかへランダムに飛ばされる。そこから少し先の名所が最初の宿場に決まり、着いたらその場所から次の宿場へ出発する。スポーンし直すことはなく、道は何か月もかけて街を抜け、国境を越えて伸びていく。

> 現在は設計と環境構築の段階で、機能はまだ実装されていない。
> 画面のモック: [docs/mock/](docs/mock/README.md)(画像と要点、ブラウザで動くソース)。`docs/mock/index.html?flow=1` をブラウザで開くと、初回起動のスポーンから、歩いて宿場に着き、次の宿場を選ぶまでを通しで見られる

このファイルが仕様の正本。段取りは [PROGRESS.md](PROGRESS.md)、設計を変えた経緯は [docs/decisions.md](docs/decisions.md) にある。

## コンセプト

- **スポーン**: 世界中の Street View がある屋外の地点から、ランダムに 1 か所が選ばれる。最初の 1 回だけ行う。
- **道**: スポーン地点から伸びる 1 本の道のり。leg をつないだもので、終点は決めていない。
- **leg**: 宿場から次の宿場までの 1 区間。経路は徒歩の最短の道のり。
- **宿場**: leg の終点になる名所。着いても旅は終わらず、そこが次の leg の始点になる。
- **次の宿場**: 宿場に着くと、候補が 2〜3 件出る。これまでの道へ戻る方角の候補は出さない。選ぶと、そこへ向けて出発する。
- **進み方**: 現実で歩いた歩数を距離に直し、そのぶんだけ道を進む。始めるボタンも止めるボタンもない。
- **地図**: 3 段の縮尺を切り替える。段ごとに出すものが違う。
  - 街路: 現在地を中央に置いた、寄せた表示。街路と沿道の場所が見える。
  - 区間: 前の宿場から次の宿場まで。間の街の名前と主な道が見える。
  - 全体: スポーン地点からの跡、通った宿場、越えた国境が 1 枚に入る。
- **沿道の場所**: 通り過ぎた公園・教会・店・カフェを、通った順に一覧で見られる。
- **Street View**: いまいる地点の風景を、アプリの中で見回せる。一覧で選んだ沿道の場所や通った宿場の風景も、同じように見られる。地図とは別の画面に出す。
- **実績**: 初めて入った街・地域・国を数える。歩いた国は、国旗と世界地図で見られる。進んだ距離に応じた XP と level もあり、プロフィールのいちばん上に出す。

## 約束

- 位置情報は使わない。現実のどこを歩いたかは、アプリも知らない。
- 端末から読むのは歩数だけ。サーバーに送るのは、現地(旅先)の座標だけ。
- アカウントは要らない。

## 仕組み

| 機能 | 方法 |
|---|---|
| スポーン地点の選定 | 球面一様サンプリングで候補点を引き、Street View metadata で屋外カバレッジを検証する |
| 街の名前と国 | 逆ジオコーディング(Nominatim)で、点を含む街か自治体と、国を求める。日本語名と英語名が足りなければ、Wikidata のラベルで補う |
| 次の宿場の候補 | 始点から一定の道のりの帯にある名所(OpenStreetMap の POI)を取り、これまでの道へ戻る方角のものを外し、方角の違う 2〜3 件を残す |
| 経路 | routing engine が返す、徒歩の最短の道のり。leg ごとに 1 本の折れ線として持つ |
| 移動距離 | 端末の歩数計から読んだ歩数を、距離に直す |
| 距離から位置への変換 | linear referencing(経路に沿った「始点から何 m」で位置を表す)。leg の中の距離と、スポーン地点からの通算の距離の両方を持つ |
| 地図の 3 段 | 縮尺ごとに、重ねて描くもの(沿道の場所、街の名前、宿場、国境)を切り替える。歩いた跡は縮尺に合わせて間引く |
| 沿道の場所 | 経路の線から一定の距離内にある POI を、種類を絞って取り出す |
| Street View | Maps Embed API の Street View モードを、アプリの中の WebView に埋め込む。サーバーは通さない |
| 国・地域 | 経路上の点を逆ジオコーディングし、ISO 3166-1(国)/ ISO 3166-2(地域)コードで蓄積する |
| 初めて入った街 | 未定(国・地域と違い、街の境界のデータが要る) |
| XP と level | 進んだ距離を XP に換算し、しきい値ごとに level を上げる |

## 構成

クライアントサーバー型。サーバーは外部 API の窓口に徹し、進捗の正本は端末に置く。leg を受け取ったあとは圏外でも進められ、サーバーはステートレスで済む。通信が要るのは、スポーンするときと、次の候補を取るとき。次の候補は、宿場を選んだ直後に、その先のぶんを先に取っておく。着いたときには手元にあるので、サーバーの応答が遅くても待たせず、圏外でも次の宿場を選べる。

```
┌──────────────────────────┐        ┌────────────────────────────┐
│ app (Flutter)            │        │ server (Go / AWS Lambda)   │
│                          │  HTTP  │                            │
│ ・歩数の読み取り         │ ─────▶ │ POST /spawn      最初の地点│──▶ Street View metadata
│ ・距離 → 位置の変換      │        │ POST /legs       次の宿場の│──▶ OpenStreetMap (POI)
│ ・道 / leg / 宿場 /      │        │                  候補と経路│──▶ routing engine
│   実績の保存             │        │ POST /pois       沿道の場所│──▶ OpenStreetMap (POI)
│ ・地図の描画             │        │ GET  /region     国・地域  │──▶ Natural Earth (同梱)
│ ・Street View (WebView)  │        │                            │
└──────────────────────────┘        └────────────────────────────┘
              │
              └── サーバーを通さずに直接 ───────────────────────────▶ Maps Embed API
```

### API

| エンドポイント | 役割 |
|---|---|
| `POST /spawn` | seed を受け取り、スポーン地点を返す |
| `POST /legs` | 始点(スポーン地点か、着いた宿場)と、これまでの道のあらましを受け取り、次の宿場の候補を経路つきで返す |
| `POST /pois` | 経路を受け取り、沿道の場所を返す |
| `GET /region` | 現地の座標を受け取り、ISO 3166-1 / 3166-2 コードを返す |
| `GET /healthz` | 死活確認 |

入出力の形は [api/main.tsp](api/main.tsp) に [TypeSpec](https://typespec.io/) で書いてある(MVP の `/spawn`・`/legs`・`/region`。`/pois` は沿道の場所を作るときに足す)。例は `api/examples/` の JSON。OpenAPI が要るときは、`api` で `make openapi` を実行すると `api/dist/openapi.yaml` に書き出される(コミットはしない)。

- **座標**: どこでも経度、緯度の順。1 点は `{"lon": ..., "lat": ...}`、折れ線は `[経度, 緯度]` の列(GeoJSON と同じ順)
- **名前**: 名所と街の名前は、日本語と英語の両方を `{"ja": ..., "en": ...}` で返す。どちらを出すかは、アプリが端末の言語で決める。その言葉の名前がないときは、サーバーが別の言葉の名前で埋める
- **街の名前**: その点を含む街か、街の外なら自治体の名前。読める名前(日本語の欄なら日本語か英語かラテン文字、英語の欄なら英語かラテン文字)がない欄には、上の区域(郡、州・県)の名前が入る
- **leg**: 宿場(名前、街、国コード、座標)、道のり(m)、始点から見た方角、経路の折れ線。折れ線は始点と宿場の座標にぴったりつながる
- **これまでの道のあらまし**: スポーン地点と通った宿場の座標を、通った順に並べたもの
- **エラー**: `{"error": "コード", "message": "説明"}`。4xx は送り直しても通らないもの、5xx はあとからやり直せるもの。候補が 1 件も出なかったときは 422 の `no_candidates`
- **Dart のクライアント**: 生成しない。型は両側で手で書き、`api/examples/` の同じ JSON を両方のテストが読んで、ずれを見つける

## まだ決めていないこと

- 次の宿場を自分で選ぶか、アプリが 1 つ決めるか(モックは「候補から選ぶ」)
- leg の長さの幅(モックは 15〜38 km)
- 島や海岸、経路が引けない国境で、道が続けられなくなったときの扱い
- 道に終点を置くかどうか
- 歩数を距離に直す方法(OS が出す歩行距離を使うか、歩数に歩幅を掛けるか)

## 技術スタック

| 層 | 採用 |
|---|---|
| クライアント | Flutter(iOS から始め、Android に展開する) |
| 歩数 | [health](https://pub.dev/packages/health)(iOS は HealthKit、Android は Health Connect) |
| 地図 | [maplibre_gl](https://pub.dev/packages/maplibre_gl) |
| 端末内の保存 | [drift](https://pub.dev/packages/drift)(SQLite) |
| サーバー | Go、AWS Lambda(コンテナイメージ、arm64、Function URL)。経路探索の Valhalla も同じ Lambda に入れる |
| 地理計算 | [paulmach/orb](https://github.com/paulmach/orb)、[paulmach/osm](https://github.com/paulmach/osm) |
| 経路探索 | [Valhalla](https://github.com/valhalla/valhalla)(自前。サーバーと同じ Lambda で動かし、tiles は非公開の S3 から読む) |
| キャッシュ | S3(経路と沿道の場所)、DynamoDB(スポーン候補) |

## 外部サービス

| 用途 | サービス | 料金 |
|---|---|---|
| スポーン検証 | Google Street View Static API の metadata | 無料(API キーの取得には課金を有効にした Cloud プロジェクトが必要) |
| Street View の表示 | Google Maps Embed API(Street View モード) | 無料・無制限(API キーと、課金を有効にした Cloud プロジェクトが必要) |
| 街の名前と国 | Nominatim の公開サーバー(逆ジオコーディング) | 無料(アプリ全体で 1 秒に 1 回まで。結果は自分の側で保存する) |
| 日本語名と英語名の補い | Wikidata の API | 無料 |
| 宿場の候補と沿道の場所 | Overpass API の公開インスタンス | 無料(1 日約 10,000 リクエスト・1 GB が目安) |
| 経路 | なし(自前の Valhalla。データは OpenStreetMap) | Lambda と、tiles の保存にかかるぶんだけ |
| 境界データ | Natural Earth | 無料、パブリックドメイン |

料金と条件は 2026-12 時点の各公式ページの記載による。Google の規約に従い、Street View の画像は保存せず、Google 以外の地図(MapLibre)と同じ画面には出さない。

## ディレクトリ

```
.
├── api/              サーバーとアプリの間の入出力(TypeSpec と例の JSON)
├── app/              Flutter アプリ
├── server/           Go の API サーバー
├── docs/             設計を変えた経緯、画面のモック(docs/mock/)
├── spike/            決める前に試した捨てコード(spike/routing/ は経路探索の候補の見比べ)
├── .github/          CI
└── PROGRESS.md       ロードマップ
```

## 開発環境

必要なもの:

- Go、golangci-lint、Flutter、Node.js(バージョンは `mise.toml` で決めている。[mise](https://mise.jdx.dev/) があれば `mise install` で揃う)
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

実機で動かすには Apple の署名チームが要る。チーム ID はリポジトリに入れず、環境変数 `FLUTTER_XCODE_DEVELOPMENT_TEAM` で渡す。`.env.example` を `.env` に写して値を入れると、mise が読み込んで `flutter` に渡す。シミュレータだけなら要らない。

Xcode の画面から直接ビルドするときは、この環境変数は届かない。Signing & Capabilities で Team を選ぶと `project.pbxproj` に ID が書き込まれるので、その行はコミットしない。

### まとめて確認

```sh
make check   # API の定義・サーバー・アプリの確認をまとめて(CI と同じ)
```

## ロードマップ

進み具合と細かい作業項目は [PROGRESS.md](PROGRESS.md) で管理している。

## データの出典

- 道路・場所のデータ: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors(ODbL)
- 境界データ: [Natural Earth](https://www.naturalearthdata.com/)(パブリックドメイン)
- 街の名前の補い: [Wikidata](https://www.wikidata.org/)(CC0)
- 風景の画像: Google Street View
