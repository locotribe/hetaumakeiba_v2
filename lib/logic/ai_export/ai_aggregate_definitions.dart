// lib/logic/ai_export/ai_aggregate_definitions.dart

import 'package:hetaumakeiba_v2/logic/analysis/condition_aptitude_analyzer.dart';
import 'package:hetaumakeiba_v2/logic/earned_prize_calculator.dart';
import 'package:hetaumakeiba_v2/logic/parse.dart';
import 'package:hetaumakeiba_v2/logic/race_class_grade.dart';

// [追加] AI集計 段階1 Step1: AIに渡す集計ファイル（集計_過去の全馬・集計_レースと物差し）の区分と定義。設計書 2章のとおり。画面の集計とは別に持つ（画面の区分は変えない） (v.2026.12.14+26121401)
// 画面・DB・通信に触れない純粋な関数だけを置く。

// ---------------------------------------------------------------------------
// 位置（設計書 2-2）
// ---------------------------------------------------------------------------

/// 位置の区分（前走・今回の最初のコーナーなど）。頭数では割らない。
const List<String> aiPositionBands = ['1〜2番手', '3〜5番手', '6〜9番手', '10番手以下'];

/// 位置（番手）の区分。番手が無いときは null。
String? aiPositionBandOf(int? position) {
  if (position == null || position <= 0) return null;
  if (position <= 2) return aiPositionBands[0];
  if (position <= 5) return aiPositionBands[1];
  if (position <= 9) return aiPositionBands[2];
  return aiPositionBands[3];
}

/// 4角の位置の区分。
const List<String> aiCorner4Bands = ['1番手', '2〜5番手', '6〜10番手', '11〜14番手', '15番手以下'];

/// 4角の位置（番手）の区分。番手が無いときは null。
String? aiCorner4BandOf(int? position) {
  if (position == null || position <= 0) return null;
  if (position == 1) return aiCorner4Bands[0];
  if (position <= 5) return aiCorner4Bands[1];
  if (position <= 10) return aiCorner4Bands[2];
  if (position <= 14) return aiCorner4Bands[3];
  return aiCorner4Bands[4];
}

/// 3角→4角の上げ下げ（3角の順位−4角の順位。プラス＝上げた）。どちらかが無いときは null。
int? aiCornerMove(int? corner3, int? corner4) {
  if (corner3 == null || corner4 == null) return null;
  return corner3 - corner4;
}

/// 3角→4角の上げ下げの区分。
const List<String> aiCornerMoveBands = ['2以上上げた', '±1', '2以上下げた'];

/// 3角→4角の上げ下げ（[aiCornerMove] の値）の区分。値が無いときは null。
String? aiCornerMoveBandOf(int? move) {
  if (move == null) return null;
  if (move >= 2) return aiCornerMoveBands[0];
  if (move <= -2) return aiCornerMoveBands[2];
  return aiCornerMoveBands[1];
}

/// 4角→着順で抜いた数（4角の順位−着順）。どちらかが無いときは null。
int? aiGainedAfterCorner4(int? corner4, int? finish) {
  if (corner4 == null || finish == null) return null;
  return corner4 - finish;
}

// ---------------------------------------------------------------------------
// 上り順位（設計書 2-5・4章の5と7）
// ---------------------------------------------------------------------------

/// 値の小さい順の順位。同じ値は同じ順位（小さい方）。値が無い（null）ものは順位も null で、順位の数にも入れない。
/// 例: [34.5, 34.3, 34.5, null] → [2, 1, 2, null]
List<int?> aiAscendingRanks(List<double?> values) {
  final tenths = values.map((v) => v == null ? null : (v * 10).round()).toList();
  return tenths.map((v) {
    if (v == null) return null;
    var rank = 1;
    for (final o in tenths) {
      if (o != null && o < v) rank++;
    }
    return rank;
  }).toList();
}

/// 上り順位の区分（今回の走）。
const List<String> aiAgariRankBands = ['1位', '2〜3位', '4〜5位', '6〜9位', '10位以下'];

