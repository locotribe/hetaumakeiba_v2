// lib/logic/ai_export/ai_cushion_yardstick_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_position_markdown_builder.dart' show aiNoPastDataText;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_yardstick_builder.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/services/statistics_service.dart' show StatisticsService;

// [追加] AI集計 段階2 Step3: AIに渡す集計ファイル「集計_クッション値の物差し」（md）を、1走ずつの事実（aiBuildHorseRunFacts）と過去の結果から作る。レースの部分は集計_レースと物差しの10章と同じ関数（aiBuildRaceCushionYardstickBody）。設計書 5章と 13章のとおり (v.2026.12.15+26121503)
// 画面・DB・通信に触れない純粋な関数だけを置く。今回のオッズ・人気、過去走の人気は出さない。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiCushionHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiCushionHeading2 = '## 2. 今回の値';

/// 3章の見出し。
const String aiCushionHeading3 = '## 3. レースの物差し';

/// 4章の見出し。
const String aiCushionHeading4 = '## 4. 馬ごとの物差しの一覧';

/// 5章の見出し。
const String aiCushionHeading5 = '## 5. 馬ごとの物差し';

/// 6章の見出し。
const String aiCushionHeading6 = '## 6. 馬体重の物差し';

// ---------------------------------------------------------------------------
// 範囲の当てはめ（設計書 2-4・5章の4、計画書 5-6）
// ---------------------------------------------------------------------------

/// クッション値の帯の境目（設計書 2-4）。
const List<double> aiCushionBorders = [9.0, 10.0, 11.0];

/// ダートの含水率（ゴール前）の帯の境目（設計書 2-4。6%以下／7〜10%／11〜13%／14%以上の境目）。
const List<double> aiDirtMoistureBorders = [7.0, 11.0, 14.0];

/// 今回の値が帯の境目に近いか（境目から [width] 以内。10倍して四捨五入した整数で比べる）。近い境目を返す。無ければ null。
double? aiNearBorderOf(double value, List<double> borders, double width) {
  for (final b in borders) {
    if (aiIsNear(value, b, width)) return b;
  }
  return null;
}

/// 範囲（走った範囲・好走した範囲）に対する今回の値の位置。
/// - 走った範囲の外：「未経験（上）」「未経験（下）」。
/// - 走った範囲の中：好走した範囲の「内」（端と同じも内）、「外（上）」「外（下）」。好走した走が無ければ「好走なし」。
/// 値は10倍して四捨五入した整数で比べる。[values] が空なら null。
String? aiRangePositionOf({
  required double reference,
  required List<double> values,
  required List<double> goodValues,
}) {
  if (values.isEmpty) return null;
  int t(double v) => (v * 10).round();
  final ref = t(reference);
  final runMin = values.map(t).reduce((a, b) => a < b ? a : b);
  final runMax = values.map(t).reduce((a, b) => a > b ? a : b);
  if (ref > runMax) return '未経験（上）';
  if (ref < runMin) return '未経験（下）';
  if (goodValues.isEmpty) return '好走なし';
  final goodMin = goodValues.map(t).reduce((a, b) => a < b ? a : b);
  final goodMax = goodValues.map(t).reduce((a, b) => a > b ? a : b);
  if (ref > goodMax) return '外（上）';
  if (ref < goodMin) return '外（下）';
  return '内';
}

// ---------------------------------------------------------------------------
// 今回の出走馬
// ---------------------------------------------------------------------------

/// 集計_クッション値の物差しの1頭の材料。
class AiCushionRunner {
  /// 集計_適性診断と同じ材料（馬番・馬名・取消・1走ずつの事実）。
  final AiAptitudeRunner base;

  /// 今回の馬体重（出馬表の表記。例「478(+4)」。未発表なら null か空文字）。
  final String? currentHorseWeight;

  const AiCushionRunner({
    required this.base,
    this.currentHorseWeight,
  });
}

// ---------------------------------------------------------------------------
// 書き方
// ---------------------------------------------------------------------------

/// 表のセルに入れる文字（「|」と改行を置き換える）。空は「-」。
String _cell(String v) {
  final s = v.replaceAll('|', '／').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  return s.isEmpty ? '-' : s;
}

