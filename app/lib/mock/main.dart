// モック(docs/mock/index.html?flow=1)を Flutter でなぞった spike。
//
// 起動: flutter run -t lib/mock/main.dart
//
// 範囲は、スポーン → 着地 → 1 日目 → 歩く → 宿場に着く → 次の宿場を選ぶ、の 1 本。
// データは全部作り物で、通信、保存、歩数の読み取りはしない。本体(lib/main.dart)とは別の入口。
// 分かったことと、モックと合わなかった点は README.md にある。
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'fake_data.dart';
import 'journey.dart';
import 'map/map_screen.dart';
import 'motion.dart';
import 'spawn/camera.dart';
import 'spawn/phase.dart';
import 'spawn/spawn_controller.dart';
import 'spawn/title_flag_atlas.dart';
import 'spawn/world_painter.dart';
import 'tokens.dart';
import 'widgets.dart';

void main() => runApp(const MockApp());

class MockApp extends StatelessWidget {
  const MockApp({
    super.key,
    this.skipSpawn = false,
    this.fontFamily,
    this.fontFamilyFallback,
  });

  /// スポーンの一連を流さず、着地後(1 日目)から始める。
  final bool skipSpawn;

  /// 書体。省くと端末の標準。テストで、モックと同じ書体を当てるのに使う。
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'spawnwalk mock',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        extensions: const [MockTokens()],
      ),
      home: MockStage(skipSpawn: skipSpawn),
    );
  }
}

/// 端末の枠(390 × 844)と、その外の操作盤。操作盤はアプリの画面の一部ではない。
class MockStage extends StatefulWidget {
  const MockStage({super.key, this.skipSpawn = false});

  final bool skipSpawn;

  @override
  State<MockStage> createState() => _MockStageState();
}

class _MockStageState extends State<MockStage> {
  late Journey _journey;
  SpawnController? _spawn;

  @override
  void initState() {
    super.initState();
    _start(spawn: !widget.skipSpawn);
  }

  void _start({required bool spawn}) {
    _journey = Journey();
    _spawn = spawn ? SpawnController(SpawnSite(spawnPlace, firstLeg)) : null;
  }

  void _restart({required bool spawn}) {
    final oldJourney = _journey, oldSpawn = _spawn;
    setState(() => _start(spawn: spawn));
    // 古い画面が外れてから捨てる。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldJourney.dispose();
      oldSpawn?.dispose();
    });
  }

  @override
  void dispose() {
    _journey.dispose();
    _spawn?.dispose();
    super.dispose();
  }

  /// 画面いっぱいに出す。モックは 390 × 844 の固定なので、縦横の比を保ったまま、画面を覆う大きさに拡大する
  /// (比が違うぶん、端が少し切れる)。操作盤は、左の端のつまみから開く。
  Widget _fullScreen(BuildContext context, Size size) {
    final scale = math.max(
      size.width / screen.width,
      size.height / screen.height,
    );
    // ステータスバーや Dynamic Island の下に、上の札を下げる。モックの座標に直して渡す。
    final safeTop = MediaQuery.paddingOf(context).top;
    final topInset = math.max(0.0, (safeTop - 8) / scale);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: MockScreen(
                key: ObjectKey(_journey),
                journey: _journey,
                spawn: _spawn,
                topInset: topInset,
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: size.height * 0.42,
            child: _DebugHandle(onTap: () => _openPanel(context)),
          ),
        ],
      ),
    );
  }

  void _openPanel(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: _DebugPanel(
          journey: _journey,
          spawn: _spawn,
          // 押したら操作盤を閉じて、画面を見せる。
          onReplay: () {
            Navigator.pop(sheet);
            _restart(spawn: true);
          },
          onSkip: () {
            Navigator.pop(sheet);
            _restart(spawn: false);
          },
          onWalked: () => Navigator.pop(sheet),
          vertical: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), wide = size.width >= 720;
    // 幅の狭い端末(iPhone など)では、画面いっぱいに出す。
    if (!wide) return _fullScreen(context, size);
    final phone = FittedBox(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        // 作り直したときに、ticker ごと新しくする。
        child: MockScreen(
          key: ObjectKey(_journey),
          journey: _journey,
          spawn: _spawn,
        ),
      ),
    );
    final panel = _DebugPanel(
      journey: _journey,
      spawn: _spawn,
      onReplay: () => _restart(spawn: true),
      onSkip: () => _restart(spawn: false),
      vertical: wide,
    );
    return Scaffold(
      backgroundColor: const Color(0xFFE9E9EE),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Row(
            spacing: 32,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(child: phone),
              panel,
            ],
          ),
        ),
      ),
    );
  }
}

/// 操作盤を開く小さなつまみ。画面いっぱいに出しているとき、左の端に置く。
class _DebugHandle extends StatelessWidget {
  const _DebugHandle({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '操作盤を開く',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 28,
          height: 56,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color.fromRGBO(27, 25, 22, 0.55),
            borderRadius: BorderRadius.horizontal(right: Radius.circular(14)),
          ),
          child: const Icon(Icons.more_vert, size: 18, color: Colors.white),
        ),
      ),
    );
  }
}

/// 端末の画面(390 × 844)。スポーンの一連が終わるまでは、世界地図とその上の案内を重ねる。
///
/// [spawn] が null なら、着地後(1 日目)のマップの画面だけを出す。
class MockScreen extends StatefulWidget {
  const MockScreen({
    super.key,
    required this.journey,
    this.spawn,
    this.topInset = 0,
  });

  final Journey journey;
  final SpawnController? spawn;

  /// 上の札を下げる量(モックの座標で)。
  final double topInset;

