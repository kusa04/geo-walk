import 'package:flutter/material.dart';

import '../fake_data.dart';
import '../tokens.dart';
import 'dive.dart';
import 'street_view_session.dart';

/// Street View だけを出す入口。WebView からの読み込みが通るかを確かめるのに使う。
///
/// 起動するとすぐ読みはじめ、届いたら、かすみが晴れて風景が出る(マップの眼のボタンと同じ出し方)。
/// `flutter run -t lib/mock/streetview/main.dart --dart-define-from-file=../.env`
void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(extensions: const [MockTokens()]),
    home: const _Opener(),
  ),
);

class _Opener extends StatefulWidget {
  const _Opener();

  @override
  State<_Opener> createState() => _OpenerState();
}

class _OpenerState extends State<_Opener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    final t = MockTokens.of(context);
    final watch = Stopwatch()..start();
    final session = StreetViewSession(spawnPlace.ll, heading: 20);
    session
        .ready(limit: const Duration(seconds: 30))
        .then(
          (_) =>
              debugPrint('Street View: 読み込みに ${watch.elapsedMilliseconds}ms'),
        );
    await Navigator.of(context)
        .push(streetViewRoute(session: session, haze: t.land));
  }

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: MockTokens.of(context).land);
}
