// lib/logic/ai_export/ai_lap_sections.dart

// [追加] AI集計 段階1 Step1: レースのラップから区間（前半3F・中盤・上り3F・前後差）を出す。設計書 2-4 のとおり (v.2026.12.14+26121401)
// 画面・DB・通信に触れない純粋な関数だけを置く。

/// 中盤の状態。
enum AiMiddleStatus {
  /// 中盤を出せた。
  ok,

  /// 距離が短く、中盤の区間が無い（1150m以下）。
  none,

  /// ラップの数と距離が合わない（ラップが無いときも含む）。
  invalid,
}

/// 中盤の状態の表記。出せたときは空文字。
String aiMiddleStatusLabel(AiMiddleStatus status) {
  switch (status) {
    case AiMiddleStatus.ok:
      return '';
    case AiMiddleStatus.none:
      return '中盤なし';
    case AiMiddleStatus.invalid:
      return '計算不可';
  }
}

/// 1つのレースのラップの区間。
class AiLapSections {
  /// レースの距離（m）。
  final int distance;

  /// 先頭の馬の区間タイム（秒。前から順）。
  final List<double> laps;

  /// 各ラップの距離（m）。ラップの数と距離が合わないときは空。
  final List<int> lapLengths;

  /// 前半3F（ペースの括弧の値。netkeiba の値）。無いときは null。
  final double? first3f;

  /// 上り3F（ペースの括弧の値。netkeiba の値）。無いときは null。
  final double? last3f;

  /// 中盤の状態。
  final AiMiddleStatus middleStatus;

  /// 中盤の始まり（スタートからの距離 m）。中盤が無いときは null。
  final int? middleStart;

  /// 中盤の終わり（スタートからの距離 m）。中盤が無いときは null。
  final int? middleEnd;

  /// 中盤のラップの合計（秒。小数1桁）。中盤が無いときは null。
  final double? middleTotal;

  const AiLapSections({
    required this.distance,
    required this.laps,
    required this.lapLengths,
    required this.first3f,
    required this.last3f,
    required this.middleStatus,
    required this.middleStart,
    required this.middleEnd,
    required this.middleTotal,
  });

  /// 中盤の1Fあたりの平均（秒。小数2桁）。中盤が無いときは null。
  double? get middlePerFurlong {
    if (middleTotal == null || middleStart == null || middleEnd == null) return null;
    final furlongs = (middleEnd! - middleStart!) / 200;
    if (furlongs <= 0) return null;
    return (middleTotal! / furlongs * 100).round() / 100;
  }

  /// 中盤の区間の表記（例「600〜1000m」）。中盤が無いときは null。
  String? get middleRangeLabel {
    if (middleStart == null || middleEnd == null) return null;
    return '$middleStart〜${middleEnd}m';
  }

  /// 前後差（上り3F−前半3F。秒。小数1桁）。どちらかが無いときは null。
  double? get frontBackDiff {
    if (first3f == null || last3f == null) return null;
    return ((last3f! - first3f!) * 10).round() / 10;
  }
}

/// レースのラップ（RaceResult.lapTimes の「ラップ:」の行）を秒の並びにする。無ければ空。
List<double> aiLapsOf(List<String> lapTimes) {
  for (final line in lapTimes) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('ラップ')) continue;
    final colon = trimmed.indexOf(':');
    final body = colon >= 0 ? trimmed.substring(colon + 1) : trimmed;
    return RegExp(r'\d+\.\d+').allMatches(body).map((m) => double.parse(m.group(0)!)).toList();
  }
  return const [];
}

/// レースのペース（RaceResult.lapTimes の「ペース:」の行の末尾の括弧「(33.7-35.3)」）から前半3F・上り3Fを読む。無ければ null。
({double first3f, double last3f})? aiPaceFirstLast3fOf(List<String> lapTimes) {
  for (final line in lapTimes) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('ペース')) continue;
    final m = RegExp(r'\(\s*(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)\s*\)').firstMatch(trimmed);
    if (m == null) continue;
    return (first3f: double.parse(m.group(1)!), last3f: double.parse(m.group(2)!));
  }
  return null;
}

/// 各ラップの距離（m）。距離が200で割り切れるときは全部200m、割り切れないときは最初のラップだけ余りの距離（100m・150mなど）。
/// ラップの数と距離が合わないときは空。
List<int> aiLapLengthsOf(int distance, int lapCount) {
  if (distance <= 0 || lapCount <= 0) return const [];
  final rest = distance % 200;
  final firstLength = rest == 0 ? 200 : rest;
  final expectedCount = (distance - firstLength) ~/ 200 + 1;
  if (lapCount != expectedCount) return const [];
  return List<int>.generate(lapCount, (i) => i == 0 ? firstLength : 200);
}

/// ラップの区間を出す。
/// - 前半3F・上り3F：ペースの括弧の値をそのまま使う。
/// - 中盤：最初の3つのラップ（前半3F）の後から、最後の3つのラップ（上り3F）の前までのラップの合計。
///   距離が200で割り切れるときは「600m地点から 距離−600m 地点まで」と同じ（1600m＝600〜1000m、1400m＝600〜800m）。
///   1200m（ラップが6つで、最初が200m）は区間が無いので、400〜800mの2Fとする。
///   ラップが6つ以下のほかの距離（1150m以下）は中盤なし。
/// - ラップの数と距離が合わないときは、中盤を「計算不可」にする（前半3F・上り3Fは括弧の値を出す）。
AiLapSections aiLapSectionsOf({required int distance, required List<String> lapTimes}) {
  final laps = aiLapsOf(lapTimes);
  final pace = aiPaceFirstLast3fOf(lapTimes);
  final lengths = aiLapLengthsOf(distance, laps.length);

  if (lengths.isEmpty) {
    return AiLapSections(
      distance: distance,
      laps: laps,
      lapLengths: const [],
      first3f: pace?.first3f,
      last3f: pace?.last3f,
      middleStatus: AiMiddleStatus.invalid,
      middleStart: null,
      middleEnd: null,
      middleTotal: null,
    );
  }

  final n = laps.length;
  int from;
  int to;
  if (n == 6 && lengths.first == 200) {
    from = 2;
    to = 4;
  } else {
    from = 3;
    to = n - 3;
  }

  if (to <= from) {
    return AiLapSections(
      distance: distance,
      laps: laps,
      lapLengths: lengths,
      first3f: pace?.first3f,
      last3f: pace?.last3f,
      middleStatus: AiMiddleStatus.none,
      middleStart: null,
      middleEnd: null,
      middleTotal: null,
    );
  }

  var start = 0;
  for (var i = 0; i < from; i++) {
    start += lengths[i];
  }
  var end = start;
  var total = 0.0;
  for (var i = from; i < to; i++) {
    end += lengths[i];
    total += laps[i];
  }

  return AiLapSections(
    distance: distance,
    laps: laps,
    lapLengths: lengths,
    first3f: pace?.first3f,
    last3f: pace?.last3f,
    middleStatus: AiMiddleStatus.ok,
    middleStart: start,
    middleEnd: end,
    middleTotal: (total * 10).round() / 10,
  );
}
