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
| 街の名前と国 | 逆ジオコーディング(自前の Nominatim)で、点を含む街か自治体と、国を求める。日本語名と英語名が足りなければ、Wikidata のラベルで補う |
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
| 街の名前と国 | なし(自前の Nominatim。データは OpenStreetMap) | Lambda と、データの保存にかかるぶんだけ |
| 日本語名と英語名の補い | Wikidata の API | 無料 |
| 宿場の候補と沿道の場所 | Overpass API の公開インスタンス | 無料(1 日約 10,000 リクエスト・1 GB が目安) |
| 経路 | なし(自前の Valhalla。データは OpenStreetMap) | Lambda と、tiles の保存にかかるぶんだけ |
| 境界データ | Natural Earth | 無料、パブリックドメイン |

料金と条件は 2026-12 時点の各公式ページの記載による。Google の規約に従い、Street View の画像は保存せず、Google 以外の地図(MapLibre)と同じ画面には出さない。

## 地図まわりの道具とデータ

名前が多いので、何が何で、どこで使うかをまとめる。段は [PROGRESS.md](PROGRESS.md) の見出しの番号。

### 全体の関係

まず、データがどこから来て、どの道具になるか。矢印は「これを材料にして作る」の向き。

```mermaid
flowchart LR
  OSM["OpenStreetMap<br>(地図のデータベース)"]
  PLANET["planet<br>(全体を書き出したファイル)"]
  TILES["Valhalla の tiles<br>(道のつながりだけ。S3 に置く)"]
  VALHALLA["Valhalla<br>(経路探索)"]
  NOMOWN["自前の Nominatim<br>(逆ジオコーディング。SQLite のファイルを Lambda に入れる)"]
  OVERPASS["Overpass の公開サーバー<br>(条件で検索)"]
  WIKIDATA["Wikidata<br>(街の ID と、言語ごとの呼び名)"]

  OSM -->|書き出す| PLANET
  PLANET -->|道だけ取り出す| TILES
  TILES -->|読む| VALHALLA
  OSM -->|運営者が取り込む| OVERPASS
  PLANET -->|行政区域と街だけ取り込む| NOMOWN
  OSM -.-|"街に付いた ID でつながる"| WIKIDATA
```

- planet から自分で作るのは、Valhalla の tiles と、自前の Nominatim のデータの 2 つ。どちらも段 14 で、同じ機械で作る
- 公開サーバーの Overpass は、運営者が OpenStreetMap を取り込んで動かしている。こちらは呼ぶだけ
- Wikidata は OpenStreetMap とは別のデータベース。OpenStreetMap の街に Wikidata の ID が書かれているので、その ID で呼び名を引ける

次に、アプリとサーバーが動いているときに、どこが何を呼ぶか。矢印は「問い合わせる」の向き。

```mermaid
flowchart LR
  subgraph APP["アプリ"]
    MAP["地図<br>(MapLibre)"]
    WEBVIEW["Street View の画面<br>(WebView)"]
  end

  subgraph LAMBDA["サーバー(1 つの Lambda)"]
    SPAWN["POST /spawn"]
    LEGS["POST /legs"]
    POIS["POST /pois"]
    REGION["GET /region"]
    VALHALLA["Valhalla"]
    NOMINATIM["Nominatim<br>(SQLite のファイルを同梱)"]
    NE["Natural Earth<br>(同梱)"]
  end

  SVMETA["Street View の metadata<br>(Google)"]
  WIKIDATA["Wikidata の API"]
  OVERPASS["Overpass"]
  S3["S3<br>(Valhalla の tiles)"]
  EMBED["Maps Embed API<br>(Google)"]
  TILESRV["地図タイルの配信元<br>(未定)"]

  SPAWN -->|"1. 海の点を捨てる"| NE
  SPAWN -->|"2. 画像があるか"| SVMETA
  SPAWN -->|"3. どの街、どの国か"| NOMINATIM
  SPAWN -->|"4. 日本語名と英語名"| WIKIDATA
  LEGS -->|"近くの名所"| OVERPASS
  LEGS -->|"経路と道のり"| VALHALLA
  LEGS -->|"宿場の街と国"| NOMINATIM
  LEGS -->|"日本語名と英語名"| WIKIDATA
  POIS -->|"沿道の場所"| OVERPASS
  REGION -->|"国と地域"| NE
  VALHALLA -->|"要る tile だけ読む"| S3
  MAP -->|"地図の絵"| TILESRV
  WEBVIEW -->|"風景"| EMBED
```

