// lib/logic/ai_export/ai_index_spread.dart

import 'dart:math' show sqrt;

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart'
    show aiIntervalDays, aiTurfTypeOf, aiVenueNameOfRaceId;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart' show AiAptitudeRunner;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_head_to_head.dart' show aiRunnerLabelOf;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/models/horse_simulation_params_model.dart';
import 'package:hetaumakeiba_v2/models/horse_speed_index_model.dart';

// [追加] AI集計 段階3 Step2: 指数の横並び・順位・偏差値・目安の印と、1年以内の大敗した走の条件（今回と違う条件）を、出走馬（AiAptitudeRunner）から作る。設計書 2-8・2-9・12章のとおり (v.2026.12.15+26121507)
// 画面・DB・通信に触れない純粋な関数だけを置く。過去の結果（過去10年）と、出走していない馬のレース結果は使わない。

// ---------------------------------------------------------------------------
// 決まり（設計書 2-8・2-9）
// ---------------------------------------------------------------------------

/// 偏差値を出すのに要る、値のある馬の数（これ未満なら偏差値を出さない）。
const int aiIndexMinRunners = 3;

/// 目安の印：高い側（偏差値を10倍した整数。この値以上）。
const int aiIndexHighDeviationTenths = 650;

/// 目安の印：低い側（偏差値を10倍した整数。この値以下）。
const int aiIndexLowDeviationTenths = 350;

/// 目安の印の名前（高い側）。
const String aiIndexHighLabel = '高い側に離れている';

/// 目安の印の名前（低い側）。
const String aiIndexLowLabel = '低い側に離れている';

/// スピード指数の信頼度が低いとする境（信頼度を100倍した整数。この値未満）。
const int aiLowConfidenceHundredths = 60;

/// スピード指数の信頼度が低いとする走数（この走数以下）。
const int aiLowConfidenceMaxRuns = 3;

/// 注記：信頼度が低い。
const String aiLowConfidenceLabel = '信頼度が低い';

/// タイム指数の近走平均に使う走の数。
const int aiTimeIndexRecentRuns = 3;

/// 大敗した走を見る期間（今回の日からの日数。この日数以内）。
const int aiBigLossDays = 365;

/// 今回と違う条件：距離の差（m。この値以上なら違う）。
const int aiBigLossDistanceWidth = 200;

/// 今回と違う条件：斤量の差（今回より重い kg を10倍した整数。この値以上なら違う）。
const int aiBigLossWeightTenths = 20;

/// 今回と違う条件が1つも当てはまらないとき。
const String aiNoDifferenceLabel = '違いなし';

/// 1年以内に大敗した走が無い馬。
const String aiNoBigLossLabel = '対象なし';

// ---------------------------------------------------------------------------
// 並べる指数（設計書 2-8）
// ---------------------------------------------------------------------------

/// 順位と偏差値を出す指数。[decimals] は値を書く小数の桁（順位はこの桁で同じ値なら同じ順位）。
enum AiSpreadIndex {
  speedBest('スピード指数のベスト', 2),
  speedRecentAverage('スピード指数の近走平均', 2),
  speedTrend('スピード指数のトレンド', 2),
  tenAccel('テン加速', 2),
  finishingPower('末脚', 2),
  stamina('スタミナ', 2),
  timeIndexBest('タイム指数の最高', 0),
  timeIndexRecentAverage('タイム指数の近3走平均', 1);

  const AiSpreadIndex(this.label, this.decimals);

  /// 名前。
  final String label;

  /// 値を書く小数の桁。
  final int decimals;
}

// ---------------------------------------------------------------------------
// 結果の入れ物（指数の横並び）
// ---------------------------------------------------------------------------

/// 1頭の1つの指数の値・順位・偏差値。
class AiIndexValue {
  /// 値（無ければ null）。
  final double? value;

  /// 順位（値の大きい順。同じ値は同じ順位〈小さい方〉。値が無ければ null）。
  final int? rank;

  /// 偏差値を10倍した整数（出さないときは null）。
  final int? deviationTenths;

  const AiIndexValue({this.value, this.rank, this.deviationTenths});

  /// 偏差値（小数1桁。出さないときは null）。
  double? get deviation => deviationTenths == null ? null : deviationTenths! / 10;

