// lib/logic/ai_export/ai_horse_run_facts.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_corner_formation.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_course_shape.dart';
import 'package:hetaumakeiba_v2/logic/analysis/condition_aptitude_analyzer.dart';
import 'package:hetaumakeiba_v2/logic/earned_prize_calculator.dart';
import 'package:hetaumakeiba_v2/logic/previous_race.dart';
import 'package:hetaumakeiba_v2/logic/race_class_grade.dart';
import 'package:hetaumakeiba_v2/models/horse_past_race_extra_model.dart';
import 'package:hetaumakeiba_v2/models/horse_performance_model.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/services/statistics_service.dart' show StatisticsService;

// [追加] AI集計 段階2 Step1: 今回の出走馬の1走ずつの事実（面・距離・位置・上げ下げ・前半3F・勝ち馬との差・好走/大敗・クッション値/含水率・芝の種類・コースの形・間隔・叩き何戦目・体重など）を作る。設計書 2-1〜2-10 のとおり。集計_適性診断・位置取り・クッション値の物差しは、この事実から数える (v.2026.12.15+26121501)
// 画面・DB・通信に触れない純粋な関数だけを置く。

// ---------------------------------------------------------------------------
// 段階2の区分と決まり（設計書 2-2・2-3・2-7・2-8・2-9）
// ---------------------------------------------------------------------------

/// 当てはまる走が無いセルの書き方（苦手とは扱わない）。
const String aiNoDataLabel = 'データなし';

/// 今回と同じ面の走がこの数以下の馬は「走数が少ない」。
const int aiFewRunsThreshold = 3;

/// 「走数が少ない」の注記。
const String aiFewRunsLabel = '走数が少ない';

/// 叩き何戦目を数え直す間隔（中○週。この週以上あいたら1戦目に戻す）。
const int aiSpellResetWeeks = 10;

/// 馬場指数の帯（マイナスほど速い）。
const List<String> aiTrackIndexBands = ['-20以下', '-19〜-10', '-9〜0', '+1以上'];

/// 馬場指数（netkeibaの値）の帯。値が無いときは null。
String? aiTrackIndexBandOf(int? index) {
  if (index == null) return null;
  if (index <= -20) return aiTrackIndexBands[0];
  if (index <= -10) return aiTrackIndexBands[1];
  if (index <= 0) return aiTrackIndexBands[2];
  return aiTrackIndexBands[3];
}

/// 前半3Fの帯（過去10年のこのレースの前半3Fの中央値との比較）。
const List<String> aiFirst3fBands = ['速い', '中央値並み', '遅い'];

/// 前半3F（秒）の帯。中央値より0.5秒以上速い＝速い、±0.4秒以内＝中央値並み、0.5秒以上遅い＝遅い。
/// どちらかの値が無いときは null。10倍して四捨五入した整数で比べる。
String? aiFirst3fBandOf(double? first3f, double? median) {
  if (first3f == null || median == null) return null;
  final diff = (first3f * 10).round() - (median * 10).round();
  if (diff <= -5) return aiFirst3fBands[0];
  if (diff >= 5) return aiFirst3fBands[2];
  return aiFirst3fBands[1];
}

/// 前半3Fの帯に入れる距離の幅（今回の距離±200m）。
const int aiFirst3fDistanceWidth = 200;

/// 体重の帯×距離の距離の区分。
const List<String> aiWeightDistanceBands = ['1400m以下', '1500〜1800m', '1900〜2200m', '2300m以上'];

/// 体重の帯×距離の距離の区分。距離が無いときは null。
String? aiWeightDistanceBandOf(int? meters) {
  if (meters == null || meters <= 0) return null;
  if (meters <= 1400) return aiWeightDistanceBands[0];
  if (meters <= 1800) return aiWeightDistanceBands[1];
  if (meters <= 2200) return aiWeightDistanceBands[2];
  return aiWeightDistanceBands[3];
}

/// 馬場状態の区分（良／稍重／重／不良）。
const List<String> aiGoingLabels = ['良', '稍重', '重', '不良'];