- `/spawn` は、上から順に 4 つを呼ぶ。海の点は外部を呼ぶ前に捨てるので、Google に聞くのは陸の点だけ。街と国は Lambda の中の Nominatim が答え、外に聞くのは Google と Wikidata だけ
- `/legs` は、Overpass で名所の候補を集め、Valhalla で候補までの経路を引き、残った宿場の街の名前を Nominatim と Wikidata で埋める
- `/region` は外部を呼ばない。同梱した Natural Earth だけで答える
- Google を呼ぶのは 2 か所だけ。サーバーからは metadata(画像があるかの確認)、アプリからは Maps Embed API(風景の表示)。風景はサーバーを通らない
- 地図(MapLibre)と Street View は、別の画面に出す。Google の規約が、Street View を Google 以外の地図と一緒に出すことを禁じているため

### 元になるデータ

| 名前 | 何か | ここでの使い道 |
|---|---|---|
| OpenStreetMap | 世界中の人が編集している地図のデータベース。道、建物、街、名前が入っている。ライセンスは ODbL | 下の道具のほとんどが、これを加工したもの |
| planet | OpenStreetMap の全体を 1 つのファイルに書き出したもの(96.5 GB)。ただのファイルで、問い合わせには答えない | Valhalla の tiles と、自前の Nominatim のデータを作る材料(段 14) |
| Natural Earth | 国、州・県、陸地の形を、粗い縮尺でまとめたデータ。パブリックドメインで、小さいのでサーバーに同梱できる | 海の点を捨てる判定(段 3)、`GET /region`(段 5)、歩いた国を塗る世界地図(段 11) |
| Wikidata | Wikipedia の姉妹プロジェクトの、事物のデータベース。街ごとに ID があり、言語ごとの呼び名(ラベル)を持つ。CC0 | 街の日本語名と英語名を補う(段 3・4) |

OpenStreetMap の街には Wikidata の ID が付いていることが多く(`town` で 79%)、この ID で 2 つのデータをつなぐ。

### 使う道具

| 名前 | 何をするものか | 元のデータ | どこで動かすか | 使う段 |
|---|---|---|---|---|
| Valhalla | 経路探索。始点と終点を渡すと、徒歩の経路の折れ線と道のりを返す | planet から作った tiles(道のつながりだけを取り出したもの) | 自前。Go のサーバーと同じ Lambda に入れ、tiles は非公開の S3 から読む | 4 |
| Nominatim | 逆ジオコーディング。座標を渡すと、その点を含む街・自治体・国を返す | planet から作った SQLite のファイル(行政区域と街だけ。8.0 GB) | 自前。Go のサーバーと同じ Lambda に入れる | 3・4 |
| Wikidata の API | ID を渡すと、日本語と英語のラベルを返す | Wikidata | 公開の API | 3・4 |
| Overpass API | OpenStreetMap を条件で検索する。「この点から 20〜30 km の帯にある名所」のような問い合わせに答える | OpenStreetMap | 公開サーバー(1 日約 10,000 リクエストが目安) | 4・12 |
| Street View Static API の metadata | 座標を渡すと、近くに Street View の画像があるかと、その画像の座標を返す。画像は返さない | Google | Google の API(無料) | 3 |
| Maps Embed API | Street View を、見回せる形でアプリの WebView に埋め込む | Google | Google の API(無料)。サーバーは通さない | 13 |
| MapLibre | アプリの中で地図を描く部品。地図の絵のもと(地図タイル)は別に要り、配信元は未定(段 9) | 地図タイル | アプリの中 | 9 |

Valhalla・Nominatim・Overpass は、どれも OpenStreetMap を、用途に合わせて作り直したもの。経路は Valhalla、「ここはどこか」は Nominatim、「近くに何があるか」は Overpass と、答えられる問いが違う。Valhalla の tiles には街の名前が入っていないので、tiles から街の名前は引けない。

自前の Nominatim は、planet を行政区域と街だけ取り込み、SQLite のファイルに書き出して、Valhalla と同じ Lambda に入れる。全世界のファイルは 8.0 GB で、Lambda のイメージの上限(10 GB)に入る。実際の Lambda では、起動が 0.9〜1.7 秒、まだ読まれていない地域を初めて引くと数秒かかった(段 14)。スポーン地点は乱数で決まり、どの呼び出しも初めての地域を引くと考えるので、この待ち時間は、アプリの起動の演出とローディングで受け止める(経緯は [docs/decisions.md](docs/decisions.md) の項目 17)。