  /// 高い側に離れている（偏差値65以上）か。
  bool get isHigh => deviationTenths != null && deviationTenths! >= aiIndexHighDeviationTenths;

  /// 低い側に離れている（偏差値35以下）か。
  bool get isLow => deviationTenths != null && deviationTenths! <= aiIndexLowDeviationTenths;

  /// 目安の印の名前（無ければ null）。
  String? get markLabel => isHigh ? aiIndexHighLabel : (isLow ? aiIndexLowLabel : null);
}

/// 1つの指数の、値のある馬の数・平均・標準偏差（母標準偏差）。
class AiIndexColumn {
  /// 指数。
  final AiSpreadIndex kind;

  /// 値のある馬の数。
  final int count;

  /// 平均（値のある馬が無ければ null）。
  final double? mean;

  /// 母標準偏差（値のある馬が無ければ null）。
  final double? standardDeviation;

  /// 偏差値を出したか（値のある馬が3頭以上で、値が全部同じではない）。
  final bool hasDeviation;

  const AiIndexColumn({
    required this.kind,
    required this.count,
    required this.mean,
    required this.standardDeviation,
    required this.hasDeviation,
  });
}

/// 1頭の指数の横並び。
class AiIndexSpreadRow {
  /// 今回の出走馬。
  final AiAptitudeRunner runner;

  /// 指数ごとの値・順位・偏差値（AiSpreadIndex の全部が入る）。
  final Map<AiSpreadIndex, AiIndexValue> values;

  /// タイム指数の近3走平均に使った走の数（0〜3。3走に足りなければその数）。
  final int timeIndexRecentCount;

  /// 芝の走数（今回の日より前の全期間）。
  final int turfRunCount;

  /// ダの走数（今回の日より前の全期間）。
  final int dirtRunCount;

  const AiIndexSpreadRow({
    required this.runner,
    required this.values,
    required this.timeIndexRecentCount,
    required this.turfRunCount,
    required this.dirtRunCount,
  });

  /// 「馬番 馬名」。
  String get label => aiRunnerLabelOf(runner);

  /// スピード指数（無いとき、計算に使った走数が0のときは null）。
  HorseSpeedIndex? get speedIndex => aiSpeedIndexOf(runner);

  /// 展開指数（無ければ null）。
  HorseSimulationParams? get simulationParams => runner.simulationParams;

  /// スピード指数があるか。
  bool get hasSpeedIndex => speedIndex != null;

  /// 展開指数があるか。
  bool get hasSimulationParams => simulationParams != null;

  /// スピード指数の信頼度が低い（信頼度0.6未満、または走数3以下）か。スピード指数が無ければ false。
  bool get isSpeedLowConfidence {
    final s = speedIndex;
    if (s == null) return false;
    return (s.confidence * 100).round() < aiLowConfidenceHundredths || s.sampleCount <= aiLowConfidenceMaxRuns;
  }

  /// 注記（スピード指数が無い・信頼度が低い、展開指数が無い）。無ければ空。
  List<String> get notes => [
        if (!hasSpeedIndex) 'スピード指数：$aiNoDataLabel',
        if (isSpeedLowConfidence) 'スピード指数：$aiLowConfidenceLabel',
        if (!hasSimulationParams) '展開指数：$aiNoDataLabel',
      ];

  /// [kind] の値・順位・偏差値。
  AiIndexValue valueOf(AiSpreadIndex kind) => values[kind]!;
}

/// 目安の印の付いた1頭の1つの指数。
class AiIndexMark {
  /// 指数。
  final AiSpreadIndex kind;

  /// その馬の横並び。
  final AiIndexSpreadRow row;

  const AiIndexMark({required this.kind, required this.row});

  /// その指数の値・順位・偏差値。
  AiIndexValue get value => row.valueOf(kind);
}

// ---------------------------------------------------------------------------
// 結果の入れ物（大敗した走の条件）
// ---------------------------------------------------------------------------

/// 1年以内の大敗した走1つと、今回と違う条件。
class AiBigLossRun {
  /// その走の事実。
  final AiHorseRunFact fact;

  /// 今回の日からの日数。
  final int daysBefore;

