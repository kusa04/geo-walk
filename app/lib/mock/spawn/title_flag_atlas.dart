import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'title_flags.dart';

/// title sequence の国旗の画像。42 か国ぶんを 1 枚に並べてある。
///
/// painter は待てないので、起動したときに読みはじめ、届くまでは旗を描かない
/// (手本の `img.complete` を見るのと同じ)。
abstract final class TitleFlagAtlas {
  static ui.Image? image;
  static Future<ui.Image>? _loading;

  static Future<ui.Image> load() => _loading ??= () async {
    final data = await rootBundle.load('assets/mock/title_flags.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    return image = (await codec.getNextFrame()).image;
  }();

  /// 画像の中で、番号 [flag] の旗が入っている範囲。
  static ui.Rect cell(int flag) => ui.Rect.fromLTWH(
    (flag % titleFlagCols) * titleFlagCell,
    (flag ~/ titleFlagCols) * titleFlagCell,
    titleFlagCell,
    titleFlagCell,
  );
}
