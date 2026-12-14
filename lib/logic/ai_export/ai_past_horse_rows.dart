// lib/logic/ai_export/ai_past_horse_rows.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_corner_formation.dart';
import 'package:hetaumakeiba_v2/logic/analysis/condition_aptitude_analyzer.dart';
import 'package:hetaumakeiba_v2/logic/earned_prize_calculator.dart';
import 'package:hetaumakeiba_v2/logic/past_race_horse_data.dart';
import 'package:hetaumakeiba_v2/logic/previous_race.dart';
import 'package:hetaumakeiba_v2/logic/race_class_grade.dart';
import 'package:hetaumakeiba_v2/models/horse_performance_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/services/statistics_service.dart' show StatisticsService;
import 'package:hetaumakeiba_v2/utils/speed_index_date_parser.dart';

// [追加] AI集計 段階1 Step2: 過去の同じレースの全出走馬（数える馬）を1行ずつにした「集計_過去の全馬」の行とCSVを作る。設計書 2章・3章のとおり (v.2026.12.14+26121402)
// 画面・DB・通信に触れない純粋な関数だけを置く。

/// 前走の状態：前走がある。
const String aiPrevStatusFound = 'あり';

/// 前走の状態：その馬の戦績がアプリに無い（馬IDが空の馬も含む）。
const String aiPrevStatusNoRecords = '戦績未取得';

/// 前走の状態：その年のレースより前に実際に出走した走が無い。
const String aiPrevStatusFirstStart = '初出走';

/// 過去の1年の1頭（数える馬）の行。
/// 区分の列（位置の区分・間隔の区分など）は、ほかの値から getter で出す。
class AiPastHorseRow {
  // ---- その年 ----

  /// 年（raceId の頭4桁）。
  final int year;

  /// その年の raceId。
  final String raceId;

  /// その年の競馬場（raceId の5〜6桁目。中央の10場以外は空文字）。
  final String venue;

  /// 代替開催（その年の競馬場が今回と違う）か。
  final bool isAlternateVenue;

  /// その年の頭数（数える馬の数。取消・除外を除く）。
  final int fieldSize;

  // ---- 今回の走 ----

  /// 着順（数字）。競走中止・失格は null（着外として数える）。降着は確定の着順。
  final int? finish;

  /// 着順の表記（着順表のまま。例「1」「13(降)」「中」「失」）。
  final String finishText;

  /// 枠。
  final int? frame;

  /// 馬番。
  final int? horseNumber;

  /// 馬名。
  final String horseName;

  /// 馬ID（CSVには出さない）。
  final String horseId;

  /// 性（牡・牝・セ）。
  final String sex;

  /// 齢。
  final int? age;

  /// 斤量（着順表のまま）。
  final String carriedWeight;

  /// タイム（秒）。
  final double? timeSeconds;

  /// 勝ち馬との差（秒）。勝ち馬は0.0。
  final double? marginToWinner;

  /// 最初のコーナーの順位。
  final int? firstCorner;

  /// 3角の順位。
  final int? corner3;

  /// 4角の順位。
  final int? corner4;

  /// 上り（秒）。
  final double? agari;

  /// 上り順位（その年の数える馬のうち、上りが読める馬の中の順位）。
  final int? agariRank;

  /// 人気。
  final int? popularity;

  /// 馬体重（kg）。
  final int? horseWeight;

  /// 馬体重の増減（kg）。
  final int? weightChange;

  // ---- 前走 ----

  /// 前走の状態（[aiPrevStatusFound]・[aiPrevStatusNoRecords]・[aiPrevStatusFirstStart]）。
  final String prevStatus;

  /// 前走の日付（戦績のまま。例「2025/08/31」）。
  final String? prevDateText;

  /// 間隔（日）。
  final int? intervalDays;

  /// 前走の開催（例「4中京4」「園田」）。
  final String? prevVenue;

  /// 前走の主催（中央・地方・外国）。
  final String? prevSource;

  /// 前走のレース名。
  final String? prevRaceName;

  /// 前走の格（新馬・未勝利・1勝・2勝・3勝・OP/L・G3・G2・G1・地方・不明）。
  final String? prevClass;

  /// 前走の芝ダ（芝・ダ・障）。
  final String? prevSurface;

  /// 前走の距離（m）。
  final int? prevDistance;

  /// 距離の組（延長・同距離・短縮）。
  final String? distanceGroup;

