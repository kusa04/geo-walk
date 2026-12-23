# モックの spike(Flutter)

HTML のモック([docs/mock/](../../../docs/mock/README.md) の `index.html?flow=1`)を手本にして、同じ流れを Flutter でなぞった捨てコード。作れるか、どこが難しいかを確かめるためのもので、本体(`lib/main.dart`)からは参照しない。あとで書き直す前提。

```sh
cd app
flutter run -t lib/mock/main.dart
```

範囲は 1 本だけ: スポーン → 着地 → 1 日目 → 歩く → 宿場に着く → 次の宿場を選ぶ。

- データは全部作り物(fake)。保存、歩数の読み取りはしない。通信するのは Street View だけ
- 地図は `CustomPainter` で描く。`maplibre_gl` は使わない
- 歩数の代わりに、画面の外の操作盤(「1 日ぶん歩く」「宿場まで歩く」)で進める
- 幅の狭い端末(iPhone など)では画面いっぱいに出る。操作盤は、左の端の黒いつまみから開く。幅の広い画面では、端末の枠の横に操作盤が並ぶ

## ファイル

読む順に並べてある。

| ファイル | 中身 |
|---|---|
| `main.dart` | 入口。端末の枠(390 × 844)、操作盤、スポーン中に重ねる案内(「スポーンする」、待ちの札) |
| `tokens.dart` | design tokens(`ThemeExtension`)。色、文字の大きさ、影、ぼかし |
| `motion.dart` | 動きの時間割と easing。モックの `T`・`AFTER`・`TT`・`E` と同じ値 |
| `fake_data.dart` | 作り物のデータ。スポーン地点、最初の leg、候補、沿道の場所、地形 |
| `journey.dart` | 旅の状態(`ChangeNotifier`)。歩く、着く、出発する |
| `geo.dart` | 折れ線の計算、街路の作り物の街、投影、モックと同じ乱数 |
| `spawn/phase.dart` | 初回起動の相(sealed class) |
| `spawn/spawn_controller.dart` | 相を進める。毎フレーム、時刻からカメラと点を決める |
| `spawn/camera.dart` | カメラ、飛行の計画、スポーン地点のまわりの地形 |
| `spawn/title_plan.dart` | title sequence の ping を打つ場所と時刻。`spawn.html` の `planTitle()` と同じ計算 |
| `spawn/title_flags.dart` | 国旗を立てる 42 か国の代表点と、手本と比べるための値。`docs/mock/export-flags.sh` が書き出す |
| `spawn/title_flag_atlas.dart` | 国旗の画像(`assets/mock/title_flags.png`)を読む |
| `spawn/world_painter.dart` | 世界地図から街路までを 1 つのカメラで描く。title sequence もここ |
| `map/map_screen.dart` | マップの画面。札、数字、レール、タブバー、着地後に順に出す仕組み |
| `map/map_painters.dart` | 街路の段、区間の段、全体の段 |
| `map/arrival_modal.dart` | 宿場に着いたときのモーダル |
| `streetview/street_view_session.dart` | Street View を 1 回開くぶんの読み込み。Maps Embed API の iframe を WebView に読ませる |
| `streetview/dive.dart` | 眼のボタンを押したときの動き。地図のカメラが現在地へ寄り(ダイブ)、円の穴があいた幕が開く |
| `streetview/street_view_screen.dart` | Street View の画面 |
| `streetview/main.dart` | Street View だけを出す入口 |
| `widgets.dart` | ガラスの札、icon(SVG path の読み取り)、rise で出す部品 |
| `world_land.dart` | 世界の陸地の形。`spawn.html` から書き出したもの |

## Street View

眼のボタンを押すと、現在地の Street View が、地図とは別の画面で開く(Google の規約で、Google 以外の地図と同じ画面には出せない)。

開くときの動きは、`index.html` のダイブをもとにした 2 拍。

1. 地図のカメラが現在地へ寄る(460ms、加速、9 倍、5px のぼかし)。絵を引き伸ばさず、寄った状態で描き直す。後半で地図は地面の色に溶け、札やボタンも一緒に消える
2. 画面が替わり、現在地から円が開く(640ms、減速)。円の外は地の色で、地図は見せない

手本と違うところ。

- **待ちが入る**: 手本の風景は絵なのですぐ出せるが、WebView は読み込みを待つ必要がある。それで 1 と 2 の間に、地の色の幕を閉じたまま現在地の印だけを出して待つ時間が入る。1 の終わりの絵と幕は同じなので、画面が替わるところで絵は飛ばない
- **現在地の印を大きくしない**: 手本は地図の層ごと 9 倍にするので、印も 9 倍になる。こちらは印を別に描き、大きさを保ったまま、幕の印(円が開きはじめる大きさの朱の点)へ形を変える。印まで大きくすると、画面が朱で埋まって見えた
- **倍率を対数で動かす**: 手本は倍率をまっすぐ 1 → 9 に動かす。それだと終わりぎわにだけ急に大きく見えるので、同じ時間に同じ割合ずつ大きくなるようにした(スポーンの飛行と同じ)
- **曲線が違う**: 手本の `cubic-bezier(0.6, 0, 0.85, 0.3)` は、300ms ほど止まって見えたあと急に寄る。はじめから少しずつ加速する `cubic-bezier(0.4, 0, 1, 1)` にした。時間、倍率、ぼかしは手本のまま

