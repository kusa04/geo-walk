import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../fake_data.dart';
import '../geo.dart';
import '../motion.dart';
import '../tokens.dart';
import '../widgets.dart';

/// 宿場に着いたときのモーダル。何番目の宿場か、通算の距離と日数、次の宿場の候補を出す。
///
/// 候補を選ぶと [onDepart] が呼ばれ、そこから次の leg が始まる。
/// 中身は引数で受け取る。消えていく間も、着いた宿場の名前のまま出しておくため。
class ArrivalModal extends StatelessWidget {
  const ArrivalModal({
    super.key,
    required this.station,
    required this.count,
    required this.totalKm,
    required this.day,
    required this.candidates,
    required this.backDir,
    required this.onDepart,
  });

  final Place station;

  /// 何番目の宿場か。
  final int count;
  final double totalKm;
  final int day;
  final List<Leg> candidates;

  /// 来た道の方角。
  final String backDir;
  final ValueChanged<Leg> onDepart;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return ColoredBox(
      color: t.scrim,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          // 箱は、0.95 から 240ms で出る(pop)。
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.popMs,
            curve: Motion.pop,
            builder: (context, u, child) => Opacity(
              opacity: u,
              child: Transform.scale(scale: 0.95 + 0.05 * u, child: child),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [t.modalShadow],
              ),
              child: Column(
                spacing: 20,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_header(t), _candidates(t)],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(MockTokens t) => Column(
    spacing: 12,
    children: [
      const SizedBox(width: 152, height: 88, child: _Badge()),
      Column(
        spacing: 4,
        children: [
          Text(
            '${station.name}に到着',
            textAlign: TextAlign.center,
            style: t.display(t.fsL).copyWith(height: 1.3),
          ),
          Text(
            '$count つ目の宿場 · 通算 ${totalKm.round()} km · $day 日目',
            textAlign: TextAlign.center,
            style: t.secondary.copyWith(height: 1.5),
          ),
        ],
      ),
    ],
  );

  Widget _candidates(MockTokens t) => Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '次の宿場',
              style: TextStyle(
                fontSize: t.fsS,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.08 * t.fsS,
              ),
            ),
            Text('道はここから続きます', style: t.secondary),
          ],
        ),
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: t.groupBg,
          child: Column(
            children: [
              for (final (i, c) in candidates.indexed)
                _CandidateRow(
                  leg: c,
                  from: station,
                  divider: i > 0,
                  onTap: () => onDepart(c),
                ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          '来た道のある$backDirは、候補に入りません。',
          style: t.secondary.copyWith(height: 1.5),
        ),
      ),
    ],
  );
}

/// 候補の 1 行。方角の矢印、名前と街、道のりと日数の目安。
class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    required this.leg,
    required this.from,
    required this.divider,
    required this.onTap,
  });

  final Leg leg;
  final Place from;
  final bool divider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    final d = kmPlane(leg.goal.ll) - kmPlane(from.ll);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          border: divider ? Border(top: BorderSide(color: t.rule)) : null,
        ),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: t.ink, width: 1.5),
              ),
              child: Transform.rotate(
                angle: math.atan2(d.dx, -d.dy),
                child: const PathIcon(
                  IconPaths.arrow,
                  size: 16,
                  strokeWidth: 2.4,
                ),
              ),
            ),
            Expanded(
              child: Column(
                spacing: 4,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    leg.goal.name,
                    style: TextStyle(
                      fontSize: t.fsM,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    '${leg.goal.town} · ${leg.dir}',
                    style: t.secondary.copyWith(height: 1.2),
                  ),
                ],
              ),
            ),
            Column(
              spacing: 4,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${leg.km.round()} km',
                  style: t.display(t.fsM).copyWith(height: 1.2),
                ),
                Text(
                  '約 ${(leg.km / pacePerDay).round()} 日',
                  style: t.secondary.copyWith(height: 1.2),
                ),
              ],
            ),
            PathIcon(IconPaths.right, size: 14, strokeWidth: 2.6, color: t.sec),
          ],
        ),
      ),
    );
  }
}

/// 到着の印。朱の丸にチェック、まわりに星が 4 つ。
///
/// モックの星は、少し遅れて 1 つずつ出る(spark)。ここでは 1 本の進み具合から、星ごとの区間を切り出している。
class _Badge extends StatelessWidget {
  const _Badge();

  // 星の大きさ、位置、出はじめる時刻(ms)。
  static const _sparks = [
    (16.0, 12.0, 12.0, 140.0),
    (12.0, 128.0, 4.0, 180.0),
    (16.0, 132.0, 52.0, 210.0),
    (12.0, 4.0, 60.0, 230.0),
  ];

  @override
  Widget build(BuildContext context) {
    final t = MockTokens.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 750),
      duration: const Duration(milliseconds: 750),
      builder: (context, ms, child) => Stack(
        children: [
          child!,
          for (final (size, left, top, delay) in _sparks)
            Positioned(
              left: left,
              top: top,
              child: () {
                final u = ease(Motion.pop, (ms - delay) / 520);
                return Opacity(
                  opacity: u,
                  child: Transform.rotate(
                    angle: -20 * math.pi / 180 * (1 - u),
                    child: Transform.scale(
                      scale: 0.6 + 0.4 * u,
                      child: PathIcon(
                        IconPaths.star,
                        size: size,
                        color: t.star,
                        filled: true,
                      ),
                    ),
                  ),
                );
              }(),
            ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 40,
            top: 8,
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: t.accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: t.accent.withValues(alpha: 0.22),
                    blurRadius: 32,
                    spreadRadius: 8,
                  ),
                ],
              ),
              child: const PathIcon(
                IconPaths.check,
                size: 32,
                strokeWidth: 2.8,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
