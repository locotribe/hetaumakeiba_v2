// lib/logic/ai_export/ai_confirmed_entries.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart' show AiAptitudeRunner, aiIsSameJockey;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_head_to_head.dart' show aiRunnerLabelOf;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_position_markdown_builder.dart'
    show AiPositionRunner, aiIsLeadRun, aiIsTopTwoRun, aiRecentRuns10, aiRecentRuns5, aiRunsWithPassing;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_yardstick_builder.dart' show aiRecordText, aiTop3YearsText;

// [追加] AI集計 段階4 Step1: 確定後の出走馬の照合・騎手と斤量（前走から）・今回の騎手と今回の枠でのその馬の成績と位置・今回の並び・枠の過去10年の成績を、1走ずつの事実（AiHorseRunFacts）と過去の全馬の行（AiPastHorseRow）から作る。設計書 3-1〜3-3・12章のとおり (v.2026.12.16+26121601)
// 画面・DB・通信に触れない純粋な関数だけを置く。登録の段階（全データ・前回の追加データ）との差は出さない（前回の書き出しの値を保存していないため）。

// ---------------------------------------------------------------------------
// 表記（設計書 3-2・3-3・12章）
// ---------------------------------------------------------------------------

/// 出否：出走。
const String aiEntryStartLabel = '出走';

/// 出否：取消（アプリは取消と除外を区別しない）。
const String aiEntryScratchedLabel = '取消';

/// 前走が無い馬の書き方。
const String aiNoPreviousRunLabel = '前走なし';

/// 今回の騎手がこの馬に乗った走が無いときの書き方。
const String aiFirstRideLabel = '初騎乗';

/// 今回の枠が未定のときの書き方。
const String aiFrameUndecidedLabel = '枠未定';

/// 今回の馬番が未定のときの書き方。
const String aiNumberUndecidedLabel = '馬番未定';

/// 走が1つも無い馬（初出走）の書き方。
const String aiNoRunsLabel = '初出走';

/// 枠の過去10年の成績の表の区分の名前：枠。
const List<String> aiFrameNumberLabels = ['1枠', '2枠', '3枠', '4枠', '5枠', '6枠', '7枠', '8枠'];

// ---------------------------------------------------------------------------
// 並び（取消を含めるか）
// ---------------------------------------------------------------------------