/// 日時を「2026-12-14 06:58」の形にする。
String _formatExportedAt(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 日付を「2026/12/13」の形にする。
String _formatDate(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

/// 馬の表記（「1 ジーティーマイカ」）。
String _horseLabel(AiAptitudeRunner r) => '${r.horseNumber ?? '-'} ${r.horseName}';

/// 小数1桁。
String _f1(double v) => v.toStringAsFixed(1);

/// 範囲（最小〜最大・走数。設計書 2-4）。1走だけのときは「値（1走のみ）」。値が無ければ「データなし」。
String _rangeText(List<double> values, String Function(double v) format) {
  if (values.isEmpty) return aiNoDataLabel;
  if (values.length == 1) return '${format(values.first)}（1走のみ）';
  final sorted = [...values]..sort();
  return '${format(sorted.first)}〜${format(sorted.last)}（${values.length}走）';
}

/// 着順の表記（数字が無い走は戦績の表記）。
String _finishText(AiHorseRunFact f) => f.finish == null ? f.record.rank.trim() : '${f.finish}着';

/// 勝ち馬との差の表記（例「+0.4秒」「0.0秒」。読めなければ「-」）。
String _marginText(AiHorseRunFact f) {
  final m = f.marginToWinner;
  if (m == null) return '-';
  final t = (m * 10).round();
  final s = (t.abs() / 10).toStringAsFixed(1);
  if (t > 0) return '+$s秒';
  if (t < 0) return '-$s秒';
  return '$s秒';
}

/// 好走・大敗の印（両方に当たる走〈3着で勝ち馬と1.0秒以上など〉は「好走・大敗」）。
String _markText(AiHorseRunFact f) => [
      if (f.isGoodRun) '好走',
      if (f.isBigLoss) '大敗',
    ].join('・');

// ---------------------------------------------------------------------------
// 値の読み方（芝はクッション値、ダートはダートの含水率〈ゴール前〉）
// ---------------------------------------------------------------------------

/// 芝・ダートで変わる値の扱い。
class _Measure {
  final bool isDirt;

  const _Measure(this.isDirt);

  /// 値の名前。
  String get name => isDirt ? 'ダートの含水率（ゴール前）' : 'クッション値';

  /// 値の単位。
  String get unit => isDirt ? '%' : '';

  /// 近い値の幅。
  double get width => isDirt ? aiNearMoisture : aiNearCushion;

  /// 帯。
  List<String> get bands => isDirt ? aiDirtMoistureBands : aiCushionBands;

  /// 帯の境目。
  List<double> get borders => isDirt ? aiDirtMoistureBorders : aiCushionBorders;

  /// 値の帯。
  String bandOf(double v) => isDirt ? aiDirtMoistureBandOf(v) : aiCushionBandOf(v);

  /// その走の値（芝はクッション値、ダートはダートの含水率〈ゴール前〉）。
  double? valueOf(AiHorseRunFact f) => isDirt ? f.moistureGoal : f.cushion;

  /// 参考値の値。
  double? referenceOf(TrackConditionRecord? tc) => isDirt ? tc?.moistureDirtGoal : tc?.cushionValue;

  /// 値の表記（例「9.4」「7.2%」）。
  String text(double v) => '${_f1(v)}$unit';

  /// 値の表記に競馬場（と芝の種類）を添えたもの（例「9.4（阪神・野芝）」「7.2%（中山）」）。
  String textWithVenue(AiHorseRunFact f) {
    final v = valueOf(f)!;
    final venue = f.venueName ?? '競馬場不明';
    if (isDirt || f.turfType == null) return '${text(v)}（$venue）';
    return '${text(v)}（$venue・${f.turfType}）';
  }
}

/// 範囲を分けて見る対象（同じ競馬場／同じ芝の種類／全部）。
typedef _Scope = ({String label, List<AiHorseRunFact> runs});

/// [runs]（今回と同じ面の走）を、同じ競馬場／同じ芝の種類／全部の3つに分ける（ダートは全部だけ）。
List<_Scope> _scopesOf(_Measure m, AiCurrentRace current, List<AiHorseRunFact> runs) {
  final all = (label: '全部の走', runs: runs);
  if (m.isDirt) return [all];
  final venueCode = aiVenueCodeOfRaceId(current.raceId);
  final venueName = aiVenueNameOfRaceId(current.raceId) ?? '';
  final turfType = aiTurfTypeOf(venueName);
  return [
    (
      label: '同じ競馬場（$venueName）',
      runs: [
        for (final f in runs)
          if (venueCode != null && f.venueCode == venueCode) f,
      ],
    ),
    (
      label: '同じ芝の種類（${turfType ?? '不明'}）',
      runs: [
        for (final f in runs)
          if (turfType != null && f.turfType == turfType) f,
      ],
    ),
    all,
  ];
}

/// 範囲の値（値のある走）と好走した走の値。
({List<double> values, List<double> good}) _valuesOf(_Measure m, List<AiHorseRunFact> runs) => (
      values: [
        for (final f in runs)
          if (m.valueOf(f) != null) m.valueOf(f)!,
      ],
      good: [
        for (final f in runs)
          if (m.valueOf(f) != null && f.isGoodRun) m.valueOf(f)!,
      ],
    );

/// 今回の値の位置（同じ競馬場→同じ芝の種類→全部の走の順に当てはめる。設計書 5章の4、計画書 5-6）。
/// 例「内（同じ競馬場）」「この競馬場では未経験・同じ芝の種類で外（上）」。当てはめた範囲が1走だけなら「1走のみ」を添える。
/// ダートは全部の走だけ（例「内（全部の走）」）。値のある走が1つも無ければ「値のある走なし」。
String _positionText(_Measure m, AiCurrentRace current, List<AiHorseRunFact> runs, double? reference) {
  if (reference == null) return aiNoReferenceLabel;
  const names = ['同じ競馬場', '同じ芝の種類', '全部の走'];
  const misses = ['この競馬場では未経験', '同じ芝の種類では未経験'];
  final scopes = _scopesOf(m, current, runs);
  if (_valuesOf(m, scopes.last.runs).values.isEmpty) return '値のある走なし';
  final prefix = <String>[];
  for (var i = 0; i < scopes.length; i++) {
    final v = _valuesOf(m, scopes[i].runs);
    final pos = aiRangePositionOf(reference: reference, values: v.values, goodValues: v.good);
    if (pos == null) {
      prefix.add(misses[i]);
      continue;
    }
    final one = v.values.length == 1;
    final name = m.isDirt ? names.last : names[i];
    final text = prefix.isEmpty ? '$pos（$name${one ? '・1走のみ' : ''}）' : '$nameで$pos${one ? '（1走のみ）' : ''}';
    return [...prefix, text].join('・');
  }
  return '値のある走なし';
}

/// 今回の体重と好走時の体重の範囲との関係（内／外（上）／外（下）。端と同じは内）。好走時の体重が無ければ「好走なし」。
String _weightRelationText(int weight, List<double> goodWeights) {
  if (goodWeights.isEmpty) return '好走なし';
  final sorted = [...goodWeights]..sort();
  if (weight > sorted.last.round()) return '外（上）';
  if (weight < sorted.first.round()) return '外（下）';
  return '内';
}

// [追加] AI集計 段階4 Step4: 4章の位置の文と6章の体重の内外を、集計_当日からも同じ書き方で使うための public 関数。中身は _positionText・_weightRelationText のまま。設計書 5章 (v.2026.12.16+26121604)

/// 今回の値の位置の文（4章の「今回の値の位置」と同じ。例「内（同じ競馬場）」「この競馬場では未経験・同じ芝の種類で外（上）」）。
/// 値は [current] の面で選ぶ（芝はクッション値、ダートはダートの含水率〈ゴール前〉）。[runs] は今回と同じ面の走（`facts.sameSurfaceRuns`）。
/// [reference] が null なら「参考値なし」、値のある走が無ければ「値のある走なし」。
String aiCushionPositionTextOf({
  required AiCurrentRace current,
  required List<AiHorseRunFact> runs,
  required double? reference,
}) =>
    _positionText(_Measure(current.surface == 'ダ'), current, runs, reference);

/// 今回の体重と好走時の体重の範囲との関係（6章の「好走時の範囲との関係」と同じ。内／外（上）／外（下）、好走時の体重が無ければ「好走なし」）。
String aiWeightRelationTextOf(int weight, List<double> goodWeights) => _weightRelationText(weight, goodWeights);

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 「集計_クッション値の物差し」のmdを組み立てる。
/// - [current] は今回のレース（[runners] の事実を作ったときと同じもの）。[raceName] は今回のレース名。芝はクッション値、ダートはダートの含水率（ゴール前）。
/// - [runners] は今回の出走馬（取消の馬は出さない）。並びは馬番の順（馬番の無い馬は後ろに、渡した順のまま）。
/// - [pastResults]・[pastRows]・[trackByRaceId] は過去の同じレースの結果・全馬の行・その日の馬場（集計_レースと物差しと同じもの）。無ければ空。
/// - [referenceTrack] は今回の競馬場の最新の発表値（参考値）。無ければ null。
/// - [todayValues] は今回の値（発表・予報。[aiCushionTodayValuesOf] で作る）。渡すと2章・3章・4章を値ごとに書き、5章の位置は発表（無ければ予報）の値で当てはめる。
///   渡さない（空の）ときの出力は今までと同じ。
// [修正] AI集計 段階4 Step4: 予報・発表の値で出し直すための引数 todayValues を足した。渡さないときの出力は変えない。設計書 5章 (v.2026.12.16+26121604)
String aiBuildCushionYardstickMarkdown({
  required AiCurrentRace current,
  required String raceName,
  required List<AiCushionRunner> runners,
  required DateTime exportedAt,
  List<RaceResult> pastResults = const [],
  List<AiPastHorseRow> pastRows = const [],
  Map<String, TrackConditionRecord?> trackByRaceId = const {},
  TrackConditionRecord? referenceTrack,
  List<AiTodayTrackValue> todayValues = const [],
}) {
  final m = _Measure(current.surface == 'ダ');
  final sorted = _sortedRunners(runners);
  final reference = m.referenceOf(referenceTrack);
  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_クッション値の物差し（${m.name}）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(current.raceId)}');
  buf.writeln('- 開催日: ${_formatDate(current.raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  _writeDefinitions(buf, m, current);
  // [修正] AI集計 段階4 Step4: 今回の値（発表・予報）を渡したときは2〜5章を値ごとに書く。渡さないときは今までの4行のまま (v.2026.12.16+26121604)
  if (todayValues.isEmpty) {
    _writeReference(buf, m, referenceTrack, reference);
    _writeRaceYardstick(buf, current, pastResults, pastRows, trackByRaceId, referenceTrack);
    _writeHorseList(buf, m, current, sorted, reference);
    _writeHorseSections(buf, m, current, sorted, reference);
  } else {
    final main = _mainTodayValue(todayValues);
    _writeTodayValues(buf, m, todayValues, referenceTrack, reference);
    _writeRaceYardstick(buf, current, pastResults, pastRows, trackByRaceId, referenceTrack, todayValues: todayValues);
    _writeHorseListToday(buf, m, current, sorted, todayValues);
    _writeHorseSections(buf, m, current, sorted, main.value,
        positionNote: '「走った範囲と好走した範囲」の「今回の値の位置」は${main.label}の値（${m.text(main.value)}）で当てはめる（値ごとの位置は4章）。');
  }
  _writeWeights(buf, sorted);
  return buf.toString();
}

/// 取消を除き、馬番の順に並べる（馬番の無い馬は後ろに、渡した順のまま）。
List<AiCushionRunner> _sortedRunners(List<AiCushionRunner> runners) {
  final indexed = [
    for (var i = 0; i < runners.length; i++)
      if (!runners[i].base.isScratched) (i, runners[i]),
  ];
  indexed.sort((a, b) {
    final na = a.$2.base.horseNumber;
    final nb = b.$2.base.horseNumber;
    if (na != null && nb != null && na != nb) return na.compareTo(nb);
    if (na != null && nb == null) return -1;
    if (na == null && nb != null) return 1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

// ---- 1. この資料の定義 ----

void _writeDefinitions(StringBuffer buf, _Measure m, AiCurrentRace current) {
  buf.writeln(aiCushionHeading1);
  buf.writeln();
  if (m.isDirt) {
    buf.writeln('- ダートのレースのため、その日のJRA発表のダートの含水率（ゴール前）で物差しを作る。帯は 6%以下／7〜10%／11〜13%／14%以上。近い値は±${_f1(m.width)}%。');
    buf.writeln('- ダートの含水率は競馬場ごとの砂の違いはあるが、範囲は競馬場で分けない（各走に競馬場を添える）。');
  } else {
    buf.writeln('- 芝のレースのため、その日のJRA発表のクッション値で物差しを作る。帯は 〜8.9／9.0〜9.9／10.0〜10.9／11.0〜。近い値は±${_f1(m.width)}。');
    buf.writeln('- 芝の種類: 札幌・函館＝洋芝、ほかの中央8場＝野芝（オーバーシードは扱わない。日付を添えるだけ）。同じ値でも芝の種類が違えば同じ硬さとは言えないので、範囲を「同じ競馬場／同じ芝の種類／全部の走」に分けて出す。帯ごとの着度数は同じ芝の種類の走を主にし、全部の走は参考。');
  }
  buf.writeln('- 数える走: 今回の出走馬の、今回のレースの日より前に実際に出走した走のうち、今回と同じ面（${current.surface}）の走。取消・除外は数えない。競走中止・失格は着外。');
  buf.writeln('- 成績のセル: `勝-2着-3着-着外(n走・好走k)`。好走＝3着以内、または勝ち馬と0.3秒以内。大敗＝6着以下、または勝ち馬と1.0秒以上。当てはまる走が無ければ「データなし」（苦手とは扱わない）。');
  buf.writeln('- 走数が少ない: 今回と同じ面の走が3走以下の馬。範囲が1走だけで決まるときは「1走のみ」と書き、幅として扱わない。');
  buf.writeln('- 範囲: 最小〜最大（端の値も除かない。走数つき）。値の順の一覧を馬ごとの節に付ける（端の1走が別の理由〈格・距離・不利〉の結果でないかを確かめるため）。');
  buf.writeln('- 今回の値の位置: 好走した範囲の「内」（端と同じも内）・「外（上）」「外（下）」、走った範囲の外は「未経験（上）」「未経験（下）」。走った範囲の中で好走が無ければ「好走なし」。${m.isDirt ? '全部の走で当てはめる。' : '同じ競馬場→同じ芝の種類→全部の走の順に当てはめ、同じ競馬場の走が無ければ「この競馬場では未経験」、同じ芝の種類の走も無ければ「同じ芝の種類では未経験」と書く。'}');
  buf.writeln('- 上限・下限は、その馬が実際に走って結果を出した値の範囲という事実で、適性の限界ではない。範囲の外は未経験で、苦手とは扱わない。好走した範囲と大敗した走の値が分かれているかの判定はAIがする。');
  buf.writeln('- 道悪: 馬場状態が稍重以上の走。帯にも数え、「道悪」の行にも重ねて載せる。');
  buf.writeln('- 測定データなし: ${m.name}の無い走（公表前の走・地方・外国）。走数だけ出し、範囲には入れない。');
  buf.writeln('- 馬体重: 面を問わず全部の走（障害も）。近い値は±${aiNearWeightKg}kg。');
  buf.writeln();
}

// ---- 2. 今回の値 ----

void _writeReference(StringBuffer buf, _Measure m, TrackConditionRecord? tc, double? reference) {
  buf.writeln(aiCushionHeading2);
  buf.writeln();
  if (tc == null || reference == null) {
    buf.writeln('- 参考値（今回の競馬場の最新の発表値）: アプリに保存された値なし');
    buf.writeln();
    return;
  }
  final date = tc.date.trim().isEmpty ? '日付不明' : tc.date.trim();
  final ref = (reference * 10).round();
  final w = (m.width * 10).round();
  final border = aiNearBorderOf(reference, m.borders, m.width);
  buf.writeln('- 参考値（今回の競馬場の最新の発表値）: ${m.name} ${m.text(reference)}（$date）。予報の値ではない。');
  buf.writeln('- 当たる帯: ${m.bandOf(reference)}');
  buf.writeln('- 境目: ${border == null ? '境目に近くない' : '境目に近い（境目 ${_f1(border)}${m.unit} から±${_f1(m.width)}${m.unit} 以内。隣の帯も見る）'}');
  buf.writeln('- 近い値の範囲: ${m.text((ref - w) / 10)}〜${m.text((ref + w) / 10)}（±${_f1(m.width)}${m.unit}）');
  buf.writeln();
}

// ---- 3. レースの物差し ----

void _writeRaceYardstick(
  StringBuffer buf,
  AiCurrentRace current,
  List<RaceResult> pastResults,
  List<AiPastHorseRow> pastRows,
  Map<String, TrackConditionRecord?> trackByRaceId,
  TrackConditionRecord? referenceTrack, {
  // [追加] AI集計 段階4 Step4: 今回の値（発表・予報）。空なら今までと同じ (v.2026.12.16+26121604)
  List<AiTodayTrackValue> todayValues = const [],
}) {
  buf.writeln(aiCushionHeading3);
  buf.writeln();
  final body = aiBuildRaceCushionYardstickBody(
    raceId: current.raceId,
    pastResults: pastResults,
    rows: pastRows,
    trackByRaceId: trackByRaceId,
    referenceTrack: referenceTrack,
    todayValues: todayValues,
  );
  if (body.isEmpty) {
    buf.writeln(aiNoPastDataText);
    buf.writeln();
    return;
  }
  buf.writeln('集計_レースと物差しの10章と同じ表（過去10年のこのレース）。');
  buf.writeln();
  buf.write(body);
}

// ---- 4. 馬ごとの物差しの一覧 ----

void _writeHorseList(
  StringBuffer buf,
  _Measure m,
  AiCurrentRace current,
  List<AiCushionRunner> runners,
  double? reference,
) {
  buf.writeln(aiCushionHeading4);
  buf.writeln();
  final nearHead = reference == null
      ? '今回±${_f1(m.width)}${m.unit}（$aiNoReferenceLabel）'
      : '今回±${_f1(m.width)}${m.unit}（${m.text(((reference * 10).round() - (m.width * 10).round()) / 10)}〜${m.text(((reference * 10).round() + (m.width * 10).round()) / 10)}）の成績';
  buf.writeln('| 馬 | 同じ面の走数 | 今回の値の位置 | $nearHead | 注記 |');
  buf.writeln('|---|---|---|---|---|');
  for (final p in runners) {
    final r = p.base;
    final same = r.facts.sameSurfaceRuns;
    final measured = same.where((f) => m.valueOf(f) != null).length;
    final near = reference == null
        ? aiNoReferenceLabel
        : AiRunTally.of(same.where((f) => m.valueOf(f) != null && aiIsNear(m.valueOf(f)!, reference, m.width))).text;
    final notes = [if (r.facts.hasFewRuns) aiFewRunsLabel];
    final cells = [
      _horseLabel(r),
      '${same.length}走（値あり $measured・$aiNoMeasurementLabel ${same.length - measured}）',
      same.isEmpty ? '同じ面の走なし' : _positionText(m, current, same, reference),
      near,
      notes.isEmpty ? '-' : notes.join('・'),
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}

// ---- 5. 馬ごとの物差し ----

void _writeHorseSections(
  StringBuffer buf,
  _Measure m,
  AiCurrentRace current,
  List<AiCushionRunner> runners,
  double? reference, {
  // [追加] AI集計 段階4 Step4: 今回の値（発表・予報）で出し直すときに、位置をどの値で当てはめたかの1行。null なら書かない (v.2026.12.16+26121604)
  String? positionNote,
}) {
  buf.writeln(aiCushionHeading5);
  buf.writeln();
  if (positionNote != null) {
    buf.writeln(positionNote);
    buf.writeln();
  }
  for (final p in runners) {
    final r = p.base;
    final same = r.facts.sameSurfaceRuns;
    buf.writeln('### ${_cell(_horseLabel(r))}${r.facts.hasFewRuns ? '（$aiFewRunsLabel）' : ''}');
    buf.writeln();
    if (same.isEmpty) {
      buf.writeln('今回と同じ面（${current.surface}）の走なし。');
      buf.writeln();
      continue;
    }
    final scopes = _scopesOf(m, current, same);

    // 帯ごとの着度数
    final tableScopes = m.isDirt ? [scopes.last] : [scopes[1], scopes.last];
    buf.writeln('帯ごとの着度数${m.isDirt ? '' : '（同じ芝の種類が主、全部の走は参考）'}');
    buf.writeln();
    buf.writeln('| 帯 | ${tableScopes.map((s) => s.label).join(' | ')} |');
    buf.writeln('|---|${'---|' * tableScopes.length}');
    for (final band in m.bands) {
      final cells = [
        for (final s in tableScopes)
          AiRunTally.of(s.runs.where((f) => m.valueOf(f) != null && m.bandOf(m.valueOf(f)!) == band)).text,
      ];
      buf.writeln('| $band | ${cells.join(' | ')} |');
    }
    buf.writeln('| $aiBadGoingLabel | ${[for (final s in tableScopes) AiRunTally.of(s.runs.where((f) => f.isBadGoing)).text].join(' | ')} |');
    buf.writeln('| $aiNoMeasurementLabel | ${[for (final s in tableScopes) '${s.runs.where((f) => m.valueOf(f) == null).length}走'].join(' | ')} |');
    buf.writeln();

    // 走った範囲と好走した範囲
    buf.writeln('走った範囲と好走した範囲');
    buf.writeln();
    buf.writeln('| 範囲 | 走った範囲 | 好走した範囲 | 今回の値の位置 |');
    buf.writeln('|---|---|---|---|');
    for (final s in scopes) {
      final v = _valuesOf(m, s.runs);
      final pos = reference == null
          ? aiNoReferenceLabel
          : (aiRangePositionOf(reference: reference, values: v.values, goodValues: v.good) ?? '未経験（値のある走なし）');
      buf.writeln('| ${_cell(s.label)} | ${_rangeText(v.values, m.text)} | ${_rangeText(v.good, m.text)} | $pos |');
    }
    buf.writeln();

    // 大敗した走の値
    final losses = [
      for (final f in same)
        if (f.isBigLoss && m.valueOf(f) != null) f,
    ]..sort((a, b) {
        final c = m.valueOf(a)!.compareTo(m.valueOf(b)!);
        return c != 0 ? c : a.date.compareTo(b.date);
      });
    buf.writeln(losses.isEmpty ? '大敗した走の値: なし' : '大敗した走の値（${losses.length}走。値の小さい順）');
    if (losses.isNotEmpty) {
      buf.writeln();
      for (final f in losses) {
        buf.writeln('- ${m.textWithVenue(f)} ${f.record.date.trim()} ${f.classLabel} ${f.surface ?? ''}${f.distance ?? '-'}m ${_finishText(f)} ${_marginText(f)}');
      }
    }
    buf.writeln();

    // 全走の値の順の一覧
    final measured = [
      for (final f in same)
        if (m.valueOf(f) != null) f,
    ]..sort((a, b) {
        final c = m.valueOf(a)!.compareTo(m.valueOf(b)!);
        return c != 0 ? c : a.date.compareTo(b.date);
      });
    buf.writeln('全走の値の順の一覧（${m.name}の小さい順）');
    buf.writeln();
    if (measured.isEmpty) {
      buf.writeln('値のある走なし（$aiNoMeasurementLabel ${same.length}走）');
      buf.writeln();
      continue;
    }
    buf.writeln('| 値 | 日付 | 格 | 距離 | 着順 | 勝ち馬との差 | 印 |');
    buf.writeln('|---|---|---|---|---|---|---|');
    for (final f in measured) {
      final cells = [
        m.textWithVenue(f),
        f.record.date.trim(),
        f.classLabel,
        '${f.surface ?? ''}${f.distance ?? '-'}m',
        _finishText(f),
        _marginText(f),
        _markText(f),
      ];
      buf.writeln('| ${cells.map(_cell).join(' | ')} |');
    }
    buf.writeln();
  }
}

// ---- 6. 馬体重の物差し ----

void _writeWeights(StringBuffer buf, List<AiCushionRunner> runners) {
  buf.writeln(aiCushionHeading6);
  buf.writeln();
  buf.writeln('面を問わず全部の走（障害も）。今回の体重は出馬表に値があるときだけ（無ければ「未発表」）。');
  buf.writeln();
  buf.writeln('| 馬 | 好走時の体重の範囲 | 大敗時の体重 | 増減の区分ごと | 前走の体重 | 今回の体重 | 好走時の範囲との関係 | 今回±${aiNearWeightKg}kgの成績 |');
  buf.writeln('|---|---|---|---|---|---|---|---|');
  for (final p in runners) {
    final runs = p.base.facts.runs;
    final good = [
      for (final f in runs)
        if (f.isGoodRun && f.horseWeight != null) f.horseWeight!.toDouble(),
    ];
    final losses = [
      for (final f in runs)
        if (f.isBigLoss && f.horseWeight != null) f,
    ]..sort((a, b) {
        final c = a.horseWeight!.compareTo(b.horseWeight!);
        return c != 0 ? c : a.date.compareTo(b.date);
      });
    final changeCell = _weightChangeCell(runs);
    final prev = p.base.facts.previousRun;
    final prevText = prev == null
        ? aiFirstStartLabel
        : (prev.horseWeight == null
            ? aiNoDataLabel
            : '${prev.horseWeight}kg${prev.weightChange == null ? '' : '(${prev.weightChange! > 0 ? '+${prev.weightChange}' : '${prev.weightChange}'})'}');
    final current = aiParseHorseWeight(p.currentHorseWeight ?? '');
    final String currentText;
    final String relation;
    final String near;
    if (current == null) {
      currentText = '未発表';
      relation = '-';
      near = '-';
    } else {
      currentText =
          '${current.weight}kg${current.change == null ? '' : '(${current.change! > 0 ? '+${current.change}' : '${current.change}'})'}';
      relation = _weightRelationText(current.weight, good);
      near = AiRunTally.of(runs.where((f) => f.horseWeight != null && (f.horseWeight! - current.weight).abs() <= aiNearWeightKg)).text;
    }
    final cells = [
      _horseLabel(p.base),
      _rangeText(good, (v) => '${v.round()}kg'),
      losses.isEmpty ? 'なし' : losses.map((f) => '${f.horseWeight}kg（${f.record.date.trim()}）').join(' / '),
      changeCell,
      prevText,
      currentText,
      relation,
      near,
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}

/// 増減の区分ごとの成績（アプリの7区分の順。走のある区分だけ）。
String _weightChangeCell(List<AiHorseRunFact> runs) {
  final parts = <String>[];
  for (final band in StatisticsService.weightChangeCategories) {
    final t = AiRunTally.of(runs.where((f) => f.weightChangeBand == band));
    if (t.total > 0) parts.add('$band:${t.text}');
  }
  return parts.isEmpty ? aiNoDataLabel : parts.join(' / ');
}

// ---------------------------------------------------------------------------
// 今回の値（発表・予報）での出し直し（段階4。設計書 5章・15章）
// ---------------------------------------------------------------------------

// [追加] AI集計 段階4 Step4: 予報・発表の値で出し直すときの今回の値の作り方と、2章（今回の値）・4章（馬ごとの物差しの一覧）の書き方 (v.2026.12.16+26121604)

/// 集計_クッション値の物差しの出し直しに渡す今回の値（発表・予報）を作る。並びは発表・予報の順。値の無いものは入れない。
/// - 発表: [announced]（JRA のレースの日の測定）の、芝はクッション値、ダートはダートの含水率（ゴール前）。補足は「測定日 の測定」。
/// - 予報: 芝は [predictedCushion]、ダートは [predictedMoisture]（アプリの馬場予測。AiWeatherSnapshot の値）。
///   補足は「取得時刻 取得・起点 測定日 の測定」（[forecastFetchedAt] の「T」は空白にする。[forecastBaselineDate] が無ければ起点を書かない）。
/// 値は小数1桁に丸める（帯・境目・近い値・位置の当てはめと表記を同じ値にするため）。
List<AiTodayTrackValue> aiCushionTodayValuesOf({
  required AiCurrentRace current,
  TrackConditionRecord? announced,
  double? predictedCushion,
  double? predictedMoisture,
  String? forecastFetchedAt,
  String? forecastBaselineDate,
}) {
  final isDirt = current.surface == 'ダ';
  double round1(double v) => (v * 10).round() / 10;
  final announcedValue = isDirt ? announced?.moistureDirtGoal : announced?.cushionValue;
  final forecastValue = isDirt ? predictedMoisture : predictedCushion;
  final measuredDate = announced?.date.trim() ?? '';
  final fetched = (forecastFetchedAt ?? '').trim().replaceFirst('T', ' ');
  final baseDate = (forecastBaselineDate ?? '').trim();
  return [
    if (announcedValue != null)
      AiTodayTrackValue(
        isAnnounced: true,
        value: round1(announcedValue),
        note: measuredDate.isEmpty ? '測定日不明' : '$measuredDate の測定',
      ),
    if (forecastValue != null)
      AiTodayTrackValue(
        isAnnounced: false,
        value: round1(forecastValue),
        note: [
          fetched.isEmpty ? '取得時刻不明' : '$fetched 取得',
          if (baseDate.isNotEmpty) '起点 $baseDate の測定',
        ].join('・'),
      ),
  ];
}

/// 主に使う今回の値（発表があれば最初の発表、無ければ最初の値）。[values] は空でないこと。
AiTodayTrackValue _mainTodayValue(List<AiTodayTrackValue> values) =>
    values.firstWhere((v) => v.isAnnounced, orElse: () => values.first);

/// 符号つきの差（+0.1・0.0・-1.1。10倍して四捨五入した整数で引く）。
String _signedDiffText(double a, double b) {
  final d = (a * 10).round() - (b * 10).round();
  final s = (d.abs() / 10).toStringAsFixed(1);
  if (d > 0) return '+$s';
  if (d < 0) return '-$s';
  return s;
}

/// 近い値の範囲（例「8.8〜9.6」「6.6%〜9.6%」）。
String _nearRangeText(_Measure m, double value) {
  final t = (value * 10).round();
  final w = (m.width * 10).round();
  return '${m.text((t - w) / 10)}〜${m.text((t + w) / 10)}';
}

// ---- 2. 今回の値（発表・予報） ----

void _writeTodayValues(
  StringBuffer buf,
  _Measure m,
  List<AiTodayTrackValue> values,
  TrackConditionRecord? tc,
  double? reference,
) {
  buf.writeln(aiCushionHeading2);
  buf.writeln();
  buf.writeln('| 値 | 測定・取得 | ${m.name} | 当たる帯 | 境目 | 近い値の範囲 |');
  buf.writeln('|---|---|---|---|---|---|');
  for (final v in values) {
    final border = aiNearBorderOf(v.value, m.borders, m.width);
    final cells = [
      v.label,
      v.note,
      m.text(v.value),
      m.bandOf(v.value),
      border == null ? '境目に近くない' : '境目に近い（境目 ${_f1(border)}${m.unit} から±${_f1(m.width)}${m.unit} 以内。隣の帯も見る）',
      '${_nearRangeText(m, v.value)}（±${_f1(m.width)}${m.unit}）',
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
  final announced = [
    for (final v in values)
      if (v.isAnnounced) v,
  ];
  final forecast = [
    for (final v in values)
      if (!v.isAnnounced) v,
  ];
  if (announced.isEmpty) buf.writeln('- 発表: なし（予報の値だけ）');
  if (forecast.isEmpty) buf.writeln('- 予報: なし（発表の値だけ）');
  if (announced.isNotEmpty && forecast.isNotEmpty) {
    buf.writeln('- 発表−予報: ${_signedDiffText(announced.first.value, forecast.first.value)}${m.unit}');
  }
  final main = _mainTodayValue(values);
  buf.writeln('- 3章・4章は値ごと（${values.map((v) => v.label).join('・')}）に当てはめる。5章の「今回の値の位置」は${main.label}の値（${m.text(main.value)}）で当てはめる。');
  if (tc == null || reference == null) {
    buf.writeln('- 前日までの最新の発表値（参考）: アプリに保存された値なし');
  } else {
    final date = tc.date.trim().isEmpty ? '日付不明' : tc.date.trim();
    buf.writeln('- 前日までの最新の発表値（参考）: ${m.name} ${m.text(reference)}（$date）');
  }
  buf.writeln();
}

// ---- 4. 馬ごとの物差しの一覧（発表・予報の値ごとの列） ----

void _writeHorseListToday(
  StringBuffer buf,
  _Measure m,
  AiCurrentRace current,
  List<AiCushionRunner> runners,
  List<AiTodayTrackValue> values,
) {
  buf.writeln(aiCushionHeading4);
  buf.writeln();
  final heads = [
    for (final v in values) ...[
      '今回の値の位置（${v.label} ${m.text(v.value)}）',
      '${v.label}±${_f1(m.width)}${m.unit}（${_nearRangeText(m, v.value)}）の成績',
    ],
  ];
  buf.writeln('| 馬 | 同じ面の走数 | ${heads.join(' | ')} | 注記 |');
  buf.writeln('|---|---|${'---|' * heads.length}---|');
  for (final p in runners) {
    final r = p.base;
    final same = r.facts.sameSurfaceRuns;
    final measured = same.where((f) => m.valueOf(f) != null).length;
    final notes = [if (r.facts.hasFewRuns) aiFewRunsLabel];
    final cells = [
      _horseLabel(r),
      '${same.length}走（値あり $measured・$aiNoMeasurementLabel ${same.length - measured}）',
      for (final v in values) ...[
        same.isEmpty ? '同じ面の走なし' : _positionText(m, current, same, v.value),
        AiRunTally.of(same.where((f) => m.valueOf(f) != null && aiIsNear(m.valueOf(f)!, v.value, m.width))).text,
      ],
      notes.isEmpty ? '-' : notes.join('・'),
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}
