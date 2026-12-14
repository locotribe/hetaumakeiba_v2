// lib/logic/ai_export/ai_aptitude_csv_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_course_shape.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_lap_sections.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart' show aiCsvField;
import 'package:hetaumakeiba_v2/models/horse_simulation_params_model.dart';
import 'package:hetaumakeiba_v2/models/horse_speed_index_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/services/statistics_service.dart' show StatisticsService;

// [追加] AI集計 段階2 Step2: AIに渡す集計ファイル「集計_適性診断」（CSV。1行＝今回の出走馬1頭）を、1走ずつの事実（aiBuildHorseRunFacts）から作る。設計書 3章と 12章のとおり。列の意味の文は aiAptitudeColumnMeanings に置き、集計_位置取りの md（Step3）の末尾の節から使う (v.2026.12.15+26121502)
// 画面・DB・通信に触れない純粋な関数だけを置く。今回のオッズ・人気、過去走の人気は出さない。

// ---------------------------------------------------------------------------
// 区分と決まり（設計書 12章）
// ---------------------------------------------------------------------------

/// 芝の含水率（ゴール前・%）の帯（2%刻み）。
const List<String> aiTurfMoistureBands = ['〜9.9', '10.0〜11.9', '12.0〜13.9', '14.0〜15.9', '16.0〜'];

/// 芝の含水率（ゴール前・%）の帯。値を10倍して四捨五入した整数で判定する。
String aiTurfMoistureBandOf(double value) {
  final t = (value * 10).round();
  if (t < 100) return aiTurfMoistureBands[0];
  if (t < 120) return aiTurfMoistureBands[1];
  if (t < 140) return aiTurfMoistureBands[2];
  if (t < 160) return aiTurfMoistureBands[3];
  return aiTurfMoistureBands[4];
}

/// 格の区分の順（aiClassLabelOf の表記）。
const List<String> aiClassLabelOrder = ['新馬', '未勝利', '1勝', '2勝', '3勝', 'OP/L', 'G3', 'G2', 'G1', '地方', '不明'];

/// コースの形が分からない走の区分の名前。
const String aiNoCourseDataLabel = 'コースのデータなし';

/// 回り・内外・競馬場が分からない走の区分の名前。
const String aiUnknownLabel = '不明';

/// 内外の区別の無いコースの区分の名前。
const String aiNoInOutLabel = '区別なし';

/// 馬場指数が無い走の区分の名前。
const String aiNoTrackIndexLabel = '未掲載';

/// 条件（付帯情報）が無い走の区分の名前。
const String aiUnknownConditionLabel = '条件不明';

/// 過去の結果が無く、前半3Fの帯を作れないときの書き方。
const String aiNoPastResultsLabel = '過去の結果なし';

/// 今回の値（参考値）が無いときの書き方。
const String aiNoReferenceLabel = '参考値なし';

/// 初出走の馬の書き方。
const String aiFirstStartLabel = '初出走';

/// 過去10年のこのレースの前半3F（ペースの括弧の前半の値。代替開催の年も含む）の中央値（秒）。
/// 値を10倍して四捨五入した整数で並べ、数が偶数のときは真ん中の2つの平均を0.1秒に四捨五入する（0.05は遅い側に上げる）。
/// 前半3Fの読める年が無ければ null。
double? aiPastFirst3fMedian(List<RaceResult> pastResults) {
  final tenths = <int>[];
  for (final r in pastResults) {
    final pace = aiPaceFirstLast3fOf(r.lapTimes);
    if (pace == null || pace.first3f <= 0) continue;
    tenths.add((pace.first3f * 10).round());
  }
  if (tenths.isEmpty) return null;
  tenths.sort();
  final n = tenths.length;
  final medianTenths = n.isOdd ? tenths[n ~/ 2] : (tenths[n ~/ 2 - 1] + tenths[n ~/ 2] + 1) ~/ 2;
  return medianTenths / 10;
}

/// 騎手の名前を比べるときの形（空白を外す）。
String _jockeyNameKey(String name) => name.replaceAll(RegExp(r'[\s　]+'), '');

/// 今回の騎手と、過去の走の騎手が同じか。
/// 1) 両方に騎手IDがあれば、IDで比べる。
/// 2) どちらかにIDが無ければ、名前（空白を外したもの）で比べ、片方がもう片方の頭と同じなら同じ騎手とする
///    （出馬表は短い名前「松山」、戦績は長い名前「松山弘平」のことがあるため）。名前が空なら false。
bool aiIsSameJockey({
  required String currentJockeyId,
  required String currentJockeyName,
  required String runJockeyId,
  required String runJockeyName,
}) {
  final cid = currentJockeyId.trim();
  final rid = runJockeyId.trim();
  if (cid.isNotEmpty && rid.isNotEmpty) return cid == rid;
  final c = _jockeyNameKey(currentJockeyName);
  final r = _jockeyNameKey(runJockeyName);
  if (c.isEmpty || r.isEmpty) return false;
  return c.startsWith(r) || r.startsWith(c);
}