/// 上り順位（今回の走）の区分。順位が無いときは null。
String? aiAgariRankBandOf(int? rank) {
  if (rank == null || rank <= 0) return null;
  if (rank == 1) return aiAgariRankBands[0];
  if (rank <= 3) return aiAgariRankBands[1];
  if (rank <= 5) return aiAgariRankBands[2];
  if (rank <= 9) return aiAgariRankBands[3];
  return aiAgariRankBands[4];
}

/// 前走の上りの年内順位の区分（前走の上り・前走の上り−後半3Fの順位に使う）。
const List<String> aiPrevAgariRankBands = ['1位', '2〜3位', '4〜6位', '7位以下'];

/// 前走の上りの年内順位の区分。順位が無いときは null。
String? aiPrevAgariRankBandOf(int? rank) {
  if (rank == null || rank <= 0) return null;
  if (rank == 1) return aiPrevAgariRankBands[0];
  if (rank <= 3) return aiPrevAgariRankBands[1];
  if (rank <= 6) return aiPrevAgariRankBands[2];
  return aiPrevAgariRankBands[3];
}

// ---------------------------------------------------------------------------
// 時計（設計書 2-5）
// ---------------------------------------------------------------------------

/// 時計の文字を秒にする（「1:32.6」→92.6、「58.3」→58.3）。読めなければ null。
double? aiTimeToSeconds(String text) {
  final m = RegExp(r'^(?:(\d+):)?(\d+(?:\.\d+)?)$').firstMatch(text.trim());
  if (m == null) return null;
  final minutes = m.group(1) == null ? 0 : int.parse(m.group(1)!);
  final seconds = double.parse(m.group(2)!);
  return ((minutes * 60 + seconds) * 10).round() / 10;
}

/// 前走の上り−前走の後半3F（秒）。
/// [agari] は前走の上り（例「34.3」）、[pace] は前走のペース（例「33.3-34.9」の「前半-後半」）。
/// 上りが0や空のとき、ペースの前半・後半のどちらかが0や空のとき（地方の「0.0-41.3」など）は null。
double? aiAgariMinusLast3f({required String agari, required String pace}) {
  final a = double.tryParse(agari.trim());
  if (a == null || a <= 0) return null;
  final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)\s*$').firstMatch(pace);
  if (m == null) return null;
  final first = double.parse(m.group(1)!);
  final last = double.parse(m.group(2)!);
  if (first <= 0 || last <= 0) return null;
  return ((a - last) * 10).round() / 10;
}

// ---------------------------------------------------------------------------
// 前走・間隔・距離の組（設計書 2-6）
// ---------------------------------------------------------------------------

/// 間隔（日）。今回の日付−前走の日付。時刻は見ない。
int aiIntervalDays(DateTime current, DateTime previous) {
  final c = DateTime.utc(current.year, current.month, current.day);
  final p = DateTime.utc(previous.year, previous.month, previous.day);
  return c.difference(p).inDays;
}

/// 中○週（日数÷7 を四捨五入して−1。7日＝連闘＝中0週）。
/// 四捨五入にするのは、土曜→日曜・月曜（祝日）→日曜のように開催の曜日がずれても、開催の週の数で数えるため。
/// 3日以下（中0週にもならない）のときは null。
int? aiIntervalWeeks(int days) {
  final weeks = (days / 7).round() - 1;
  if (weeks < 0) return null;
  return weeks;
}

/// 間隔の区分。
const List<String> aiIntervalBands = ['連闘・中1週', '中2週', '中3〜4週', '中5〜8週', '中9〜15週', '中16週以上'];

/// 中○週（[aiIntervalWeeks] の値）の区分。値が無いときは null。
String? aiIntervalBandOf(int? weeks) {
  if (weeks == null || weeks < 0) return null;
  if (weeks <= 1) return aiIntervalBands[0];
  if (weeks == 2) return aiIntervalBands[1];
  if (weeks <= 4) return aiIntervalBands[2];
  if (weeks <= 8) return aiIntervalBands[3];
  if (weeks <= 15) return aiIntervalBands[4];
  return aiIntervalBands[5];
}