  @override
  State<MockScreen> createState() => _MockScreenState();
}

class _MockScreenState extends State<MockScreen>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;

  @override
  void initState() {
    super.initState();
    final spawn = widget.spawn;
    if (spawn == null) return;
    // 国旗の画像。届いたら描き直す(title sequence の最初の旗は 320ms あと)。
    if (TitleFlagAtlas.image == null) {
      TitleFlagAtlas.load().then((_) {
        if (mounted) setState(() {});
      });
    }
    // 毎フレーム、起動してからの時刻を渡す。出そろったら止める。
    _ticker = createTicker((elapsed) {
      final before = spawn.phase.value;
      spawn.tick(elapsed.inMicroseconds / 1000);
      // 着地。カメラが止まったフレームで haptic を 1 回。
      if (before is FlyingPhase && spawn.phase.value is LandedPhase) {
        HapticFeedback.mediumImpact();
      }
      if (spawn.phase.value is DonePhase) _ticker?.stop();
    })..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.spawn?.reducedMotion = reducedMotionOf(context);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return SizedBox.fromSize(
      size: screen,
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: t.ink,
          fontSize: 16,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        child: Builder(builder: _content),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final spawn = widget.spawn;
    if (spawn == null) {
      return MapScreen(journey: widget.journey, topInset: widget.topInset);
    }
    final t = MockTokens.of(context),
        style = DefaultTextStyle.of(context).style;
    return ValueListenableBuilder(
      valueListenable: spawn.phase,
      builder: (context, phase, _) {
        final done = phase is DonePhase;
        return Stack(
          children: [
            MapScreen(
              journey: widget.journey,
              intro: spawn.landAge,
              // 着地したフレームの絵は街路の段と同じなので、出そろったところで本物の地図に替える。
              mapOverride: done
                  ? null
                  : RepaintBoundary(
                      child: CustomPaint(
                        painter: WorldPainter(spawn, t, style),
                        size: Size.infinite,
                      ),
                    ),
              // title sequence の間は白い画面なので、地図の出典を出さない。
              showCredit: phase is! TitlePhase,
              topInset: widget.topInset,
            ),
            if (!done)
              Positioned(
                left: 16,
                right: 16,
                bottom: 32,
                child: _SpawnPrompt(spawn),
              ),
          ],
        );
      },
    );
  }
}

/// 画面の下に出す案内。attract mode の「スポーンする」と、待ちの相の札。同じ位置に、同じ rise で出す。
class _SpawnPrompt extends StatelessWidget {
  const _SpawnPrompt(this.spawn);

  final SpawnController spawn;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return ListenableBuilder(
      listenable: spawn,
      builder: (context, _) => Stack(
        alignment: Alignment.bottomCenter,
        children: [
          RiseIn(
            visible: spawn.ctaVisible,
            child: Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '世界のどこかへ。1 回きりです。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: t.fsS,
                    fontWeight: FontWeight.w600,
                    shadows: t.hudHalo,
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: [t.shadow],
                  ),
                  child: FilledButton(
                    onPressed: spawn.press,
                    style: FilledButton.styleFrom(
                      backgroundColor: t.pin,
                      foregroundColor: t.pinFg,
                      minimumSize: const Size.fromHeight(52),
                    ),
                    // 書体はテーマのものを使いたいので、ボタンの textStyle ではなく、文字の側で大きさを決める。
                    child: Text(
                      'スポーンする',
                      style: TextStyle(
                        fontSize: t.fsM,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          RiseIn(
            visible: spawn.waiting,
            child: Glass(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 4,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'スポーン地点を探しています',
                    style: TextStyle(
                      fontSize: t.fsM,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    spawn.waitingLong
                        ? 'いつもより時間がかかっています。このままお待ちください。'
                        : '世界中の屋外から、ランダムに 1 か所を選びます。',
                    style: t.secondary.copyWith(height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 歩いたことにするための操作盤。歩数はアプリの外で貯まる想定なので、画面に walk ボタンはない。
class _DebugPanel extends StatelessWidget {
  const _DebugPanel({
    required this.journey,
    required this.spawn,
    required this.onReplay,
    required this.onSkip,
    required this.vertical,
    this.onWalked,
  });

  final Journey journey;
  final SpawnController? spawn;
  final VoidCallback onReplay, onSkip;

  /// 歩くボタンを押したあとに呼ぶ。
  final VoidCallback? onWalked;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final ValueListenable<SpawnPhase> phase =
        spawn?.phase ?? const AlwaysStoppedAnimation(DonePhase());
    return ValueListenableBuilder(
      valueListenable: phase,
      builder: (context, phase, _) {
        // 着地の動きが終わるまでは、歩けない。
        final ready = phase is DonePhase;
        void walk(double km) {
          journey.walk(km);
          onWalked?.call();
        }

        final buttons = [
          FilledButton(
            onPressed: ready ? () => walk(2.1) : null,
            child: const Text('1 日ぶん歩く'),
          ),
          FilledButton(
            onPressed: ready ? () => walk(999) : null,
            child: const Text('宿場まで歩く'),
          ),
          OutlinedButton(onPressed: onReplay, child: const Text('最初から')),
          OutlinedButton(
            onPressed: ready ? null : onSkip,
            child: const Text('スポーンを飛ばす'),
          ),
        ];
        return vertical
            ? SizedBox(
                width: 200,
                child: Column(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'spawnwalk モック(Flutter の spike)',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Text(
                      '下のボタンは、歩いたことにするための操作で、アプリの画面の一部ではない。',
                      style: TextStyle(fontSize: 13),
                    ),
                    ...buttons,
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: buttons,
                ),
              );
      },
    );
  }
}