/// 戦績の馬場（「良」「稍」「重」「不」など）を [aiGoingLabels] の表記にする。読めなければ null。
String? aiGoingLabelOf(String going) {
  final g = going.trim();
  if (g.startsWith('良')) return aiGoingLabels[0];
  if (g.startsWith('稍')) return aiGoingLabels[1];
  if (g.startsWith('重')) return aiGoingLabels[2];
  if (g.startsWith('不')) return aiGoingLabels[3];
  return null;
}

// ---------------------------------------------------------------------------
// 今回のレース
// ---------------------------------------------------------------------------

/// 今回のレース（1走ずつの事実を作るときの基準）。
class AiCurrentRace {
  /// 今回の raceId。
  final String raceId;

  /// 今回の開催日（時刻は見ない）。
  final DateTime raceDate;

  /// 今回の面（「芝」「ダ」）。
  final String surface;

  /// 今回の距離（m）。
  final int distance;

  /// 今回の回り（「右」「左」「直線」。分からなければ null）。
  final String? direction;

  /// 今回の内外（「内」「外」。書かれていなければ null）。
  final String? inOut;

  /// 今回の齢（出馬表の性齢の数字。分からなければ null）。過去の走の齢を出すのに使う。
  final int? age;

  const AiCurrentRace({
    required this.raceId,
    required this.raceDate,
    required this.surface,
    required this.distance,
    this.direction,
    this.inOut,
    this.age,
  });
}

// ---------------------------------------------------------------------------
// 1走の事実
// ---------------------------------------------------------------------------

/// 今回の出走馬の1走（今回のレースの日より前に実際に出走した走）の事実。
class AiHorseRunFact {
  /// 元の戦績の行（日付・レース名・開催などの表記はここから出す）。
  final HorseRaceRecord record;

  /// その走の日付。
  final DateTime date;

  /// 面（「芝」「ダ」「障」。読めなければ null）。
  final String? surface;

  /// 距離（m）。
  final int? distance;

  /// 着順（数字）。競走中止・失格は null（着外として数える）。降着は確定の着順。
  final int? finish;

  /// 競走中止・失格か。
  final bool isStoppedOrDisqualified;

  /// 勝ち馬との差（秒）。着順が1の走は0.0、ほかは着差の値。着差が読めない走は null。
  final double? marginToWinner;

  /// 頭数。
  final int? fieldSize;

  /// 枠。
  final int? frame;

  /// 馬番。
  final int? horseNumber;

  /// 騎手（戦績の表記のまま）。
  final String jockey;

  /// 騎手をまとめるキー（騎手IDがあれば ID、無ければ騎手名。ConditionAptitudeAnalyzer.jockeyKeyOf と同じ）。
  final String? jockeyKey;

  /// 斤量（kg）。
  final double? carriedWeight;

  /// 馬体重（kg）。
  final int? horseWeight;

  /// 馬体重の増減（kg）。
  final int? weightChange;

  /// 馬場状態（良／稍重／重／不良）。
  final String? going;

  /// 最初のコーナーの順位。
  final int? firstCorner;

  /// 3角の順位。
  final int? corner3;

  /// 4角の順位。
  final int? corner4;

  /// 上り（秒）。
  final double? agari;

  /// 前半3F（秒。ペースの「前半-後半」の前半。0や空は null）。
  final double? first3f;

  /// 後半3F（秒。ペースの「前半-後半」の後半。0や空は null）。
  final double? last3f;

  /// ペース記号（S/M/H。付帯情報）。
  final String? paceMark;

  /// タイム指数（付帯情報）。
  final int? timeIndex;

  /// 馬場指数（付帯情報）。
  final int? trackIndex;

  /// レースの質（加速戦・瞬発戦など。付帯情報）。
  final String? lapRaceType;

  /// 条件（付帯情報。例「3歳以上オープン」）。
  final String? raceCondition;

  /// 競馬場の名前（開催の表記から数字を外したもの。例「中京」「大井」）。
  final String? venueName;

