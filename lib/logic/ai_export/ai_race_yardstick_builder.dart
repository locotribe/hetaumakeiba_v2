// lib/logic/ai_export/ai_race_yardstick_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_corner_formation.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_lap_sections.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart';
import 'package:hetaumakeiba_v2/logic/past_race_horse_data.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/services/statistics_service.dart' show StatisticsService;
import 'package:hetaumakeiba_v2/utils/speed_index_date_parser.dart';

// [追加] AI集計 段階1 Step3: AIに渡す集計ファイル「集計_レースと物差し」（md）を、過去の全馬の行（aiBuildPastHorseRows）と過去の結果から組み立てる。設計書 4章のとおり (v.2026.12.14+26121403)
// 画面・DB・通信に触れない純粋な関数だけを置く。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiYardstickHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiYardstickHeading2 = '## 2. 年ごとの条件';

/// 3章の見出し。
const String aiYardstickHeading3 = '## 3. 年ごとの3着以内';

/// 4章の見出し。
const String aiYardstickHeading4 = '## 4. 中盤と上り最速の馬';

/// 5章の見出し。
const String aiYardstickHeading5 = '## 5. 位置ごとの成績';

/// 6章の見出し。
const String aiYardstickHeading6 = '## 6. 前走の距離の組と位置';

/// 7章の見出し。
const String aiYardstickHeading7 = '## 7. 前走の上り';

/// 8章の見出し。
const String aiYardstickHeading8 = '## 8. 馬体重と斤量';

/// 9章の見出し。
const String aiYardstickHeading9 = '## 9. 条件ごとの成績';

/// 10章の見出し。
const String aiYardstickHeading10 = '## 10. クッション値の物差し（レースの部分）';

/// 区分に当てはまらない馬（値が無い馬）の行の名前。
const String aiNoValueLabel = '値なし';

// ---------------------------------------------------------------------------
// 成績の書き方（設計書 2-1）
// ---------------------------------------------------------------------------

/// [rows] の成績「勝-2着-3着-着外（3着以内/頭数・3着以内の率%）」。0頭のときは「0頭」。
/// 競走中止・失格（着順が無い馬）は着外として数える。
String aiRecordText(List<AiPastHorseRow> rows) {
  if (rows.isEmpty) return '0頭';
  var win = 0;
  var second = 0;
  var third = 0;
  for (final r in rows) {
    if (r.finish == 1) {
      win++;
    } else if (r.finish == 2) {
      second++;
    } else if (r.finish == 3) {
      third++;
    }
  }
  final top3 = win + second + third;
  final other = rows.length - top3;
  final rate = (top3 * 1000 / rows.length).round() / 10;
  return '$win-$second-$third-$other（$top3/${rows.length}・${rate.toStringAsFixed(1)}%）';
}

/// [rows] のうち3着以内の馬がいた年（西暦の下2桁。古い順。カンマ区切り）。いなければ「-」。
String aiTop3YearsText(List<AiPastHorseRow> rows) {
  final years = <int>{
    for (final r in rows)
      if (r.isTop3) r.year,
  }.toList()
    ..sort();
  if (years.isEmpty) return '-';
  return years.map((y) => (y % 100).toString().padLeft(2, '0')).join(',');
}

// ---------------------------------------------------------------------------
// 数の書き方
// ---------------------------------------------------------------------------

/// 小数1桁。null は「-」。
String _f1(double? v) => v == null ? '-' : v.toStringAsFixed(1);

/// 小数2桁。null は「-」。
String _f2(double? v) => v == null ? '-' : v.toStringAsFixed(2);

/// 整数なら整数、そうでなければ小数1桁（中央値・範囲に使う）。null は「-」。
String _num(double? v) {
  if (v == null) return '-';
  final t = (v * 10).round();
  if (t % 10 == 0) return (t ~/ 10).toString();
  return (t / 10).toStringAsFixed(1);
}

/// 符号つきの整数（+3・0・-2）。null は「-」。
String _signedInt(int? v) {
  if (v == null) return '-';
  return v > 0 ? '+$v' : '$v';
}

/// 符号つきの小数1桁（+2.8・0.0・-1.9）。null は「-」。
String _signedF1(double? v) {
  if (v == null) return '-';
  final t = (v * 10).round();
  final s = (t.abs() / 10).toStringAsFixed(1);
  if (t > 0) return '+$s';
  if (t < 0) return '-$s';
  return s;
}

/// 符号つきの中央値（+3・+2.5・0・-1）。null は「-」。
String _signedNum(double? v) {
  if (v == null) return '-';
  final t = (v * 10).round();
  final s = _num(t.abs() / 10);
  if (t > 0) return '+$s';
  if (t < 0) return '-$s';
  return s;
}

/// 表のセルに入れる文字（「|」と改行を置き換える）。空は「-」。
String _cell(String v) {
  final s = v.replaceAll('|', '／').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  return s.isEmpty ? '-' : s;
}

/// 平均。値が無ければ null。
double? _mean(Iterable<num> values) {
  final list = values.toList();
  if (list.isEmpty) return null;
  var sum = 0.0;
  for (final v in list) {
    sum += v;
  }
  return sum / list.length;
}

/// 分位点（0〜1）。値を小さい順に並べ、間を直線で補う（表計算ソフトの PERCENTILE.INC と同じ）。値が無ければ null。
double? _quantile(Iterable<num> values, double q) {
  final list = values.map((v) => v.toDouble()).toList()..sort();
  if (list.isEmpty) return null;
  final pos = (list.length - 1) * q;
  final lower = pos.floor();
  final upper = pos.ceil();
  if (lower == upper) return list[lower];
  return list[lower] + (list[upper] - list[lower]) * (pos - lower);
}

/// 中央値。値が無ければ null。
double? _median(Iterable<num> values) => _quantile(values, 0.5);

/// 「平均／中央値」。値が無ければ「-」。
String _meanMedian(Iterable<num> values) {
  final list = values.toList();
  if (list.isEmpty) return '-';
  return '${_f1(_mean(list))}／${_num(_median(list))}';
}

/// 「平均／中央値」（符号つき。差に使う）。値が無ければ「-」。
String _signedMeanMedian(Iterable<num> values) {
  final list = values.toList();
  if (list.isEmpty) return '-';
  return '${_signedF1(_mean(list))}／${_signedNum(_median(list))}';
}

/// 秒を時計の文字にする（92.6 → 1:32.6、58.3 → 58.3）。
String _clock(double? seconds) {
  if (seconds == null) return '-';
  final tenths = (seconds * 10).round();
  final minutes = tenths ~/ 600;
  final rest = (tenths - minutes * 600) / 10;
  if (minutes == 0) return rest.toStringAsFixed(1);
  return '$minutes:${rest.toStringAsFixed(1).padLeft(4, '0')}';
}