  /// 今回との距離の差（その走−今回。m。読めなければ null）。
  final int? distanceDiff;

  /// 今回との斤量の差（その走−今回。kg を10倍した整数。どちらかが無ければ null）。
  final int? carriedWeightDiffTenths;

  /// 今回と違う条件（当てはまる順。当てはまらなければ空）。
  final List<String> differences;

  const AiBigLossRun({
    required this.fact,
    required this.daysBefore,
    required this.distanceDiff,
    required this.carriedWeightDiffTenths,
    required this.differences,
  });

  /// 今回と違う条件を「・」でつないだもの（当てはまらなければ「違いなし」）。
  String get differenceText => differences.isEmpty ? aiNoDifferenceLabel : differences.join('・');

  /// 間隔が中10週以上（休み明け）か。間隔が無ければ false。
  bool get isLongRest => fact.intervalWeeks != null && fact.intervalWeeks! >= aiSpellResetWeeks;
}

/// 1頭の、1年以内の大敗した走（新しい順）。
class AiBigLossRunner {
  /// 今回の出走馬。
  final AiAptitudeRunner runner;

  /// 大敗した走（新しい順）。無ければ空。
  final List<AiBigLossRun> runs;

  const AiBigLossRunner({required this.runner, required this.runs});

  /// 「馬番 馬名」。
  String get label => aiRunnerLabelOf(runner);

  /// 対象の走が無い（「対象なし」）か。
  bool get hasNoTarget => runs.isEmpty;
}

/// 指数の横並びと偏差、大敗した走の条件。
class AiIndexSpread {
  /// 今回のレース。
  final AiCurrentRace current;

  /// 出走馬ごとの指数の横並び（取消を除く。馬番の順、馬番が未定の馬は渡した順で後ろ）。
  final List<AiIndexSpreadRow> rows;

  /// 指数ごとの値のある馬の数・平均・標準偏差（AiSpreadIndex の順）。
  final List<AiIndexColumn> columns;

  /// 目安の印の付いた馬（指数の順、同じ指数の中は値の大きい順〈同じ値は出走馬の並びの順〉）。
  final List<AiIndexMark> marks;

  /// 出走馬ごとの1年以内の大敗した走（rows と同じ並び。対象の走が無い馬も入る）。
  final List<AiBigLossRunner> bigLossRunners;

  const AiIndexSpread({
    required this.current,
    required this.rows,
    required this.columns,
    required this.marks,
    required this.bigLossRunners,
  });

  /// [kind] の値のある馬の数・平均・標準偏差。
  AiIndexColumn columnOf(AiSpreadIndex kind) => columns.firstWhere((c) => c.kind == kind);
}

// ---------------------------------------------------------------------------
// 入口
// ---------------------------------------------------------------------------

/// スピード指数（無いとき、計算に使った走数が0のときは null）。
HorseSpeedIndex? aiSpeedIndexOf(AiAptitudeRunner r) {
  final s = r.speedIndex;
  if (s == null || s.sampleCount <= 0) return null;
  return s;
}