  /// 中央の競馬場コード（raceId の5〜6桁目）。中央の走でなければ null。
  final String? venueCode;

  /// 主催（中央／地方／外国）。
  final String source;

  /// 格（新馬・未勝利・1勝・2勝・3勝・OP/L・G3・G2・G1・地方・不明）。
  final String classLabel;

  /// 芝の種類（洋芝／野芝）。中央の芝の走だけ。
  final String? turfType;

  /// クッション値（芝の走だけ。その日のJRA発表の値）。
  final double? cushion;

  /// 含水率（ゴール前・%。芝の走は芝、ダートの走はダートの値）。
  final double? moistureGoal;

  /// 回り（「右」「左」「直線」。分からなければ null）。
  final String? direction;

  /// 内外（「内」「外」「直線」。内外の区別の無いコースは空文字。分からなければ null）。
  final String? inOut;

  /// コースの形（見つからない走は null）。
  final AiCourseShape? courseShape;

  /// その走のときの齢（今回の齢から数えた値。今回の齢が分からなければ null）。
  final int? ageAtRun;

  /// 前の走（実際に出走した一つ前の走。面を問わない）からの間隔（日）。デビュー戦は null。
  final int? intervalDays;

  /// 前の走の距離（m）。デビュー戦は null。
  final int? previousDistance;

  /// 前の走の面（「芝」「ダ」「障」）。デビュー戦は null。
  final String? previousSurface;

  /// 叩き何戦目（デビュー戦が1戦目。前の走から中10週以上あいたら、そこでまた1戦目）。障害の走も数える。
  final int spellRunNumber;

  const AiHorseRunFact({
    required this.record,
    required this.date,
    required this.surface,
    required this.distance,
    required this.finish,
    required this.isStoppedOrDisqualified,
    required this.marginToWinner,
    required this.fieldSize,
    required this.frame,
    required this.horseNumber,
    required this.jockey,
    required this.jockeyKey,
    required this.carriedWeight,
    required this.horseWeight,
    required this.weightChange,
    required this.going,
    required this.firstCorner,
    required this.corner3,
    required this.corner4,
    required this.agari,
    required this.first3f,
    required this.last3f,
    required this.paceMark,
    required this.timeIndex,
    required this.trackIndex,
    required this.lapRaceType,
    required this.raceCondition,
    required this.venueName,
    required this.venueCode,
    required this.source,
    required this.classLabel,
    required this.turfType,
    required this.cushion,
    required this.moistureGoal,
    required this.direction,
    required this.inOut,
    required this.courseShape,
    required this.ageAtRun,
    required this.intervalDays,
    required this.previousDistance,
    required this.previousSurface,
    required this.spellRunNumber,
  });

  /// 好走（馬ごとの物差し）：3着以内、または勝ち馬と0.3秒以内。
  bool get isGoodRun => aiIsGoodRunForHorse(finish: finish, marginToWinner: marginToWinner);

  /// 大敗：6着以下、または勝ち馬と1.0秒以上。
  bool get isBigLoss => aiIsBigLoss(finish: finish, marginToWinner: marginToWinner);

  /// 馬場状態が稍重以上か。
  bool get isBadGoing => aiIsBadGoing(record.trackCondition);

  /// 3角→4角の上げ下げ（プラス＝上げた）。
  int? get cornerMove => aiCornerMove(corner3, corner4);

  /// 季節（冬・春・夏・秋）。
  String get season => aiSeasonOf(date.month);

  /// 枠の区分（内1〜3／中4〜6／外7〜8）。
  String? get frameBand => aiFrameBandOf(frame);

  /// 多頭数（14頭以上）か。頭数が無いときは false。
  bool get isLargeField => fieldSize != null && aiIsLargeField(fieldSize!);

  /// 重賞（格が G1・G2・G3）か。
  bool get isGraded => classLabel == 'G1' || classLabel == 'G2' || classLabel == 'G3';

  /// 体重の帯。
  String? get weightBand => horseWeight == null ? null : aiWeightBandOf(horseWeight!);