- 読み込みは、寄りはじめるのと同時に始める。ただし WebView は、画面に載ってからでないと風景を描かない
- 「ページを読み終えた」合図のあと 300ms で円を開く。シミュレータでは、この合図は風景が出そろうのとほぼ同時に来た
- 12 秒待っても読み終えなければ、そのまま開く
- 待っている間、幕は動かさない。輪を広げ続ける版は、下の WebView の読み込みが目に見えて遅くなった
- WebView(platform view)は切り抜かない。上にかぶせた幕に、円の穴を広げる
- 閉じるときは、動かさずに地図へ戻る。動きを減らす設定のときは、寄らずにすぐ開く

Maps Embed API のキーが要る。リポジトリには入れず、直下の `.env` に `GOOGLE_MAPS_EMBED_API_KEY=...` と書いて、起動するときに渡す。

```sh
cd app
flutter run -t lib/mock/main.dart --dart-define-from-file=../.env
# Street View の画面だけを出す
flutter run -t lib/mock/streetview/main.dart --dart-define-from-file=../.env
```

- キーを渡さないと、画面には案内の文だけが出る
- ページは HTML の文字列として読ませている(`loadHtmlString`)。配信元がないので、キーに読み込み元の制限をかけると通らなくなるはず。そのときは `--dart-define=STREET_VIEW_BASE_URL=https://...` で基準 URL を渡す(制限をかけた状態では未確認)
- 作り物の道は街どうしを直線で結んでいるので、道の途中では Street View のない地点に当たることがある

## 確かめ方

```sh
cd app
flutter test test/mock
```

- `mock_logic_test.dart`: 画面を描かない部分(相の進み方、旅の状態、モックの JavaScript と同じ値になること)。CI でも走る
- `street_view_test.dart`: Street View を開く地点の計算、iframe の URL、眼のボタンからのダイブと幕、動きを減らす設定。WebView の中身は見ない。CI でも走る
- `mock_golden_test.dart`: 描いた絵を、HTML のモックの画像と比べる。着地後の画面(`docs/mock/screens/00-spawned.png`)と、title sequence で国旗が立った 1380ms のコマ(`00a-title-flags.png`)。**macOS でだけ走る**(基準の画像と書体が macOS のものなので。CI では飛ばす)

比べ方は「はっきり違う画素の割合」。1 画素の色の差が 48 / 255 を超えた画素を数え、6% 以下なら通す。いまは **3.04%** で、違うのはほとんどが文字の輪郭(1 px ほどのずれ)。

テストを走らせると、`app/build/mock_golden/` に絵が出る。

- `00-spawned.flutter.png` と `00-spawned.diff.png`: 描いた絵と、違う画素を赤くした絵
- `flow-*.png`: title sequence から着地までの途中のコマ(目で見る用。`flow-1-title-flags` だけは手本と比べている)
- `dive-*.png`: 眼のボタンを押してから Street View が開くまでのコマ(目で見る用)。寄りの途中が 4 枚、幕、円が開く途中、開いたあと
- `walk-*.png`: 歩いたあと、到着、次の leg、全体の段

## 難しかった点

作りながら実際につまずいたところ。書き直すときに、同じ場所で時間を使わないように。