  /// 前走の馬場（戦績のまま。例「良」「稍」）。
  final String? prevGoing;

  /// 前走の頭数。
  final int? prevFieldSize;

  /// 前走の着順。
  final int? prevFinish;

  /// 前走の着差（秒。勝った走はマイナスで2着との差）。
  final double? prevMargin;

  /// 前走の最初のコーナーの順位。
  final int? prevFirstCorner;

  /// 前走の最後のコーナーの順位。
  final int? prevLastCorner;

  /// 前走の上り（秒）。
  final double? prevAgari;

  /// 前走の後半3F（前走のペースの「前半-後半」の後半。前半・後半のどちらかが0や空のときは null）。
  final double? prevLast3f;

  /// 前走の上り−前走の後半3F（秒）。
  final double? prevAgariMinusLast3f;

  /// 前走の上りの年内順位。
  final int? prevAgariRank;

  /// 前走の上り−後半3Fの年内順位。
  final int? prevAgariMinusLast3fRank;

  const AiPastHorseRow({
    required this.year,
    required this.raceId,
    required this.venue,
    required this.isAlternateVenue,
    required this.fieldSize,
    required this.finish,
    required this.finishText,
    required this.frame,
    required this.horseNumber,
    required this.horseName,
    required this.horseId,
    required this.sex,
    required this.age,
    required this.carriedWeight,
    required this.timeSeconds,
    required this.marginToWinner,
    required this.firstCorner,
    required this.corner3,
    required this.corner4,
    required this.agari,
    required this.agariRank,
    required this.popularity,
    required this.horseWeight,
    required this.weightChange,
    required this.prevStatus,
    required this.prevDateText,
    required this.intervalDays,
    required this.prevVenue,
    required this.prevSource,
    required this.prevRaceName,
    required this.prevClass,
    required this.prevSurface,
    required this.prevDistance,
    required this.distanceGroup,
    required this.prevGoing,
    required this.prevFieldSize,
    required this.prevFinish,
    required this.prevMargin,
    required this.prevFirstCorner,
    required this.prevLastCorner,
    required this.prevAgari,
    required this.prevLast3f,
    required this.prevAgariMinusLast3f,
    required this.prevAgariRank,
    required this.prevAgariMinusLast3fRank,
  });

  /// レースの集計の好走（3着以内）か。
  bool get isTop3 => aiIsTop3(finish);

  /// 最初のコーナーの区分。
  String? get firstCornerBand => aiPositionBandOf(firstCorner);

  /// 4角の区分。
  String? get corner4Band => aiCorner4BandOf(corner4);

  /// 3角→4角の上げ下げ（プラス＝上げた）。
  int? get cornerMove => aiCornerMove(corner3, corner4);

  /// 4角→着順で抜いた数。
  int? get gainedAfterCorner4 => aiGainedAfterCorner4(corner4, finish);

  /// 体重の帯。
  String? get weightBand => horseWeight == null ? null : aiWeightBandOf(horseWeight!);

  /// 増減の区分（過去分析の画面と同じ7区分）。
  String? get weightChangeBand =>
      weightChange == null ? null : StatisticsService.weightChangeCategoryOf(weightChange!);

  /// 中○週。
  int? get intervalWeeks => intervalDays == null ? null : aiIntervalWeeks(intervalDays!);

  /// 間隔の区分。
  String? get intervalBand => aiIntervalBandOf(intervalWeeks);

  /// 前走の月。
  int? get prevMonth {
    if (prevDateText == null) return null;
    return parseEarnedPrizeDate(prevDateText!)?.month;
  }

  /// 前走の着差の区分。
  String? get prevMarginBand {
    if (prevStatus != aiPrevStatusFound) return null;
    return aiPrevMarginBandOf(finish: prevFinish, margin: prevMargin);
  }

  /// 前走の最初のコーナーの区分。
  String? get prevFirstCornerBand => aiPositionBandOf(prevFirstCorner);
}

/// 着順の表記の頭の数字（「13(降)」→13）。数字で始まらない（中・失など）ときは null。
int? _leadingInt(String text) {
  final m = RegExp(r'^\s*(\d+)').firstMatch(text);
  if (m == null) return null;
  return int.parse(m.group(1)!);
}

/// 上りなどの秒の値。0以下や読めないときは null。
double? _positiveSeconds(String text) {
  final v = double.tryParse(text.trim());
  if (v == null || v <= 0) return null;
  return v;
}