/// 距離の組。
const List<String> aiDistanceGroups = ['延長', '同距離', '短縮'];

/// 距離の組（前走の距離が今回より短い＝延長、同じ＝同距離、長い＝短縮）。
/// 芝・ダが違っても距離だけで分ける。前走が障害（[previousSurface] が「障」）や距離が無いときは null。
String? aiDistanceGroupOf({
  required String? previousSurface,
  required int? previousMeters,
  required int currentMeters,
}) {
  if (previousSurface == '障') return null;
  if (previousMeters == null || previousMeters <= 0) return null;
  if (previousMeters < currentMeters) return aiDistanceGroups[0];
  if (previousMeters == currentMeters) return aiDistanceGroups[1];
  return aiDistanceGroups[2];
}

/// 前走の着差の区分。
const List<String> aiPrevMarginBands = ['勝ち', '負けて0.4秒以内', '0.5〜0.9秒', '1.0秒以上'];

/// 前走の着差（秒。勝った走はマイナスで2着との差）の区分。
/// [finish] が1なら「勝ち」。それ以外で着差が無いときは null。
String? aiPrevMarginBandOf({required int? finish, required double? margin}) {
  if (finish == 1) return aiPrevMarginBands[0];
  if (margin == null) return null;
  final tenths = (margin * 10).round();
  if (tenths <= 4) return aiPrevMarginBands[1];
  if (tenths <= 9) return aiPrevMarginBands[2];
  return aiPrevMarginBands[3];
}

/// 前走の着順の区分（条件ごとの成績に使う）。
const List<String> aiPrevFinishBands = ['1着', '2〜3着', '4〜5着', '6着以下'];

/// 前走の着順の区分。着順が無いときは null。
String? aiPrevFinishBandOf(int? finish) {
  if (finish == null || finish <= 0) return null;
  if (finish == 1) return aiPrevFinishBands[0];
  if (finish <= 3) return aiPrevFinishBands[1];
  if (finish <= 5) return aiPrevFinishBands[2];
  return aiPrevFinishBands[3];
}

/// 主催の表記（中央／地方／外国）。
String aiSourceLabelOf(EarnedPrizeSource source) {
  switch (source) {
    case EarnedPrizeSource.jra:
      return '中央';
    case EarnedPrizeSource.local:
      return '地方';
    case EarnedPrizeSource.foreign:
      return '外国';
  }
}

/// 格の表記（新馬・未勝利・1勝・2勝・3勝・OP/L・G3・G2・G1・地方・不明）。
String aiClassLabelOf(RaceClassGrade grade) {
  switch (grade) {
    case RaceClassGrade.newcomer:
      return '新馬';
    case RaceClassGrade.maiden:
      return '未勝利';
    case RaceClassGrade.win1:
      return '1勝';
    case RaceClassGrade.win2:
      return '2勝';
    case RaceClassGrade.win3:
      return '3勝';
    case RaceClassGrade.listed:
    case RaceClassGrade.open:
      return 'OP/L';
    case RaceClassGrade.g3:
      return 'G3';
    case RaceClassGrade.g2:
      return 'G2';
    case RaceClassGrade.g1:
      return 'G1';
    case RaceClassGrade.local:
      return '地方';
    case RaceClassGrade.unknown:
      return '不明';
  }
}

// ---------------------------------------------------------------------------
// 馬体重（設計書 2-7）
// ---------------------------------------------------------------------------

/// 着順表・戦績の「馬体重」（例「478(+4)」「478(0)」）を体重と増減にする。
/// 括弧が無い「478」は増減を null にする。計不など体重が読めないときは null。
({int weight, int? change})? aiParseHorseWeight(String text) {
  final m = RegExp(r'^\s*(\d+)\s*(?:\(\s*([+\-]?\d+)\s*\))?').firstMatch(text);
  if (m == null) return null;
  final weight = int.parse(m.group(1)!);
  final change = m.group(2) == null ? null : int.tryParse(m.group(2)!);
  return (weight: weight, change: change);
}

