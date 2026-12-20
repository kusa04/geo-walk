# spawnwalk

現実で歩いたぶんだけ、世界のどこかから始まる 1 本の長い道を、宿場から宿場へ歩きつないでいく散歩アプリ。アプリの名前は 1 語の spawnwalk、リポジトリ名はハイフン入りの spawn-walk。

## 先に読むもの

- 仕様の正本は [README.md](README.md)。段取りは [PROGRESS.md](PROGRESS.md)、設計を変えた経緯は [docs/decisions.md](docs/decisions.md)
- **UI を作る・直す前に [docs/mock/README.md](docs/mock/README.md) を読み、`docs/mock/screens/` の画像を見る**。モックのソース(`docs/mock/index.html`)は大きいので、寸法や動きの細部が要るときだけ読む

## 約束

- 位置情報は使わない。端末から読むのは歩数だけで、サーバーに送るのは現地(旅先)の座標だけ
- 公開リポジトリなので、API キーや認証情報をコミットしない

## 確認

- push の前に、リポジトリの直下で `make check` を通す