/// レース結果の「コース・天候・馬場」（例「芝右 外1600m / 天候 : 晴 / …」）の距離（m）。読めなければ null。
int? _distanceOfRaceInfo(String raceInfo) {
  final m = RegExp(r'(\d{3,4})m').firstMatch(raceInfo);
  if (m == null) return null;
  return int.parse(m.group(1)!);
}

/// 前走のペース（例「33.3-34.9」）の後半3F。前半・後半のどちらかが0や空のときは null。
double? _last3fOfPace(String pace) {
  final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)\s*$').firstMatch(pace);
  if (m == null) return null;
  final first = double.parse(m.group(1)!);
  final last = double.parse(m.group(2)!);
  if (first <= 0 || last <= 0) return null;
  return last;
}

/// 過去の全馬の行を作る。
/// - [currentRaceId] は今回のレースの raceId（代替開催の判定に使う）。
/// - [pastResults] は過去の同じレースの結果。年の新しい順（raceId の大きい順）に並べ替える。
/// - [recordsByHorseId] は馬ID → 戦績。前走は、その年のレースより前に実際に出走した一番新しい走（今の過去データの「各馬の前走」と同じ）。
///   基準日は、その馬の戦績にあるその年のレースの行の日付。無ければその年のレース結果の開催日。
/// - 数える馬は、取消・除外を除いた馬（競走中止・失格は着外として数える）。1年の中は着順の順で、着順の無い馬（中止・失格）は最後に着順表の順で並べる。
List<AiPastHorseRow> aiBuildPastHorseRows({
  required String currentRaceId,
  required List<RaceResult> pastResults,
  Map<String, List<HorseRaceRecord>> recordsByHorseId = const {},
}) {
  final sorted = [...pastResults]..sort((a, b) => b.raceId.compareTo(a.raceId));
  final rows = <AiPastHorseRow>[];
  for (final r in sorted) {
    rows.addAll(_rowsOfYear(currentRaceId, r, recordsByHorseId));
  }
  return rows;
}

