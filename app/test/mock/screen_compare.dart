import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// HTML のモックの画像(docs/mock/screens/)を基準にする、golden test の比べ方。
///
/// 基準は Chrome が描いた絵なので、Flutter の絵とは 1 px 単位では合わない(文字の
/// 描き方、ぼかし、アンチエイリアスが違う)。そこで「はっきり違う画素の割合」を測り、
/// それが [tolerance] 以下なら通す。描いた絵と、違う画素を赤くした絵は
/// build/mock_golden/ に書き出す。見比べるときはそれを開く。
class MockScreenComparator extends LocalFileComparator {
  MockScreenComparator(super.testFile, {required this.tolerance});

  /// はっきり違う画素の割合の上限(0〜1)。
  final double tolerance;

  /// 1 画素の色の差が、どれだけあれば「はっきり違う」とみなすか(0〜255)。
  static const int _threshold = 48;

  /// 直前の比較で測った、違う画素の割合。
  static double lastDiff = 0;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final name = golden.pathSegments.last.replaceAll('.png', '');
    final out = Directory('build/mock_golden')..createSync(recursive: true);
    File('${out.path}/$name.flutter.png').writeAsBytesSync(imageBytes);

    final actual = await _decode(imageBytes);
    final expected = await _decode(
      Uint8List.fromList(await getGoldenBytes(golden)),
    );
    if (actual.width != expected.width || actual.height != expected.height) {
      throw TestFailure(
        '大きさが違う: ${actual.width}x${actual.height} と ${expected.width}x${expected.height}',
      );
    }
    final a = (await actual.toByteData())!, b = (await expected.toByteData())!;
    final diff = Uint8List(a.lengthInBytes);
    var count = 0;
    for (var i = 0; i < a.lengthInBytes; i += 4) {
      var worst = 0;
      for (var c = 0; c < 3; c++) {
        final d = (a.getUint8(i + c) - b.getUint8(i + c)).abs();
        if (d > worst) worst = d;
      }
      final far = worst > _threshold;
      if (far) count++;
      // 違う画素は赤、ほかは基準の絵を薄くして残す。
      diff[i] = far ? 255 : 128 + b.getUint8(i) ~/ 2;
      diff[i + 1] = far ? 0 : 128 + b.getUint8(i + 1) ~/ 2;
      diff[i + 2] = far ? 0 : 128 + b.getUint8(i + 2) ~/ 2;
      diff[i + 3] = 255;
    }
    lastDiff = count / (actual.width * actual.height);
    final png = await _encode(diff, actual.width, actual.height);
    File('${out.path}/$name.diff.png').writeAsBytesSync(png);
    // ignore: avoid_print
    print(
      '$name: はっきり違う画素 ${(lastDiff * 100).toStringAsFixed(2)}%(上限 ${tolerance * 100}%)',
    );
    return lastDiff <= tolerance;
  }

  /// 基準はモックの画像なので、ここからは書き換えない。
  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {
    throw StateError('基準の画像は docs/mock/shoot.sh で撮り直す');
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  }

  static Future<Uint8List> _encode(
    Uint8List rgba,
    int width,
    int height,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final image =
        (await (await descriptor.instantiateCodec()).getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }
}

/// モックと同じ書体を読み込む。macOS にしか入っていないので、ほかでは false を返す。
///
/// テストの既定の書体は、どの文字も四角で描く。それではモックと比べられないので、
/// システムの SF と ヒラギノ角ゴシック を読む。
Future<bool> loadMockFonts() async {
  const dir = '/System/Library/Fonts';
  final sans = File('$dir/SFNS.ttf');
  final jp = [File('$dir/ヒラギノ角ゴシック W3.ttc'), File('$dir/ヒラギノ角ゴシック W6.ttc')];
  if (!sans.existsSync() || jp.any((f) => !f.existsSync())) return false;
  Future<ByteData> read(File f) async =>
      ByteData.sublistView(await f.readAsBytes());
  await (FontLoader(mockSans)..addFont(read(sans))).load();
  final loader = FontLoader(mockJp);
  for (final f in jp) {
    loader.addFont(read(f));
  }
  await loader.load();
  return true;
}

const String mockSans = 'MockSans', mockJp = 'MockJP';

/// 端末の画面(390 × 844)を、2 倍の画素で描く準備をする。docs/mock/shoot.sh と同じ大きさ。
void useMockSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// 撮った絵を、比べずに build/mock_golden/ へ書き出す。動きの途中を目で確かめるのに使う。
Future<void> saveFrame(WidgetTester tester, String name) async {
  final image = await shoot(tester);
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  final out = Directory('build/mock_golden')..createSync(recursive: true);
  File('${out.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
}

/// 撮る範囲に付ける目印。
final GlobalKey shotKey = GlobalKey();

/// [shotKey] の範囲を、2 倍の画素で撮る。
///
/// `matchesGoldenFile(finder)` は等倍でしか撮らないので、自前で撮って画像を渡す。
Future<ui.Image> shoot(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(shotKey),
  );
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: 2)))!;
}
