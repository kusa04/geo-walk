# モックの spike(Flutter)

HTML のモック([docs/mock/](../../../docs/mock/README.md) の `index.html?flow=1`)を手本にして、同じ流れを Flutter でなぞった捨てコード。作れるか、どこが難しいかを確かめるためのもので、本体(`lib/main.dart`)からは参照しない。あとで書き直す前提。

```sh
cd app
flutter run -t lib/mock/main.dart
```

範囲は 1 本だけ: スポーン → 着地 → 1 日目 → 歩く → 宿場に着く → 次の宿場を選ぶ。

- データは全部作り物(fake)。通信、保存、歩数の読み取りはしない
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
| `spawn/world_painter.dart` | 世界地図から街路までを 1 つのカメラで描く。title sequence もここ |
| `map/map_screen.dart` | マップの画面。札、数字、レール、タブバー、着地後に順に出す仕組み |
| `map/map_painters.dart` | 街路の段、区間の段、全体の段 |
| `map/arrival_modal.dart` | 宿場に着いたときのモーダル |
| `widgets.dart` | ガラスの札、icon(SVG path の読み取り)、rise で出す部品 |
| `world_land.dart` | 世界の陸地の形。`spawn.html` から書き出したもの |

## 確かめ方

```sh
cd app
flutter test test/mock
```

- `mock_logic_test.dart`: 画面を描かない部分(相の進み方、旅の状態、モックの JavaScript と同じ値になること)。CI でも走る
- `mock_golden_test.dart`: 描いた絵を、HTML のモックの画像(`docs/mock/screens/00-spawned.png`)と比べる。**macOS でだけ走る**(基準の画像と書体が macOS のものなので。CI では飛ばす)

比べ方は「はっきり違う画素の割合」。1 画素の色の差が 48 / 255 を超えた画素を数え、6% 以下なら通す。いまは **3.04%** で、違うのはほとんどが文字の輪郭(1 px ほどのずれ)。

テストを走らせると、`app/build/mock_golden/` に絵が出る。

- `00-spawned.flutter.png` と `00-spawned.diff.png`: 描いた絵と、違う画素を赤くした絵
- `flow-*.png`: title sequence から着地までの途中のコマ(比べてはいない。目で見る用)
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

- **title sequence**: ping に国旗を立てていない。ping の場所は手で置いた 9 点で固定(モックは 42 か国から散るように選ぶ)。wordmark は案 a(太さ 700)だけ
- **スポーン**: seed がなく、場所はヨーテボリだけ。応答が遅い・失敗する場合、「やり直す」がない。画面を押して飛ばす操作がない
- **reduced motion**: `MediaQuery.disableAnimations` を見ていない。コントラストを上げる設定も見ていない
- **画面**: プロフィール、一覧のシート、Street View、「開いたときの札」はない。眼のボタン、シートの頭、プロフィールのタブは、押しても何も起きない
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