/// [runners] を馬番の順に並べる（馬番の無い馬は後ろに、渡した順のまま）。
/// [includeScratched] が false なら取消の馬を除く。
List<AiPositionRunner> aiSortedEntries(List<AiPositionRunner> runners, {required bool includeScratched}) {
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

/// 取消の馬（馬番の順）。
List<AiPositionRunner> aiScratchedEntries(List<AiPositionRunner> runners) => [
      for (final r in aiSortedEntries(runners, includeScratched: true))
        if (r.base.isScratched) r,
    ];

// ---------------------------------------------------------------------------
// 小さな書き方
// ---------------------------------------------------------------------------

/// 小数1桁の値（55.0 → 55、55.5 → 55.5）。
String _trim1(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// 10倍した整数の差を符号つきで書く（5 → +0.5、0 → ±0、-30 → -3）。
String aiSignedTenthsText(int tenths) {
  if (tenths == 0) return '±0';
  final abs = _trim1(tenths.abs() / 10);
  return tenths > 0 ? '+$abs' : '-$abs';
}

/// 今回の騎手がその走に乗ったか（騎手IDがあれば ID、無ければ名前。集計_適性診断の「今回の騎手」と同じ判定）。
bool aiRodeByCurrentJockey(AiAptitudeRunner r, AiHorseRunFact f) => aiIsSameJockey(
      currentJockeyId: r.jockeyId,
      currentJockeyName: r.jockey,
      runJockeyId: f.record.jockeyId,
      runJockeyName: f.record.jockey,
    );

/// その走のコース（例「阪神芝外1600m」「中京芝1400m」）。集計_位置取りの書き方と同じ。
String aiEntryRunCourseText(AiHorseRunFact f) {
  final inOut = (f.inOut == '内' || f.inOut == '外') ? f.inOut! : '';
  return '${f.venueName ?? ''}${f.surface ?? ''}$inOut${f.distance ?? '-'}m';
}

/// 1走の位置の表記「日付 競馬場＋芝ダ＋内外＋距離（頭数・枠） 最初のコーナー→4角」。番手が無いところは「-」。
String aiEntryRunPositionText(AiHorseRunFact f) {
  final first = f.firstCorner == null ? '-' : '${f.firstCorner}';
  final c4 = f.corner4 == null ? '-' : '${f.corner4}';
  return '${f.record.date.trim()} ${aiEntryRunCourseText(f)}（${f.fieldSize ?? '-'}頭・${f.frame ?? '-'}枠） $first→$c4';
}

// ---------------------------------------------------------------------------
// 出走馬の照合と騎手・斤量（設計書 3-2）
// ---------------------------------------------------------------------------

/// 出走馬の照合の1行（取消の馬も入る）。
class AiEntryCheck {
  /// 今回の出走馬（取消を含む）。
  final AiPositionRunner runner;

  /// 前走（1走ずつの事実の一番新しい走。面を問わない。取消・除外は入らない）。初出走は null。
  final AiHorseRunFact? previousRun;

  /// 前走の騎手が今回の騎手と同じか（継続）。前走が無ければ null。
  final bool? isContinued;

  /// 今回の騎手がこの馬に乗った走の数（今回より前の走。面を問わない。前走が同じ騎手でも数える）。
  final int rideCount;

  /// 前走の斤量→今回の斤量の差（10倍した整数）。前走が無い、どちらかが読めないときは null。
  final int? carriedWeightDiffTenths;

  const AiEntryCheck({
    required this.runner,
    required this.previousRun,
    required this.isContinued,
    required this.rideCount,
    required this.carriedWeightDiffTenths,
  });

  /// 出否（「出走」「取消」）。
  String get statusText => runner.base.isScratched ? aiEntryScratchedLabel : aiEntryStartLabel;

  /// 前走の騎手（戦績の表記のまま）。前走が無ければ「前走なし」。
  String get previousJockeyText => previousRun == null ? aiNoPreviousRunLabel : previousRun!.jockey;

  /// 継続／乗り替わり（この騎手での騎乗回数）。例「継続（2回）」「乗り替わり（初騎乗）」「乗り替わり（1回）」。前走が無ければ「前走なし」。
  String get jockeyChangeText {
    if (previousRun == null) return aiNoPreviousRunLabel;
    final count = rideCount == 0 ? aiFirstRideLabel : '$rideCount回';
    return '${isContinued! ? '継続' : '乗り替わり'}（$count）';
  }

  /// 前走の斤量→今回の斤量（差）。例「57.5→57（-0.5）」「55→55（±0）」。前走が無ければ「前走なし」、どちらかが読めなければ「-」。
  String get carriedWeightText {
    final prev = previousRun;
    if (prev == null) return aiNoPreviousRunLabel;
    final now = runner.base.carriedWeight;
    final before = prev.carriedWeight;
    if (now == null || before == null || carriedWeightDiffTenths == null) return '-';
    return '${_trim1(before)}→${_trim1(now)}（${aiSignedTenthsText(carriedWeightDiffTenths!)}）';
  }
}

/// 1頭の照合の行を作る。
AiEntryCheck aiEntryCheckOf(AiPositionRunner runner) {
  final r = runner.base;
  final prev = r.facts.previousRun;
  final rides = r.facts.runs.where((f) => aiRodeByCurrentJockey(r, f)).length;
  int? diff;
  if (prev != null && prev.carriedWeight != null && r.carriedWeight != null) {
    diff = (r.carriedWeight! * 10).round() - (prev.carriedWeight! * 10).round();
  }
  return AiEntryCheck(
    runner: runner,
    previousRun: prev,
    isContinued: prev == null ? null : aiRodeByCurrentJockey(r, prev),
    rideCount: rides,
    carriedWeightDiffTenths: diff,
  );
}

/// 出走馬の照合の表（取消の馬も含めて馬番の順）。
List<AiEntryCheck> aiBuildEntryChecks(List<AiPositionRunner> runners) => [
      for (final r in aiSortedEntries(runners, includeScratched: true)) aiEntryCheckOf(r),
    ];

// ---------------------------------------------------------------------------
// 今回の騎手・今回の枠でのその馬の成績と位置（設計書 3-3）
// ---------------------------------------------------------------------------

/// 条件に当てはまる走（今回と同じ面）の成績と位置。
class AiConditionRuns {
  /// 今回の出走馬。
  final AiPositionRunner runner;

  /// 当てはまる走（古い順）。
  final List<AiHorseRunFact> runsOldestFirst;

  /// 当てはまる走が無いときの理由（「初出走」「初騎乗」「枠未定」「データなし」など）。走があるときは null。
  final String? emptyReason;

  const AiConditionRuns({
    required this.runner,
    required this.runsOldestFirst,
    required this.emptyReason,
  });

  /// 成績 `勝-2着-3着-着外(n走・好走k)`。走が無ければ [emptyReason]。
  String get recordText => runsOldestFirst.isEmpty ? emptyReason! : AiRunTally.of(runsOldestFirst).text;

  /// 位置（走ごとの「日付 コース（頭数・枠） 最初のコーナー→4角」を古い順に「 / 」でつなぐ）。走が無ければ [emptyReason]。
  String get positionsText =>
      runsOldestFirst.isEmpty ? emptyReason! : runsOldestFirst.map(aiEntryRunPositionText).join(' / ');
}

/// 今回の騎手でのその馬の成績と位置：今回と同じ面の走のうち、今回の騎手が乗った走。
/// 走が無いとき：初出走なら「初出走」、今回の騎手が1度も乗っていなければ「初騎乗」、ほかの面でだけ乗っていれば「同じ面（芝）の騎乗なし（ほかの面で n回）」。
AiConditionRuns aiCurrentJockeyRunsOf(AiPositionRunner runner) {
  final r = runner.base;
  final facts = r.facts;
  final runs = [
    for (final f in facts.sameSurfaceRuns)
      if (aiRodeByCurrentJockey(r, f)) f,
  ].reversed.toList();
  String? reason;
  if (runs.isEmpty) {
    if (facts.runs.isEmpty) {
      reason = aiNoRunsLabel;
    } else {
      final all = facts.runs.where((f) => aiRodeByCurrentJockey(r, f)).length;
      reason = all == 0 ? aiFirstRideLabel : '同じ面（${facts.current.surface}）の騎乗なし（ほかの面で$all回）';
    }
  }
  return AiConditionRuns(runner: runner, runsOldestFirst: runs, emptyReason: reason);
}

/// 今回の枠でのその馬の成績と位置：今回と同じ面の走のうち、今回と同じ枠の区分（内1〜3／中4〜6／外7〜8）の走。
/// 走が無いとき：初出走なら「初出走」、今回の枠が未定なら「枠未定」、ほかは「データなし」。
AiConditionRuns aiCurrentFrameBandRunsOf(AiPositionRunner runner) {
  final facts = runner.base.facts;
  final band = aiFrameBandOf(runner.frameNumber);
  if (facts.runs.isEmpty) {
    return AiConditionRuns(runner: runner, runsOldestFirst: const [], emptyReason: aiNoRunsLabel);
  }
  if (band == null) {
    return AiConditionRuns(runner: runner, runsOldestFirst: const [], emptyReason: aiFrameUndecidedLabel);
  }
  final runs = [
    for (final f in facts.sameSurfaceRuns)
      if (f.frameBand == band) f,
  ].reversed.toList();
  return AiConditionRuns(runner: runner, runsOldestFirst: runs, emptyReason: runs.isEmpty ? aiNoDataLabel : null);
}

// ---------------------------------------------------------------------------
// 今回の並び（設計書 3-3）
// ---------------------------------------------------------------------------

/// 今回の並びの1行（取消を除く）。
class AiLineupRow {
  /// 今回の出走馬。
  final AiPositionRunner runner;

  /// 内の隣（馬番が小さい側で一番近い、取消でない馬）。いなければ null。
  final AiPositionRunner? inner;

  /// 外の隣（馬番が大きい側で一番近い、取消でない馬）。いなければ null。
  final AiPositionRunner? outer;

  /// 内の隣との間にいる取消の馬の馬番（小さい順）。
  final List<int> innerScratchedNumbers;

  /// 外の隣との間にいる取消の馬の馬番（小さい順）。
  final List<int> outerScratchedNumbers;

  /// 今回と同じ面で通過順のある走（新しい順）。
  final List<AiHorseRunFact> passing;

  const AiLineupRow({
    required this.runner,
    required this.inner,
    required this.outer,
    required this.innerScratchedNumbers,
    required this.outerScratchedNumbers,
    required this.passing,
  });

  /// 枠（未定なら「未定」）。
  String get frameText => runner.frameNumber == null ? '未定' : '${runner.frameNumber}';

  /// 内の隣（例「1 ジーティーマイカ」「3 ローズサルーテ（間の4 取消）」）。いなければ「なし（最内）」。馬番が未定なら「馬番未定」。
  String get innerText => _neighborText(inner, innerScratchedNumbers, 'なし（最内）');

  /// 外の隣（例「2 ラプチュラス」）。いなければ「なし（大外）」。馬番が未定なら「馬番未定」。
  String get outerText => _neighborText(outer, outerScratchedNumbers, 'なし（大外）');

  String _neighborText(AiPositionRunner? n, List<int> scratched, String noneText) {
    if (runner.base.horseNumber == null) return aiNumberUndecidedLabel;
    final gap = scratched.isEmpty ? '' : '（間の${scratched.join('・')} 取消）';
    if (n == null) return '$noneText$gap';
    return '${aiRunnerLabelOf(n.base)}$gap';
  }

  /// 逃げた走の数／今回と同じ面で通過順のある走の数（例「2/2」）。集計_位置取りの「逃げ（全体）」と同じ数え方。走が無ければ「データなし」。
  String get leadText =>
      passing.isEmpty ? aiNoDataLabel : '${passing.where(aiIsLeadRun).length}/${passing.length}';

  /// 2番手以内の走の数／近10走の数（例「1/2」）。集計_位置取りの「2番手以内（近10）」と同じ数え方。走が無ければ「データなし」。
  String get topTwoRecent10Text {
    if (passing.isEmpty) return aiNoDataLabel;
    final recent = passing.take(aiRecentRuns10).toList();
    return '${recent.where(aiIsTopTwoRun).length}/${recent.length}';
  }

  /// 最初のコーナーの番手（近5走・古い順。例「3→6」）。走が無ければ「データなし」。
  String get recentFirstCornersText {
    if (passing.isEmpty) return aiNoDataLabel;
    return passing.take(aiRecentRuns5).toList().reversed.map((f) => '${f.firstCorner}').join('→');
  }
}

/// 今回の並び（取消を除き、馬番の順）。
/// 隣は馬番で決める（馬番が未定の馬は隣を持たず、ほかの馬の隣にもならない）。間に取消の馬がいれば、その馬番を添える。
List<AiLineupRow> aiBuildLineup(List<AiPositionRunner> runners) {
  final all = aiSortedEntries(runners, includeScratched: true);
  final numbered = [
    for (final r in all)
      if (r.base.horseNumber != null) r,
  ];
  final rows = <AiLineupRow>[];
  for (final r in aiSortedEntries(runners, includeScratched: false)) {
    final n = r.base.horseNumber;
    AiPositionRunner? inner;
    AiPositionRunner? outer;
    final innerGap = <int>[];
    final outerGap = <int>[];
    if (n != null) {
      for (final o in numbered.reversed) {
        final on = o.base.horseNumber!;
        if (on >= n) continue;
        if (o.base.isScratched) {
          innerGap.add(on);
          continue;
        }
        inner = o;
        break;
      }
      for (final o in numbered) {
        final on = o.base.horseNumber!;
        if (on <= n) continue;
        if (o.base.isScratched) {
          outerGap.add(on);
          continue;
        }
        outer = o;
        break;
      }
    }
    innerGap.sort();
    rows.add(AiLineupRow(
      runner: r,
      inner: inner,
      outer: outer,
      innerScratchedNumbers: innerGap,
      outerScratchedNumbers: outerGap,
      passing: aiRunsWithPassing(r.base.facts.sameSurfaceRuns),
    ));
  }
  return rows;
}

// ---------------------------------------------------------------------------
// 枠の過去10年の成績（設計書 3-3）
// ---------------------------------------------------------------------------

/// 枠の過去10年の成績の1行。
class AiFrameRecordRow {
  /// 区分の名前（「1枠」「内1〜3」「1〜4」など）。
  final String label;

  /// その区分の過去の馬（取消・除外を除く。競走中止・失格は着外）。
  final List<AiPastHorseRow> rows;

  /// 今回この区分に入る出走馬（取消を除き、馬番の順）。
  final List<AiPositionRunner> currentRunners;

  const AiFrameRecordRow({
    required this.label,
    required this.rows,
    required this.currentRunners,
  });

  /// 頭数。
  int get count => rows.length;

  /// 成績「勝-2着-3着-着外（3着以内/頭数・率%）」。0頭は「0頭」。集計_レースと物差しの9章と同じ書き方。
  String get recordText => aiRecordText(rows);

  /// 3着以内の馬がいた年（西暦の下2桁。古い順）。いなければ「-」。
  String get top3YearsText => aiTop3YearsText(rows);

  /// 今回の該当馬（「1 ジーティーマイカ、2 ラプチュラス」）。いなければ「-」。
  String get currentRunnersText =>
      currentRunners.isEmpty ? '-' : currentRunners.map((r) => aiRunnerLabelOf(r.base)).join('、');
}

/// 枠の過去10年の成績（枠・枠の区分・馬番の帯の3つの表）。
class AiFrameRecords {
  /// 枠（1〜8）。
  final List<AiFrameRecordRow> frames;

  /// 枠の区分（内1〜3／中4〜6／外7〜8）。
  final List<AiFrameRecordRow> frameBands;

  /// 馬番の帯（1〜4／5〜8／9〜12／13〜）。
  final List<AiFrameRecordRow> numberBands;

  /// 過去の年の数。
  final int yearCount;

  /// 過去の馬の数（取消・除外を除く）。
  final int horseCount;

  const AiFrameRecords({
    required this.frames,
    required this.frameBands,
    required this.numberBands,
    required this.yearCount,
    required this.horseCount,
  });
}

/// 枠の過去10年の成績を作る。
/// - [pastRows] は過去の同じレースの全馬の行（aiBuildPastHorseRows。取消・除外は入っていない）。集計_レースと物差しの9章の「枠」「馬番」の行と同じ数え方。
/// - [runners] は今回の出走馬（取消の馬は該当馬に入れない）。枠・馬番が未定の馬はどの区分にも入れない。
/// 0頭の区分も行を出す。枠・馬番の無い過去の馬は、どの区分にも入れない（頭数の合計には入る）。
AiFrameRecords aiBuildFrameRecords(List<AiPastHorseRow> pastRows, List<AiPositionRunner> runners) {
  final current = aiSortedEntries(runners, includeScratched: false);
  AiFrameRecordRow rowOf(
    String label,
    bool Function(AiPastHorseRow r) pastTest,
    bool Function(AiPositionRunner r) currentTest,
  ) =>
      AiFrameRecordRow(
        label: label,
        rows: [
          for (final r in pastRows)
            if (pastTest(r)) r,
        ],
        currentRunners: [
          for (final r in current)
            if (currentTest(r)) r,
        ],
      );

  return AiFrameRecords(
    frames: [
      for (var f = 1; f <= 8; f++)
        rowOf(aiFrameNumberLabels[f - 1], (r) => r.frame == f, (r) => r.frameNumber == f),
    ],
    frameBands: [
      for (final band in aiFrameBands)
        rowOf(band, (r) => aiFrameBandOf(r.frame) == band, (r) => aiFrameBandOf(r.frameNumber) == band),
    ],
    numberBands: [
      for (final band in aiHorseNumberBands)
        rowOf(
          band,
          (r) => aiHorseNumberBandOf(r.horseNumber) == band,
          (r) => aiHorseNumberBandOf(r.base.horseNumber) == band,
        ),
    ],
    yearCount: <int>{for (final r in pastRows) r.year}.length,
    horseCount: pastRows.length,
  );
}