List<AiPastHorseRow> _rowsOfYear(
  String currentRaceId,
  RaceResult r,
  Map<String, List<HorseRaceRecord>> recordsByHorseId,
) {
  final starters = <HorseResult>[
    for (final h in r.horseResults)
      if (!isNonStarterRank(h.rank)) h,
  ];
  // 着順の順。着順の無い馬（中止・失格）は最後に、着順表の順のまま。
  final indexed = [for (var i = 0; i < starters.length; i++) (i, starters[i])];
  indexed.sort((a, b) {
    final fa = _leadingInt(a.$2.rank) ?? 9999;
    final fb = _leadingInt(b.$2.rank) ?? 9999;
    if (fa != fb) return fa.compareTo(fb);
    return a.$1.compareTo(b.$1);
  });
  final horses = [for (final e in indexed) e.$2];

  final year = RegExp(r'^\d{12}$').hasMatch(r.raceId)
      ? int.parse(r.raceId.substring(0, 4))
      : (parseRaceDateForSpeedIndex(r.raceDate)?.year ?? 0);
  final venue = aiVenueNameOfRaceId(r.raceId) ?? '';
  final isAlternate = aiIsAlternateVenue(pastRaceId: r.raceId, currentRaceId: currentRaceId);
  final currentMeters = _distanceOfRaceInfo(r.raceInfo);
  final fallbackDay = parseRaceDateForSpeedIndex(r.raceDate);

  double? winnerTime;
  for (final h in horses) {
    if (_leadingInt(h.rank) == 1) {
      winnerTime = aiTimeToSeconds(h.time);
      break;
    }
  }

  final agaris = [for (final h in horses) _positiveSeconds(h.agari)];
  final agariRanks = aiAscendingRanks(agaris);

  // 前走
  final prevs = <HorseRaceRecord?>[];
  final prevStatuses = <String>[];
  final raceDays = <DateTime?>[];
  for (final h in horses) {
    final records = h.horseId.isEmpty
        ? const <HorseRaceRecord>[]
        : (recordsByHorseId[h.horseId] ?? const <HorseRaceRecord>[]);
    if (records.isEmpty) {
      prevs.add(null);
      prevStatuses.add(aiPrevStatusNoRecords);
      raceDays.add(fallbackDay);
      continue;
    }
    DateTime? raceDay;
    for (final record in records) {
      if (record.raceId == r.raceId) {
        raceDay = parseEarnedPrizeDate(record.date);
        break;
      }
    }
    raceDay ??= fallbackDay;
    raceDays.add(raceDay);
    final prev = previousStartOf(records, raceDay);
    prevs.add(prev);
    prevStatuses.add(prev == null ? aiPrevStatusFirstStart : aiPrevStatusFound);
  }

  final prevAgaris = [for (final p in prevs) p == null ? null : _positiveSeconds(p.agari)];
  final prevDiffs = [
    for (final p in prevs) p == null ? null : aiAgariMinusLast3f(agari: p.agari, pace: p.pace),
  ];
  final prevAgariRanks = aiAscendingRanks(prevAgaris);
  final prevDiffRanks = aiAscendingRanks(prevDiffs);

  final rows = <AiPastHorseRow>[];
  for (var i = 0; i < horses.length; i++) {
    final h = horses[i];
    final finish = _leadingInt(h.rank);
    final time = aiTimeToSeconds(h.time);
    final passing = aiPassingPositionsOf(h.cornerRanking);
    final weight = aiParseHorseWeight(h.horseWeight);
    final sexAge = RegExp(r'^\s*([^\d\s]+)\s*(\d+)').firstMatch(h.sexAndAge);

    final p = prevs[i];
    final prevDate = p == null ? null : parseEarnedPrizeDate(p.date);
    final raceDay = raceDays[i];
    final prevSurface = p == null ? null : ConditionAptitudeAnalyzer.surfaceOf(p.distance);
    final prevMeters = p == null ? null : ConditionAptitudeAnalyzer.distanceMetersOf(p.distance);
    final prevPassing = p == null ? null : aiPassingPositionsOf(p.cornerPassage);

    rows.add(AiPastHorseRow(
      year: year,
      raceId: r.raceId,
      venue: venue,
      isAlternateVenue: isAlternate,
      fieldSize: horses.length,
      finish: finish,
      finishText: h.rank.trim(),
      frame: int.tryParse(h.frameNumber.trim()),
      horseNumber: int.tryParse(h.horseNumber.trim()),
      horseName: h.horseName.trim(),
      horseId: h.horseId,
      sex: sexAge?.group(1) ?? '',
      age: sexAge == null ? null : int.parse(sexAge.group(2)!),
      carriedWeight: h.weightCarried.trim(),
      timeSeconds: time,
      marginToWinner:
          (time == null || winnerTime == null) ? null : ((time - winnerTime) * 10).round() / 10,
      firstCorner: passing.first,
      corner3: passing.corner3,
      corner4: passing.corner4,
      agari: agaris[i],
      agariRank: agariRanks[i],
      popularity: int.tryParse(h.popularity.trim()),
      horseWeight: weight?.weight,
      weightChange: weight?.change,
      prevStatus: prevStatuses[i],
      prevDateText: p?.date.trim(),
      intervalDays: (prevDate == null || raceDay == null) ? null : aiIntervalDays(raceDay, prevDate),
      prevVenue: p?.venue.trim(),
      prevSource: p == null ? null : aiSourceLabelOf(earnedPrizeSourceOf(p)),
      prevRaceName: p?.raceName.trim(),
      prevClass: p == null ? null : aiClassLabelOf(raceClassGradeOfRecord(p)),
      prevSurface: prevSurface,
      prevDistance: prevMeters,
      distanceGroup: (p == null || currentMeters == null)
          ? null
          : aiDistanceGroupOf(
              previousSurface: prevSurface,
              previousMeters: prevMeters,
              currentMeters: currentMeters,
            ),
      prevGoing: p?.trackCondition.trim(),
      prevFieldSize: p == null ? null : int.tryParse(p.numberOfHorses.trim()),
      prevFinish: p == null ? null : _leadingInt(p.rank),
      prevMargin: p == null ? null : double.tryParse(p.margin.trim()),
      prevFirstCorner: prevPassing?.first,
      prevLastCorner: prevPassing?.corner4,
      prevAgari: prevAgaris[i],
      prevLast3f: p == null ? null : _last3fOfPace(p.pace),
      prevAgariMinusLast3f: prevDiffs[i],
      prevAgariRank: prevAgariRanks[i],
      prevAgariMinusLast3fRank: prevDiffRanks[i],
    ));
  }
  return rows;
}

// ---------------------------------------------------------------------------
// CSV（設計書 3章）
// ---------------------------------------------------------------------------