/// 出走馬（集計_適性診断の AiAptitudeRunner のまま）から、指数の横並びと偏差、1年以内の大敗した走の条件を作る。
/// 取消の馬は入れない。並びは集計_適性診断・横比較と同じ（馬番の順、馬番が未定の馬は渡した順で後ろ）。
AiIndexSpread aiBuildIndexSpread({
  required AiCurrentRace current,
  required List<AiAptitudeRunner> runners,
}) {
  final sorted = _sortedRunners(runners);

  // 指数の値（設計書 2-8）。
  final rawValues = <AiSpreadIndex, List<double?>>{
    for (final kind in AiSpreadIndex.values) kind: <double?>[],
  };
  final recentCounts = <int>[];
  for (final r in sorted) {
    final s = aiSpeedIndexOf(r);
    final p = r.simulationParams;
    final timeIndexes = [
      for (final f in r.facts.sameSurfaceRuns)
        if (f.timeIndex != null) f.timeIndex!,
    ];
    final recent = timeIndexes.take(aiTimeIndexRecentRuns).toList();
    recentCounts.add(recent.length);
    rawValues[AiSpreadIndex.speedBest]!.add(s?.bestIndex);
    rawValues[AiSpreadIndex.speedRecentAverage]!.add(s?.recentAvgIndex);
    rawValues[AiSpreadIndex.speedTrend]!.add(s?.trend);
    rawValues[AiSpreadIndex.tenAccel]!.add(p?.tenAccelIndex);
    rawValues[AiSpreadIndex.finishingPower]!.add(p?.finishingPower);
    rawValues[AiSpreadIndex.stamina]!.add(p?.staminaIndex);
    rawValues[AiSpreadIndex.timeIndexBest]!.add(
      timeIndexes.isEmpty ? null : timeIndexes.reduce((a, b) => a > b ? a : b).toDouble(),
    );
    rawValues[AiSpreadIndex.timeIndexRecentAverage]!.add(
      recent.isEmpty ? null : recent.reduce((a, b) => a + b) / recent.length,
    );
  }

  final columns = <AiIndexColumn>[];
  final valuesByKind = <AiSpreadIndex, List<AiIndexValue>>{};
  for (final kind in AiSpreadIndex.values) {
    final result = _spreadOf(kind, rawValues[kind]!);
    columns.add(result.column);
    valuesByKind[kind] = result.values;
  }

  final rows = <AiIndexSpreadRow>[];
  for (var i = 0; i < sorted.length; i++) {
    final r = sorted[i];
    rows.add(AiIndexSpreadRow(
      runner: r,
      values: {for (final kind in AiSpreadIndex.values) kind: valuesByKind[kind]![i]},
      timeIndexRecentCount: recentCounts[i],
      turfRunCount: r.facts.runs.where((f) => f.surface == '芝').length,
      dirtRunCount: r.facts.runs.where((f) => f.surface == 'ダ').length,
    ));
  }

  // 目安の印（指数の順、同じ指数の中は値の大きい順〈同じ値は出走馬の並びの順〉）。
  final marks = <AiIndexMark>[];
  for (final kind in AiSpreadIndex.values) {
    final marked = [
      for (var i = 0; i < rows.length; i++)
        if (rows[i].valueOf(kind).markLabel != null) i,
    ];
    marked.sort((a, b) {
      final byRank = rows[a].valueOf(kind).rank!.compareTo(rows[b].valueOf(kind).rank!);
      if (byRank != 0) return byRank;
      return a.compareTo(b);
    });
    for (final i in marked) {
      marks.add(AiIndexMark(kind: kind, row: rows[i]));
    }
  }

  // 1年以内の大敗した走の条件（設計書 2-9）。
  final bigLossRunners = [
    for (final r in sorted) AiBigLossRunner(runner: r, runs: _bigLossRunsOf(current, r)),
  ];

  return AiIndexSpread(
    current: current,
    rows: rows,
    columns: columns,
    marks: marks,
    bigLossRunners: bigLossRunners,
  );
}

// ---------------------------------------------------------------------------
// 指数の順位・偏差値
// ---------------------------------------------------------------------------

({AiIndexColumn column, List<AiIndexValue> values}) _spreadOf(AiSpreadIndex kind, List<double?> raw) {
  final present = raw.whereType<double>().toList();
  final mean = present.isEmpty ? 0.0 : present.reduce((a, b) => a + b) / present.length;
  var sq = 0.0;
  for (final v in present) {
    sq += (v - mean) * (v - mean);
  }
  final sd = present.isEmpty ? 0.0 : sqrt(sq / present.length);
  final allSame = present.toSet().length <= 1;
  final hasDeviation = present.length >= aiIndexMinRunners && !allSame && sd > 0;

  // 順位は、書く桁で四捨五入した整数で比べる（同じ値は同じ順位〈小さい方〉）。
  var scale = 1;
  for (var i = 0; i < kind.decimals; i++) {
    scale *= 10;
  }
  int keyOf(double v) => (v * scale).round();
  final keys = [for (final v in present) keyOf(v)];

  final values = <AiIndexValue>[];
  for (final v in raw) {
    if (v == null) {
      values.add(const AiIndexValue());
      continue;
    }
    final key = keyOf(v);
    final rank = 1 + keys.where((k) => k > key).length;
    final deviation = hasDeviation ? ((50 + 10 * (v - mean) / sd) * 10).round() : null;
    values.add(AiIndexValue(value: v, rank: rank, deviationTenths: deviation));
  }
  return (
    column: AiIndexColumn(
      kind: kind,
      count: present.length,
      mean: present.isEmpty ? null : mean,
      standardDeviation: present.isEmpty ? null : sd,
      hasDeviation: hasDeviation,
    ),
    values: values,
  );
}