  /// 増減の区分（過去分析の画面と同じ7区分）。
  String? get weightChangeBand =>
      weightChange == null ? null : StatisticsService.weightChangeCategoryOf(weightChange!);

  /// 中○週（前の走から）。
  int? get intervalWeeks => intervalDays == null ? null : aiIntervalWeeks(intervalDays!);

  /// 間隔の区分（前の走から）。
  String? get intervalBand => aiIntervalBandOf(intervalWeeks);

  /// 延長・短縮（前の走の距離とこの走の距離の比較。前の走が障害・この走が障害・デビュー戦は null）。
  String? get distanceChange {
    if (surface == null || surface == '障' || distance == null) return null;
    return aiDistanceGroupOf(
      previousSurface: previousSurface,
      previousMeters: previousDistance,
      currentMeters: distance!,
    );
  }

  /// 牝馬限定か（条件に「牝」）。条件が無い走は null（条件不明）。
  bool? get isFillyOnly => raceCondition?.contains('牝');

  /// 古馬との混合戦（条件に「3歳以上」または「4歳以上」）か。条件が無い走は null。
  bool? get isOlderMixedRace => raceCondition == null
      ? null
      : (raceCondition!.contains('3歳以上') || raceCondition!.contains('4歳以上'));

  /// 3歳時の古馬混合の走か。条件か齢が無い走は null。
  bool? get isThreeYearOldVsOlder {
    final mixed = isOlderMixedRace;
    if (mixed == null || ageAtRun == null) return null;
    return mixed && ageAtRun == 3;
  }
}

/// 今回の出走馬1頭の、1走ずつの事実と、今回のレースの間隔・叩き何戦目。
class AiHorseRunFacts {
  /// 今回のレース。
  final AiCurrentRace current;

  /// 今回のレースのコースの形（見つからなければ null）。
  final AiCourseShape? currentCourseShape;

  /// 今回のレースの日より前に実際に出走した走（新しい順）。取消・除外は入れない。競走中止・失格は入れる。障害の走も入れる。
  final List<AiHorseRunFact> runs;

  /// 今回の間隔（前走〈今回より前に実際に出走した一番新しい走〉から今回の日まで。初出走は null）。
  final int? currentIntervalDays;

  /// 今回の叩き何戦目（初出走は1）。
  final int currentSpellRunNumber;

  const AiHorseRunFacts({
    required this.current,
    required this.currentCourseShape,
    required this.runs,
    required this.currentIntervalDays,
    required this.currentSpellRunNumber,
  });

  /// 前走（今回より前に実際に出走した一番新しい走）。初出走は null。
  AiHorseRunFact? get previousRun => runs.isEmpty ? null : runs.first;

  /// 今回の中○週。
  int? get currentIntervalWeeks =>
      currentIntervalDays == null ? null : aiIntervalWeeks(currentIntervalDays!);

  /// 今回の間隔の区分。
  String? get currentIntervalBand => aiIntervalBandOf(currentIntervalWeeks);

  /// 今回の距離の変化（前走の距離→今回の距離の組。前走が障害・初出走は null）。
  String? get currentDistanceChange {
    final prev = previousRun;
    if (prev == null) return null;
    return aiDistanceGroupOf(
      previousSurface: prev.surface,
      previousMeters: prev.distance,
      currentMeters: current.distance,
    );
  }

  /// 今回と同じ面の走（新しい順）。障害の走は入らない。
  List<AiHorseRunFact> get sameSurfaceRuns =>
      [for (final f in runs) if (f.surface == current.surface) f];

  /// もう一方の面（今回が芝ならダ、ダなら芝）の走（新しい順）。
  List<AiHorseRunFact> get otherSurfaceRuns {
    final other = current.surface == '芝' ? 'ダ' : '芝';
    return [for (final f in runs) if (f.surface == other) f];
  }

  /// 今回と同じ面の走が3走以下か（「走数が少ない」）。
  bool get hasFewRuns => sameSurfaceRuns.length <= aiFewRunsThreshold;