/// 日時を「2026-12-14 06:58」の形にする。
String _formatExportedAt(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

// ---------------------------------------------------------------------------
// 年ごとの材料
// ---------------------------------------------------------------------------

/// 1年分の材料（過去の結果1つと、その年の行）。
class _Year {
  final RaceResult result;
  final List<AiPastHorseRow> rows;
  final int year;
  final String venue;
  final bool isAlternate;
  final int? distance;
  final AiLapSections? laps;
  final AiCornerFormation? formation3;
  final AiCornerFormation? formation4;
  final TrackConditionRecord? track;

  _Year({
    required this.result,
    required this.rows,
    required this.year,
    required this.venue,
    required this.isAlternate,
    required this.distance,
    required this.laps,
    required this.formation3,
    required this.formation4,
    required this.track,
  });

  /// 3着以内の馬（着順の順）。
  List<AiPastHorseRow> get top3 => [
        for (final r in rows)
          if (r.isTop3) r,
      ];

  /// 着外の馬（中止・失格を含む）。
  List<AiPastHorseRow> get others => [
        for (final r in rows)
          if (!r.isTop3) r,
      ];

  /// 勝ち馬（1着が複数のとき＝同着は最初の馬）。
  AiPastHorseRow? get winner {
    for (final r in rows) {
      if (r.finish == 1) return r;
    }
    return null;
  }

  /// 馬場状態（「芝 : 良」「ダート : 稍重」の値）。読めなければ空文字。
  String get going {
    final m = RegExp(r'(?:芝|ダート|障害)\s*:\s*([^\s/]+)').firstMatch(result.raceInfo);
    return m?.group(1) ?? '';
  }

  /// 年の表記（代替開催の年は「2020（代替開催・京都）」）。
  String get yearLabel => isAlternate ? '$year（代替開催・$venue）' : '$year';
}

/// レース結果の距離（m）。読めなければ null。
int? _distanceOfRaceInfo(String raceInfo) {
  final m = RegExp(r'(\d{3,4})m').firstMatch(raceInfo);
  if (m == null) return null;
  return int.parse(m.group(1)!);
}

/// ダートのレースか（レース結果の「コース・天候・馬場」が「ダ」で始まる）。
bool _isDirtRaceInfo(String raceInfo) => raceInfo.trim().startsWith('ダ');

List<_Year> _yearsOf(
  String currentRaceId,
  List<RaceResult> pastResults,
  List<AiPastHorseRow> rows,
  Map<String, TrackConditionRecord?> trackByRaceId,
) {
  final sorted = [...pastResults]..sort((a, b) => b.raceId.compareTo(a.raceId));
  final years = <_Year>[];
  for (final r in sorted) {
    final yearRows = [
      for (final row in rows)
        if (row.raceId == r.raceId) row,
    ];
    final excluded = <int>{
      for (final h in r.horseResults)
        if (isNonStarterRank(h.rank) && int.tryParse(h.horseNumber.trim()) != null)
          int.parse(h.horseNumber.trim()),
    };
    final distance = _distanceOfRaceInfo(r.raceInfo);
    final year = RegExp(r'^\d{12}$').hasMatch(r.raceId)
        ? int.parse(r.raceId.substring(0, 4))
        : (parseRaceDateForSpeedIndex(r.raceDate)?.year ?? 0);
    years.add(_Year(
      result: r,
      rows: yearRows,
      year: year,
      venue: aiVenueNameOfRaceId(r.raceId) ?? '',
      isAlternate: aiIsAlternateVenue(pastRaceId: r.raceId, currentRaceId: currentRaceId),
      distance: distance,
      laps: distance == null ? null : aiLapSectionsOf(distance: distance, lapTimes: r.lapTimes),
      formation3: aiCornerFormationOf(r.cornerPassages, 3, excludedHorseNumbers: excluded),
      formation4: aiCornerFormationOf(r.cornerPassages, 4, excludedHorseNumbers: excluded),
      track: trackByRaceId[r.raceId],
    ));
  }
  return years;
}

/// 隊列の馬身差の目安の、対象の年の中での順位（大きい順。同じ値は同じ順位）。キー: raceId。
Map<String, int> _lengthRanks(List<_Year> years, AiCornerFormation? Function(_Year) pick) {
  final values = <String, int>{
    for (final y in years)
      if (pick(y) != null) y.result.raceId: (pick(y)!.totalLengths * 10).round(),
  };
  return {
    for (final e in values.entries)
      e.key: 1 + values.values.where((v) => v > e.value).length,
  };
}

/// 隊列の表記（例「2頭の併走・先頭と2番手「,」・14.5馬身（3位）・馬群9」）。
String _formationText(AiCornerFormation? f, int? rank) {
  if (f == null) return '-';
  final gap = f.leaderGapSymbol == null ? 'なし' : '「${f.leaderGapSymbol}」';
  return '${f.leaderShape}・先頭と2番手$gap・${_f1(f.totalLengths)}馬身（${rank ?? '-'}位）・馬群${f.groupCount}';
}

/// 馬の表記（「9 スターアニス」）。
String _horseLabel(AiPastHorseRow r) => '${r.horseNumber ?? '-'} ${r.horseName}';

/// 着順の表記（数字が無い馬は着順表の表記）。
String _finishLabel(AiPastHorseRow r) => r.finish?.toString() ?? r.finishText;

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 「集計_レースと物差し」のmdを組み立てる。
/// - [raceId]・[raceName]・[raceDate] は今回のレース。
/// - [pastResults] は過去の同じレースの結果（今の過去データと同じもの）。年の新しい順に並べ替えて出す。
/// - [rows] は [aiBuildPastHorseRows]（同じ [raceId]・[pastResults]）で作った過去の全馬の行。集計はこの行から数える。
/// - [trackByRaceId] は過去の年の raceId → その日のJRA発表の馬場（今の過去データと同じもの）。
/// - [referenceTrack] は今回の競馬場の最新の発表値（参考値）。無ければ null。
String aiBuildRaceYardstickMarkdown({
  required String raceId,
  required String raceName,
  required String raceDate,
  required List<RaceResult> pastResults,
  required List<AiPastHorseRow> rows,
  required DateTime exportedAt,
  Map<String, TrackConditionRecord?> trackByRaceId = const {},
  TrackConditionRecord? referenceTrack,
}) {
  final years = _yearsOf(raceId, pastResults, rows, trackByRaceId);
  final isDirt = years.isNotEmpty && _isDirtRaceInfo(years.first.result.raceInfo);
  final counted = [for (final y in years) ...y.rows];

  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_レースと物差し（過去の同じレースの集計）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(raceId)}');
  buf.writeln('- 開催日: ${_cell(raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  _writeDefinitions(buf, years, counted, isDirt);
  if (years.isEmpty) {
    buf.writeln('（過去のレース結果なし）');
    return buf.toString();
  }
  _writeYearConditions(buf, years, isDirt);
  _writeTop3ByYear(buf, years);
  _writeMiddleAndFastest(buf, years);
  _writePositions(buf, counted);
  _writeDistanceGroups(buf, counted);
  _writePrevAgari(buf, counted);
  _writeWeights(buf, counted);
  _writeConditions(buf, counted, raceDate);
  _writeYardstick(buf, years, isDirt, referenceTrack);
  return buf.toString();
}

// ---- 1. この資料の定義 ----

void _writeDefinitions(StringBuffer buf, List<_Year> years, List<AiPastHorseRow> counted, bool isDirt) {
  buf.writeln(aiYardstickHeading1);
  final yearList = years.map((y) => y.yearLabel).join('、');
  buf.writeln('- 対象: 過去の同じレースのうちアプリに結果がある${years.length}年（${yearList.isEmpty ? 'なし' : yearList}）。');
  buf.writeln('- 数えた頭数: 延べ${counted.length}頭（取消・除外は数えない。競走中止・失格は着外として数える。降着は確定の着順）。');
  buf.writeln('- 全体の成績: ${aiRecordText(counted)}');
  buf.writeln('- 成績の書き方: 勝-2着-3着-着外（3着以内/頭数・3着以内の率%）。「3着以内の年」は3着以内の馬がいた年（西暦の下2桁）。好走＝3着以内。');
  buf.writeln('- 代替開催（その年の競馬場が今回と違う年）は、年ごとの表と2〜9章の集計に入れ、10章の帯の集計からは外して別の行にする。');
  buf.writeln('- 位置: 着順表の「通過」の最初の値＝最初のコーナー、最後の値＝4角、最後から2番目の値＝3角（値が1つのときは最初のコーナー＝4角で、3角なし）。区分は 1〜2番手／3〜5番手／6〜9番手／10番手以下（頭数では割らない）。4角は 1番手／2〜5／6〜10／11〜14／15番手以下。');
  buf.writeln('- 3角→4角の上げ下げ＝3角の順位−4角の順位（プラス＝上げた）。4角→着順で抜いた数＝4角の順位−着順。');
  buf.writeln('- 上り順位: その年の数えた馬のうち、上りが読める馬の中の順位（同じ値は同じ順位）。');
  buf.writeln('- 隊列: 3角・4角の通過順の記号から、馬群と馬群の間を「,」＝1.5・「-」＝3.5・「=」＝6.0馬身として足した目安（馬群の中は0。記号が無く隣り合う馬群は「,」）。「（n位）」は対象の年の中で馬身差の大きい順。縦長・団子の名前は付けない。');
  buf.writeln('- ラップの区間: 前半3F・上り3Fはペースの括弧の値。中盤は前半3Fの後から上り3Fの前までのラップの合計（1200mは400〜800m、1150m以下は中盤なし）。前後差＝上り3F−前半3F。');
  buf.writeln('- 前走: その年のこのレースより前に実際に出走した一番新しい走。間隔の中○週＝日数÷7を四捨五入して−1。距離の組は前走の距離が今回より短い＝延長、同じ＝同距離、長い＝短縮（芝・ダが違っても距離だけで分ける。障害は組なし）。');
  buf.writeln('- 前走の上り−後半3F: 前走の上り−前走のペースの後半の値（前半・後半のどちらかが0や空なら計算しない）。年内順位は、その年の数えた馬の中の順位（小さい順）。');
  if (isDirt) {
    buf.writeln('- 馬場の物差し（10章）: ダートのレースのため、ゴール前のダートの含水率の帯（${aiDirtMoistureBands.join('／')}）。近い値は±${_f1(aiNearMoisture)}%。');
  } else {
    buf.writeln('- 馬場の物差し（10章）: 芝のレースのため、クッション値の帯（${aiCushionBands.join('／')}）。近い値は±${_f1(aiNearCushion)}。');
  }
  buf.writeln('- 「$aiNoValueLabel」は、その区分の値が無い馬（前走が無い・通過順が無いなど）。「-」は不明・該当なし。');
  buf.writeln();
}

// ---- 2. 年ごとの条件 ----

void _writeYearConditions(StringBuffer buf, List<_Year> years, bool isDirt) {
  buf.writeln(aiYardstickHeading2);
  buf.writeln();
  final ranks3 = _lengthRanks(years, (y) => y.formation3);
  final ranks4 = _lengthRanks(years, (y) => y.formation4);
  final moistureHead = isDirt ? 'ダート含水率 ゴール前/4角(%)' : 'クッション値 | 芝含水率 ゴール前/4角(%)';
  buf.writeln('| 年 | 競馬場 | 馬場状態 | $moistureHead | 勝ちタイム | 前半3F | 中盤の区間 | 中盤の合計 | 中盤の1Fあたり | 上り3F | 前後差 | 頭数 | 3角の隊列 | 4角の隊列 |');
  buf.writeln('|---|---|---|${isDirt ? '---|' : '---|---|'}---|---|---|---|---|---|---|---|---|---|');
  for (final y in years) {
    final tc = y.track;
    String moisture(double? goal, double? corner) =>
        (goal == null && corner == null) ? aiNoMeasurementLabel : '${_num(goal)}/${_num(corner)}';
    final moistureCells = isDirt
        ? (tc == null ? aiNoMeasurementLabel : moisture(tc.moistureDirtGoal, tc.moistureDirt4c))
        : '${tc?.cushionValue == null ? aiNoMeasurementLabel : _num(tc!.cushionValue)} | ${tc == null ? aiNoMeasurementLabel : moisture(tc.moistureTurfGoal, tc.moistureTurf4c)}';
    final laps = y.laps;
    final middleRange = laps == null
        ? '-'
        : (laps.middleStatus == AiMiddleStatus.ok ? laps.middleRangeLabel! : aiMiddleStatusLabel(laps.middleStatus));
    final venue = y.isAlternate ? '${y.venue}（代替開催）' : y.venue;
    buf.writeln('| ${y.year} | ${_cell(venue)} | ${_cell(y.going)} | $moistureCells | ${_clock(y.winner?.timeSeconds)} | ${_f1(laps?.first3f)} | $middleRange | ${_f1(laps?.middleTotal)} | ${_f2(laps?.middlePerFurlong)} | ${_f1(laps?.last3f)} | ${_signedF1(laps?.frontBackDiff)} | ${y.rows.length} | ${_formationText(y.formation3, ranks3[y.result.raceId])} | ${_formationText(y.formation4, ranks4[y.result.raceId])} |');
  }
  buf.writeln();
  buf.writeln('| 年 | ラップ（前から） |');
  buf.writeln('|---|---|');
  for (final y in years) {
    final laps = y.laps?.laps ?? const <double>[];
    buf.writeln('| ${y.year} | ${laps.isEmpty ? '-' : laps.map((v) => v.toStringAsFixed(1)).join(' - ')} |');
  }
  buf.writeln();
}

// ---- 3. 年ごとの3着以内 ----

void _writeTop3ByYear(StringBuffer buf, List<_Year> years) {
  buf.writeln(aiYardstickHeading3);
  buf.writeln();
  buf.writeln('| 年 | 着順 | 馬 | 最初のコーナー | 3角 | 4角 | 3角→4角の上げ下げ | 4角→着順で抜いた数 | 上り順位 | 距離の組 | 前走のレース名 | 前走の最初のコーナー |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|');
  for (final y in years) {
    for (final r in y.top3) {
      buf.writeln('| ${y.year} | ${_finishLabel(r)} | ${_cell(_horseLabel(r))} | ${r.firstCorner ?? '-'} | ${r.corner3 ?? '-'} | ${r.corner4 ?? '-'} | ${_signedInt(r.cornerMove)} | ${_signedInt(r.gainedAfterCorner4)} | ${r.agariRank ?? '-'} | ${r.distanceGroup ?? '-'} | ${_cell(r.prevRaceName ?? r.prevStatus)} | ${r.prevFirstCorner ?? '-'} |');
    }
  }
  buf.writeln();
  buf.writeln('3着以内と着外の平均（値がある馬の平均）');
  buf.writeln();
  buf.writeln('| 年 | 区分 | 頭数 | 最初のコーナー | 3角 | 4角 | 上り順位 | 4角→着順で抜いた数 | 3角→4角の上げ下げ |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|');
  void line(String yearLabel, String kind, List<AiPastHorseRow> rs) {
    buf.writeln('| $yearLabel | $kind | ${rs.length} | ${_f1(_mean([for (final r in rs) if (r.firstCorner != null) r.firstCorner!]))} | ${_f1(_mean([for (final r in rs) if (r.corner3 != null) r.corner3!]))} | ${_f1(_mean([for (final r in rs) if (r.corner4 != null) r.corner4!]))} | ${_f1(_mean([for (final r in rs) if (r.agariRank != null) r.agariRank!]))} | ${_signedF1(_mean([for (final r in rs) if (r.gainedAfterCorner4 != null) r.gainedAfterCorner4!]))} | ${_signedF1(_mean([for (final r in rs) if (r.cornerMove != null) r.cornerMove!]))} |');
  }

  for (final y in years) {
    line('${y.year}', '3着以内', y.top3);
    line('${y.year}', '着外', y.others);
  }
  final all = [for (final y in years) ...y.rows];
  line('通算', '3着以内', [for (final r in all) if (r.isTop3) r]);
  line('通算', '着外', [for (final r in all) if (!r.isTop3) r]);
  buf.writeln();
}

// ---- 4. 中盤と上り最速の馬 ----

void _writeMiddleAndFastest(StringBuffer buf, List<_Year> years) {
  buf.writeln(aiYardstickHeading4);
  buf.writeln();
  buf.writeln('| 年 | 中盤の区間 | 中盤の合計 | 中盤の1Fあたり | 上り1〜3位の馬（上り順位・4角・着順） |');
  buf.writeln('|---|---|---|---|---|');
  for (final y in years) {
    final laps = y.laps;
    final middleRange = laps == null
        ? '-'
        : (laps.middleStatus == AiMiddleStatus.ok ? laps.middleRangeLabel! : aiMiddleStatusLabel(laps.middleStatus));
    final fast = [
      for (final r in y.rows)
        if (r.agariRank != null && r.agariRank! <= 3) r,
    ]..sort((a, b) {
        final c = a.agariRank!.compareTo(b.agariRank!);
        if (c != 0) return c;
        return (a.finish ?? 9999).compareTo(b.finish ?? 9999);
      });
    final text = fast
        .map((r) => '${_horseLabel(r)}（上り${r.agariRank}位・4角${r.corner4 ?? '-'}・${r.finish == null ? r.finishText : '${r.finish}着'}）')
        .join('、');
    buf.writeln('| ${y.year} | $middleRange | ${_f1(laps?.middleTotal)} | ${_f2(laps?.middlePerFurlong)} | ${_cell(text)} |');
  }
  buf.writeln();
}

// ---- 共通: 区分ごとの成績の表 ----

/// 区分ごとの成績の表（区分 | 成績 | 3着以内の年）。[bands] の順に出し、0頭の区分も「0頭」で出す。
/// 区分が無い（null）の馬は、いるときだけ最後に「値なし」の行で出す。
void _writeBandTable(
  StringBuffer buf,
  String head,
  List<String> bands,
  List<AiPastHorseRow> rows,
  String? Function(AiPastHorseRow) bandOf,
) {
  buf.writeln('| $head | 成績 | 3着以内の年 |');
  buf.writeln('|---|---|---|');
  for (final band in bands) {
    final rs = [
      for (final r in rows)
        if (bandOf(r) == band) r,
    ];
    buf.writeln('| ${_cell(band)} | ${aiRecordText(rs)} | ${aiTop3YearsText(rs)} |');
  }
  final none = [
    for (final r in rows)
      if (bandOf(r) == null) r,
  ];
  if (none.isNotEmpty) {
    buf.writeln('| $aiNoValueLabel | ${aiRecordText(none)} | ${aiTop3YearsText(none)} |');
  }
  buf.writeln();
}

// ---- 5. 位置ごとの成績 ----

void _writePositions(StringBuffer buf, List<AiPastHorseRow> rows) {
  buf.writeln(aiYardstickHeading5);
  buf.writeln();
  _writeBandTable(buf, '4角の位置', aiCorner4Bands, rows, (r) => r.corner4Band);
  _writeBandTable(buf, '上り順位', aiAgariRankBands, rows, (r) => aiAgariRankBandOf(r.agariRank));
  _writeBandTable(buf, '3角→4角の上げ下げ', aiCornerMoveBands, rows, (r) => aiCornerMoveBandOf(r.cornerMove));
  _writeFlagTable(buf, '先頭', [
    ('4角1番手', [
      for (final r in rows)
        if (r.corner4 == 1) r,
    ]),
    ('3角1番手', [
      for (final r in rows)
        if (r.corner3 == 1) r,
    ]),
  ]);
}

/// 条件ごとに1行ずつ数えた表（条件 | 成績 | 3着以内の年）。条件どうしは重なってよい。
void _writeFlagTable(StringBuffer buf, String head, List<(String, List<AiPastHorseRow>)> items) {
  buf.writeln('| $head | 成績 | 3着以内の年 |');
  buf.writeln('|---|---|---|');
  for (final (label, rs) in items) {
    buf.writeln('| ${_cell(label)} | ${aiRecordText(rs)} | ${aiTop3YearsText(rs)} |');
  }
  buf.writeln();
}

// ---- 6. 前走の距離の組と位置 ----

/// 距離の組の表記（「組なし」は前走が無い・障害・距離が読めない馬）。
const String _noGroupLabel = '組なし';

void _writeDistanceGroups(StringBuffer buf, List<AiPastHorseRow> rows) {
  buf.writeln(aiYardstickHeading6);
  buf.writeln();

  // 6-1 組ごと
  buf.writeln('### 組ごとの位置の変化');
  buf.writeln();
  buf.writeln('位置の列は、前走と今回の両方に値がある馬だけで数える（差＝今回−前走。プラス＝後ろになった）。「位置なし」は前走の通過順が無い馬（外国・前走の中止など）の頭数。');
  buf.writeln();
  buf.writeln('| 組 | 頭数 | 位置なし | 前走の最初のコーナー 平均／中央値 | 今回の最初のコーナー 平均／中央値 | 差 平均／中央値 | 前走の最後のコーナー 平均／中央値 | 今回の4角 平均／中央値 | 差 平均／中央値 | 成績 | 3着以内の年 |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|');
  for (final group in [...aiDistanceGroups, _noGroupLabel]) {
    final rs = [
      for (final r in rows)
        if ((r.distanceGroup ?? _noGroupLabel) == group) r,
    ];
    if (group == _noGroupLabel && rs.isEmpty) continue;
    final first = [
      for (final r in rs)
        if (r.prevFirstCorner != null && r.firstCorner != null) r,
    ];
    final last = [
      for (final r in rs)
        if (r.prevLastCorner != null && r.corner4 != null) r,
    ];
    final noPosition = rs.where((r) => r.prevStatus == aiPrevStatusFound && r.prevFirstCorner == null).length;
    buf.writeln('| $group | ${rs.length} | $noPosition | ${_meanMedian([for (final r in first) r.prevFirstCorner!])} | ${_meanMedian([for (final r in first) r.firstCorner!])} | ${_signedMeanMedian([for (final r in first) r.firstCorner! - r.prevFirstCorner!])} | ${_meanMedian([for (final r in last) r.prevLastCorner!])} | ${_meanMedian([for (final r in last) r.corner4!])} | ${_signedMeanMedian([for (final r in last) r.corner4! - r.prevLastCorner!])} | ${aiRecordText(rs)} | ${aiTop3YearsText(rs)} |');
  }
  buf.writeln();

  // 6-2 位置の補正表
  buf.writeln('### 位置の補正表');
  buf.writeln();
  buf.writeln('行＝前走の最初のコーナーの区分、列＝距離の組。セルは今回の最初のコーナーの中央値（25〜75%の範囲・頭数）。');
  buf.writeln();
  buf.writeln('| 前走の最初のコーナー | ${aiDistanceGroups.join(' | ')} |');
  buf.writeln('|---|${'---|' * aiDistanceGroups.length}');
  for (final band in aiPositionBands) {
    final cells = <String>[];
    for (final group in aiDistanceGroups) {
      final values = [
        for (final r in rows)
          if (r.distanceGroup == group && r.prevFirstCornerBand == band && r.firstCorner != null) r.firstCorner!,
      ];
      cells.add(values.isEmpty
          ? '該当なし'
          : '${_num(_median(values))}（${_num(_quantile(values, 0.25))}〜${_num(_quantile(values, 0.75))}・${values.length}頭）');
    }
    buf.writeln('| $band | ${cells.join(' | ')} |');
  }
  buf.writeln();

  // 6-3 組×前走の位置の成績
  buf.writeln('### 組×前走の位置の成績');
  buf.writeln();
  buf.writeln('| 組 | 前走の最初のコーナー | 成績 | 3着以内の年 |');
  buf.writeln('|---|---|---|---|');
  for (final group in aiDistanceGroups) {
    final inGroup = [
      for (final r in rows)
        if (r.distanceGroup == group) r,
    ];
    for (final band in aiPositionBands) {
      final rs = [
        for (final r in inGroup)
          if (r.prevFirstCornerBand == band) r,
      ];
      buf.writeln('| $group | $band | ${aiRecordText(rs)} | ${aiTop3YearsText(rs)} |');
    }
    final none = [
      for (final r in inGroup)
        if (r.prevFirstCornerBand == null) r,
    ];
    if (none.isNotEmpty) {
      buf.writeln('| $group | 位置なし | ${aiRecordText(none)} | ${aiTop3YearsText(none)} |');
    }
  }
  buf.writeln();

  // 6-4 前走の位置→今回の最初のコーナー
  buf.writeln('### 前走の位置と今回の最初のコーナー（頭数）');
  buf.writeln();
  buf.writeln('| 前走の最初のコーナー | ${aiPositionBands.map((b) => '今回$b').join(' | ')} | 今回の値なし | 計 |');
  buf.writeln('|---|${'---|' * (aiPositionBands.length + 2)}');
  final prevRows = <(String, bool Function(AiPastHorseRow))>[
    ('1番手（逃げ）', (r) => r.prevFirstCorner == 1),
    for (final band in aiPositionBands) (band, (r) => r.prevFirstCornerBand == band),
  ];
  for (final (label, test) in prevRows) {
    final rs = rows.where(test).toList();
    final counts = [
      for (final band in aiPositionBands) rs.where((r) => r.firstCornerBand == band).length,
    ];
    final none = rs.where((r) => r.firstCornerBand == null).length;
    buf.writeln('| $label | ${counts.join(' | ')} | $none | ${rs.length} |');
  }
  buf.writeln();
}

// ---- 7. 前走の上り ----

void _writePrevAgari(StringBuffer buf, List<AiPastHorseRow> rows) {
  buf.writeln(aiYardstickHeading7);
  buf.writeln();
  buf.writeln('年内順位は、その年の数えた馬の中の順位（小さい順）。「値なし」は前走が無い馬、前走の上りやペースが読めない馬。');
  buf.writeln();
  _writeBandTable(buf, '前走の上りの年内順位', aiPrevAgariRankBands, rows, (r) => aiPrevAgariRankBandOf(r.prevAgariRank));
  _writeBandTable(
      buf, '前走の上り−後半3Fの年内順位', aiPrevAgariRankBands, rows, (r) => aiPrevAgariRankBandOf(r.prevAgariMinusLast3fRank));
}

// ---- 8. 馬体重と斤量 ----

/// 「頭数 | 平均 | 中央値 | 最小〜最大」。
String _statCells(List<int> values, {bool signed = false}) {
  if (values.isEmpty) return '0 | - | - | -';
  final min = values.reduce((a, b) => a < b ? a : b);
  final max = values.reduce((a, b) => a > b ? a : b);
  final mean = _mean(values);
  final median = _median(values);
  if (signed) {
    return '${values.length} | ${_signedF1(mean)} | ${_signedNum(median)} | ${_signedInt(min)}〜${_signedInt(max)}';
  }
  return '${values.length} | ${_f1(mean)} | ${_num(median)} | $min〜$max';
}

void _writeWeights(StringBuffer buf, List<AiPastHorseRow> rows) {
  buf.writeln(aiYardstickHeading8);
  buf.writeln();
  final top3 = [
    for (final r in rows)
      if (r.isTop3) r,
  ];
  final others = [
    for (final r in rows)
      if (!r.isTop3) r,
  ];
  buf.writeln('| 項目 | 区分 | 頭数 | 平均 | 中央値 | 最小〜最大 |');
  buf.writeln('|---|---|---|---|---|---|');
  buf.writeln('| 馬体重(kg) | 3着以内 | ${_statCells([for (final r in top3) if (r.horseWeight != null) r.horseWeight!])} |');
  buf.writeln('| 馬体重(kg) | 着外 | ${_statCells([for (final r in others) if (r.horseWeight != null) r.horseWeight!])} |');
  buf.writeln('| 増減(kg) | 3着以内 | ${_statCells([for (final r in top3) if (r.weightChange != null) r.weightChange!], signed: true)} |');
  buf.writeln('| 増減(kg) | 着外 | ${_statCells([for (final r in others) if (r.weightChange != null) r.weightChange!], signed: true)} |');
  buf.writeln();
  _writeBandTable(buf, '体重の帯', aiWeightBands, rows, (r) => r.weightBand);
  _writeBandTable(buf, '増減の区分', StatisticsService.weightChangeCategories, rows, (r) => r.weightChangeBand);
  final carried = <String>{
    for (final r in rows)
      if (r.carriedWeight.isNotEmpty) r.carriedWeight,
  }.toList()
    ..sort((a, b) => (double.tryParse(a) ?? 0).compareTo(double.tryParse(b) ?? 0));
  _writeBandTable(buf, '斤量(kg)', carried, rows, (r) => r.carriedWeight.isEmpty ? null : r.carriedWeight);
}

// ---- 9. 条件ごとの成績 ----

/// 前走の月の区分。今回の月とその前の3か月は1か月ずつ、それより前の8か月は1行にまとめる（12月のレースなら 12月・11月・10月・9月・1〜8月）。
List<String> _prevMonthBands(int currentMonth) {
  final singles = [for (var i = 0; i < 4; i++) ((currentMonth - 1 - i) % 12 + 12) % 12 + 1];
  final restStart = currentMonth % 12 + 1; // 今回の月の次の月（前の年）
  final restEnd = ((currentMonth - 1 - 4) % 12 + 12) % 12 + 1;
  return [...singles.map((m) => '$m月'), '$restStart〜$restEnd月'];
}

/// 前走の月（[month]）の区分。
String? _prevMonthBandOf(int? month, int currentMonth) {
  if (month == null) return null;
  final bands = _prevMonthBands(currentMonth);
  final single = '$month月';
  if (bands.contains(single)) return single;
  return bands.last;
}

/// 前走の開催（「4中京4」「園田」）から競馬場の名前（数字を外す）。
String? _prevCourseOf(AiPastHorseRow r) {
  final v = r.prevVenue;
  if (v == null) return null;
  final name = v.replaceAll(RegExp(r'[0-9]'), '').trim();
  return name.isEmpty ? null : name;
}

/// 前走の距離（「芝1600」）。
String? _prevDistanceOf(AiPastHorseRow r) {
  if (r.prevSurface == null || r.prevDistance == null) return null;
  return '${r.prevSurface}${r.prevDistance}';
}

/// 行の値の一覧（多い順。同じ数は文字の順）。
List<String> _valuesByCount(List<AiPastHorseRow> rows, String? Function(AiPastHorseRow) valueOf) {
  final counts = <String, int>{};
  for (final r in rows) {
    final v = valueOf(r);
    if (v != null) counts[v] = (counts[v] ?? 0) + 1;
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  return keys;
}

void _writeConditions(StringBuffer buf, List<AiPastHorseRow> rows, String raceDate) {
  buf.writeln(aiYardstickHeading9);
  buf.writeln();
  buf.writeln('条件を1つずつ数えた表（組み合わせた条件は作らない）。0頭の区分も出す。');
  buf.writeln();
  buf.writeln('| 条件 | 区分 | 成績 | 3着以内の年 |');
  buf.writeln('|---|---|---|---|');

  void group(String name, List<String> bands, String? Function(AiPastHorseRow) bandOf) {
    for (final band in bands) {
      final rs = [
        for (final r in rows)
          if (bandOf(r) == band) r,
      ];
      buf.writeln('| $name | ${_cell(band)} | ${aiRecordText(rs)} | ${aiTop3YearsText(rs)} |');
    }
    final none = [
      for (final r in rows)
        if (bandOf(r) == null) r,
    ];
    if (none.isNotEmpty) {
      buf.writeln('| $name | $aiNoValueLabel | ${aiRecordText(none)} | ${aiTop3YearsText(none)} |');
    }
  }

  void flag(String name, String label, bool Function(AiPastHorseRow) test) {
    final rs = rows.where(test).toList();
    buf.writeln('| $name | ${_cell(label)} | ${aiRecordText(rs)} | ${aiTop3YearsText(rs)} |');
  }

  final ages = <int>{
    for (final r in rows)
      if (r.age != null) r.age!,
  }.toList()
    ..sort();
  group('年齢', [for (final a in ages) '$a歳'], (r) => r.age == null ? null : '${r.age}歳');
  group('性別', const ['牡', '牝', 'セ'], (r) => r.sex.isEmpty ? null : r.sex);
  group('間隔', aiIntervalBands, (r) => r.intervalBand);
  final currentMonth = parseRaceDateForSpeedIndex(raceDate)?.month ?? 12;
  group('前走の月', _prevMonthBands(currentMonth), (r) => _prevMonthBandOf(r.prevMonth, currentMonth));
  group('主催', const ['中央', '地方', '外国'], (r) => r.prevSource);
  group('前走の芝ダ', const ['芝', 'ダ', '障'], (r) => r.prevSurface);
  group('前走の格', const ['新馬', '未勝利', '1勝', '2勝', '3勝', 'OP/L', 'G3', 'G2', 'G1', '地方', '不明'], (r) => r.prevClass);
  group('前走の着順', aiPrevFinishBands, (r) => aiPrevFinishBandOf(r.prevFinish));
  group('前走の着差', aiPrevMarginBands, (r) => r.prevMarginBand);
  flag('前走が重賞で4着以下', '該当', (r) {
    final c = r.prevClass;
    return (c == 'G1' || c == 'G2' || c == 'G3') && r.prevFinish != null && r.prevFinish! >= 4;
  });
  group('前走の馬場', const ['良', '良以外'], (r) {
    final g = r.prevGoing;
    if (g == null || g.isEmpty) return null;
    return g == '良' ? '良' : '良以外';
  });
  group('前走の距離', _valuesByCount(rows, _prevDistanceOf), _prevDistanceOf);
  group('前走の競馬場', _valuesByCount(rows, _prevCourseOf), _prevCourseOf);
  group('枠', const ['1', '2', '3', '4', '5', '6', '7', '8'], (r) => r.frame?.toString());
  group('馬番', aiHorseNumberBands, (r) => aiHorseNumberBandOf(r.horseNumber));
  flag('4角1番手', '該当', (r) => r.corner4 == 1);
  flag('前走で逃げた', '前走の最初のコーナー1番手', (r) => r.prevFirstCorner == 1);
  flag('前走2番手以内', '前走の最初のコーナー2番手以内', (r) => r.prevFirstCorner != null && r.prevFirstCorner! <= 2);
  group('人気', aiPopularityBands, (r) => aiPopularityBandOf(r.popularity));
  buf.writeln();
}

// ---- 10. クッション値の物差し（レースの部分） ----

// [修正] AI集計 段階2 Step3: 見出しを書かない形（集計_クッション値の物差しのレースの部分）でも使えるように withHeading を足した。今の出力は変えない (v.2026.12.15+26121503)
// [修正] AI集計 段階4 Step4: 今回の値（発表・予報）を渡したときは参考値の行の代わりに値ごとの当たる帯と近い年を書けるように todayValues を足した。渡さないときの出力は変えない (v.2026.12.16+26121604)
void _writeYardstick(StringBuffer buf, List<_Year> years, bool isDirt, TrackConditionRecord? reference,
    {bool withHeading = true, List<AiTodayTrackValue> todayValues = const []}) {
  if (withHeading) {
    buf.writeln(aiYardstickHeading10);
    buf.writeln();
  }
  double? valueOf(TrackConditionRecord? tc) => isDirt ? tc?.moistureDirtGoal : tc?.cushionValue;
  String bandOf(double v) => isDirt ? aiDirtMoistureBandOf(v) : aiCushionBandOf(v);
  final valueName = isDirt ? 'ダート含水率(ゴール前・%)' : 'クッション値';
  final bands = isDirt ? aiDirtMoistureBands : aiCushionBands;
  buf.writeln(isDirt
      ? 'ダートのレースのため、ゴール前のダートの含水率の帯で年を分ける。馬場状態が稍重以上の年は「$aiBadGoingLabel」の行にも載せる。代替開催の年は帯に入れず別の行にする。'
      : '芝のレースのため、クッション値の帯で年を分ける。馬場状態が稍重以上の年は「$aiBadGoingLabel」の行にも載せる。代替開催の年は帯に入れず別の行にする。');
  buf.writeln();

  final home = [
    for (final y in years)
      if (!y.isAlternate) y,
  ];
  final groups = <(String, List<_Year>)>[
    for (final band in bands)
      (band, [
        for (final y in home)
          if (valueOf(y.track) != null && bandOf(valueOf(y.track)!) == band) y,
      ]),
    (aiBadGoingLabel, [
      for (final y in home)
        if (aiIsBadGoing(y.going)) y,
    ]),
    (aiNoMeasurementLabel, [
      for (final y in home)
        if (valueOf(y.track) == null) y,
    ]),
    ('代替開催', [
      for (final y in years)
        if (y.isAlternate) y,
    ]),
  ];

  buf.writeln('| 帯 | 年数 | 年 |');
  buf.writeln('|---|---|---|');
  for (final (label, ys) in groups) {
    if (label == '代替開催' && ys.isEmpty) continue;
    buf.writeln('| ${_cell(label)} | ${ys.length} | ${ys.isEmpty ? '-' : ys.map((y) => y.yearLabel).join('、')} |');
  }
  buf.writeln();

  buf.writeln('| 帯 | 年 | $valueName | 馬場状態 | 勝ちタイム | 前半3F | 中盤の合計 | 中盤の1Fあたり | 上り3F | 前後差 | 勝ち馬の4角・上り順位 | 3着以内の4角・上り順位 |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|');
  for (final (label, ys) in groups) {
    for (final y in ys) {
      final laps = y.laps;
      final w = y.winner;
      final top3 = y.top3.map((r) => '${r.corner4 ?? '-'}・${r.agariRank ?? '-'}位').join('、');
      final v = valueOf(y.track);
      buf.writeln('| ${_cell(label)} | ${y.yearLabel} | ${v == null ? aiNoMeasurementLabel : _num(v)} | ${_cell(y.going)} | ${_clock(w?.timeSeconds)} | ${_f1(laps?.first3f)} | ${_f1(laps?.middleTotal)} | ${_f2(laps?.middlePerFurlong)} | ${_f1(laps?.last3f)} | ${_signedF1(laps?.frontBackDiff)} | ${w == null ? '-' : '${w.corner4 ?? '-'}・${w.agariRank ?? '-'}位'} | ${top3.isEmpty ? '-' : top3} |');
    }
  }
  buf.writeln();

  // [追加] AI集計 段階4 Step4: 今回の値（発表・予報）があれば、参考値の行の代わりに値ごとに当てはめる (v.2026.12.16+26121604)
  if (todayValues.isNotEmpty) {
    _writeYardstickToday(buf, home, isDirt, valueName, todayValues);
    return;
  }
  final refValue = valueOf(reference);
  if (reference == null || refValue == null) {
    buf.writeln('- 参考値（今回の競馬場の最新の発表値）: アプリに保存された値なし');
    buf.writeln();
    return;
  }
  final width = isDirt ? aiNearMoisture : aiNearCushion;
  final band = bandOf(refValue);
  final near = [
    for (final y in home)
      if (valueOf(y.track) != null && aiIsNear(valueOf(y.track)!, refValue, width)) y,
  ];
  final dateText = reference.date.trim().isEmpty ? '日付不明' : reference.date.trim();
  buf.writeln('- 参考値（今回の競馬場の最新の発表値）: $valueName ${_num(refValue)}（$dateText）。予報の値ではない。');
  buf.writeln('- 当たる帯: $band');
  buf.writeln('- 近い年（±${_f1(width)}${isDirt ? '%' : ''}）: ${near.isEmpty ? 'なし' : near.map((y) => '${y.year}（${_num(valueOf(y.track))}）').join('、')}');
  buf.writeln();
}

// ---------------------------------------------------------------------------
// 段階2で使う部品（集計_位置取り・集計_クッション値の物差し。この資料の出力は変えない）
// ---------------------------------------------------------------------------

// [追加] AI集計 段階2 Step3: 10章（クッション値の物差しのレースの部分）と6章の位置の補正表を、集計_位置取り・集計_クッション値の物差しから同じ数え方で使うための public 関数 (v.2026.12.15+26121503)

/// 整数なら整数、そうでなければ小数1桁（この資料の中央値・範囲と同じ書き方）。null は「-」。
String aiYardstickNumText(double? v) => _num(v);

/// 中央値（この資料の表と同じ求め方）。値が無ければ null。
double? aiYardstickMedian(Iterable<num> values) => _median(values);

/// 位置の補正表（6章）の1セル：今回の最初のコーナーの中央値・25%・75%・頭数。
typedef AiPositionCorrection = ({double median, double q25, double q75, int count});

/// 位置の補正表（6章）の1セル。[rows] のうち、距離の組が [distanceGroup]、前走の最初のコーナーの区分が [prevFirstCornerBand] で、
/// 今回の最初のコーナーがある馬の、今回の最初のコーナーの中央値・25〜75%・頭数（6章の表と同じ数え方）。0頭なら null（表の「該当なし」）。
AiPositionCorrection? aiPositionCorrectionOf(
  List<AiPastHorseRow> rows, {
  required String distanceGroup,
  required String prevFirstCornerBand,
}) {
  final values = [
    for (final r in rows)
      if (r.distanceGroup == distanceGroup && r.prevFirstCornerBand == prevFirstCornerBand && r.firstCorner != null)
        r.firstCorner!,
  ];
  if (values.isEmpty) return null;
  return (
    median: _median(values)!,
    q25: _quantile(values, 0.25)!,
    q75: _quantile(values, 0.75)!,
    count: values.length,
  );
}

/// 10章（クッション値の物差しのレースの部分）の本文（見出しの行を除く）。引数は [aiBuildRaceYardstickMarkdown] と同じ。
/// 芝・ダートの判定も同じ（一番新しい年のレース結果の「コース・天候・馬場」）。過去のレース結果が無ければ空文字。
// [修正] AI集計 段階4 Step4: 今回の値（発表・予報）[todayValues] を渡せるようにした。渡すと参考値の行の代わりに値ごとの当たる帯と近い年を書く。渡さないときの出力は変えない (v.2026.12.16+26121604)
String aiBuildRaceCushionYardstickBody({
  required String raceId,
  required List<RaceResult> pastResults,
  required List<AiPastHorseRow> rows,
  Map<String, TrackConditionRecord?> trackByRaceId = const {},
  TrackConditionRecord? referenceTrack,
  List<AiTodayTrackValue> todayValues = const [],
}) {
  final years = _yearsOf(raceId, pastResults, rows, trackByRaceId);
  if (years.isEmpty) return '';
  final isDirt = _isDirtRaceInfo(years.first.result.raceInfo);
  final buf = StringBuffer();
  _writeYardstick(buf, years, isDirt, referenceTrack, withHeading: false, todayValues: todayValues);
  return buf.toString();
}

// ---------------------------------------------------------------------------
// 段階4で使う部品（集計_クッション値の物差しの出し直し・集計_当日。この資料の出力は変えない）
// ---------------------------------------------------------------------------

// [追加] AI集計 段階4 Step4: 今回の値（発表・予報）の入れ物と、10章のレースの部分に値ごとの当たる帯と近い年を書く関数。設計書 5章・15章 (v.2026.12.16+26121604)

/// 今回の値（発表・予報）の1つ。芝はクッション値、ダートはダートの含水率（ゴール前）。
class AiTodayTrackValue {
  /// 発表（JRA のレースの日の測定）なら true、予報（アプリの馬場予測）なら false。
  final bool isAnnounced;

  /// 値（芝はクッション値、ダートはダートの含水率〈ゴール前・%〉）。
  final double value;

  /// 測定日・取得時刻の補足（例「2026-12-13 の測定」「2026-12-13 00:30 取得・起点 2026-12-12 の測定」）。
  final String note;

  const AiTodayTrackValue({
    required this.isAnnounced,
    required this.value,
    required this.note,
  });

  /// 値の名前（「発表」「予報」）。
  String get label => isAnnounced ? '発表' : '予報';
}

/// 10章（クッション値の物差しのレースの部分）の、今回の値（発表・予報）ごとの当たる帯と近い年。値の順は [todayValues] の順。
/// 帯・近い年の数え方は参考値の行と同じ（代替開催の年は入れない）。
void _writeYardstickToday(
  StringBuffer buf,
  List<_Year> home,
  bool isDirt,
  String valueName,
  List<AiTodayTrackValue> todayValues,
) {
  double? valueOf(TrackConditionRecord? tc) => isDirt ? tc?.moistureDirtGoal : tc?.cushionValue;
  final width = isDirt ? aiNearMoisture : aiNearCushion;
  for (final t in todayValues) {
    final band = isDirt ? aiDirtMoistureBandOf(t.value) : aiCushionBandOf(t.value);
    final near = [
      for (final y in home)
        if (valueOf(y.track) != null && aiIsNear(valueOf(y.track)!, t.value, width)) y,
    ];
    buf.writeln('- 今回の値（${t.label}）: $valueName ${_num(t.value)}（${t.note}）');
    buf.writeln('- 当たる帯（${t.label}）: $band');
    buf.writeln('- 近い年（${t.label}・±${_f1(width)}${isDirt ? '%' : ''}）: ${near.isEmpty ? 'なし' : near.map((y) => '${y.year}（${_num(valueOf(y.track))}）').join('、')}');
  }
  buf.writeln();
}
