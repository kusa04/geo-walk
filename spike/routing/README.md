# 経路探索の候補を見比べる spike

PROGRESS の段 2「経路探索の置き場所を決める」のための捨てコード。同じ始点と終点の組(OD pair)を、候補ごとに「徒歩・距離だけ」で引き、線と数値を 1 枚のページで並べて見る。

2026-12-23 に、自前の Valhalla に決めた(項目 16)。外部の 2 つは、回数の上限やライセンス、規約のあいまいさを理由に外した。呼んで比べるところまではしていない。

本体のサーバー(`server/`)とは別の Go モジュールで、CI と直下の `make check` の対象には入れていない(確かめるときは、ここで `make check`)。決めたら消してよい。分かったことは [docs/decisions.md](../../docs/decisions.md) の項目 15 に書いてある。

## 候補

経路を、サーバーと端末に期限なしで保存してよいものだけを残した。外したものと理由は [candidates.json](candidates.json)。

| 候補 | 種類 | 結果 |
|---|---|---|
| Valhalla | 自前 | 採用。手元の Docker と、実際の Lambda で経路が引けた |
| openrouteservice | 外部 API | 外した。1 日 2,000 回が上限で、有料のプランがない。結果が CC BY-SA 4.0。呼んでいない |
| Geoapify | 外部 API | 外した。保存と商用利用の条件が、規約からははっきりしない。呼んでいない |

外部の 2 つは、応答を読む部分(`ors.go`、`geoapify.go`)を各 API の文書をもとに書いただけで、実際の応答では試していない。はじめて録るときに、読み違いが出るかもしれない。

## 動かし方

Docker、Go、Python 3 が要る。

```sh
cd spike/routing
make data    # Geofabrik の extract を取る(エストニア、ラトビア、四国。合計 約 360 MB)
make tiles   # Valhalla の tiles を作る(約 1 分、約 530 MB)。時間と大きさを results/tiles.json に書く
make up      # Valhalla を http://localhost:8002 で起動する
make run     # 全部の組を全部の候補に流し、results/results.json に書く
make ui      # http://localhost:8765/web/ を開く
make down    # Valhalla を止める
```

外部 API を足すときは、リポジトリの直下の `.env` に `ORS_API_KEY` と `GEOAPIFY_API_KEY` を入れて(書き方は `.env.example`)、`make run` をやり直す。応答は `cassettes/` に録られ、次からは録ったものを再生するので、キーも通信も要らない。キーは cassette に残さない。録り直すときは、その cassette のファイルを消す。

## 比べ方

- **入力**: [pairs.json](pairs.json) の 11 組。直線距離が leg の幅(15〜38 km)に入るもの。街なか、道から離れた点、島、フェリーが要る組、国境をまたぐ組、extract の端をまたぐ組を混ぜてある。
- **揃えたこと**: どの候補も、徒歩で、距離だけを見る設定にした(Valhalla は `shortest: true`、openrouteservice は `preference: "shortest"`、Geoapify は `type=short`)。道から離れた点の扱いは、各候補の既定のままにして、違いを見る。
- **形**: どの応答も、API の leg と同じ `path`(`[経度, 緯度]` の列)と `distance_m` に直す。Valhalla の polyline は 6 桁で読む。折れ線を測り直した長さが道のりと 5% 以上ずれたら、ページに警告を出す。
- **測ったこと**: 道のり、circuity(道のり ÷ 直線距離)、snap で動いた距離(渡した点から線の端まで)、フェリーの区間の長さ、失敗とその理由、応答時間。
- **応答時間**: Valhalla は手元で 3 回呼んだ中央値。外部 API は録ったときの 1 回で、手元の回線の遅さを含む。並べて比べる数字ではない。

## ファイル

| ファイル | 中身 |
|---|---|
| `pairs.json`・`pairs-kanto.json`・`pairs-world.json` | 始点と終点の組(四国とエストニア、東京、世界の街) |
| `candidates.json` | 規約で残した候補と外した候補、その出典 |
| `main.go` | 組を流し、数値を出して、結果を書く |
| `valhalla.go`・`ors.go`・`geoapify.go` | 候補ごとの adapter |
| `cassette.go` | 外部 API の応答を録って再生する(go-vcr) |
| `scripts/build-tiles.sh` | tiles を作り、時間と大きさを記録する |
| `scripts/world-*.sh` | 全世界の tiles を EC2 で作り、S3 に置く |
| `web/index.html` | 見比べるページ(MapLibre。背景の地図は OpenFreeMap) |
| `results/` | `make run` と `make tiles` の出力 |
| `data/` | extract と tiles(コミットしない) |