/// 体重の帯。過去分析「馬体重」の帯（volatility_analyzer.dart の HorseWeightAnalyzer.analyze の中の区分）と同じ区切り・同じ書き方。
const List<String> aiWeightBands = ['~439kg', '440~459kg', '460~479kg', '480~499kg', '500~519kg', '520kg~'];

/// 体重（kg）の帯。
String aiWeightBandOf(int weight) {
  if (weight < 440) return aiWeightBands[0];
  if (weight < 460) return aiWeightBands[1];
  if (weight < 480) return aiWeightBands[2];
  if (weight < 500) return aiWeightBands[3];
  if (weight < 520) return aiWeightBands[4];
  return aiWeightBands[5];
}

// ---------------------------------------------------------------------------
// 馬場（設計書 2-8）
// ---------------------------------------------------------------------------

/// クッション値の帯（芝のレース。テンプレートの帯。馬詳細の得意条件まとめの帯とは別）。
const List<String> aiCushionBands = ['〜8.9', '9.0〜9.9', '10.0〜10.9', '11.0〜'];

/// クッション値の帯。値を10倍して四捨五入した整数で判定する。
String aiCushionBandOf(double value) {
  final t = (value * 10).round();
  if (t < 90) return aiCushionBands[0];
  if (t < 100) return aiCushionBands[1];
  if (t < 110) return aiCushionBands[2];
  return aiCushionBands[3];
}

/// ダートの含水率（ゴール前）の帯。アプリの今の区分（馬詳細の得意条件まとめと同じ）。
const List<String> aiDirtMoistureBands = ConditionAptitudeAnalyzer.moistureBandOrder;

/// ダートの含水率（ゴール前・%）の帯。馬詳細の得意条件まとめと同じ判定を使う。
String aiDirtMoistureBandOf(double value) => ConditionAptitudeAnalyzer.moistureBand(value);

/// 値の無い年の行の名前。
const String aiNoMeasurementLabel = '測定データなし';

/// 馬場状態が稍重以上の年の行の名前。
const String aiBadGoingLabel = '道悪';

/// 馬場状態（「良」「稍重」「稍」「重」「不良」「不」など）が稍重以上か。
bool aiIsBadGoing(String going) {
  final g = going.trim();
  return g.startsWith('稍') || g.startsWith('重') || g.startsWith('不');
}

/// 近い値の幅：クッション値。
const double aiNearCushion = 0.4;

/// 近い値の幅：含水率（%）。
const double aiNearMoisture = 1.5;

/// 近い値の幅：馬体重（kg。段階2で使う）。
const int aiNearWeightKg = 6;

/// [value] が [reference] の±[width] に入るか。小数1桁の誤差を避けるため、10倍して四捨五入した整数で比べる。
bool aiIsNear(double value, double reference, double width) {
  final diff = ((value * 10).round() - (reference * 10).round()).abs();
  return diff <= (width * 10).round();
}

// ---------------------------------------------------------------------------
// 好走・大敗（設計書 2-1・2-9）
// ---------------------------------------------------------------------------

/// レースの集計の好走（3着以内）。
bool aiIsTop3(int? finish) => finish != null && finish >= 1 && finish <= 3;

/// 馬ごとの物差しの好走（3着以内、または勝ち馬と0.3秒以内の差）。段階2で使う。
/// [marginToWinner] は勝ち馬とのタイムの差（秒）。
bool aiIsGoodRunForHorse({required int? finish, required double? marginToWinner}) {
  if (aiIsTop3(finish)) return true;
  if (marginToWinner == null) return false;
  return (marginToWinner * 10).round() <= 3;
}

