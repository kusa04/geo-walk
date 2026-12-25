# Nominatim を SQLite に書き出す試し

街の名前と国コード(`POST /spawn` の `town` と `country_code`)を、公開の Nominatim を呼ばずに Lambda の中で引けるかを確かめた捨てコード。行政区域と街だけを Nominatim に取り込み、`nominatim convert` で SQLite のファイル 1 つに書き出して、PostgreSQL なしで逆ジオコーディングを返す。決めたことと数字は [PROGRESS.md](../../PROGRESS.md) の段 3 と段 14。

## 置いてあるもの

```
scripts/Dockerfile.import     # 取り込み用のイメージ(PostgreSQL 16、Nominatim 5.3.3、SpatiaLite)
scripts/import-local.sh       # 手元で、国ごとの抜き出しを取り込んで書き出す(2 か国の試し)
scripts/prune.sh              # zoom=12 に要らない行を SQLite から消して詰める
scripts/world-run.sh          # 止まっている EC2 を起こし、全世界の取り込みを起動する
scripts/world-build.sh        # EC2 の中で動く。取り込み → 書き出し → 行の削除 → 確認 → S3
scripts/world-import.sh       # コンテナの中で動く。取り込みと書き出し
scripts/world-check.sh        # コンテナの中で動く。SQLite だけで地点を引いて、答えを書き出す
scripts/world-report.sh       # 途中経過を S3 に書く仕掛けだけを、別に起こすもの
scripts/world-status.sh       # 途中経過を見る
runtime/Dockerfile            # SQLite だけで答えるコンテナ(Lambda Web Adapter つき)
runtime/patch-reverse-distance.py  # SQLite 版の距離の判定を、PostgreSQL 版と同じ値にする
runtime/Dockerfile.lambda     # SQLite のファイルを入れた、実際の Lambda に載せる形のイメージ
scripts/lambda-up.sh          # ECR、ロール、Lambda の関数を作る(呼べる口は作らない)
scripts/lambda-aws-test.py    # 実際の Lambda で、起動と検索を測り、公開サーバーの答えと比べる
scripts/lambda-down.sh        # lambda-up.sh が作ったものを全部消す
public-answers/               # 公開サーバーの答え(スウェーデンとフィンランドの 12 地点、全世界の 167 地点)
results/world.json            # 全世界でやった結果(2026-12-25)
results/lambda-aws-world-2048mb-first.json  # 実際の Lambda での結果。イメージを置いた直後
results/lambda-aws-world-2048mb.json        # 同じ。2 回目(同じ地点をもう一度引く計測つき)
```

## 全世界でやるとき

EC2 と planet は、Valhalla の tiles を作るもの(`spike/routing/scripts/world-up.sh` と `world-run.sh`)をそのまま使う。EC2 が止まっていて、planet が `/data/world/pbf/data.osm.pbf` にある状態から始める。

```sh
scripts/world-run.sh nominatim-world 20 '' clean-tiles   # 上限 20 時間。tiles の作業用ファイルを消してから始める
scripts/world-status.sh nominatim-world                  # 途中経過
```

終わると(失敗しても)EC2 は自分で止まる。EC2 とディスクを消すのは `spike/routing/scripts/world-down.sh`。2026-12-25 に消したので、次にやるときは EC2 を作り、planet を取るところからになる。

## 動かして確かめたこと、確かめていないこと

- `world-*.sh` は、全世界で 1 回通した。そのあと `world-build.sh` の途中経過の誤りと、`prune.sh` の消す決まりを直した。直した `prune.sh` は EC2 で動かしたが、直した `world-build.sh` は通していない。
- `runtime/patch-reverse-distance.py` は、取り込み用のイメージの中でかけて、167 地点を公開サーバーと比べた。`runtime/Dockerfile` に入れた形でも、実際の Lambda で同じ 167 地点を引いて確かめた。
- 8.0 GB のファイルを入れたイメージを実際の Lambda に載せて測った(`scripts/lambda-up.sh data/nominatim-r18.sqlite` → `scripts/lambda-aws-test.py` → `scripts/lambda-down.sh`)。SQLite は S3 から `data/` に取っておく。