## Lambda で動くかの下調べ

決めたあとに足した。Valhalla を Lambda で動かす形を、手元でまねて測る。

```sh
docker build -t spawnwalk-valhalla-lambda lambda      # Valhalla + Lambda Web Adapter のイメージ
mkdir -p data/rie && curl -fsL -o data/rie/aws-lambda-rie \
  https://github.com/aws/aws-lambda-runtime-interface-emulator/releases/latest/download/aws-lambda-rie-arm64 \
  && chmod +x data/rie/aws-lambda-rie                 # 手元で Lambda をまねる道具(arm64)
scripts/tile-fetch-test.py                            # tiles を HTTP で読むと、経路 1 本が何枚・何 MB を取るか
scripts/lambda-local-test.py                          # Lambda をまねた環境で、起動・1 本目・2 本目・メモリ
scripts/lambda-local-test.py data/kanto/tiles pairs-kanto.json 2048   # 東京の組(関東の tiles を data/kanto/ に作ってから)
```

実際の AWS で測るときは、認証情報を設定したうえで次を実行する。Lambda・ECR・非公開の S3 バケット・IAM ロールを作り、最後に全部消す。インターネットから呼べる口は作らない。

```sh
scripts/aws-up.sh                                              # 作る(イメージと tiles を置く)
scripts/lambda-aws-test.py base pairs.json 2048                # 四国・エストニアの 11 組
scripts/lambda-aws-test.py kanto pairs-kanto.json 2048         # 東京の 5 組
scripts/aws-down.sh                                            # 全部消す
```

手元でまねる側について:

- まねているもの: 呼び出しの形(Function URL の event)、読み取り専用のファイルシステム、root でないユーザー、メモリの上限。
- まねられないもの: 実際の cold start(イメージの取得)、S3 との距離、CPU の割り当て。
- tiles は、S3 の代わりに手元の HTTP サーバーから配る。

## 全世界の tiles を作る

決めたあとに足した。全世界の OpenStreetMap(planet、96.5 GB)から tiles を作り、非公開の S3 に置く。手元の機械では作れないので、EC2 を借りる。**EC2 を起動したときから課金される**(2026-12-24 の実績は、9 時間で EC2 とディスクが 12 ドル前後の見込み)。

```sh
scripts/world-up.sh                    # 既定の VPC、バケット、EC2 用のロール、EC2(r7g.4xlarge、800 GB)を作る
scripts/world-run.sh https://download.geofabrik.de/asia/japan/shikoku-latest.osm.pbf test-shikoku keep   # 先に小さい地域で通しで試す
scripts/world-run.sh https://planet.openstreetmap.org/pbf/planet-latest.osm.pbf world                   # 全世界。起動したらすぐ戻る
scripts/world-status.sh world          # 途中経過(EC2 が 5 分おきに S3 へ書く)
scripts/world-lambda-up.sh             # できた tiles を読む Lambda を作る(tiles を作ったのと同じ版の Valhalla)
scripts/lambda-aws-test.py world pairs-world.json 2048   # 世界の街の 8 組。pairs.json と pairs-kanto.json も同じように流せる
scripts/aws-down.sh                    # Lambda・ECR・Lambda 用のロールを消す
scripts/world-down.sh                  # EC2 とディスク、EC2 用のロールを消す。バケット(tiles)は残る
```

- 変換は EC2 の中で動くので、手元を閉じても止まらない。EC2 に SSH の口は開けず、コマンドは SSM で送る。
- 変換が終わると(失敗しても)、EC2 は自分で止まる。止まっている間も、ディスクの料金はかかる。`keep` を付けたときは止まらない。
- 止め忘れに備えて、EC2 は起動から 48 時間で止まる。この仕掛けは、止めて起こし直したあとは働かない。
- バケットは本番でも使うので、消すスクリプトは作っていない。
- 結果は `results/world-tiles.json`(時間、大きさ、メモリとディスクの最大)と `results/lambda-aws-world*.json`(Lambda からの計測)。

## この spike で扱わないこと

- matrix や isochrone を使った、候補の絞り込み。段 4 で考える。

## データの出典

- 経路と背景の地図: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors(ODbL)。extract は [Geofabrik](https://download.geofabrik.de/)
- 背景の地図のタイル: [OpenFreeMap](https://openfreemap.org/)