  /// 今回と同じ舞台（競馬場・芝ダ・距離・内外が今回と同じ）の走か。
  bool isSameStage(AiHorseRunFact f) {
    final venue = aiVenueCodeOfRaceId(current.raceId);
    if (venue == null || f.venueCode != venue) return false;
    if (f.surface != current.surface || f.distance != current.distance) return false;
    final currentKey = currentCourseShape?.trackType ?? (current.inOut ?? '');
    final runKey = f.courseShape?.trackType ?? (f.inOut ?? '');
    return currentKey == runKey;
  }

  /// 今回と同じ面で、今回の距離±200m の走か（前半3Fの帯に入れる走）。
  bool isNearCurrentDistance(AiHorseRunFact f) {
    if (f.surface != current.surface || f.distance == null) return false;
    return (f.distance! - current.distance).abs() <= aiFirst3fDistanceWidth;
  }
}

// ---------------------------------------------------------------------------
// 成績のセル（設計書 2-2）
// ---------------------------------------------------------------------------

/// 着度数と好走の数（成績のセル `勝-2着-3着-着外(n走・好走k)`）。
class AiRunTally {
  int first = 0;
  int second = 0;
  int third = 0;
  int out = 0;
  int good = 0;

  AiRunTally();

  /// 走の数から作る。
  factory AiRunTally.of(Iterable<AiHorseRunFact> runs) {
    final t = AiRunTally();
    for (final f in runs) {
      t.add(f);
    }
    return t;
  }

  /// 1走を足す（競走中止・失格は着外）。
  void add(AiHorseRunFact f) {
    switch (f.finish) {
      case 1:
        first++;
        break;
      case 2:
        second++;
        break;
      case 3:
        third++;
        break;
      default:
        out++;
    }
    if (f.isGoodRun) good++;
  }

  /// 走の数。
  int get total => first + second + third + out;

  /// `1-0-2-3(6走・好走4)` の形。走が無ければ「データなし」。
  String get text =>
      total == 0 ? aiNoDataLabel : '$first-$second-$third-$out($total走・好走$good)';
}

// ---------------------------------------------------------------------------
// コースの表記（設計書 2-6）
// ---------------------------------------------------------------------------

/// 1走のコースの表記から読んだ回りと内外。
typedef AiRunCourseText = ({String? direction, String? inOut});

/// 1走の回り（右／左／直線）と内外（内／外。書かれていなければ null）を読む。
/// 1) レース結果のコース表記（[raceInfo] を「/」で区切った中の1つ。例「芝右 外1600m」「芝1600m (右 外 C)」）で、芝ダと距離がその走と合うもの。
/// 2) 無ければ、新聞ページの回り・区分（[courseSection]。例「右 外C」「右B」）。
/// どちらも読めなければ、回り・内外とも null。
AiRunCourseText aiRunCourseTextOf({
  required String? surface,
  required int? distance,
  String? raceInfo,
  String? courseSection,
}) {
  String? dirOf(String d) => (d == '直' || d == '直線') ? '直線' : d;
  if (surface != null && distance != null) {
    for (final part in (raceInfo ?? '').split('/')) {
      final seg = part.replaceAll(RegExp(r'\s+'), ' ').trim();
      final dbForm = RegExp(r'^(芝|ダ)(右|左|直線)(?: ?(内|外))?(\d+)m$').firstMatch(seg);
      if (dbForm != null && dbForm.group(1) == surface && int.parse(dbForm.group(4)!) == distance) {
        return (direction: dirOf(dbForm.group(2)!), inOut: dbForm.group(3));
      }
      final raceForm = RegExp(r'^(芝|ダ)(\d+)m ?\( ?(右|左|直線|直)(?: ?(内|外))?(?: ?[A-DＡ-Ｄ])? ?\)$')
          .firstMatch(seg);
      if (raceForm != null && raceForm.group(1) == surface && int.parse(raceForm.group(2)!) == distance) {
        return (direction: dirOf(raceForm.group(3)!), inOut: raceForm.group(4));
      }
    }
  }
  final section = (courseSection ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final cm = RegExp(r'^(右|左|直線|直)(?: ?(内|外))? ?[A-DＡ-Ｄ]?$').firstMatch(section);
  if (cm == null) return (direction: null, inOut: null);
  return (direction: dirOf(cm.group(1)!), inOut: cm.group(2));
}

// ---------------------------------------------------------------------------
// 1走ずつの事実を作る
// ---------------------------------------------------------------------------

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

/// ペース（例「34.2-33.8」）の前半と後半。0や空の側は null。
({double? first, double? last}) _paceOf(String pace) {
  final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)\s*$').firstMatch(pace);
  if (m == null) return (first: null, last: null);
  final first = double.parse(m.group(1)!);
  final last = double.parse(m.group(2)!);
  return (first: first > 0 ? first : null, last: last > 0 ? last : null);
}