1. **公園の位置がモックと合わない。** モックの `hash()` は 32 bit の整数演算のつもりで書かれているが、JavaScript の掛け算は倍精度の浮動小数なので、2^53 を超えた分が丸められている。Dart の整数でそのまま書くと別の値になる。丸めまでなぞって合わせた(`geo.dart` の `jsHash`)。本物の地図になれば要らなくなる
2. **札の影が濃く出る。** `BoxDecoration` の影は箱の真下にも描かれるので、白 8 割の半透明の札だと透けて暗くなる。CSS の `box-shadow` は箱の内側を描かない。箱の形をくり抜いてから描く painter を書いた(`widgets.dart` の `_OuterShadow`)
3. **`BackdropFilter` は clip しないと画面全体がぼける。** 札ごとに `ClipRRect` で囲む。`saturate(180%)` は行列を自分で書いて `ImageFilter.compose` で重ねた
4. **CSS の border は中身を押すが、Flutter の border は押さない。** 1 px ずつ寸法がずれる。ガラスの札の余白に 1 px 足して合わせた
5. **SVG の path を読む道具がない。** モックの icon は path の文字列なので、使っている命令(M L H V C S A Z)だけ読む小さな parser を書いた(`widgets.dart` の `parseSvgPath`)。本番では icon font か、`flutter_svg` を入れるかを決める
6. **着地の瞬間に絵が跳ねないようにする。** 飛行の最後のコマ(世界地図の painter)と、マップの画面の街路の段(別の painter)が同じ絵でないと、切り替えで公園や道がずれる。街の形(区画、公園、道のり)を 1 か所(`geo.dart`)に置き、両方の painter がそこから描くようにした。HTML のモックはここが別々なので、クロスフェードでつないでいる
7. **地名が札の中へ飛ぶ動き。** 画面をまたがないので `Hero` は使えない。出発点と行き先を `GlobalKey` で測って補間した。測る目印を、動かす `Transform` の中に置くと、動かした結果を測ってしまう。外に置く
8. **`Stack` が 0 × 0 になって、札が全部消えた。** 位置を決めない子(`SizedBox.shrink`)が 1 つあると、`Stack` はその大きさになる。`fit: StackFit.expand` で直した
9. **ボタンの `textStyle` を指定すると、テーマの書体が外れる。** 文字が豆腐になった。大きさと太さは、ボタンではなく中の `Text` に付ける
10. **golden test がそのままでは使えない。** (a) テストの既定の書体はどの文字も四角で描く。(b) 影のぼかしがテストでは切られている(`debugDisableShadows`)。(c) `matchesGoldenFile(finder)` は等倍でしか撮らない。(d) 基準が Chrome の絵なので、1 px 単位では決して合わない。システムの書体を読み込み、影を入れ、2 倍で撮り、割合で比べる comparator を書いた(`test/mock/screen_compare.dart`)。`--update-goldens` でモックの画像を上書きしないよう、`update` は例外を投げる

## モックと合わなかった点、やっていないこと

### 作りを変えたところ

- **staggered animation の持ち方。** Flutter の手引きの形(1 つの `AnimationController` と、部品ごとの `Interval`)ではなく、「着地からの ms」の時計(`ValueListenable<double>`)を 1 つ流し、部品ごとに `AFTER` の時刻から進み具合を出している。世界地図の painter と同じ時計で動かしたかったため。書き直すときは、`AnimationController` に替えられる
- **引き継ぎ。** HTML は 2 つのページを重ねてクロスフェードするが、こちらは同じ画面のまま、出そろったところで地図の painter だけを替える(上の 6)
- **到着のモーダルの退場。** モックは箱が 0.97 へ縮みながら消える。こちらは幕ごとフェードするだけ

### 省いたところ

- **title sequence**: wordmark は案 a(太さ 700)だけ。コントラストを上げる設定のときに国旗を出さない、という分岐はない
- **スポーン**: seed がなく、場所はヨーテボリだけ。応答が遅い・失敗する場合、「やり直す」がない。画面を押して飛ばす操作がない
- **reduced motion**: 見ているのは、title sequence の国旗(行き過ぎて戻る動きを省く)と、Street View へのダイブ(寄らずにすぐ開く)だけ。飛行をクロスフェードに替えるなど、ほかの分岐はない。コントラストを上げる設定も見ていない
- **画面**: プロフィール、一覧のシート、「開いたときの札」はない。シートの頭、プロフィールのタブは、押しても何も起きない。Street View は現在地からだけ開ける(一覧の場所や宿場からは開けない)
- **区間の段**: 間の街の名前を出していない
- **端末の大きさ**: 390 × 844 に固定して、画面を覆う大きさに拡大している(比が違うぶん、端が少し切れる)。safe area は、上の札をステータスバーの下へ下げるのにだけ使っている。下のタブバーとホームの線の間は見ていない

### 合っていないところ

- **文字の高さ**: 行の高さが 1 px ほど違い、上の札が 1 px 低い。その下の札も 1 px 上にずれる
- **ぼかし**: CSS の `blur(24px)` を sigma 24 としたが、同じ見え方かは目で比べただけ
- **到着の星**: 出る順と時刻は合わせたが、1 本の進み具合から切り出しているので、厳密には同じでない
- **wordmark**: 毎フレーム、文字を組み直している(遅い)。モックは最初に 1 度だけ測る

## 確かめていないこと

- 実機では動かしていない。iOS シミュレータ(iPhone 17)では、起動して title sequence が流れ、attract mode で世界が流れて「スポーンする」が出るところまで見た。そこから先(押す、飛ぶ、着地、歩く、到着)は、テストの中でだけ動かしている
- golden で比べたのは、スポーンした直後の 1 枚だけ。ほかのコマは、撮って目で見ただけ
- 出発した直後に道が伸びる動き(600ms)は、書いたが、動いているところは見ていない