// ---------------------------------------------------------------------------
// 今回の出走馬
// ---------------------------------------------------------------------------

/// 集計_適性診断の1行の材料（今回の出走馬1頭）。
class AiAptitudeRunner {
  /// 馬番（未定なら null）。
  final int? horseNumber;

  /// 馬名。
  final String horseName;

  /// 性齢（出馬表の表記。例「牝2」）。
  final String sexAge;

  /// 今回の斤量（kg）。
  final double? carriedWeight;

  /// 今回の騎手（出馬表の表記）。
  final String jockey;

  /// 今回の騎手ID（無ければ空文字）。
  final String jockeyId;

  /// 取消か（取消の馬は行を出さない）。
  final bool isScratched;

  /// 1走ずつの事実（aiBuildHorseRunFacts の結果）。
  final AiHorseRunFacts facts;

  /// スピード指数（無ければ null）。
  final HorseSpeedIndex? speedIndex;

  /// 展開指数（無ければ null）。
  final HorseSimulationParams? simulationParams;

  const AiAptitudeRunner({
    required this.horseNumber,
    required this.horseName,
    required this.sexAge,
    required this.carriedWeight,
    required this.jockey,
    required this.jockeyId,
    required this.facts,
    this.isScratched = false,
    this.speedIndex,
    this.simulationParams,
  });
}

// ---------------------------------------------------------------------------
// セルの書き方（設計書 2-2・2-4）
// ---------------------------------------------------------------------------

/// 区分ごとの成績のセル（「区分:成績」を「 / 」でつなぐ）。キーが null の走は数えない。
/// [order] があればその順（[order] に無い区分は後ろ）。同じ順の中は走数の多い順、同じなら新しい走がある順、同じなら名前の順。
/// 当てはまる走が無ければ「データなし」。
String _groupCell(
  Iterable<AiHorseRunFact> runs,
  String? Function(AiHorseRunFact f) keyOf, {
  List<String>? order,
  String Function(String key)? labelOf,
}) {
  final tallies = <String, AiRunTally>{};
  final newest = <String, DateTime>{};
  for (final f in runs) {
    final k = keyOf(f);
    if (k == null) continue;
    tallies.putIfAbsent(k, AiRunTally.new).add(f);
    final d = newest[k];
    if (d == null || f.date.isAfter(d)) newest[k] = f.date;
  }
  if (tallies.isEmpty) return aiNoDataLabel;
  int rank(String k) {
    if (order == null) return 0;
    final i = order.indexOf(k);
    return i < 0 ? order.length : i;
  }

  final keys = tallies.keys.toList()
    ..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      final c = tallies[b]!.total.compareTo(tallies[a]!.total);
      if (c != 0) return c;
      final d = newest[b]!.compareTo(newest[a]!);
      if (d != 0) return d;
      return a.compareTo(b);
    });
  return [for (final k in keys) '${labelOf == null ? k : labelOf(k)}:${tallies[k]!.text}'].join(' / ');
}

/// 1つの成績のセル（当てはまる走が無ければ「データなし」）。
String _tallyCell(Iterable<AiHorseRunFact> runs) => AiRunTally.of(runs).text;