/// 今回の出走馬1頭の、1走ずつの事実を作る。
/// - [records] はその馬の戦績（並び順は問わない）。今回のレースの日より前に実際に出走した走（previous_race.dart の startsBefore と同じ）だけを事実にする。
/// - [extrasByRaceId] は過去走の付帯情報（コース区分・ペース記号・タイム指数・馬場指数・レースの質・条件）。キーは過去走の raceId。
/// - [trackByRaceId] は過去走のその日の馬場（クッション値・含水率）。キーは過去走の raceId。
/// - [raceInfoByRaceId] は過去走のレース結果のコース表記（例「芝右 外1600m / 天候 : 晴 / …」）。キーは過去走の raceId。
AiHorseRunFacts aiBuildHorseRunFacts({
  required AiCurrentRace current,
  required List<HorseRaceRecord> records,
  Map<String, HorsePastRaceExtra> extrasByRaceId = const {},
  Map<String, TrackConditionRecord> trackByRaceId = const {},
  Map<String, String> raceInfoByRaceId = const {},
}) {
  final starts = startsBefore(records, current.raceDate);
  // 古い順に、前の走からの間隔と叩き何戦目を数える。
  final oldestFirst = starts.reversed.toList();
  final facts = <AiHorseRunFact>[];
  RaceStart? prev;
  int spell = 0;
  for (final s in oldestFirst) {
    final r = s.record;
    final days = prev == null ? null : aiIntervalDays(s.date, prev.date);
    final weeks = days == null ? null : aiIntervalWeeks(days);
    spell = (prev == null || (weeks != null && weeks >= aiSpellResetWeeks)) ? 1 : spell + 1;
    facts.add(_factOf(
      current: current,
      start: s,
      extra: r.raceId.isEmpty ? null : extrasByRaceId[r.raceId],
      track: r.raceId.isEmpty ? null : trackByRaceId[r.raceId],
      raceInfo: r.raceId.isEmpty ? null : raceInfoByRaceId[r.raceId],
      intervalDays: days,
      previous: prev?.record,
      spellRunNumber: spell,
    ));
    prev = s;
  }

  int? currentDays;
  int currentSpell = 1;
  if (prev != null) {
    currentDays = aiIntervalDays(current.raceDate, prev.date);
    final weeks = aiIntervalWeeks(currentDays);
    currentSpell = (weeks != null && weeks >= aiSpellResetWeeks) ? 1 : spell + 1;
  }

  final currentShape = aiCourseShapeOfRun(
    raceId: current.raceId,
    surface: current.surface,
    distance: current.distance,
    direction: current.direction,
    inOut: current.inOut,
  );

  return AiHorseRunFacts(
    current: current,
    currentCourseShape: currentShape,
    runs: facts.reversed.toList(),
    currentIntervalDays: currentDays,
    currentSpellRunNumber: currentSpell,
  );
}

