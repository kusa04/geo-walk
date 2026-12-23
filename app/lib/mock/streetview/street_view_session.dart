import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../geo.dart';

/// Maps Embed API のキー。リポジトリには入れず、起動するときに渡す。
///
/// `flutter run -t lib/mock/main.dart --dart-define-from-file=../.env`
const _apiKey = String.fromEnvironment('GOOGLE_MAPS_EMBED_API_KEY');

/// iframe を置くページの基準 URL。キーに読み込み元の制限をかけたときに、
/// その制限に合う URL を渡す。空なら、配信元のないページとして読む。
const _baseUrl = String.fromEnvironment('STREET_VIEW_BASE_URL');

/// Street View を 1 回開くぶんの読み込み。
///
/// 作った時点で WebView が読みはじめる。画面を出す前(地図が寄っている間)に作っておくと、
/// 円が開くころには風景が届いている。
class StreetViewSession {
  StreetViewSession(this.at, {this.heading = 0}) {
    if (_apiKey.isEmpty) {
      error.value =
          'Maps Embed API のキーがありません。'
          '--dart-define-from-file=../.env を付けて起動してください。';
      _ready.complete();
      return;
    }
    web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          // 「Google マップで見る」などのリンクは、アプリの中では開かない。
          // 最初に読むページ(about:blank か基準 URL)と、iframe の中の読み込みだけ通す。
          onNavigationRequest: (request) {
            final own =
                request.url.startsWith('about:') ||
                (_baseUrl.isNotEmpty && request.url.startsWith(_baseUrl));
            return !request.isMainFrame || own
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          // ページ(iframe の中身を含む)を読み終えた。
          onPageFinished: (_) => _finish(),
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) {
              error.value = e.description;
              _finish();
            }
          },
        ),
      )
      ..loadHtmlString(
        embedHtml(at, heading, _apiKey),
        baseUrl: _baseUrl.isEmpty ? null : _baseUrl,
      );
  }

  /// 見たい地点。
  final LonLat at;

  /// カメラの向き。北を 0 とした度。
  final double heading;

  /// キーがないときは null。
  WebViewController? web;

  /// 風景の代わりに出す文(キーがない、読めなかった)。画面を出したあとに決まることもある。
  final ValueNotifier<String?> error = ValueNotifier(null);

  final Completer<void> _ready = Completer<void>();

  /// 読み終えるか、読めないと分かるまで待つ。長くても [limit] で切り上げる。
  Future<void> ready({Duration limit = const Duration(seconds: 3)}) =>
      _ready.future.timeout(limit, onTimeout: () {});

  void _finish() {
    if (!_ready.isCompleted) _ready.complete();
  }
}

/// WebView に読ませるページ。画面いっぱいの iframe が 1 つだけある。
///
/// Maps Embed API は iframe の中でしか動かない(URL を直接開くと断られる)。
String embedHtml(LonLat at, double heading, String key) {
  final src = Uri.https('www.google.com', '/maps/embed/v1/streetview', {
    'key': key,
    'location': '${at.$2},${at.$1}',
    'heading': heading.toStringAsFixed(0),
    'pitch': '0',
    'fov': '90',
    'source': 'outdoor',
  });
  final escaped = src.toString().replaceAll('&', '&amp;');
  return '''
<!doctype html>
<meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<style>html,body{margin:0;height:100%;background:#000}iframe{width:100vw;height:100vh;border:0}</style>
<iframe allowfullscreen referrerpolicy="strict-origin-when-cross-origin" src="$escaped"></iframe>
''';
}