/// 大敗（6着以下、または勝ち馬と1.0秒以上の差）。段階2で使う。
/// [marginToWinner] は勝ち馬とのタイムの差（秒）。
bool aiIsBigLoss({required int? finish, required double? marginToWinner}) {
  if (finish != null && finish >= 6) return true;
  if (marginToWinner == null) return false;
  return (marginToWinner * 10).round() >= 10;
}

// ---------------------------------------------------------------------------
// 競馬場・芝の種類・季節（設計書 2-1・2-9）
// ---------------------------------------------------------------------------

/// raceId（12桁）の競馬場コード（5〜6桁目）。12桁の数字でなければ null。
String? aiVenueCodeOfRaceId(String raceId) {
  if (!RegExp(r'^\d{12}$').hasMatch(raceId)) return null;
  return raceId.substring(4, 6);
}

/// raceId（12桁）の競馬場の名前（中央の10場）。分からなければ null。
String? aiVenueNameOfRaceId(String raceId) {
  final code = aiVenueCodeOfRaceId(raceId);
  if (code == null) return null;
  return racecourseDict[code];
}

/// 過去の年が代替開催か（その年の競馬場が今回と違う）。どちらかの競馬場が分からないときは false。
bool aiIsAlternateVenue({required String pastRaceId, required String currentRaceId}) {
  final past = aiVenueCodeOfRaceId(pastRaceId);
  final current = aiVenueCodeOfRaceId(currentRaceId);
  if (past == null || current == null) return false;
  return past != current;
}

/// 芝の種類（札幌・函館＝洋芝、ほかの中央8場＝野芝）。中央の10場でなければ null。
/// オーバーシードは扱わない（日付を添えるだけ）。
String? aiTurfTypeOf(String venueName) {
  final name = venueName.replaceAll(RegExp(r'[0-9]'), '').trim();
  if (name == '札幌' || name == '函館') return '洋芝';
  if (racecourseDict.values.contains(name)) return '野芝';
  return null;
}

/// 季節（冬12〜2月・春3〜5月・夏6〜8月・秋9〜11月）。
String aiSeasonOf(int month) {
  if (month == 12 || month <= 2) return '冬';
  if (month <= 5) return '春';
  if (month <= 8) return '夏';
  return '秋';
}

// ---------------------------------------------------------------------------
// 枠・馬番・人気・頭数（設計書 4章の9・計画 2-3）
// ---------------------------------------------------------------------------

/// 枠の区分（内1〜3／中4〜6／外7〜8）。
const List<String> aiFrameBands = ['内1〜3', '中4〜6', '外7〜8'];

/// 枠番の区分。枠番が無いときは null。
String? aiFrameBandOf(int? frame) {
  if (frame == null || frame <= 0) return null;
  if (frame <= 3) return aiFrameBands[0];
  if (frame <= 6) return aiFrameBands[1];
  return aiFrameBands[2];
}

/// 馬番の区分。
const List<String> aiHorseNumberBands = ['1〜4', '5〜8', '9〜12', '13〜'];

/// 馬番の区分。馬番が無いときは null。
String? aiHorseNumberBandOf(int? number) {
  if (number == null || number <= 0) return null;
  if (number <= 4) return aiHorseNumberBands[0];
  if (number <= 8) return aiHorseNumberBands[1];
  if (number <= 12) return aiHorseNumberBands[2];
  return aiHorseNumberBands[3];
}

/// 人気の区分（過去の年の人気。今回のレースの人気には使わない）。
const List<String> aiPopularityBands = ['1', '2〜3', '4〜6', '7〜9', '10以下'];

/// 人気の区分。人気が無いときは null。
String? aiPopularityBandOf(int? popularity) {
  if (popularity == null || popularity <= 0) return null;
  if (popularity == 1) return aiPopularityBands[0];
  if (popularity <= 3) return aiPopularityBands[1];
  if (popularity <= 6) return aiPopularityBands[2];
  if (popularity <= 9) return aiPopularityBands[3];
  return aiPopularityBands[4];
}

/// 多頭数（14頭以上）か。
bool aiIsLargeField(int fieldSize) => fieldSize >= 14;