// ---------------------------------------------------------------------------
// 大敗した走の条件
// ---------------------------------------------------------------------------

/// 1年以内（365日以内）の大敗した走（新しい順）。障害の走・競走中止・失格は入れない。
List<AiBigLossRun> _bigLossRunsOf(AiCurrentRace current, AiAptitudeRunner r) {
  final facts = r.facts;
  final currentDirection = facts.currentCourseShape?.directionLabel ?? current.direction;
  final currentTurnSize = facts.currentCourseShape?.turnSize;
  final currentVenue = aiVenueNameOfRaceId(current.raceId);
  final currentTurfType =
      (current.surface == '芝' && currentVenue != null) ? aiTurfTypeOf(currentVenue) : null;
  final currentWeightTenths = r.carriedWeight == null ? null : (r.carriedWeight! * 10).round();

  final result = <AiBigLossRun>[];
  for (final f in facts.runs) {
    if (f.surface == '障' || f.isStoppedOrDisqualified) continue;
    final days = aiIntervalDays(current.raceDate, f.date);
    if (days > aiBigLossDays) continue;
    if (!f.isBigLoss) continue;

    final distanceDiff = f.distance == null ? null : f.distance! - current.distance;
    final weightDiff = (f.carriedWeight == null || currentWeightTenths == null)
        ? null
        : (f.carriedWeight! * 10).round() - currentWeightTenths;

    final diffs = <String>[];
    if (f.surface != null && f.surface != current.surface) diffs.add('面（${f.surface}）');
    if (distanceDiff != null && distanceDiff.abs() >= aiBigLossDistanceWidth) {
      diffs.add('距離（${distanceDiff > 0 ? '+' : ''}${distanceDiff}m）');
    }
    if (f.source == '地方' || f.source == '外国') diffs.add(f.source);
    if (weightDiff != null && weightDiff >= aiBigLossWeightTenths) {
      diffs.add('斤量（+${_tenthsText(weightDiff)}kg）');
    }
    if (f.direction != null && currentDirection != null && f.direction != currentDirection) {
      diffs.add('回り（${f.direction}）');
    }
    final turnSize = f.courseShape?.turnSize;
    if (turnSize != null && currentTurnSize != null && turnSize != currentTurnSize) {
      diffs.add('小回り/大回り（$turnSize）');
    }
    if (f.surface == '芝' &&
        f.turfType != null &&
        currentTurfType != null &&
        f.turfType != currentTurfType) {
      diffs.add('芝の種類（${f.turfType}）');
    }
    if (f.isBadGoing) diffs.add('馬場（${f.going ?? f.record.trackCondition.trim()}）');

    result.add(AiBigLossRun(
      fact: f,
      daysBefore: days,
      distanceDiff: distanceDiff,
      carriedWeightDiffTenths: weightDiff,
      differences: diffs,
    ));
  }
  return result;
}

/// 10倍した整数を小数で書く（端数が無ければ整数で書く）。
String _tenthsText(int tenths) =>
    tenths % 10 == 0 ? '${tenths ~/ 10}' : '${tenths ~/ 10}.${tenths % 10}';

// ---------------------------------------------------------------------------
// 並び
// ---------------------------------------------------------------------------

/// 取消を除き、馬番の順に並べる（馬番が未定の馬は渡した順で後ろ。ai_head_to_head.dart・集計_適性診断と同じ）。
List<AiAptitudeRunner> _sortedRunners(List<AiAptitudeRunner> runners) {
  final indexed = [
    for (var i = 0; i < runners.length; i++)
      if (!runners[i].isScratched) (i, runners[i]),
  ];
  indexed.sort((a, b) {
    final na = a.$2.horseNumber;
    final nb = b.$2.horseNumber;
    if (na != null && nb != null && na != nb) return na.compareTo(nb);
    if (na != null && nb == null) return -1;
    if (na == null && nb != null) return 1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