/// 「集計_過去の全馬」のCSVの列名（この順で出す）。
const List<String> aiPastHorseCsvHeaders = [
  // その年
  '年', 'raceId', '競馬場', '代替開催', '頭数',
  // 今回の走
  '着順', '着順の表記', '枠', '馬番', '馬名', '性', '齢', '斤量', 'タイム(秒)', '勝ち馬との差(秒)',
  '最初のコーナー', '3角', '4角', '最初のコーナーの区分', '4角の区分', '3角→4角の上げ下げ', '4角→着順で抜いた数',
  '上り', '上り順位', '人気', '馬体重', '増減', '体重の帯', '増減の区分',
  // 前走
  '前走の状態', '前走の日付', '間隔(日)', '中○週', '間隔の区分', '前走の月', '前走の開催', '主催', '前走のレース名',
  '前走の格', '前走の芝ダ', '前走の距離', '距離の組', '前走の馬場', '前走の頭数', '前走の着順', '前走の着差(秒)',
  '前走の着差の区分', '前走の最初のコーナー', '前走の最後のコーナー', '前走の最初のコーナーの区分', '前走の上り',
  '前走の後半3F', '前走の上り−後半3F', '前走の上りの年内順位', '前走の上り−後半3Fの年内順位',
];

/// 代替開催の列の値（代替開催の年だけ）。
const String aiAlternateVenueMark = 'あり';

/// 秒などの小数を小数1桁の文字にする。null は空文字。
String _d1(double? v) => v == null ? '' : v.toStringAsFixed(1);

/// 整数を文字にする。null は空文字。
String _i(int? v) => v == null ? '' : v.toString();

/// CSVの1つの値。カンマ・改行・「"」があるときは「"」で囲み、中の「"」は2つにする。
String aiCsvField(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// 1行の値（[aiPastHorseCsvHeaders] の順）。
List<String> aiPastHorseCsvValues(AiPastHorseRow r) {
  return [
    _i(r.year),
    r.raceId,
    r.venue,
    r.isAlternateVenue ? aiAlternateVenueMark : '',
    _i(r.fieldSize),
    _i(r.finish),
    r.finishText,
    _i(r.frame),
    _i(r.horseNumber),
    r.horseName,
    r.sex,
    _i(r.age),
    r.carriedWeight,
    _d1(r.timeSeconds),
    _d1(r.marginToWinner),
    _i(r.firstCorner),
    _i(r.corner3),
    _i(r.corner4),
    r.firstCornerBand ?? '',
    r.corner4Band ?? '',
    _i(r.cornerMove),
    _i(r.gainedAfterCorner4),
    _d1(r.agari),
    _i(r.agariRank),
    _i(r.popularity),
    _i(r.horseWeight),
    _i(r.weightChange),
    r.weightBand ?? '',
    r.weightChangeBand ?? '',
    r.prevStatus,
    r.prevDateText ?? '',
    _i(r.intervalDays),
    _i(r.intervalWeeks),
    r.intervalBand ?? '',
    _i(r.prevMonth),
    r.prevVenue ?? '',
    r.prevSource ?? '',
    r.prevRaceName ?? '',
    r.prevClass ?? '',
    r.prevSurface ?? '',
    _i(r.prevDistance),
    r.distanceGroup ?? '',
    r.prevGoing ?? '',
    _i(r.prevFieldSize),
    _i(r.prevFinish),
    _d1(r.prevMargin),
    r.prevMarginBand ?? '',
    _i(r.prevFirstCorner),
    _i(r.prevLastCorner),
    r.prevFirstCornerBand ?? '',
    _d1(r.prevAgari),
    _d1(r.prevLast3f),
    _d1(r.prevAgariMinusLast3f),
    _i(r.prevAgariRank),
    _i(r.prevAgariMinusLast3fRank),
  ];
}

/// 「集計_過去の全馬」のCSVの中身（BOM付き。カンマ区切り。改行は \n）。
String aiBuildPastHorseCsv(List<AiPastHorseRow> rows) {
  final buf = StringBuffer('﻿');
  buf.write(aiPastHorseCsvHeaders.map(aiCsvField).join(','));
  buf.write('\n');
  for (final r in rows) {
    buf.write(aiPastHorseCsvValues(r).map(aiCsvField).join(','));
    buf.write('\n');
  }
  return buf.toString();
}