/// 小数1桁の値（55.0 → 55、55.5 → 55.5）。
String _trim1(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// 小数1桁の値（9.0 → 9.0）。
String _f1(double v) => v.toStringAsFixed(1);

/// 範囲（最小〜最大・走数。設計書 2-4）。1走だけのときは「値（1走のみ）」。値が無ければ「データなし」。
String _rangeText(List<double> values, String Function(double v) format, String unit) {
  if (values.isEmpty) return aiNoDataLabel;
  if (values.length == 1) return '${format(values.first)}$unit（1走のみ）';
  final sorted = [...values]..sort();
  return '${format(sorted.first)}〜${format(sorted.last)}$unit（${values.length}走）';
}

/// 近い値の範囲の表記（例「参考値9.2・8.8〜9.6」）。
String _nearRangeText(double reference, double width, String unit) {
  final ref = (reference * 10).round();
  final w = (width * 10).round();
  return '参考値${_f1(reference)}$unit・${_f1((ref - w) / 10)}〜${_f1((ref + w) / 10)}$unit';
}

/// 着順の表記（数字が無い走は戦績の表記）。
String _finishText(AiHorseRunFact f) => f.finish == null ? f.record.rank.trim() : '${f.finish}着';

/// その走の面と距離（例「芝1600m」）。
String _courseText(String? surface, int? distance) => '${surface ?? ''}${distance == null ? '-' : '$distance'}m';

// ---------------------------------------------------------------------------
// 表を作る
// ---------------------------------------------------------------------------

/// 列（見出しと、1頭ぶんの値）。
typedef _Column = ({String header, String Function(AiAptitudeRunner r) value});

/// 集計_適性診断の表（見出しと行。CSV の書き方にする前の値）。
typedef AiAptitudeTable = ({List<String> headers, List<List<String>> rows});

/// 集計_適性診断の表を作る。
/// - [current] は今回のレース（[runners] の事実を作ったときと同じもの）。
/// - [runners] は今回の出走馬（取消の馬は行を出さない）。並びは馬番の順（馬番が無い馬は後ろに、渡した順のまま）。
/// - [pastResults] は過去10年のこのレースの結果（前半3Fの帯の中央値に使う。代替開催の年も含める）。無ければ帯を作らない。
/// - [referenceTrack] は今回の競馬場の最新の発表値（参考値。芝はクッション値、ダートはダートの含水率〈ゴール前〉を使う）。
AiAptitudeTable aiBuildAptitudeTable({
  required AiCurrentRace current,
  required List<AiAptitudeRunner> runners,
  List<RaceResult> pastResults = const [],
  TrackConditionRecord? referenceTrack,
}) {
  final columns = _columnsOf(
    current: current,
    first3fMedian: aiPastFirst3fMedian(pastResults),
    referenceTrack: referenceTrack,
  );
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
  return (
    headers: [for (final c in columns) c.header],
    rows: [
      for (final e in indexed) [for (final c in columns) c.value(e.$2)],
    ],
  );
}

/// 「集計_適性診断」のCSVの中身（BOM付き。カンマ区切り。改行は \n。段階1の CSV と同じ書き方）。
String aiBuildAptitudeCsv({
  required AiCurrentRace current,
  required List<AiAptitudeRunner> runners,
  List<RaceResult> pastResults = const [],
  TrackConditionRecord? referenceTrack,
}) {
  final table = aiBuildAptitudeTable(
    current: current,
    runners: runners,
    pastResults: pastResults,
    referenceTrack: referenceTrack,
  );
  final buf = StringBuffer('﻿');
  buf.write(table.headers.map(aiCsvField).join(','));
  buf.write('\n');
  for (final row in table.rows) {
    buf.write(row.map(aiCsvField).join(','));
    buf.write('\n');
  }
  return buf.toString();
}

List<_Column> _columnsOf({
  required AiCurrentRace current,
  required double? first3fMedian,
  required TrackConditionRecord? referenceTrack,
}) {
  final isDirt = current.surface == 'ダ';
  final otherSurface = isDirt ? '芝' : 'ダ';
  List<AiHorseRunFact> same(AiAptitudeRunner r) => r.facts.sameSurfaceRuns;

  // ---- 基本 ----
  final columns = <_Column>[
    (header: '馬番', value: (r) => r.horseNumber?.toString() ?? ''),
    (header: '馬名', value: (r) => r.horseName),
    (header: '性齢', value: (r) => r.sexAge),
    (header: '今回の斤量', value: (r) => r.carriedWeight == null ? '' : _trim1(r.carriedWeight!)),
    (
      header: 'キャリア',
      value: (r) {
        final parts = ['${current.surface} ${_tallyCell(same(r))}'];
        final other = r.facts.otherSurfaceRuns;
        if (other.isNotEmpty) parts.add('$otherSurface ${_tallyCell(other)}');
        if (r.facts.hasFewRuns) parts.add(aiFewRunsLabel);
        return parts.join(' / ');
      },
    ),

    // ---- 斤量 ----
    (
      header: '斤量ごと',
      value: (r) {
        final values = <double>{for (final f in same(r)) if (f.carriedWeight != null) f.carriedWeight!}.toList()..sort();
        return _groupCell(same(r), (f) => f.carriedWeight == null ? null : '${_trim1(f.carriedWeight!)}kg',
            order: [for (final v in values) '${_trim1(v)}kg']);
      },
    ),

    // ---- 指数 ----
    (
      header: 'タイム指数の推移（新しい5走・古い順）',
      value: (r) {
        final runs = same(r).take(5).toList().reversed;
        if (runs.isEmpty) return aiNoDataLabel;
        return [for (final f in runs) '${f.record.date.trim()}:${f.timeIndex ?? '-'}'].join(' → ');
      },
    ),
    (
      header: 'スピード指数',
      value: (r) {
        final s = r.speedIndex;
        if (s == null) return aiNoDataLabel;
        return 'ベスト ${s.bestIndex.toStringAsFixed(2)} / 近走平均 ${s.recentAvgIndex.toStringAsFixed(2)} / '
            'トレンド ${s.trend.toStringAsFixed(2)} / 信頼度 ${s.confidence.toStringAsFixed(2)} / ${s.sampleCount}走';
      },
    ),
    (
      header: '展開指数',
      value: (r) {
        final p = r.simulationParams;
        if (p == null) return aiNoDataLabel;
        return 'テン加速 ${p.tenAccelIndex.toStringAsFixed(2)} / 末脚 ${p.finishingPower.toStringAsFixed(2)} / '
            'スタミナ ${p.staminaIndex.toStringAsFixed(2)} / 脚質 ${p.legStyle}';
      },
    ),

    // ---- 馬体重（全部の走。面を問わない） ----
    (
      header: '好走時の体重の幅',
      value: (r) => _rangeText(
          [for (final f in r.facts.runs) if (f.isGoodRun && f.horseWeight != null) f.horseWeight!.toDouble()],
          (v) => v.round().toString(),
          'kg'),
    ),
    (
      header: '大敗時の体重',
      value: (r) {
        final runs = [for (final f in r.facts.runs) if (f.isBigLoss && f.horseWeight != null) f]
          ..sort((a, b) {
            final c = a.horseWeight!.compareTo(b.horseWeight!);
            return c != 0 ? c : a.date.compareTo(b.date);
          });
        if (runs.isEmpty) return aiNoDataLabel;
        return [for (final f in runs) '${f.horseWeight}kg（${f.record.date.trim()}）'].join(' / ');
      },
    ),
    (
      header: '増減の区分ごと',
      value: (r) => _groupCell(r.facts.runs, (f) => f.weightChangeBand, order: StatisticsService.weightChangeCategories),
    ),
    (
      header: '体重の帯×距離',
      value: (r) => _groupCell(
        r.facts.runs,
        (f) {
          final band = f.weightBand;
          final dist = aiWeightDistanceBandOf(f.distance);
          return (band == null || dist == null) ? null : '$band×$dist';
        },
        order: [
          for (final w in aiWeightBands)
            for (final d in aiWeightDistanceBands) '$w×$d',
        ],
      ),
    ),
    (
      header: 'デビューからの体重（デビュー→前走）',
      value: (r) {
        final runs = r.facts.runs;
        if (runs.isEmpty) return aiFirstStartLabel;
        String w(AiHorseRunFact f) => f.horseWeight == null ? '-' : '${f.horseWeight}kg';
        if (runs.length == 1) return '${w(runs.first)}（1走のみ）';
        return '${w(runs.last)}→${w(runs.first)}';
      },
    ),
    (
      header: '前走の体重',
      value: (r) {
        final prev = r.facts.previousRun;
        if (prev == null) return aiFirstStartLabel;
        if (prev.horseWeight == null) return aiNoDataLabel;
        final change = prev.weightChange;
        if (change == null) return '${prev.horseWeight}kg';
        return '${prev.horseWeight}kg(${change > 0 ? '+$change' : '$change'})';
      },
    ),

    // ---- 季節 ----
    for (final season in const ['冬', '春', '夏', '秋'])
      (header: season, value: (r) => _tallyCell(same(r).where((f) => f.season == season))),
  ];

  // ---- 馬場 ----
  if (!isDirt) {
    final reference = referenceTrack?.cushionValue;
    columns.addAll(<_Column>[
      for (final band in aiCushionBands)
        (
          header: 'クッション値$band',
          value: (r) => _tallyCell(same(r).where((f) => f.cushion != null && aiCushionBandOf(f.cushion!) == band)),
        ),
      (header: 'クッション値 $aiNoMeasurementLabel', value: (r) => '${same(r).where((f) => f.cushion == null).length}走'),
      (
        header: 'クッション値 今回±${_f1(aiNearCushion)}（${reference == null ? aiNoReferenceLabel : _nearRangeText(reference, aiNearCushion, '')}）',
        value: (r) => reference == null
            ? aiNoReferenceLabel
            : _tallyCell(same(r).where((f) => f.cushion != null && aiIsNear(f.cushion!, reference, aiNearCushion))),
      ),
      (
        header: '好走時のクッション値の幅',
        value: (r) => _rangeText([for (final f in same(r)) if (f.isGoodRun && f.cushion != null) f.cushion!], _f1, ''),
      ),
      (
        header: '芝の含水率（ゴール前）の帯',
        value: (r) => _groupCell(
          same(r),
          (f) => f.moistureGoal == null ? aiNoMeasurementLabel : aiTurfMoistureBandOf(f.moistureGoal!),
          order: [...aiTurfMoistureBands, aiNoMeasurementLabel],
        ),
      ),
    ]);
  } else {
    final reference = referenceTrack?.moistureDirtGoal;
    columns.addAll(<_Column>[
      for (final band in aiDirtMoistureBands)
        (
          header: '含水率（ゴール前）$band',
          value: (r) =>
              _tallyCell(same(r).where((f) => f.moistureGoal != null && aiDirtMoistureBandOf(f.moistureGoal!) == band)),
        ),
      (header: '含水率（ゴール前） $aiNoMeasurementLabel', value: (r) => '${same(r).where((f) => f.moistureGoal == null).length}走'),
      (
        header: '含水率（ゴール前） 今回±${_f1(aiNearMoisture)}（${reference == null ? aiNoReferenceLabel : _nearRangeText(reference, aiNearMoisture, '%')}）',
        value: (r) => reference == null
            ? aiNoReferenceLabel
            : _tallyCell(
                same(r).where((f) => f.moistureGoal != null && aiIsNear(f.moistureGoal!, reference, aiNearMoisture))),
      ),
      (
        header: '好走時の含水率の幅',
        value: (r) =>
            _rangeText([for (final f in same(r)) if (f.isGoodRun && f.moistureGoal != null) f.moistureGoal!], _f1, '%'),
      ),
    ]);
  }

  final sameStageCourse = _sameStageText(current);
  final nearLow = current.distance - aiFirst3fDistanceWidth;
  final nearHigh = current.distance + aiFirst3fDistanceWidth;

  columns.addAll(<_Column>[
    // ---- 馬場（共通） ----
    (
      header: '馬場指数の帯',
      value: (r) => _groupCell(same(r), (f) => aiTrackIndexBandOf(f.trackIndex) ?? aiNoTrackIndexLabel,
          order: [...aiTrackIndexBands, aiNoTrackIndexLabel]),
    ),
    (header: '馬場状態', value: (r) => _groupCell(same(r), (f) => f.going, order: aiGoingLabels)),
    (header: aiBadGoingLabel, value: (r) => _tallyCell(same(r).where((f) => f.isBadGoing))),

    // ---- コース ----
    (header: '競馬場', value: (r) => _groupCell(same(r), (f) => f.venueName ?? aiUnknownLabel)),
    (
      header: '回り',
      value: (r) => _groupCell(same(r), (f) => f.direction ?? aiUnknownLabel, order: const ['右', '左', '直線', aiUnknownLabel]),
    ),
    (
      header: '内外',
      value: (r) => _groupCell(
        same(r),
        (f) => f.inOut == null ? aiUnknownLabel : (f.inOut!.isEmpty ? aiNoInOutLabel : f.inOut!),
        order: const ['内', '外', '直線', aiNoInOutLabel, aiUnknownLabel],
      ),
    ),
    (
      header: '直線の長さ',
      value: (r) => _groupCell(same(r), (f) => f.courseShape?.straightLengthLabel ?? aiNoCourseDataLabel,
          order: [...aiStraightLengthLabels, aiNoCourseDataLabel]),
    ),
    (
      header: '坂',
      value: (r) => _groupCell(same(r), (f) => f.courseShape?.slopeLabel ?? aiNoCourseDataLabel,
          order: [...aiSlopeLabels, aiNoCourseDataLabel]),
    ),
    (
      header: '小回り/大回り',
      value: (r) => _groupCell(same(r), (f) => f.courseShape?.turnSize ?? aiNoCourseDataLabel,
          order: [...aiTurnSizeLabels, aiNoCourseDataLabel]),
    ),
    (header: '同じ舞台（$sameStageCourse）', value: (r) => _tallyCell(same(r).where(r.facts.isSameStage))),

    // ---- 距離とペース ----
    (header: '距離ごと', value: (r) => _groupCell(same(r), (f) => f.distance == null ? null : '${f.distance}m')),
    (header: '延長・短縮', value: (r) => _groupCell(same(r), (f) => f.distanceChange, order: aiDistanceGroups)),
    (
      header: '今回の距離の変化（前走→今回）',
      value: (r) {
        final prev = r.facts.previousRun;
        if (prev == null) return aiFirstStartLabel;
        final from = _courseText(prev.surface, prev.distance);
        final to = _courseText(current.surface, current.distance);
        final change = r.facts.currentDistanceChange;
        if (change == null) return '前走が障害（$from→$to）';
        return '$change（$from→$to）';
      },
    ),
    (header: 'ペースS/M/H', value: (r) => _groupCell(same(r), (f) => f.paceMark, order: const ['S', 'M', 'H'])),
    (
      header: first3fMedian == null
          ? '前半3Fの帯（$aiNoPastResultsLabel）'
          : '前半3Fの帯（中央値${_f1(first3fMedian)}・$nearLow〜${nearHigh}m）',
      value: (r) {
        if (first3fMedian == null) return aiNoPastResultsLabel;
        return _groupCell(
          same(r).where(r.facts.isNearCurrentDistance),
          (f) => aiFirst3fBandOf(f.first3f, first3fMedian),
          order: aiFirst3fBands,
        );
      },
    ),
    (
      header: '前半3Fの値（帯に入れない走・古い順）',
      value: (r) {
        final runs = [
          for (final f in same(r).reversed)
            if (f.first3f != null && (first3fMedian == null || !r.facts.isNearCurrentDistance(f))) f,
        ];
        if (runs.isEmpty) return aiNoDataLabel;
        return [
          for (final f in runs) '${f.record.date.trim()} ${_courseText(f.surface, f.distance)} ${_f1(f.first3f!)}→${_finishText(f)}',
        ].join(' / ');
      },
    ),
    (header: 'レースの質', value: (r) => _groupCell(same(r), (f) => f.lapRaceType)),

    // ---- 枠・頭数・間隔 ----
    (header: '枠', value: (r) => _groupCell(same(r), (f) => f.frameBand, order: aiFrameBands)),
    (header: '多頭数（14頭以上）', value: (r) => _tallyCell(same(r).where((f) => f.isLargeField))),
    (header: '間隔の区分ごと', value: (r) => _groupCell(same(r), (f) => f.intervalBand, order: aiIntervalBands)),
    (
      header: '叩き何戦目ごと',
      value: (r) {
        final numbers = <int>{for (final f in same(r)) f.spellRunNumber}.toList()..sort();
        return _groupCell(same(r), (f) => '${f.spellRunNumber}戦目', order: [for (final n in numbers) '$n戦目']);
      },
    ),
    (
      header: '今回の間隔と叩き何戦目',
      value: (r) {
        final facts = r.facts;
        if (facts.previousRun == null) return '$aiFirstStartLabel・${facts.currentSpellRunNumber}戦目';
        final days = facts.currentIntervalDays!;
        final weeks = facts.currentIntervalWeeks;
        final interval = weeks == null ? '$days日' : '中$weeks週（$days日）';
        return '$interval・${facts.currentSpellRunNumber}戦目';
      },
    ),

    // ---- 格と条件 ----
    (
      header: '前走の格と距離',
      value: (r) {
        final prev = r.facts.previousRun;
        if (prev == null) return aiFirstStartLabel;
        return '${prev.classLabel} ${_courseText(prev.surface, prev.distance)}（${prev.record.raceName.trim()}）';
      },
    ),
    (header: '格ごと', value: (r) => _groupCell(same(r), (f) => f.classLabel, order: aiClassLabelOrder)),
    (
      header: '牝馬限定/混合',
      value: (r) => _groupCell(
        same(r),
        (f) => f.isFillyOnly == null ? aiUnknownConditionLabel : (f.isFillyOnly! ? '牝馬限定' : '混合'),
        order: const ['牝馬限定', '混合', aiUnknownConditionLabel],
      ),
    ),
    (
      header: '古馬混合・地方・外国',
      value: (r) {
        final parts = <String>[];
        final older = same(r).where((f) => f.isThreeYearOldVsOlder == true);
        if (older.isNotEmpty) parts.add('3歳時の古馬混合:${_tallyCell(older)}');
        for (final source in const ['地方', '外国']) {
          final runs = same(r).where((f) => f.source == source);
          if (runs.isNotEmpty) parts.add('$source:${_tallyCell(runs)}');
        }
        return parts.isEmpty ? aiNoDataLabel : parts.join(' / ');
      },
    ),

    // ---- 騎手 ----
    (header: '騎手ごと', value: (r) => _jockeyCell(same(r))),
    (header: '今回の騎手', value: (r) => _currentJockeyText(r)),
  ]);
  return columns;
}

/// 同じ舞台の表記（例「阪神芝外1600m」「中山ダ1200m」）。
String _sameStageText(AiCurrentRace current) {
  final venue = aiVenueNameOfRaceId(current.raceId) ?? '';
  final shape = aiCourseShapeOfRun(
    raceId: current.raceId,
    surface: current.surface,
    distance: current.distance,
    direction: current.direction,
    inOut: current.inOut,
  );
  final inOut = shape?.inOutLabel ?? current.inOut ?? '';
  final inOutText = (inOut == '内' || inOut == '外') ? inOut : '';
  return '$venue${current.surface}$inOutText${current.distance}m';
}

/// 騎手ごとの成績（騎手ID、無ければ名前でまとめる。名前はその騎手の一番新しい走の表記）。走数の多い順。
String _jockeyCell(List<AiHorseRunFact> runs) {
  final latestName = <String, String>{};
  final latestDate = <String, DateTime>{};
  for (final f in runs) {
    final key = f.jockeyKey;
    if (key == null) continue;
    final d = latestDate[key];
    if (d == null || f.date.isAfter(d)) {
      latestDate[key] = f.date;
      latestName[key] = f.jockey;
    }
  }
  return _groupCell(runs, (f) => f.jockeyKey, labelOf: (k) => latestName[k] ?? k);
}

/// 今回の騎手（継続／乗り替わりと、その騎手での成績）。
/// - 継続：前走（面を問わない、実際に出走した一番新しい走）と同じ騎手。
/// - 乗り替わり（乗り戻り）：前走とは違うが、それより前にこの馬に乗った走がある。
/// - 乗り替わり（初騎乗）：この馬に乗った走が無い。
/// 成績は、今回と同じ面でその騎手が乗った走（無ければ「データなし」）。
String _currentJockeyText(AiAptitudeRunner r) {
  final name = r.jockey.trim();
  final facts = r.facts;
  final prev = facts.previousRun;
  if (prev == null) return '$name $aiFirstStartLabel';
  bool rodeBy(AiHorseRunFact f) => aiIsSameJockey(
        currentJockeyId: r.jockeyId,
        currentJockeyName: r.jockey,
        runJockeyId: f.record.jockeyId,
        runJockeyName: f.record.jockey,
      );
  final String label;
  if (rodeBy(prev)) {
    label = '継続';
  } else if (facts.runs.any(rodeBy)) {
    label = '乗り替わり（乗り戻り・前走 ${prev.jockey}）';
  } else {
    label = '乗り替わり（初騎乗・前走 ${prev.jockey}）';
  }
  return '$name $label ${_tallyCell(facts.sameSurfaceRuns.where(rodeBy))}';
}

// ---------------------------------------------------------------------------
// 列の意味（集計_位置取りの md の末尾の節「集計_適性診断の列の意味」で使う。設計書 4章の7）
// ---------------------------------------------------------------------------

/// 集計_適性診断の列ごとの意味と区分。[isDirt] が true ならダートのレースの列（クッション値・芝の含水率の列の代わりにダートの含水率の列）。
/// 列の名前の「（…）」は、レースごとに中身が変わる部分（参考値・中央値・舞台）。
List<({String column, String meaning})> aiAptitudeColumnMeanings({required bool isDirt}) {
  final surfaceNote = '今回と同じ面（${isDirt ? 'ダ' : '芝'}）の走だけを数える（障害・取消・除外の走は数えない。競走中止・失格は着外）。';
  return [
    (column: '成績のセルの書き方', meaning: '`勝-2着-3着-着外(n走・好走k)`。好走＝3着以内、または勝ち馬と0.3秒以内。区分が複数あるときは「区分:成績」を「 / 」でつなぐ。当てはまる走が無いときは「データなし」（苦手とは扱わない）。$surfaceNote'),
    (column: '馬番・馬名・性齢・今回の斤量', meaning: '今回の出馬表の値。今回のオッズ・人気、過去走の人気は出さない。'),
    (column: 'キャリア', meaning: '今回と同じ面の成績、もう一方の面の成績（走があるときだけ）。今回と同じ面の走が3走以下の馬は「走数が少ない」。'),
    (column: '斤量ごと', meaning: 'その走の斤量の値ごと（軽い順）。'),
    (column: 'タイム指数の推移（新しい5走・古い順）', meaning: '`日付:タイム指数`。指数の無い走は「-」。'),
    (column: 'スピード指数', meaning: 'アプリのスピード指数（ベスト／近走平均／トレンド／信頼度／計算に使った走数）。'),
    (column: '展開指数', meaning: 'アプリの展開指数（テン加速／末脚／スタミナ／脚質）。'),
    (column: '好走時の体重の幅', meaning: '好走した走の馬体重の最小〜最大（走数つき。1走だけなら「1走のみ」）。体重の列は面を問わず全部の走（障害も）で数える。'),
    (column: '大敗時の体重', meaning: '大敗（6着以下、または勝ち馬と1.0秒以上）した走の馬体重（軽い順、日付つき）。'),
    (column: '増減の区分ごと', meaning: '馬体重の増減の7区分（-10kg以下／-9~-5kg／-4~-1kg／0kg／+1~+4kg／+5~+9kg／+10kg以上）。全部の走。'),
    (column: '体重の帯×距離', meaning: '体重の帯（~439kg／440~459kg／460~479kg／480~499kg／500~519kg／520kg~）×距離（1400m以下／1500〜1800m／1900〜2200m／2300m以上）。全部の走。'),
    (column: 'デビューからの体重（デビュー→前走）', meaning: 'デビュー戦（記録のある一番古い走）と前走の馬体重。'),
    (column: '前走の体重', meaning: '前走の馬体重と増減。'),
    (column: '冬・春・夏・秋', meaning: '冬12〜2月・春3〜5月・夏6〜8月・秋9〜11月。'),
    if (!isDirt) ...[
      (column: 'クッション値〜8.9・9.0〜9.9・10.0〜10.9・11.0〜', meaning: 'その日のJRA発表のクッション値の帯。稍重以上の走も帯に数える（道悪の列にも重ねて数える）。'),
      (column: 'クッション値 測定データなし', meaning: 'クッション値の無い走（公表前・地方・外国）の走数。帯と範囲には入れない。'),
      (column: 'クッション値 今回±0.4（…）', meaning: '今回の競馬場の最新の発表値（参考値。予報の値ではない）の±0.4に入る走。括弧は参考値と範囲。'),
      (column: '好走時のクッション値の幅', meaning: '好走した走のクッション値の最小〜最大（走数つき）。値の順の一覧は集計_クッション値の物差しにある。'),
      (column: '芝の含水率（ゴール前）の帯', meaning: 'その日のJRA発表の芝の含水率（ゴール前）の帯（〜9.9／10.0〜11.9／12.0〜13.9／14.0〜15.9／16.0〜）。値の無い走は「測定データなし」。'),
    ] else ...[
      (column: '含水率（ゴール前）6%以下・7〜10%・11〜13%・14%以上', meaning: 'その日のJRA発表のダートの含水率（ゴール前）の帯。稍重以上の走も帯に数える（道悪の列にも重ねて数える）。'),
      (column: '含水率（ゴール前） 測定データなし', meaning: '含水率の無い走（公表前・地方・外国）の走数。帯と範囲には入れない。'),
      (column: '含水率（ゴール前） 今回±1.5（…）', meaning: '今回の競馬場の最新の発表値（参考値。予報の値ではない）の±1.5%に入る走。括弧は参考値と範囲。'),
      (column: '好走時の含水率の幅', meaning: '好走した走の含水率の最小〜最大（走数つき）。値の順の一覧は集計_クッション値の物差しにある。'),
    ],
    (column: '馬場指数の帯', meaning: 'netkeibaの馬場指数（マイナスほど速い）の帯（-20以下／-19〜-10／-9〜0／+1以上）。値の無い走は「未掲載」。'),
    (column: '馬場状態', meaning: '良／稍重／重／不良。'),
    (column: '道悪', meaning: '馬場状態が稍重以上の走。'),
    (column: '競馬場', meaning: '競馬場ごと（走数の多い順）。'),
    (column: '回り', meaning: '右／左／直線（コースのデータ、無ければレース結果のコース表記、無ければ中央の競馬場で決める）。分からない走は「不明」。'),
    (column: '内外', meaning: '内／外／直線／区別なし（内外の無いコース）。分からない走は「不明」。'),
    (column: '直線の長さ', meaning: 'ゴール前の直線（320m以下＝短い／420m以下＝中／長い／直線コース）。アプリのコースのデータから計算。見つからない走は「コースのデータなし」。'),
    (column: '坂', meaning: 'ゴール前の直線の中の高低差（0.5m未満＝なし／1.5m未満＝小さい起伏／1.5m以上＝あり）。3〜4コーナーの坂は見ない。'),
    (column: '小回り/大回り', meaning: '1周の長さ（芝 1700m以下＝小回り／1950m以下＝中間／大回り、ダ 1500m以下＝小回り／1650m以下＝中間／大回り。新潟芝1000mは直線コース）。'),
    (column: '同じ舞台（…）', meaning: '競馬場・芝ダ・距離・内外が今回と同じ走。'),
    (column: '距離ごと', meaning: '距離ごと（走数の多い順）。'),
    (column: '延長・短縮', meaning: 'その走の距離と、その一つ前の走（面を問わない）の距離の比較。前の走が障害の走とデビュー戦は数えない。'),
    (column: '今回の距離の変化（前走→今回）', meaning: '前走（面を問わない）の距離と今回の距離の比較。'),
    (column: 'ペースS/M/H', meaning: 'netkeibaのペース記号。無い走は数えない。'),
    (column: '前半3Fの帯（…）', meaning: '今回の距離±200mの走だけを、過去10年のこのレースの前半3F（代替開催の年も含む）の中央値と比べる。中央値より0.5秒以上速い＝速い／±0.4秒以内＝中央値並み／0.5秒以上遅い＝遅い。前半3Fはその走のペースの前半の値。過去の結果が無いレースは帯を作らない。'),
    (column: '前半3Fの値（帯に入れない走・古い順）', meaning: '前半3Fの帯に入れない走（今回の距離±200mの外の走。過去の結果が無いレースは全部の走）の `日付 面距離 前半3F→着順`。'),
    (column: 'レースの質', meaning: 'その走のレースの質（加速戦・瞬発戦など）。無い走は数えない。'),
    (column: '枠', meaning: '内1〜3／中4〜6／外7〜8。'),
    (column: '多頭数（14頭以上）', meaning: '14頭以上の走。'),
    (column: '間隔の区分ごと', meaning: '前の走（面を問わない、実際に出走した一つ前の走）からの間隔（連闘・中1週／中2週／中3〜4週／中5〜8週／中9〜15週／中16週以上）。中○週は日数÷7の四捨五入−1。'),
    (column: '叩き何戦目ごと', meaning: 'デビュー戦が1戦目。前の走から中10週以上あいたら、そこでまた1戦目（障害の走も戦数に数える）。'),
    (column: '今回の間隔と叩き何戦目', meaning: '前走から今回の日までの間隔と、今回が叩き何戦目か。'),
    (column: '前走の格と距離', meaning: '前走（面を問わない）の格（新馬・未勝利・1勝・2勝・3勝・OP/L・G3・G2・G1・地方・不明）・面と距離・レース名。'),
    (column: '格ごと', meaning: '格ごと（上と同じ区分）。'),
    (column: '牝馬限定/混合', meaning: '付帯情報の条件に「牝」があれば牝馬限定、無ければ混合。条件の無い走は「条件不明」。'),
    (column: '古馬混合・地方・外国', meaning: '3歳時の古馬混合（条件に「3歳以上」「4歳以上」がある、3歳のときの走）・地方・外国の走（ある区分だけ）。'),
    (column: '騎手ごと', meaning: '騎手ごと（騎手ID、無ければ名前でまとめる。走数の多い順）。'),
    (column: '今回の騎手', meaning: '今回の騎手と、継続（前走と同じ騎手）／乗り替わり（乗り戻り＝前にこの馬に乗った走がある、初騎乗）と、今回と同じ面でその騎手が乗った走の成績。騎手はIDで照合し、IDが無いときは名前（片方がもう片方の頭と同じ）で照合する。'),
  ];
}
