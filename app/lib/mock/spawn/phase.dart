import 'camera.dart';

/// 初回起動の一連の相。時刻はどれも、起動してからの ms。
///
/// sealed なので、`switch` で相を分けるとき、書き忘れた相があれば解析で分かる。
sealed class SpawnPhase {
  const SpawnPhase();
}

/// title sequence。白 → ping → wordmark → wipe。
final class TitlePhase extends SpawnPhase {
  const TitlePhase(this.startedAt);

  final double startedAt;
}

/// attract mode。世界が流れ続け、「スポーンする」が押されるのを待つ。通信はしない。
final class AttractPhase extends SpawnPhase {
  const AttractPhase({required this.ctaAt});

  /// 「スポーンする」を出す時刻。
  final double ctaAt;
}

/// 待ちの相。「スポーンする」が押され、応答を待っている。
final class WaitingPhase extends SpawnPhase {
  const WaitingPhase(this.startedAt);

  final double startedAt;
}

/// 飛ぶ相。場所が決まり、カメラが世界 → 区間 → 街路と寄っていく。
final class FlyingPhase extends SpawnPhase {
  const FlyingPhase(this.startedAt, this.plan);

  final double startedAt;
  final FlightPlan plan;
}

/// 着地した。地名 → 上の札 → スポーン地点の札 → 道具 → タブバーの順に出している途中。
final class LandedPhase extends SpawnPhase {
  const LandedPhase(this.landedAt, this.plan);

  final double landedAt;
  final FlightPlan plan;
}

/// 出そろった。ここからは、ふつうのマップの画面。
final class DonePhase extends SpawnPhase {
  const DonePhase();
}