### 採らなかったもの

経路探索(経緯は [docs/decisions.md](docs/decisions.md) の項目 15・16)。経路は端末に何か月も保存するので、長期の保存を規約が認めないものは使えない。

| 名前 | 採らなかった理由 |
|---|---|
| Google Routes API | 保存できるのは緯度と経度だけで、30 日まで。Google 以外の地図と一緒に使うことも禁じている |
| Mapbox Directions API | 規約が、結果の保存を禁じている |
| Stadia Maps | サーバー側の保存を禁じ、端末側も 7 日まで。無料プランは非商用のみ |
| GraphHopper Directions API | 認めるのは端末側の一時的な保存だけ。無料プランは非商用のみ |
| Amazon Location Service | 規約が保存を禁じている。例外は 30 日まで |
| TomTom | 規約の本文を読めず、確かめられなかった |
| openrouteservice | 保存はできるが、1 日 2,000 回までで有料のプランがない。足りなくなっても増やせない。結果のライセンス(CC BY-SA 4.0)を引き継ぐ必要もある |
| Geoapify | 「保存できる」と書いているのは製品ページだけで、規約の本文にない。無料プランの商用利用も、ページによって書き方が食い違う |

街の名前と国(2026-12-24 に調べた)。

| 名前 | 何か | 採らなかった理由 |
|---|---|---|
| Nominatim の公開サーバー | 運営者が動かしている Nominatim。無料 | アプリ全体で 1 秒に 1 回までで、利用者が増えると待ちが積み上がる。結果を自分の側で保存する決まりもある。自前の Nominatim が Lambda に入ると分かったので、はじめから自前にした(2026-12-25) |
| Overpass で、いちばん近い街の点を採る | OpenStreetMap の `place=city` などの点から、近いものを選ぶ | 境界を見ないので、国境の近くで隣の国の街を返す。ハパランダの 1 地点では、ハパランダまで 0.5 km、国境の向こうのトルニオまで 0.7 km だった |
| Overpass の `is_in` | 点を含む行政区域を全部返す | どの階層が街にあたるかが国ごとに違い、その対応を自分で持つことになる。試した 5 回のうち 2 回は、サーバーが断った |
| Overture Maps の divisions | 行政区域と街の形を配るデータ。元は OpenStreetMap | 自分で点の内外を判定することになり、国ごとの階層の違いも自分で持つ。自前の Nominatim が Lambda で成り立たなくなったときの、代わりの案として残している |
| GeoNames | 地名の辞典(人口 500 人以上の街など、約 23.8 万件) | 点だけで境界がない。日本語名があるのは 7.9% |
| Natural Earth の都市データ | 主な都市 7,342 件。日本語名と英語名が全件にある | 都市が少なく、「いまいる街」ではなく「最寄りの大きな都市」しか答えられない |
| Natural Earth の国の形から国コードを取る | — | 境界が粗く、国境の近くで、Nominatim が返す街と国が食い違う恐れがある。街と同じ応答から取ることにした(`GET /region` では使う) |
| Google Geocoding API | Google の逆ジオコーディング | Google の規約が、Google 以外の地図(MapLibre)と一緒に使うことを禁じている |
| Mapbox Geocoding API | Mapbox の逆ジオコーディング | 結果をずっと保存できる使い方(permanent)は 1,000 回 5 ドルで、無料枠がない。日本語名がどのくらい出るかと、Mapbox 以外の地図に出してよいかを確かめていない |
| LocationIQ | Nominatim と同じ API を出している会社 | 無料プランでは、結果を保存できるのが 48 時間まで |
| 常に動くサーバーに置く、自前の Nominatim | PostgreSQL の上で動く、ふつうの形 | 常に動くサーバーを持たない方針に合わない。SQLite に書き出す形が成り立たなかったときの、代わりの案として残している |
| 機械翻訳、機械的なローマ字 | 日本語名や英語名がない街の名前を、機械で作る | 地名は翻訳ではなく音の写しになる。アラビア文字とタイ文字は、機械的なローマ字が英語名とほぼ合わなかった。読める名前がない欄は、上の区域(郡、州・県)の名前に上げることにした |

Street View(経緯は docs/decisions.md の項目 4・14)。

| 名前 | 採らなかった理由 |
|---|---|
| Street View Static API の画像 | 静止画 1 枚で、見回せない。画像 1 枚ごとに費用がかかる。metadata(無料)だけは、スポーンの検証に使う |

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
