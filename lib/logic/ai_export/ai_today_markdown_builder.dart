// lib/logic/ai_export/ai_today_markdown_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_confirmed_entries.dart' show aiEntryCheckOf;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_cushion_yardstick_builder.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_head_to_head.dart' show aiRunnerLabelOf;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_position_markdown_builder.dart' show AiPositionRunner;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_yardstick_builder.dart' show AiTodayTrackValue;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_weather_snapshot.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';

// [追加] AI集計 段階4 Step5: AIに渡す集計ファイル「集計_当日」（md）を、当日の発表の値（TrackConditionRecord）・開催中の馬場推移・天気と馬場予測・出馬表の馬場状態と天候と馬体重・1走ずつの事実から作る。設計書 3-5・3-6・6章と 16章のとおり (v.2026.12.16+26121605)
// 画面・DB・通信に触れない純粋な関数だけを置く。AIへの依頼文・評価は入れない。今回のオッズ・人気、過去走の人気は出さない。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiTodayHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiTodayHeading2 = '## 2. 発表の値';

/// 3章の見出し。
const String aiTodayHeading3 = '## 3. 最新の天気・馬場予測';

/// 4章の見出し。
const String aiTodayHeading4 = '## 4. 物差しの当たった行';

/// 5章の見出し。
const String aiTodayHeading5 = '## 5. 馬ごとの上限・下限の内か外か';

/// 6章の見出し。
const String aiTodayHeading6 = '## 6. 馬場状態ごとの成績';

/// 7章の見出し。
const String aiTodayHeading7 = '## 7. 出否・騎手・馬体重';

/// 8章の見出し。
const String aiTodayHeading8 = '## 8. 馬体重の物差し';

/// 出馬表の馬場状態・天候・馬体重がまだ無いときの書き方。
const String aiTodayNotAnnouncedLabel = '未発表';

/// 全頭の馬体重がまだ無いときの書き方。
const String aiTodayAllWeightsNotAnnouncedLabel = '未発表（全頭）';

// ---------------------------------------------------------------------------
// 予報の値
// ---------------------------------------------------------------------------

/// 集計_当日に使う天気・馬場予測の値（AiWeatherSnapshot から必要な値だけを持つ）。
class AiTodayForecast {
  /// 取得時刻（AiWeatherSnapshot.fetchedAt。例「12/13 00:30」）。
  final String fetchedAt;

  /// 馬場予測の起点にした測定の日付（例「2026-12-12」。無ければ null）。
  final String? baselineDate;

  /// 予測クッション値（ダートでも起点の値が入る。芝のレースだけに使う）。
  final double? predictedCushion;

  /// 予測含水率（%。芝のレースは芝、ダートのレースはダートのゴール前）。
  final double? predictedMoisture;

  /// JRA基準での予測（「良」「稍重」など）。
  final String? jraCondition;

  /// 予測の寄り（「(良寄り)」など。無ければ null か空）。
  final String? jraLeaning;

  /// 発走時刻の天気（例「曇り」）。
  final String? raceTimeWeather;

  /// 発走時刻の降水確率（%）。
  final int? precipitationProbability;

  /// 発走時刻の降水量（mm）。
  final double? precipitation;

  const AiTodayForecast({
    required this.fetchedAt,
    this.baselineDate,
    this.predictedCushion,
    this.predictedMoisture,
    this.jraCondition,
    this.jraLeaning,
    this.raceTimeWeather,
    this.precipitationProbability,
    this.precipitation,
  });

