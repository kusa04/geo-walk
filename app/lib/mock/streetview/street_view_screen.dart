import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../tokens.dart';
import '../widgets.dart';
import 'street_view_session.dart';

/// Street View の画面。Maps Embed API の Street View モードを WebView に埋め込む。
///
/// Google の規約で、Street View は Google 以外の地図と同じ画面に出せない。
/// それで地図の上には重ねず、画面を丸ごと切り替える。
class StreetViewScreen extends StatelessWidget {
  const StreetViewScreen({
    super.key,
    required this.session,
    this.cover,
    this.zoom,
  });

  /// 読み込みは、この画面を出す前に始まっている。
  final StreetViewSession session;

  /// 風景の上にかぶせるもの(開くときの幕)。閉じるボタンは、この上に出す。
  /// 風景が届くのを待っている間も、閉じて地図へ戻れるようにするため。
  final Widget? cover;

  /// 風景の倍率。出すときに、少し寄った状態から引いて落ち着かせるのに使う。
  final Animation<double>? zoom;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    final web = session.web;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: ScaleTransition(
              scale: zoom ?? const AlwaysStoppedAnimation(1),
              child: ValueListenableBuilder(
                valueListenable: session.error,
                builder: (context, error, _) => web == null || error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            error ?? '',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                      )
                    // 上端の住所の札が、時計や切り欠きの下に入らないようにする。
                    : SafeArea(
                        bottom: false,
                        child: WebViewWidget(controller: web),
                      ),
              ),
            ),
          ),
          if (cover != null) Positioned.fill(child: cover!),
          // 左上には Google の住所の札が、下には著作権表示が出る。隠さないよう右上に置く。
          Positioned(
            top: 0,
            right: 12,
            child: SafeArea(
              child: Glass(
                radius: BorderRadius.circular(22),
                child: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: '閉じる',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  padding: EdgeInsets.zero,
                  icon: PathIcon(IconPaths.close, size: 18, color: t.ink),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