AiHorseRunFact _factOf({
  required AiCurrentRace current,
  required RaceStart start,
  required HorsePastRaceExtra? extra,
  required TrackConditionRecord? track,
  required String? raceInfo,
  required int? intervalDays,
  required HorseRaceRecord? previous,
  required int spellRunNumber,
}) {
  final r = start.record;
  final surface = ConditionAptitudeAnalyzer.surfaceOf(r.distance);
  final distance = ConditionAptitudeAnalyzer.distanceMetersOf(r.distance);
  final finish = _leadingInt(r.rank);
  final margin = double.tryParse(r.margin.trim());
  final passing = aiPassingPositionsOf(r.cornerPassage);
  final weight = aiParseHorseWeight(r.horseWeight);
  final pace = _paceOf(r.pace);
  final source = earnedPrizeSourceOf(r);
  final venueName = ConditionAptitudeAnalyzer.venueLabelOf(r);
  final venueCode = source == EarnedPrizeSource.jra ? aiVenueCodeOfRaceId(r.raceId) : null;
  final isTurf = surface == '芝';
  final isDirt = surface == 'ダ';

  final courseText = aiRunCourseTextOf(
    surface: surface,
    distance: distance,
    raceInfo: raceInfo,
    courseSection: extra?.courseSection,
  );
  final shape = venueCode == null
      ? null
      : aiCourseShapeOfRun(
          raceId: r.raceId,
          surface: surface,
          distance: distance,
          direction: courseText.direction,
          inOut: courseText.inOut,
        );
  // 回り：コースのデータ → コースの表記 → 中央の走だけ競馬場（東京・中京・新潟＝左、ほか＝右）の順。地方・外国で表記も無い走は null。
  final direction = shape?.directionLabel ??
      courseText.direction ??
      ((surface == '障' || source != EarnedPrizeSource.jra) ? null : ConditionAptitudeAnalyzer.directionOf(r.venue));
  // 内外：コースのデータ → コースの表記の順。
  final inOut = shape?.inOutLabel ?? courseText.inOut;

  final ageAtRun = current.age == null ? null : current.age! - (current.raceDate.year - start.date.year);

  return AiHorseRunFact(
    record: r,
    date: start.date,
    surface: surface,
    distance: distance,
    finish: finish,
    isStoppedOrDisqualified: finish == null,
    marginToWinner: finish == 1 ? 0.0 : margin,
    fieldSize: int.tryParse(r.numberOfHorses.trim()),
    frame: int.tryParse(r.frameNumber.trim()),
    horseNumber: int.tryParse(r.horseNumber.trim()),
    jockey: r.jockey.trim(),
    jockeyKey: ConditionAptitudeAnalyzer.jockeyKeyOf(r.jockeyId, r.jockey),
    carriedWeight: double.tryParse(r.carriedWeight.trim()),
    horseWeight: weight?.weight,
    weightChange: weight?.change,
    going: aiGoingLabelOf(r.trackCondition),
    firstCorner: passing.first,
    corner3: passing.corner3,
    corner4: passing.corner4,
    agari: _positiveSeconds(r.agari),
    first3f: pace.first,
    last3f: pace.last,
    paceMark: extra?.paceMark,
    timeIndex: extra?.timeIndex,
    trackIndex: extra?.trackIndex,
    lapRaceType: extra?.lapRaceType,
    raceCondition: extra?.raceCondition,
    venueName: venueName,
    venueCode: venueCode,
    source: aiSourceLabelOf(source),
    classLabel: aiClassLabelOf(raceClassGradeOfRecord(r)),
    turfType: (isTurf && venueCode != null && venueName != null) ? aiTurfTypeOf(venueName) : null,
    cushion: isTurf ? track?.cushionValue : null,
    moistureGoal: isTurf ? track?.moistureTurfGoal : (isDirt ? track?.moistureDirtGoal : null),
    direction: direction,
    inOut: inOut,
    courseShape: shape,
    ageAtRun: ageAtRun,
    intervalDays: intervalDays,
    previousDistance:
        previous == null ? null : ConditionAptitudeAnalyzer.distanceMetersOf(previous.distance),
    previousSurface: previous == null ? null : ConditionAptitudeAnalyzer.surfaceOf(previous.distance),
    spellRunNumber: spellRunNumber,
  );
}