  /// 追加データの収集の天気・馬場予測（bundle.weatherSnapshot）から作る。
  factory AiTodayForecast.fromSnapshot(AiWeatherSnapshot s) => AiTodayForecast(
        fetchedAt: s.fetchedAt,
        baselineDate: s.baseline?.date,
        predictedCushion: s.predictedCushion,
        predictedMoisture: s.predictedMoisture,
        jraCondition: s.jraCondition,
        jraLeaning: s.jraLeaning,
        raceTimeWeather: s.raceTime.weatherText,
        precipitationProbability: s.raceTime.precipitationProbability,
        precipitation: s.raceTime.precipitation,
      );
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

/// 日付を「2026-12-13」の形にする（馬場の測定日と同じ形）。
String _isoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 今回のコースの表記（例「阪神 芝1600m（右・外）」）。
String _currentCourseText(AiCurrentRace current) {
  final venue = aiVenueNameOfRaceId(current.raceId) ?? '';
  final parts = [
    if (current.direction != null) current.direction!,
    if (current.inOut != null) current.inOut!,
  ];
  final tail = parts.isEmpty ? '' : '（${parts.join('・')}）';
  return '${venue.isEmpty ? '' : '$venue '}${current.surface}${current.distance}m$tail';
}

/// 「馬番 馬名」（馬番が未定なら馬名）。
String _label(AiCushionRunner r) => _cell(aiRunnerLabelOf(r.base));

/// 小数1桁。
String _f1(double v) => v.toStringAsFixed(1);

/// 値（小数1桁）と単位。値が無ければ「-」。
String _valueText(double? v, String unit) => v == null ? '-' : '${_f1(v)}$unit';

/// 符号つきの差（+0.1・0.0・-1.1。10倍して四捨五入した整数で引く）。
String _signedDiffText(double a, double b) {
  final d = (a * 10).round() - (b * 10).round();
  final s = (d.abs() / 10).toStringAsFixed(1);
  if (d > 0) return '+$s';
  if (d < 0) return '-$s';
  return s;
}

/// 近い値の範囲（例「8.8〜9.6」「12.8%〜15.8%」）。
String _nearRangeText(double value, double width, String unit) {
  final t = (value * 10).round();
  final w = (width * 10).round();
  return '${_f1((t - w) / 10)}$unit〜${_f1((t + w) / 10)}$unit';
}

/// 範囲（最小〜最大・走数）。1走だけのときは「値（1走のみ）」。値が無ければ「データなし」。
String _rangeText(List<double> values, String Function(double v) format) {
  if (values.isEmpty) return aiNoDataLabel;
  if (values.length == 1) return '${format(values.first)}（1走のみ）';
  final sorted = [...values]..sort();
  return '${format(sorted.first)}〜${format(sorted.last)}（${values.length}走）';
}

/// 今回の斤量（55.0 → 55、57.5 → 57.5）。読めなければ「-」。
String _weightText(double? v) {
  if (v == null) return '-';
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// 出馬表の文字（馬場状態・天候）。空や「-」は「未発表」。
String _announcedText(String? v) {
  final s = (v ?? '').trim();
  return (s.isEmpty || s == '-') ? aiTodayNotAnnouncedLabel : s;
}

/// 出馬表の馬体重（「478(+4)」）を「478kg(+4)」にする。読めなければ null。
String? _horseWeightText(String? raw) {
  final w = aiParseHorseWeight(raw ?? '');
  if (w == null) return null;
  final change = w.change == null ? '' : '(${w.change! > 0 ? '+${w.change}' : '${w.change}'})';
  return '${w.weight}kg$change';
}

/// 着順の表記（数字が無い走は戦績の表記）。
String _finishText(AiHorseRunFact f) => f.finish == null ? f.record.rank.trim() : '${f.finish}着';

/// 勝ち馬との差の表記（例「+0.4秒」「0.0秒」。読めなければ空）。
String _marginText(AiHorseRunFact f) {
  final m = f.marginToWinner;
  if (m == null) return '';
  final t = (m * 10).round();
  final s = (t.abs() / 10).toStringAsFixed(1);
  if (t > 0) return '+$s秒';
  if (t < 0) return '-$s秒';
  return '$s秒';
}

/// 取消を除くか選んで、馬番の順に並べる（馬番の無い馬は後ろに、渡した順のまま）。
List<AiCushionRunner> _sorted(List<AiCushionRunner> runners, {required bool includeScratched}) {
  final indexed = [
    for (var i = 0; i < runners.length; i++)
      if (includeScratched || !runners[i].base.isScratched) (i, runners[i]),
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

// ---------------------------------------------------------------------------
// 値（芝はクッション値、ダートはダートの含水率〈ゴール前〉。芝のレースは芝の含水率〈ゴール前〉も）
// ---------------------------------------------------------------------------

/// 主の値（集計_クッション値の物差しと同じ値）の名前・単位・近い値の幅・帯・境目。
class _Main {
  final bool isDirt;

  const _Main(this.isDirt);

  String get name => isDirt ? 'ダートの含水率（ゴール前）' : 'クッション値';

  String get unit => isDirt ? '%' : '';

  double get width => isDirt ? aiNearMoisture : aiNearCushion;

  List<double> get borders => isDirt ? aiDirtMoistureBorders : aiCushionBorders;

  String bandOf(double v) => isDirt ? aiDirtMoistureBandOf(v) : aiCushionBandOf(v);

  double? valueOf(AiHorseRunFact f) => isDirt ? f.moistureGoal : f.cushion;
}

/// 芝のレースの芝の含水率（ゴール前）の今回の値（発表・予報の順。値の無いものは入れない。小数1桁に丸める）。
/// 発表は [announced] の芝の含水率（ゴール前）、予報は [forecast] の予測含水率（芝のレースは芝の値）。補足は集計_クッション値の物差しの今回の値と同じ書き方。
List<AiTodayTrackValue> _turfMoistureTodayValues(TrackConditionRecord? announced, AiTodayForecast? forecast) {
  double round1(double v) => (v * 10).round() / 10;
  final measuredDate = announced?.date.trim() ?? '';
  final fetched = (forecast?.fetchedAt ?? '').trim().replaceFirst('T', ' ');
  final baseDate = (forecast?.baselineDate ?? '').trim();
  return [
    if (announced?.moistureTurfGoal != null)
      AiTodayTrackValue(
        isAnnounced: true,
        value: round1(announced!.moistureTurfGoal!),
        note: measuredDate.isEmpty ? '測定日不明' : '$measuredDate の測定',
      ),
    if (forecast?.predictedMoisture != null)
      AiTodayTrackValue(
        isAnnounced: false,
        value: round1(forecast!.predictedMoisture!),
        note: [
          fetched.isEmpty ? '取得時刻不明' : '$fetched 取得',
          if (baseDate.isNotEmpty) '起点 $baseDate の測定',
        ].join('・'),
      ),
  ];
}

/// 開催中の馬場推移の中で、[date]（YYYY-MM-DD）より前の一番新しい測定。無ければ null。
TrackConditionRecord? _previousMeasurement(List<TrackConditionRecord> history, String date) {
  TrackConditionRecord? best;
  for (final r in history) {
    final d = r.date.trim();
    if (d.isEmpty || d.compareTo(date) >= 0) continue;
    if (best == null || d.compareTo(best.date.trim()) > 0) best = r;
  }
  return best;
}

/// 開催中の馬場推移の中で一番新しい測定。無ければ null。
TrackConditionRecord? _latestMeasurement(List<TrackConditionRecord> history) {
  TrackConditionRecord? best;
  for (final r in history) {
    if (best == null || r.date.trim().compareTo(best.date.trim()) > 0) best = r;
  }
  return best;
}

/// 2章の表の行（値の名前・単位・測定の値を取り出す関数）。芝のレースだけクッション値を入れる。
List<({String name, String unit, double? Function(TrackConditionRecord r) of})> _trackRows(bool isDirt) => [
      if (!isDirt) (name: 'クッション値', unit: '', of: (r) => r.cushionValue),
      (name: '芝含水率（ゴール前）', unit: '%', of: (r) => r.moistureTurfGoal),
      (name: '芝含水率（4角）', unit: '%', of: (r) => r.moistureTurf4c),
      (name: 'ダ含水率（ゴール前）', unit: '%', of: (r) => r.moistureDirtGoal),
      (name: 'ダ含水率（4角）', unit: '%', of: (r) => r.moistureDirt4c),
    ];

/// 道悪の行も見るときの理由（馬場状態〈発表〉または予報のJRA基準が稍重以上）。どちらも当たらなければ空。
List<String> _badGoingReasons(String? going, AiTodayForecast? forecast, [String? jraGoing]) {
  final g = (going ?? '').trim();
  final j = (forecast?.jraCondition ?? '').trim();
  // [追加] JRA発表の取り込みと表示 Step5: JRA 発表の馬場状態（今回の面）が稍重以上のときも理由に入れる (v.2026.12.19+26121905)
  final jg = (jraGoing ?? '').trim();
  return [
    if (jg.isNotEmpty && aiIsBadGoing(jg)) '馬場状態（JRA発表）: $jg',
    if (g.isNotEmpty && aiIsBadGoing(g)) '馬場状態（発表）: $g',
    if (j.isNotEmpty && aiIsBadGoing(j)) '予報のJRA基準: $j${forecast?.jraLeaning ?? ''}',
  ];
}

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 「集計_当日」のmdを組み立てる。
/// - [current] は今回のレース（[runners] の事実を作ったときと同じもの）。[raceName] は今回のレース名。
/// - [runners] は今回の出走馬（取消の馬も含めて渡す。7章だけ取消の馬も出す。ほかの章は取消を除く）。馬体重は [AiCushionRunner.currentHorseWeight]（出馬表の表記）。
/// - [announced] はレースの日の JRA の測定（bundle.trackCondition）。無ければ null。
/// - [meetingTrackHistory] は同じ開催の測定（bundle.meetingTrackHistory。直前の測定との差に使う）。
/// - [latestTrack] は今回の競馬場の最新の測定（bundle.latestVenueTrackCondition。発表が無いときに出す）。無ければ推移の一番新しい測定を出す。
/// - [going]・[weather] は出馬表の馬場状態・天候（発表後の更新で入る。無ければ「未発表」）。[startTime] は発走時刻。
/// - [forecast] は天気・馬場予測（[AiTodayForecast.fromSnapshot] で作る）。取れなかったときは null で、理由を [forecastUnavailableReason] に渡す。
/// - [exportedAt] は出力日時。
/// - [jraLines] は2章の天候（出馬表）の次に足す行（JRA発表の馬場状態・天候・アプリ計算。無ければ足さない）。[jraGoing] は JRA 発表の今回の面の馬場状態で、読めていれば4章の道悪の判定と6章の今回の馬場状態に、出馬表の値より先に使う。// [追加] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
String aiBuildTodayMarkdown({
  required AiCurrentRace current,
  required String raceName,
  required List<AiCushionRunner> runners,
  required DateTime exportedAt,
  TrackConditionRecord? announced,
  List<TrackConditionRecord> meetingTrackHistory = const [],
  TrackConditionRecord? latestTrack,
  String? going,
  String? weather,
  String? startTime,
  AiTodayForecast? forecast,
  String? forecastUnavailableReason,
  // [追加] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  List<String> jraLines = const [],
  String? jraGoing,
}) {
  final main = _Main(current.surface == 'ダ');
  final mainValues = aiCushionTodayValuesOf(
    current: current,
    announced: announced,
    predictedCushion: forecast?.predictedCushion,
    predictedMoisture: forecast?.predictedMoisture,
    forecastFetchedAt: forecast?.fetchedAt,
    forecastBaselineDate: forecast?.baselineDate,
  );
  final turfValues = main.isDirt ? const <AiTodayTrackValue>[] : _turfMoistureTodayValues(announced, forecast);
  final active = _sorted(runners, includeScratched: false);
  final all = _sorted(runners, includeScratched: true);

  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_当日（発表・予報の値と馬ごとの範囲・馬場状態・馬体重）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(current.raceId)}');
  buf.writeln('- 開催日: ${_formatDate(current.raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  _writeDefinitions(buf, main, current, active.length, all.length - active.length);
  _writeAnnounced(buf, main, current, announced, meetingTrackHistory, latestTrack, going, weather, jraLines);  // [修正] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  _writeForecast(buf, main, announced, startTime, forecast, forecastUnavailableReason);
  _writeAppliedRows(buf, main, mainValues, turfValues, going, forecast, jraGoing);  // [修正] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  _writeHorseRanges(buf, main, current, active, mainValues, turfValues);
  _writeGoingRecords(buf, current, active, going, forecast, jraGoing);  // [修正] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  _writeEntries(buf, active, all);
  _writeWeights(buf, active);
  return buf.toString();
}

// ---- 1. この資料の定義 ----

void _writeDefinitions(StringBuffer buf, _Main main, AiCurrentRace current, int activeCount, int scratchedCount) {
  buf.writeln(aiTodayHeading1);
  buf.writeln();
  buf.writeln('- 対象: ${_formatDate(current.raceDate)} ${_currentCourseText(current)}・出走$activeCount頭（取消$scratchedCount頭）');
  buf.writeln('- 出力日時の時点でアプリにある値だけを出す。前回の書き出し（登録の段階の全データ・前回の追加データ）との差はこの資料に無い。今回のオッズ・人気、過去走の人気は出さない。');
  buf.writeln('- 発表の値: レースの日の JRA の測定（クッション値・含水率）としてアプリに保存された値。測定日だけを書く（アプリは測定時刻・発表時刻を保存していない）。レースの日の測定が無ければ「まだ保存されていない」と書き、最新の測定を出す。');
  buf.writeln('- 馬場状態・天候: 出馬表の「馬場」「天候」（JRA の発表のあとに出馬表を更新すると入る）。無ければ「$aiTodayNotAnnouncedLabel」。');
  buf.writeln('- 直前の測定との差: 同じ開催の測定のうち、発表の測定日より前の一番新しい測定との差（発表−直前。値ごと）。');
  buf.writeln('- 予報の値: アプリの天気・馬場予測（取得時刻の時点の予報と、それを使った推定）。確定値ではない。予測クッション値は芝のレースだけ、予測含水率は芝のレースは芝、ダートのレースはダートのゴール前の値。');
  buf.writeln('- 今回の値: 発表があれば発表を主にして予報を並べ、物差しには両方を当てる。発表が無ければ予報だけ。値は小数1桁に丸める。');
  if (main.isDirt) {
    buf.writeln('- 物差しの値: ダートのレースのため、ダートの含水率（ゴール前）。帯は 6%以下／7〜10%／11〜13%／14%以上（集計_クッション値の物差しと同じ）。境目に近い＝境目 7・11・14 から±${_f1(aiNearMoisture)}% 以内。近い値は±${_f1(aiNearMoisture)}%。');
  } else {
    buf.writeln('- 物差しの値: 芝のレースのため、クッション値。帯は 〜8.9／9.0〜9.9／10.0〜10.9／11.0〜（集計_クッション値の物差しと同じ）。境目に近い＝境目 9.0・10.0・11.0 から±${_f1(aiNearCushion)} 以内。近い値は±${_f1(aiNearCushion)}。');
    buf.writeln('- 芝の含水率（ゴール前）: 芝のレースでは、クッション値に加えて芝の含水率（ゴール前）の範囲も馬ごとに出す。帯は作らない。範囲は競馬場で分けない（各走に競馬場を添える）。近い値は±${_f1(aiNearMoisture)}%。');
  }
  buf.writeln('- 道悪の行: 馬場状態（発表）が稍重以上、または予報のJRA基準が稍重以上のときだけ、「道悪の行も見る」と書く。');
  buf.writeln('- 数える走: 今回の出走馬の、今回のレースの日より前に実際に出走した走（取消・除外は入らない。競走中止・失格は着外）。5章・6章は今回と同じ面（${current.surface}）の走、8章は面を問わず全部の走（障害も）。');
  buf.writeln('- 成績: `勝-2着-3着-着外(n走・好走k)`。好走＝3着以内、または勝ち馬と0.3秒以内。大敗＝6着以下、または勝ち馬と1.0秒以上。当てはまる走が無ければ「$aiNoDataLabel」（苦手とは扱わない）。');
  buf.writeln('- 範囲: 最小〜最大（端の値も除かない。走数つき）。範囲が1走だけで決まるときは「1走のみ」と書き、幅として扱わない。');
  buf.writeln('- 今回の値の位置: 好走した範囲の「内」（端と同じも内）・「外（上）」「外（下）」、走った範囲の外は「未経験（上）」「未経験（下）」。走った範囲の中で好走が無ければ「好走なし」。${main.isDirt ? 'ダートの含水率は全部の走で当てはめる' : 'クッション値は同じ競馬場→同じ芝の種類→全部の走の順に当てはめる'}（集計_クッション値の物差しの4章と同じ）。');
  buf.writeln('- 上限・下限は、その馬が実際に走って結果を出した値の範囲という事実で、適性の限界ではない。範囲の外は未経験で、苦手とは扱わない。');
  buf.writeln('- 馬場状態ごとの成績: 今回と同じ面の走を、その走の馬場状態（良・稍重・重・不良）で分ける。道悪＝稍重以上。今回の馬場状態は、JRAの発表（2章）が読めていればそれ、無ければ発表（出馬表の馬場）、それも無ければ予報のJRA基準。');  // [修正] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  buf.writeln('- 馬体重: 出馬表に値があるときだけ使う。全頭が無ければ「$aiTodayAllWeightsNotAnnouncedLabel」。好走時の体重の範囲は面を問わず全部の走。近い値は±${aiNearWeightKg}kg。調教後馬体重は扱わない。');
  buf.writeln('- 継続／乗り替わり: 今回の騎手と前走の騎手が同じ騎手か（集計_確定後と調教の2章と同じ判定）。かっこの中はこの騎手での騎乗回数（0なら「初騎乗」）。');
  buf.writeln();
}

// ---- 2. 発表の値 ----

void _writeAnnounced(
  StringBuffer buf,
  _Main main,
  AiCurrentRace current,
  TrackConditionRecord? announced,
  List<TrackConditionRecord> history,
  TrackConditionRecord? latestTrack,
  String? going,
  String? weather,
  List<String> jraLines,  // [追加] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
) {
  buf.writeln(aiTodayHeading2);
  buf.writeln();
  buf.writeln('- 馬場状態（出馬表）: ${_announcedText(going)}');
  buf.writeln('- 天候（出馬表）: ${_announcedText(weather)}');
  for (final line in jraLines) {
    buf.writeln(line);
  }
  final rows = _trackRows(main.isDirt);
  if (announced == null) {
    buf.writeln('- 発表の値: まだ保存されていない（レースの日〈${_isoDate(current.raceDate)}〉の測定がアプリに無い）');
    final latest = latestTrack ?? _latestMeasurement(history);
    if (latest == null) {
      buf.writeln('- 最新の測定: アプリに保存された値なし');
      buf.writeln();
      return;
    }
    final date = latest.date.trim().isEmpty ? '日付不明' : latest.date.trim();
    buf.writeln('- 最新の測定: $date（発表の値ではない）');
    buf.writeln();
    buf.writeln('| 値 | 最新の測定（$date） |');
    buf.writeln('|---|---|');
    for (final row in rows) {
      buf.writeln('| ${row.name} | ${_valueText(row.of(latest), row.unit)} |');
    }
    buf.writeln();
    return;
  }
  final date = announced.date.trim().isEmpty ? '日付不明' : announced.date.trim();
  final prev = _previousMeasurement(history, announced.date.trim());
  buf.writeln('- 測定日: $date（測定時刻は保存していない）');
  buf.writeln('- 直前の測定: ${prev == null ? '同じ開催の測定に無い' : prev.date.trim()}');
  buf.writeln();
  buf.writeln('| 値 | 発表（$date） | 直前の測定（${prev == null ? 'なし' : prev.date.trim()}） | 差（発表−直前） |');
  buf.writeln('|---|---|---|---|');
  for (final row in rows) {
    final now = row.of(announced);
    final before = prev == null ? null : row.of(prev);
    final diff = (now == null || before == null) ? '-' : '${_signedDiffText(now, before)}${row.unit}';
    buf.writeln('| ${row.name} | ${_valueText(now, row.unit)} | ${_valueText(before, row.unit)} | $diff |');
  }
  buf.writeln();
}

// ---- 3. 最新の天気・馬場予測 ----

void _writeForecast(
  StringBuffer buf,
  _Main main,
  TrackConditionRecord? announced,
  String? startTime,
  AiTodayForecast? forecast,
  String? unavailableReason,
) {
  buf.writeln(aiTodayHeading3);
  buf.writeln();
  if (forecast == null) {
    final reason = (unavailableReason ?? '').trim();
    buf.writeln('- 天気・馬場予測: 取れなかった（${reason.isEmpty ? '理由不明' : reason}）');
    buf.writeln();
    return;
  }
  final fetched = forecast.fetchedAt.trim();
  final base = (forecast.baselineDate ?? '').trim();
  final start = (startTime ?? '').trim();
  buf.writeln('- 取得時刻: ${fetched.isEmpty ? '不明' : fetched}（予報・推定はこの時点のもの。確定値ではない）');
  buf.writeln('- 起点の測定日: ${base.isEmpty ? 'なし' : base}');
  buf.writeln('- 発走時刻（${start.isEmpty ? '-' : start}）の予報: ${_cell(forecast.raceTimeWeather ?? '')} / 降水確率 ${forecast.precipitationProbability == null ? '-' : '${forecast.precipitationProbability}%'} / 降水量 ${_valueText(forecast.precipitation, 'mm')}');
  final moisture = forecast.predictedMoisture;
  if (moisture == null) {
    buf.writeln('- 馬場予測: 起点となる馬場の測定が無いため計算できない');
    buf.writeln();
    return;
  }
  final condition = (forecast.jraCondition ?? '').trim();
  buf.writeln('- JRA基準の予測: ${condition.isEmpty ? '-' : '$condition${forecast.jraLeaning ?? ''}'}');
  buf.writeln('- 予測含水率（${main.isDirt ? 'ダート・ゴール前' : '芝・ゴール前'}）: ${_valueText(moisture, '%')}');
  if (!main.isDirt) buf.writeln('- 予測クッション値: ${_valueText(forecast.predictedCushion, '')}');
  if (announced == null) {
    buf.writeln('- 発表−予報: 発表なし');
    buf.writeln();
    return;
  }
  final diffs = <String>[];
  if (!main.isDirt && announced.cushionValue != null && forecast.predictedCushion != null) {
    diffs.add('クッション値 ${_signedDiffText(announced.cushionValue!, forecast.predictedCushion!)}（発表 ${_f1(announced.cushionValue!)}・予報 ${_f1(forecast.predictedCushion!)}）');
  }
  final announcedMoisture = main.isDirt ? announced.moistureDirtGoal : announced.moistureTurfGoal;
  if (announcedMoisture != null) {
    diffs.add('${main.isDirt ? 'ダ含水率（ゴール前）' : '芝含水率（ゴール前）'} ${_signedDiffText(announcedMoisture, moisture)}%（発表 ${_f1(announcedMoisture)}%・予報 ${_f1(moisture)}%）');
  }
  buf.writeln('- 発表−予報: ${diffs.isEmpty ? '比べる値なし' : diffs.join('、')}');
  buf.writeln();
}

// ---- 4. 物差しの当たった行 ----

void _writeAppliedRows(
  StringBuffer buf,
  _Main main,
  List<AiTodayTrackValue> mainValues,
  List<AiTodayTrackValue> turfValues,
  String? going,
  AiTodayForecast? forecast,
  String? jraGoing,  // [追加] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
) {
  buf.writeln(aiTodayHeading4);
  buf.writeln();
  if (mainValues.isEmpty) {
    buf.writeln('- ${main.name}: 今回の値（発表・予報）が無いため当てはめない');
  } else {
    buf.writeln('${main.name}（集計_クッション値の物差し〈出し直し〉の3章の帯の行。発表・予報の両方を当てる）');
    buf.writeln();
    buf.writeln('| 値 | 測定・取得 | ${main.name} | 当たる帯の行 | 境目 | 近い値の範囲 |');
    buf.writeln('|---|---|---|---|---|---|');
    for (final v in mainValues) {
      final border = aiNearBorderOf(v.value, main.borders, main.width);
      final cells = [
        v.label,
        v.note,
        '${_f1(v.value)}${main.unit}',
        main.bandOf(v.value),
        border == null
            ? '境目に近くない'
            : '境目に近い（境目 ${_f1(border)}${main.unit} から±${_f1(main.width)}${main.unit} 以内。隣の帯の行も見る）',
        '${_nearRangeText(v.value, main.width, main.unit)}（±${_f1(main.width)}${main.unit}）',
      ];
      buf.writeln('| ${cells.map(_cell).join(' | ')} |');
    }
  }
  buf.writeln();
  if (!main.isDirt) {
    if (turfValues.isEmpty) {
      buf.writeln('- 芝含水率（ゴール前）: 今回の値（発表・予報）が無いため当てはめない');
    } else {
      buf.writeln('芝含水率（ゴール前）（帯は作らない。5章の馬ごとの範囲に当てる）');
      buf.writeln();
      buf.writeln('| 値 | 測定・取得 | 芝含水率（ゴール前） | 近い値の範囲 |');
      buf.writeln('|---|---|---|---|');
      for (final v in turfValues) {
        final cells = [
          v.label,
          v.note,
          '${_f1(v.value)}%',
          '${_nearRangeText(v.value, aiNearMoisture, '%')}（±${_f1(aiNearMoisture)}%）',
        ];
        buf.writeln('| ${cells.map(_cell).join(' | ')} |');
      }
    }
    buf.writeln();
  }
  final reasons = _badGoingReasons(going, forecast, jraGoing);  // [修正] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  if (reasons.isNotEmpty) {
    buf.writeln('- 道悪の行も見る（${reasons.join('・')}）');
    buf.writeln();
  }
}

// ---- 5. 馬ごとの上限・下限の内か外か ----

void _writeHorseRanges(
  StringBuffer buf,
  _Main main,
  AiCurrentRace current,
  List<AiCushionRunner> runners,
  List<AiTodayTrackValue> mainValues,
  List<AiTodayTrackValue> turfValues,
) {
  buf.writeln(aiTodayHeading5);
  buf.writeln();
  buf.writeln('### ${main.name}');
  buf.writeln();
  if (mainValues.isEmpty) {
    buf.writeln('- 今回の値（発表・予報）が無いため当てはめない（範囲は集計_クッション値の物差しの5章）');
    buf.writeln();
  } else {
    final heads = [
      for (final v in mainValues) ...[
        '今回の値の位置（${v.label} ${_f1(v.value)}${main.unit}）',
        '${v.label}±${_f1(main.width)}${main.unit}（${_nearRangeText(v.value, main.width, main.unit)}）の成績',
      ],
    ];
    buf.writeln('| 馬 | 同じ面の走数 | ${heads.join(' | ')} | 注記 |');
    buf.writeln('|---|---|${'---|' * heads.length}---|');
    for (final p in runners) {
      final r = p.base;
      final same = r.facts.sameSurfaceRuns;
      final measured = same.where((f) => main.valueOf(f) != null).length;
      final notes = [if (r.facts.hasFewRuns) aiFewRunsLabel];
      final cells = [
        _label(p),
        '${same.length}走（値あり $measured・$aiNoMeasurementLabel ${same.length - measured}）',
        for (final v in mainValues) ...[
          same.isEmpty ? '同じ面の走なし' : aiCushionPositionTextOf(current: current, runs: same, reference: v.value),
          AiRunTally.of(same.where((f) => main.valueOf(f) != null && aiIsNear(main.valueOf(f)!, v.value, main.width))).text,
        ],
        notes.isEmpty ? '-' : notes.join('・'),
      ];
      buf.writeln('| ${cells.map(_cell).join(' | ')} |');
    }
    buf.writeln();
  }
  if (!main.isDirt) _writeTurfMoistureRanges(buf, runners, turfValues);
}

/// 芝の含水率（ゴール前）の位置（値は10倍して四捨五入した整数で比べる）。範囲が1走だけなら「（1走のみ）」を添える。
String _turfPositionText(List<AiHorseRunFact> same, double reference) {
  if (same.isEmpty) return '同じ面の走なし';
  final values = [
    for (final f in same)
      if (f.moistureGoal != null) f.moistureGoal!,
  ];
  final good = [
    for (final f in same)
      if (f.moistureGoal != null && f.isGoodRun) f.moistureGoal!,
  ];
  final pos = aiRangePositionOf(reference: reference, values: values, goodValues: good);
  if (pos == null) return '値のある走なし';
  return values.length == 1 ? '$pos（1走のみ）' : pos;
}

void _writeTurfMoistureRanges(StringBuffer buf, List<AiCushionRunner> runners, List<AiTodayTrackValue> values) {
  buf.writeln('### 芝の含水率（ゴール前）');
  buf.writeln();
  buf.writeln('今回と同じ面（芝）の走のうち、その日の芝の含水率（ゴール前）のある走。競馬場で分けない。');
  buf.writeln();
  final heads = [
    for (final v in values) ...[
      '今回の値の位置（${v.label} ${_f1(v.value)}%）',
      '${v.label}±${_f1(aiNearMoisture)}%（${_nearRangeText(v.value, aiNearMoisture, '%')}）の成績',
    ],
  ];
  buf.writeln('| 馬 | 同じ面の走数 | 走った範囲 | 好走した範囲 |${heads.map((h) => ' $h |').join()}');
  buf.writeln('|---|---|---|---|${'---|' * heads.length}');
  for (final p in runners) {
    final same = p.base.facts.sameSurfaceRuns;
    final measured = [
      for (final f in same)
        if (f.moistureGoal != null) f,
    ];
    final cells = [
      _label(p),
      '${same.length}走（値あり ${measured.length}・$aiNoMeasurementLabel ${same.length - measured.length}）',
      _rangeText([for (final f in measured) f.moistureGoal!], (v) => '${_f1(v)}%'),
      _rangeText([for (final f in measured) if (f.isGoodRun) f.moistureGoal!], (v) => '${_f1(v)}%'),
      for (final v in values) ...[
        _turfPositionText(same, v.value),
        AiRunTally.of(measured.where((f) => aiIsNear(f.moistureGoal!, v.value, aiNearMoisture))).text,
      ],
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
  buf.writeln('値の順の一覧（芝の含水率〈ゴール前〉の小さい順。値（競馬場 日付 着順 勝ち馬との差 印））');
  buf.writeln();
  for (final p in runners) {
    final measured = [
      for (final f in p.base.facts.sameSurfaceRuns)
        if (f.moistureGoal != null) f,
    ]..sort((a, b) {
        final c = a.moistureGoal!.compareTo(b.moistureGoal!);
        return c != 0 ? c : a.date.compareTo(b.date);
      });
    final items = [
      for (final f in measured)
        '${_f1(f.moistureGoal!)}%（${[
          f.venueName ?? '競馬場不明',
          f.record.date.trim(),
          _finishText(f),
          _marginText(f),
          if (f.isGoodRun) '好走',
          if (f.isBigLoss) '大敗',
        ].where((s) => s.isNotEmpty).join(' ')}）',
    ];
    buf.writeln('- ${_label(p)}: ${items.isEmpty ? '値のある走なし' : items.join(' / ')}');
  }
  buf.writeln();
}

// ---- 6. 馬場状態ごとの成績 ----

void _writeGoingRecords(
  StringBuffer buf,
  AiCurrentRace current,
  List<AiCushionRunner> runners,
  String? going,
  AiTodayForecast? forecast,
  String? jraGoing,  // [追加] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
) {
  buf.writeln(aiTodayHeading6);
  buf.writeln();
  final jraGoingLabel = aiGoingLabelOf(jraGoing ?? '');
  final announcedGoing = jraGoingLabel ?? aiGoingLabelOf(going ?? '');
  final forecastGoing = aiGoingLabelOf(forecast?.jraCondition ?? '');
  final String? target;
  if (announcedGoing != null) {
    target = announcedGoing;
    buf.writeln('- 今回の馬場状態: $announcedGoing（${jraGoingLabel != null ? 'JRAの発表' : '出馬表の発表'}）');  // [修正] JRA発表の取り込みと表示 Step5 (v.2026.12.19+26121905)
  } else if (forecastGoing != null) {
    target = forecastGoing;
    buf.writeln('- 今回の馬場状態: 発表なし。予報のJRA基準は $forecastGoing${forecast?.jraLeaning ?? ''}');
  } else {
    target = null;
    buf.writeln('- 今回の馬場状態: 発表なし・予報なし');
  }
  buf.writeln('- 数える走: 今回と同じ面（${current.surface}）の走。馬場状態の読めない走は、どの列にも入らない（同じ面の走数には入る）。');
  buf.writeln();
  final heads = [for (final g in aiGoingLabels) g == target ? '$g（今回）' : g];
  buf.writeln('| 馬 | 同じ面の走数 | ${heads.join(' | ')} | $aiBadGoingLabel（稍重以上） |');
  buf.writeln('|---|---|${'---|' * aiGoingLabels.length}---|');
  for (final p in runners) {
    final same = p.base.facts.sameSurfaceRuns;
    final cells = [
      _label(p),
      '${same.length}走',
      for (final g in aiGoingLabels) AiRunTally.of(same.where((f) => f.going == g)).text,
      AiRunTally.of(same.where((f) => f.isBadGoing)).text,
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}

// ---- 7. 出否・騎手・馬体重 ----

void _writeEntries(StringBuffer buf, List<AiCushionRunner> active, List<AiCushionRunner> all) {
  buf.writeln(aiTodayHeading7);
  buf.writeln();
  final scratched = [
    for (final r in all)
      if (r.base.isScratched) r,
  ];
  final anyWeight = all.any((r) => _horseWeightText(r.currentHorseWeight) != null);
  buf.writeln('- 出走: ${active.length}頭');
  buf.writeln('- 取消: ${scratched.isEmpty ? 'なし' : '${scratched.length}頭（${scratched.map(_label).join('、')}）'}');
  if (!anyWeight) buf.writeln('- 馬体重: $aiTodayAllWeightsNotAnnouncedLabel');
  buf.writeln();
  buf.writeln('| 馬 | 出否 | 今回の騎手 | 継続・乗り替わり（この騎手での騎乗回数） | 斤量 |${anyWeight ? ' 馬体重 |' : ''}');
  buf.writeln('|---|---|---|---|---|${anyWeight ? '---|' : ''}');
  for (final p in all) {
    final check = aiEntryCheckOf(AiPositionRunner(base: p.base));
    final cells = [
      _label(p),
      check.statusText,
      p.base.jockey,
      check.jockeyChangeText,
      _weightText(p.base.carriedWeight),
      if (anyWeight) _horseWeightText(p.currentHorseWeight) ?? aiTodayNotAnnouncedLabel,
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}

// ---- 8. 馬体重の物差し ----

void _writeWeights(StringBuffer buf, List<AiCushionRunner> runners) {
  buf.writeln(aiTodayHeading8);
  buf.writeln();
  if (!runners.any((r) => _horseWeightText(r.currentHorseWeight) != null)) {
    buf.writeln('- $aiTodayAllWeightsNotAnnouncedLabel');
    buf.writeln();
    return;
  }
  buf.writeln('面を問わず全部の走（障害も）。今回の体重は出馬表の値（無い馬は「$aiTodayNotAnnouncedLabel」）。');
  buf.writeln();
  buf.writeln('| 馬 | 今回の体重 | 好走時の体重の範囲 | 今回の体重の位置 | 今回±${aiNearWeightKg}kgの成績 |');
  buf.writeln('|---|---|---|---|---|');
  for (final p in runners) {
    final runs = p.base.facts.runs;
    final good = [
      for (final f in runs)
        if (f.isGoodRun && f.horseWeight != null) f.horseWeight!.toDouble(),
    ];
    final current = aiParseHorseWeight(p.currentHorseWeight ?? '');
    final cells = [
      _label(p),
      _horseWeightText(p.currentHorseWeight) ?? aiTodayNotAnnouncedLabel,
      _rangeText(good, (v) => '${v.round()}kg'),
      current == null ? '-' : aiWeightRelationTextOf(current.weight, good),
      current == null
          ? '-'
          : AiRunTally.of(runs.where((f) => f.horseWeight != null && (f.horseWeight! - current.weight).abs() <= aiNearWeightKg)).text,
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}
