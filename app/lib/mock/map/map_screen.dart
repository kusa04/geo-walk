import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../fake_data.dart';
import '../journey.dart';
import '../motion.dart';
import '../spawn/camera.dart' show focus, streetPxPerM;
import '../streetview/dive.dart';
import '../streetview/dive_camera.dart';
import '../streetview/street_view_session.dart';
import '../tokens.dart';
import '../widgets.dart';
import 'arrival_modal.dart';
import 'map_painters.dart';

/// マップの画面。地図が主役で、札やボタンは地図の上に浮かせる。
///
/// [intro] は着地からの ms。初回起動の着地のあと、部品を順に出す(staggered animation)
/// のに使う。ふだんは無限大(全部出ている)。
/// [mapOverride] を渡すと、地図の代わりにそれを敷く。スポーンの飛行中に使う。
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.journey,
    this.intro = const AlwaysStoppedAnimation(double.infinity),
    this.mapOverride,
    this.showCredit = true,
    this.topInset = 0,
  });

  final Journey journey;
  final ValueListenable<double> intro;
  final Widget? mapOverride;
  final bool showCredit;

  /// 上の札を下げる量。実機で、ステータスバーや Dynamic Island を避けるのに使う。
  final double topInset;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  // 出発した直後、次の宿場への道を伸ばして描く(600ms)。
  late final AnimationController _legDraw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    value: 1,
  );
  late int _stations = widget.journey.passed.length;

  // Street View を開く前に、カメラが現在地へ降りる(ダイブ)。0 でふだんの地図、1 で降りきった状態。
  // 長さは、押したときの段で決まる([DivePlan])。
  late final AnimationController _dive = AnimationController(vsync: this);
  DivePlan _plan = DivePlan(fromRegion: false);
  bool _opening = false;

  // 着地で中央に出した地名を、スポーン地点の札の中へ運ぶための目印。
  final GlobalKey _stackKey = GlobalKey(),
      _slotKey = GlobalKey(),
      _nameKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.journey.addListener(_onJourney);
  }

  void _onJourney() {
    if (widget.journey.passed.length != _stations) {
      _stations = widget.journey.passed.length;
      _legDraw.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.journey.removeListener(_onJourney);
    _legDraw.dispose();
    _dive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final intro = widget.intro;
    return ListenableBuilder(
      listenable: widget.journey,
      builder: (context, _) {
        final j = widget.journey;
        final goal = j.zoom == MapZoom.street ? offscreenGoal(j) : null;
        return Stack(
          key: _stackKey,
          children: [
            Positioned.fill(child: widget.mapOverride ?? _map(context, j)),
            if (widget.mapOverride == null && goal != null && !j.spawnCardOpen)
              Positioned(
                left: goal.position.dx - 56,
                top: goal.position.dy - 22,
                child: _pushForDive(
                  _GoalPill(km: j.leftKm, angle: goal.angle),
                  here: _hereOnScreen(j),
                  at: Offset(goal.position.dx - 56, goal.position.dy - 22),
                ),
              ),
            if (widget.showCredit)
              Positioned(
                left: 16,
                bottom: 148,
                child: _pushForDive(
                  const _Credit(),
                  here: _hereOnScreen(j),
                  at: const Offset(16, 676),
                ),
              ),
            // 着地の動きが終わるまで、札やボタンは押せない。
            _pushForDive(
              here: _hereOnScreen(j),
              ValueListenableBuilder(
                valueListenable: intro,
                builder: (context, ms, child) => IgnorePointer(
                  ignoring: ms < Motion.afterDone,
                  child: child,
                ),
                child: Stack(
                  // 位置を決めない子(地名)があっても、画面いっぱいの大きさを保つ。
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 16,
                      right: 16,
                      top: 16 + widget.topInset,
                      child: Column(
                        spacing: 8,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Stagger(
                            intro,
                            at: Motion.afterTop,
                            child: _TopCard(j),
                          ),
                          _Stagger(
                            intro,
                            at: Motion.afterCard,
                            rise: false,
                            child: _SpawnCard(
                              open: j.spawnCardOpen,
                              onClose: j.closeSpawnCard,
                              slotKey: _slotKey,
                              intro: intro,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _HeroName(
                      intro: intro,
                      stackKey: _stackKey,
                      slotKey: _slotKey,
                      nameKey: _nameKey,
                    ),
                    Positioned(
                      left: 20,
                      bottom: 348,
                      child: _Stagger(
                        intro,
                        at: Motion.afterTools,
                        rise: false,
                        child: _ScaleBar(j),
                      ),
                    ),
                    Positioned(
                      left: 20,
                      bottom: 180,
                      child: _Stagger(
                        intro,
                        at: Motion.afterTools,
                        rise: false,
                        child: _Stats(j),
                      ),
                    ),
                    Positioned(
                      right: 16,
                      bottom: 212,
                      child: _Stagger(
                        intro,
                        at: Motion.afterTools,
                        rise: false,
                        child: _ZoomRail(j),
                      ),
                    ),
                    Positioned(
                      right: 16,
                      bottom: 152,
                      child: _Stagger(
                        intro,
                        at: Motion.afterTools,
                        rise: false,
                        child: Semantics(
                          button: true,
                          label: 'Street View を開く',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openStreetView(j),
                            child: Glass(
                              radius: BorderRadius.circular(26),
                              child: const SizedBox.square(
                                dimension: 50,
                                child: Center(child: PathIcon(IconPaths.eye)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 84,
                      child: _Stagger(
                        intro,
                        at: Motion.afterBottom,
                        child: _SheetHead(j),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _Stagger(
                        intro,
                        at: Motion.afterBottom,
                        child: const _NavBar(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // 到着のモーダル。幕は 200ms で出て、160ms で消える。消える間も、着いた宿場の名前のまま。
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: Motion.fadeMs,
                reverseDuration: Motion.exitMs,
                switchInCurve: Curves.easeOut,
                switchOutCurve: Motion.pop.flipped,
                child: j.arrived
                    ? ArrivalModal(
                        key: ValueKey(j.leg),
                        station: j.leg.goal,
                        count: j.passed.length + 1,
                        totalKm: j.totalKm,
                        day: j.day,
                        candidates: firstCandidates,
                        backDir: firstBackDir,
                        onDepart: j.depart,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 札やボタンを、カメラが降りるのに合わせて、画面の外へ押し出す。
  ///
  /// カメラが札を突き抜けていくように、現在地を中心に大きくする。半透明にして消す
  /// やり方は、ガラス調の札(背景のぼかし)にかけると重いので使わない。
  /// [at] は、child の左上の位置(モックの座標)。
  Widget _pushForDive(
    Widget child, {
    required Offset here,
    Offset at = Offset.zero,
  }) => AnimatedBuilder(
    animation: _dive,
    builder: (context, child) {
      if (_dive.value == 0) return child!;
      return Transform.scale(
        scale: DiveCamera.at(_plan, _dive.value).hud,
        alignment: Alignment.topLeft,
        origin: here - at,
        child: child,
      );
    },
    child: child,
  );

  /// 地図の絵。段が変わったときだけ、新しい絵を上に重ねて 200ms で出す。
  Widget _map(BuildContext context, Journey j) {
    final t = MockTokens.of(context),
        style = DefaultTextStyle.of(context).style;
    // 区間・全体の段から押したときは、その絵から街路の段へ寄ってから降りる。
    final region = switch (j.zoom) {
      MapZoom.street => null,
      MapZoom.leg => RegionPainter(j, t, style, world: false, draw: _legDraw),
      MapZoom.world => RegionPainter(j, t, style, world: true, draw: _legDraw),
    };
    return AnimatedSwitcher(
      duration: Motion.fadeMs,
      switchInCurve: Curves.easeOut,
      // 不透明な絵どうしなので、古い絵は下に残したままにして、新しい絵だけをフェードで出す。
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation.status == AnimationStatus.reverse
            ? const AlwaysStoppedAnimation(1)
            : animation,
        child: child,
      ),
      child: CustomPaint(
        key: ValueKey(j.zoom),
        painter: _scene(j, t, _dive, region),
        size: Size.infinite,
      ),
    );
  }

  /// 地図の painter。降りている間は、カメラつきで描く。
  DiveScenePainter _scene(
    Journey j,
    MockTokens t,
    Animation<double> dive,
    CustomPainter? region,
  ) => DiveScenePainter(
    journey: j,
    tokens: t,
    dive: dive,
    plan: _plan,
    turn: StreetPainter.turnToFace(j),
    region: region,
    regionHere: _hereOnScreen(j),
  );

  /// 現在地が、いまの段で画面のどこにあるか(モックの座標)。
  Offset _hereOnScreen(Journey j) => switch (j.zoom) {
    MapZoom.street => focus,
    MapZoom.leg => RegionView(j, world: false).at(j.here),
    MapZoom.world => RegionView(j, world: true).at(j.here),
  };

  /// カメラが現在地へ降りてから、Street View を開く。index.html の `openStreet` に当たる。
  ///
  /// 読み込みは、降りはじめるのと同時に始める。降りきったら画面を替え、風景が届くまでは
  /// 降りきった地図の絵を出したまま待つ。動きを減らす設定のときは、降りずにすぐ開く。
  Future<void> _openStreetView(Journey j) async {
    if (_opening) return;
    _opening = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    final t = MockTokens.of(context),
        style = DefaultTextStyle.of(context).style;
    final animate = !reducedMotionOf(context);
    final box = _stackKey.currentContext!.findRenderObject()! as RenderBox;

    final (at, heading) = j.hereOnEarth;
    final session = StreetViewSession(at, heading: heading);
    try {
      Widget? held;
      if (animate) {
        setState(() => _plan = DivePlan(fromRegion: j.zoom != MapZoom.street));
        _dive.duration = _plan.duration;
        await _dive.forward(from: 0);
        if (!mounted) return;
        // 降りきった絵。画面が替わっても同じ場所に同じ絵が出るよう、モックの画面の
        // 位置と大きさ(端末に合わせて拡大してある)をそのまま写す。
        held = Transform(
          transform: box.getTransformTo(null),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: box.size,
              child: RepaintBoundary(
                child: DefaultTextStyle(
                  style: style,
                  child: CustomPaint(
                    painter: _scene(
                      j,
                      t,
                      const AlwaysStoppedAnimation(1),
                      null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      final closed = navigator.push(
        streetViewRoute(
          session: session,
          haze: t.land,
          held: held,
          animate: animate,
        ),
      );
      // 新しい画面の下に隠れたら、地図を元に戻しておく。閉じたときは、動かさずに地図が出る。
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) _dive.value = 0;
      await closed;
    } finally {
      _opening = false;
    }
  }
}

/// 着地のあと、決めた時刻に出す。rise は下から 12px 上がりながら(320ms)、そうでなければフェードだけ(200ms)。
class _Stagger extends StatelessWidget {
  const _Stagger(
    this.intro, {
    required this.at,
    required this.child,
    this.rise = true,
  });

  final ValueListenable<double> intro;
  final double at;
  final bool rise;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: intro,
      builder: (context, ms, child) {
        final u = ease(
          rise ? Motion.rise : Curves.easeOut,
          (ms - at) / (rise ? 320 : 200),
        );
        if (u >= 1) return child!;
        return Opacity(
          opacity: u,
          child: Transform.translate(
            offset: Offset(0, rise ? 12 * (1 - u) : 0),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// 上の札。次の宿場の名前と街、残りの km、この区間の進み具合、通算。
class _TopCard extends StatelessWidget {
  const _TopCard(this.j);

  final Journey j;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context),
        n = j.passed.length,
        beads = n.clamp(0, 5);
    final status = j.leftKm <= 0
        ? '到着'
        : j.day == 1 && j.progress == 0
        ? 'きょう出発'
        : 'この調子で約 ${j.daysLeft} 日';
    return Glass(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                spacing: 4,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('次の宿場 · ${j.leg.goal.town}', style: t.secondary),
                  Row(
                    spacing: 4,
                    children: [
                      const PathIcon(
                        IconPaths.flag,
                        size: 16,
                        strokeWidth: 2.4,
                      ),
                      Text(
                        j.leg.goal.name,
                        style: TextStyle(
                          fontSize: t.fsM,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Column(
                spacing: 4,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('あと', style: t.secondary),
                  // 画面でいちばん大きい数字。
                  Text.rich(
                    TextSpan(
                      text: j.leftKm.toStringAsFixed(1),
                      style: t.display(t.fsXl),
                      children: [TextSpan(text: ' km', style: _unit(t))],
                    ),
                  ),
                ],
              ),
            ],
          ),
          Row(
            children: [
              // 通った宿場の珠(直近の 5 つまで)。古いほど薄い。
              for (var i = 0; i < beads; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Opacity(
                    opacity: 1 - (beads - 1 - i) * 0.17,
                    child: CircleAvatar(radius: 3, backgroundColor: t.accent),
                  ),
                ),
              if (beads > 0) const SizedBox(width: 2),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: j.fraction,
                    minHeight: 8,
                    backgroundColor: t.trackBg,
                    color: t.accent,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.ink, width: 2),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text.rich(
                TextSpan(
                  text: '通算 ${j.totalKm.toStringAsFixed(1)} km',
                  style: TextStyle(
                    fontSize: t.fsS,
                    fontWeight: FontWeight.w600,
                  ),
                  children: [TextSpan(text: ' · 宿場 $n', style: t.secondary)],
                ),
              ),
              Text(status, style: t.secondary),
            ],
          ),
        ],
      ),
    );
  }
}

TextStyle _unit(MockTokens t) => TextStyle(
  fontSize: t.fsS,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
  color: t.sec,
);

/// スポーン地点の札。スポーンした直後だけ出る。× で閉じる。
class _SpawnCard extends StatelessWidget {
  const _SpawnCard({
    required this.open,
    required this.onClose,
    required this.slotKey,
    required this.intro,
  });

  final bool open;
  final VoidCallback onClose;
  final GlobalKey slotKey;
  final ValueListenable<double> intro;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    // 閉じるときは、0.97 へ縮みながら 160ms で消える。
    return IgnorePointer(
      ignoring: !open,
      child: AnimatedOpacity(
        opacity: open ? 1 : 0,
        duration: Motion.exitMs,
        curve: Motion.pop,
        child: AnimatedScale(
          scale: open ? 1 : 0.97,
          duration: Motion.exitMs,
          curve: Motion.pop,
          alignment: Alignment.topCenter,
          child: Glass(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 16),
            child: Column(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('スポーン地点 · 1 日目', style: t.secondary),
                    IconButton(
                      onPressed: onClose,
                      tooltip: '閉じる',
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      padding: EdgeInsets.zero,
                      icon: PathIcon(IconPaths.close, size: 18, color: t.ink),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // 着地の動きの間は、中央に出した地名がここへ飛んでくる。着くまでは場所だけ取っておく。
                      ValueListenableBuilder(
                        valueListenable: intro,
                        builder: (context, ms, child) => Visibility.maintain(
                          visible: ms >= Motion.afterCard + _HeroName.flyMs,
                          child: child!,
                        ),
                        child: Text(
                          spawnPlace.name,
                          key: slotKey,
                          style: t.display(t.fsL),
                        ),
                      ),
                      Text(
                        spawnPlace.country,
                        style: TextStyle(
                          fontSize: t.fsS,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'ここから 1 本の道が始まります。',
                    style: t.secondary.copyWith(height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 着地で中央に出す地名。このあと、スポーン地点の札の中へ縮みながら収まる。
///
/// 画面をまたがないので Hero は使わず、出発点と行き先の位置を測って自前で補間する。
class _HeroName extends StatelessWidget {
  const _HeroName({
    required this.intro,
    required this.stackKey,
    required this.slotKey,
    required this.nameKey,
  });

  final ValueListenable<double> intro;
  final GlobalKey stackKey, slotKey, nameKey;

  static const double flyMs = 520;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return ValueListenableBuilder(
      valueListenable: intro,
      builder: (context, ms, _) {
        if (ms < Motion.afterName || ms >= Motion.afterCard + flyMs) {
          return const SizedBox.shrink();
        }
        final appear = ease(Motion.rise, (ms - Motion.afterName) / 320);
        final fly = ease(Motion.rise, (ms - Motion.afterCard) / flyMs);

        // 地名を、札の中の置き場所へ運ぶ。位置は、前のフレームの配置から測る。
        var shift = Offset.zero, scale = 1.0;
        final stack = stackKey.currentContext?.findRenderObject();
        final from = nameKey.currentContext?.findRenderObject() as RenderBox?;
        final to = slotKey.currentContext?.findRenderObject() as RenderBox?;
        if (fly > 0 && stack != null && from != null && to != null) {
          final a = from.localToGlobal(Offset.zero, ancestor: stack);
          final b = to.localToGlobal(Offset.zero, ancestor: stack);
          shift = (b - a) * fly;
          scale = lerpDouble(1, to.size.height / from.size.height, fly)!;
        }
        final halo = Shadow.lerpList(t.hudHalo, const [], fly)!;
        return Positioned(
          left: 0,
          right: 0,
          top: 282 + 12 * (1 - appear),
          child: IgnorePointer(
            child: Opacity(
              opacity: appear,
              child: Column(
                spacing: 8,
                children: [
                  Opacity(
                    opacity:
                        1 - ease(Curves.easeOut, (ms - Motion.afterCard) / 200),
                    child: Text(
                      spawnPlace.country,
                      style: TextStyle(
                        fontSize: t.fsS,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.08 * t.fsS,
                        shadows: t.hudHalo,
                      ),
                    ),
                  ),
                  // 測る目印(key)は、動かす transform の外に置く。中に置くと、動かした結果を測ってしまう。
                  SizedBox(
                    key: nameKey,
                    child: Transform(
                      transform: Matrix4.translationValues(
                        shift.dx,
                        shift.dy,
                        0,
                      )..scaleByDouble(scale, scale, 1, 1),
                      child: Text(
                        spawnPlace.name,
                        style: t.display(t.fsXl).copyWith(shadows: halo),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 縮尺の物差し。
class _ScaleBar extends StatelessWidget {
  const _ScaleBar(this.j);

  final Journey j;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    final (label, width) = switch (j.zoom) {
      MapZoom.street => ('200 m', 200 * streetPxPerM),
      MapZoom.leg || MapZoom.world => () {
        final view = RegionView(j, world: j.zoom == MapZoom.world);
        return ('${view.niceKm} km', view.niceKm * view.scale);
      }(),
    };
    return Column(
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: t.fsS,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
        Container(
          width: width.roundToDouble(),
          height: 6,
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: t.ink, width: 2),
              right: BorderSide(color: t.ink, width: 2),
              bottom: BorderSide(color: t.ink, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

/// 左下の数字。今日の歩数、今日の km、歩きはじめてからの日数。
class _Stats extends StatelessWidget {
  const _Stats(this.j);

  final Journey j;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    Widget stat(String value, String label) => Column(
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: t.display(t.fsL).copyWith(shadows: t.hudHalo)),
        Text(
          label,
          style: TextStyle(
            fontSize: t.fsS,
            fontWeight: FontWeight.w600,
            shadows: t.hudHalo,
          ),
        ),
      ],
    );
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        stat(_thousands(j.todaySteps), '今日の歩数'),
        stat(j.today.toStringAsFixed(1), '今日の km'),
        stat('${j.day}', '日目'),
      ],
    );
  }
}

/// 3 桁ごとに区切る。
String _thousands(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// 地図の縮尺を切り替えるレール。上が寄り(街路)、下が引き(全体)。
class _ZoomRail extends StatelessWidget {
  const _ZoomRail(this.j);

  final Journey j;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    Widget seg(MapZoom z, String label) {
      final on = j.zoom == z;
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          onTap: () => j.setZoom(z),
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? t.pin : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: t.fsS,
                fontWeight: FontWeight.w600,
                color: on ? t.pinFg : t.ink,
              ),
            ),
          ),
        ),
      );
    }

    return Glass(
      radius: BorderRadius.circular(26),
      padding: const EdgeInsets.all(3),
      child: Column(
        spacing: 2,
        children: [
          seg(MapZoom.street, '街路'),
          seg(MapZoom.leg, '区間'),
          seg(MapZoom.world, '全体'),
        ],
      ),
    );
  }
}

/// 一覧のシートの頭。シートそのものは、この spike では作っていない。
class _SheetHead extends StatelessWidget {
  const _SheetHead(this.j);

  final Journey j;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context), n = j.todayPois.length;
    final label = j.zoom == MapZoom.world
        ? 'これまでの道 · 宿場 ${j.passed.length}'
        : '今日の道 · ${n > 0 ? '$n か所' : 'まだありません'}';
    return Glass(
      radius: const BorderRadius.vertical(top: Radius.circular(20)),
      shadow: const BoxShadow(
        color: Color.fromRGBO(60, 50, 30, 0.1),
        offset: Offset(0, -6),
        blurRadius: 24,
      ),
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(19, 5, 19, 0),
          child: Column(
            spacing: 6,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: t.mapOff,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const PathIcon(IconPaths.up, size: 16, strokeWidth: 2.6),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// タブバー。プロフィールは、この spike では作っていない。
class _NavBar extends StatelessWidget {
  const _NavBar();

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    Widget tab(String label, String icon, bool on) {
      final color = on ? t.navOn : t.navOff;
      return SizedBox(
        width: 120,
        child: Column(
          spacing: 4,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PathIcon(icon, color: color),
            Text(
              label,
              style: TextStyle(
                fontSize: t.fsS,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return ClipRect(
      child: BackdropFilter(
        filter: t.blur,
        child: Container(
          height: 84,
          padding: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: t.card,
            border: Border(top: BorderSide(color: t.navLine)),
          ),
          child: Row(
            spacing: 32,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              tab('マップ', IconPaths.tabMap, true),
              tab('プロフィール', IconPaths.tabProfile, false),
            ],
          ),
        ),
      ),
    );
  }
}

class _Credit extends StatelessWidget {
  const _Credit();

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '© OpenStreetMap',
        style: TextStyle(fontSize: t.fsS, height: 1.4),
      ),
    );
  }
}

/// 次の宿場が画面の外にあるとき、その方角と残りを画面の端に出す札。
class _GoalPill extends StatelessWidget {
  const _GoalPill({required this.km, required this.angle});

  final double km;
  final double angle;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return Container(
      width: 112,
      height: 44,
      decoration: BoxDecoration(
        color: t.pin,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [t.shadow],
      ),
      child: Row(
        spacing: 8,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Transform.rotate(
            angle: angle,
            child: PathIcon(
              IconPaths.arrow,
              size: 16,
              strokeWidth: 2.6,
              color: t.pinFg,
            ),
          ),
          PathIcon(IconPaths.flag, size: 14, strokeWidth: 2.6, color: t.pinFg),
          Text(
            '${km.toStringAsFixed(1)} km',
            style: TextStyle(
              fontSize: t.fsS,
              fontWeight: FontWeight.w600,
              color: t.pinFg,
            ),
          ),
        ],
      ),
    );
  }
}
