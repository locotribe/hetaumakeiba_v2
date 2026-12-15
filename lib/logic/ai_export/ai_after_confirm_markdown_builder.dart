// lib/logic/ai_export/ai_after_confirm_markdown_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart'
    show aiFrameBandOf, aiVenueNameOfRaceId;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_confirmed_entries.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_head_to_head.dart' show aiRunnerLabelOf;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart' show AiCurrentRace;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart' show AiPastHorseRow;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_position_markdown_builder.dart' show AiPositionRunner;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_training_summary.dart';

// [追加] AI集計 段階4 Step3: AIに渡す集計ファイル「集計_確定後と調教」（md）を、Step1 の部品（ai_confirmed_entries.dart）と Step2 の部品（ai_training_summary.dart）から作る。設計書 4章と 14章のとおり (v.2026.12.16+26121603)
// 画面・DB・通信に触れない純粋な関数だけを置く。AIへの依頼文・評価は入れない。今回のオッズ・人気、過去走の人気は出さない。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiAfterConfirmHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiAfterConfirmHeading2 = '## 2. 出走馬の照合と騎手・斤量';

/// 3章の見出し。
const String aiAfterConfirmHeading3 = '## 3. 今回の騎手でのその馬の成績と位置';

/// 4章の見出し。
const String aiAfterConfirmHeading4 = '## 4. 今回の枠でのその馬の成績と位置';

/// 5章の見出し。
const String aiAfterConfirmHeading5 = '## 5. 今回の並び';

/// 6章の見出し。
const String aiAfterConfirmHeading6 = '## 6. 枠の過去10年の成績';

/// 7章の見出し。
const String aiAfterConfirmHeading7 = '## 7. 今回の調教と過去のレース前の調教';

/// 8章の見出し。
const String aiAfterConfirmHeading8 = '## 8. 今回の調教の横並び';

/// 当てはまるものが無いときの書き方。
const String aiAfterConfirmNoneLabel = 'なし';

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
String _label(AiPositionRunner r) => _cell(aiRunnerLabelOf(r.base));

/// 今回の斤量（55.0 → 55、57.5 → 57.5）。読めなければ「-」。
String _weightText(double? v) {
  if (v == null) return '-';
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// 今回の枠（未定なら「未定」）。
String _frameText(AiPositionRunner r) => r.frameNumber == null ? '未定' : '${r.frameNumber}';

/// 今回の枠と区分（「1枠（内1〜3）」。未定なら「枠未定」）。
String _frameBandText(AiPositionRunner r) {
  final band = aiFrameBandOf(r.frameNumber);
  if (r.frameNumber == null || band == null) return aiFrameUndecidedLabel;
  return '${r.frameNumber}枠（$band）';
}

/// 条件に当てはまる走の位置（走が無ければ「-」。理由は成績の列に書く）。
String _positionsText(AiConditionRuns c) => c.runsOldestFirst.isEmpty ? '-' : _cell(c.positionsText);

/// 馬の一覧（「2 ラプチュラス、4 タンタフェリチア」）。いなければ「なし」。
String _labels(Iterable<AiPositionRunner> runners) {
  final list = runners.map(_label).toList();
  return list.isEmpty ? aiAfterConfirmNoneLabel : list.join('、');
}

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 「集計_確定後と調教」のmdを組み立てる。
/// - [current] は今回のレース（[runners] の事実を作ったときと同じもの）。[raceName] は今回のレース名。
/// - [runners] は今回の出走馬（取消の馬も含めて渡す。2章の照合だけ取消の馬も出す。ほかの章は取消を除く）。並びは馬番の順（馬番の無い馬は後ろに、渡した順のまま）。
/// - [pastRows] は過去の同じレースの全馬の行（aiBuildPastHorseRows。集計_レースと物差しと同じ材料）。無ければ空。
/// - [trainingRunners] は今回の出走馬の調教の材料（[runners] と同じ馬。取消の馬は7・8章に出さない）。
/// - [exportedAt] は出力日時。
String aiBuildAfterConfirmMarkdown({
  required AiCurrentRace current,
  required String raceName,
  required List<AiPositionRunner> runners,
  required List<AiPastHorseRow> pastRows,
  required List<AiTrainingRunner> trainingRunners,
  required DateTime exportedAt,
}) {
  final active = aiSortedEntries(runners, includeScratched: false);
  final scratched = aiScratchedEntries(runners);
  final horses = _sortedTraining([
    for (final t in trainingRunners)
      if (!t.base.isScratched) aiBuildHorseTraining(t),
  ]);
  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_確定後と調教（出走馬の照合・騎手と斤量・枠と並び・調教）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(current.raceId)}');
  buf.writeln('- 開催日: ${_formatDate(current.raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  _writeDefinitions(buf, current, active.length, scratched.length);
  _writeEntryChecks(buf, runners, active, scratched);
  _writeJockeyRuns(buf, active);
  _writeFrameRuns(buf, active);
  _writeLineup(buf, runners);
  _writeFrameRecords(buf, pastRows, runners);
  _writeTraining(buf, horses);
  _writeTrainingLineup(buf, horses);
  return buf.toString();
}

/// 馬番の順（馬番の無い馬は後ろに、渡した順のまま）。
List<AiHorseTraining> _sortedTraining(List<AiHorseTraining> horses) {
  final indexed = [for (var i = 0; i < horses.length; i++) (i, horses[i])];
  indexed.sort((a, b) {
    final x = a.$2.runner.base.horseNumber;
    final y = b.$2.runner.base.horseNumber;
    if (x != null && y != null && x != y) return x.compareTo(y);
    if (x != null && y == null) return -1;
    if (x == null && y != null) return 1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

// ---- 1. この資料の定義 ----

void _writeDefinitions(StringBuffer buf, AiCurrentRace current, int activeCount, int scratchedCount) {
  buf.writeln(aiAfterConfirmHeading1);
  buf.writeln();
  buf.writeln('- 対象: ${_formatDate(current.raceDate)} ${_currentCourseText(current)}・出走$activeCount頭（取消$scratchedCount頭）');
  buf.writeln('- いま出馬表にある値（枠・馬番・騎手・斤量・取消の印）と、前走からの変化だけを出す。前回の書き出し（登録の段階の全データ・前回の追加データ）との差はこの資料に無い（アプリは前回の書き出しの値を保存していない）。');
  buf.writeln('- 今回のオッズ・人気、過去走の人気は出さない。着順・着差は事実として出す。');
  buf.writeln('- 出否: 出馬表に取消の印があれば「$aiEntryScratchedLabel」、無ければ「$aiEntryStartLabel」（取消と除外は区別しない）。2章の照合だけ取消の馬も出し、3〜8章は取消の馬を除く。並びは馬番の順。');
  buf.writeln('- 数える走: 今回の出走馬の、今回のレースの日より前に実際に出走した走（取消・除外の走は入らない）。3〜5章は今回と同じ面（${current.surface}）の走だけ。');
  buf.writeln('- 前走: 数える走の一番新しい走（面を問わない）。前走が無い馬は「$aiNoPreviousRunLabel」。');
  buf.writeln('- 継続／乗り替わり: 今回の騎手と前走の騎手が同じ騎手か。騎手IDがあれば ID、無ければ空白を外した名前で比べ、片方がもう片方の頭と同じなら同じ騎手（「松山」と「松山弘平」は同じ。表記の違う略称は同じにならない）。');
  buf.writeln('- この騎手での騎乗回数: 数える走（面を問わない）のうち今回の騎手が乗った走の数。0なら「$aiFirstRideLabel」（前走が同じ騎手の継続でも数える）。');
  buf.writeln('- 斤量: 前走の斤量→今回の斤量（差。+は今回が重い）。どちらかが読めなければ「-」。');
  buf.writeln('- 成績: `勝-2着-3着-着外(n走・好走k)`。好走＝3着以内、または勝ち馬と0.3秒以内。大敗＝6着以下、または勝ち馬と1.0秒以上（競走中止・失格は大敗に入れない）。');
  buf.writeln('- 位置: 走ごとに「日付 競馬場＋面＋内外＋距離（頭数・枠） 最初のコーナーの番手→4角の番手」を古い順に「 / 」でつなぐ。番手が無いところは「-」。当てはまる走が無ければ「-」（理由は成績の列）。');
  buf.writeln('- 今回の騎手でのその馬の成績と位置: 今回と同じ面の走のうち、今回の騎手が乗った走。走が無いときは「$aiNoRunsLabel」（走が1つも無い）、「$aiFirstRideLabel」（今回の騎手が1度も乗っていない）、「同じ面（芝）の騎乗なし（ほかの面でn回）」。');
  buf.writeln('- 今回の枠でのその馬の成績と位置: 今回と同じ面の走のうち、今回と同じ枠の区分（内1〜3／中4〜6／外7〜8）の走。今回の枠が未定なら「$aiFrameUndecidedLabel」、当てはまる走が無ければ「データなし」。');
  buf.writeln('- 今回の並び: 隣は馬番が1つ小さい側（内）・大きい側（外）でいちばん近い取消でない馬。間に取消の馬がいれば「（間の n 取消）」を添える。隊列は組まない。');
  buf.writeln('- 逃げ: 今回と同じ面で通過順のある走のうち、最初のコーナーが1番手の走の数／その走の数。2番手以内（近10）: 同じ走の新しい10走のうち、最初のコーナーが2番手以内の走の数／その走の数。最初のコーナーの番手（近5）: 同じ走の新しい5走を古い順に「→」でつなぐ。');
  buf.writeln('- 枠の過去10年の成績: 過去の同じレースの全馬（取消・除外を除く。競走中止・失格は着外）を、枠（1〜8）・枠の区分（内1〜3／中4〜6／外7〜8）・馬番の帯（1〜4／5〜8／9〜12／13〜）ごとに数える。成績は「勝-2着-3着-着外（3着以内/頭数・率%）」、3着以内の年は西暦の下2桁。頭数の少ない区分の率はぶれやすい。今回の該当馬は取消を除く（枠・馬番が未定の馬は入れない）。');
  buf.writeln('- 調教の材料: 追い切り（netkeiba。日付・コース・馬場・時計・脚色・評価・一番時計・併せ）と調教タイム（pakara。日付・坂路/ウッド・所属・6F〜1F）。調教評価の短評・厩舎コメントは入れない（追加データにある）。');
  buf.writeln('- 次走の結び付け: 調教の日より後でいちばん早く出走した走（取消・除外・着順が空欄の走は飛ばす）をその調教の次走とし、それが無く調教の日が今回のレースの日以前なら「今回」。全データの調教の行の「→ 次走」と同じ規則。1つのレースの調教＝そのレースに結び付いた調教。');
  buf.writeln('- 本数: 調教タイム（pakara）の本数＋同じ日の pakara が無い追い切りの本数。内訳は坂路・ウッド・その他（pakara の坂路・ウッド以外と、その追い切り。ＤＰ・芝・ダ・地方の坂路など）。期間は初日〜末日（追い切りも含む）。');
  buf.writeln('- 最速: 坂路は4F、ウッドは6F（pakara）の一番速い時計。同じ時計なら新しい日。書き方は「日付 時計（ラスト1F）」。6Fの無いウッドはウッド6F最速に入らない。');
  buf.writeln('- 1週前: レースの日の$aiTrainingWeekBeforeFromDays〜$aiTrainingWeekBeforeToDays日前（両端を含む）の pakara の、坂路4F最速・ウッド6F最速。無ければ「$aiTrainingNoneLabel」。');
  buf.writeln('- 最終追い切り: そのレースに結び付いた追い切り（netkeiba）のうち、日付が一番新しい日の全部（同じ日が複数なら「 ／ 」でつなぐ）。時計は値のあるハロンだけを長い順に「6F80.7・5F65.1・…・1F11.4」。無ければ「$aiTrainingNoFinalLabel」。');
  buf.writeln('- 所属: 結び付いた pakara の所属（栗東・美浦）の多い方（同じ数なら新しい方）。pakara が無ければ追い切りのコース（栗坂・ＣＷ＝栗東、美坂・南Ｗ＝美浦）。決まらなければ「$aiTrainingUnknownAffiliation」。');
  buf.writeln('- 並べる走: 今回と、過去の前走・好走した走（新しい順に最大$aiTrainingMaxGoodRuns走）・大敗した走（新しい順に最大$aiTrainingMaxBigLossRuns走）。面を問わない（障害の走は入れない）。1つの走が複数に当たるときは1行に区分を併記。調教が1本も結び付かない走は「$aiTrainingNoDataLabel」（取り込みの範囲より古い走が多い）。');
  buf.writeln('- 横並び: 今回の調教だけ。所属・コース・馬場で分けて（違う組の時計はそのまま比べない）、時計の速い順（同じなら馬番順）に並べる。最終追い切りの組は「コース・馬場・全体時計の距離」（全体時計＝値のある一番長いハロンの時計）。順位づけの評価は書かない。');
  buf.writeln();
  buf.writeln('列の意味:');
  buf.writeln();
  buf.writeln('- 2章: 枠／馬番＋馬名／性齢／今回の騎手／斤量／出否／前走の騎手（戦績の表記のまま）／継続・乗り替わり（この騎手での騎乗回数）／前走の斤量→今回（差）。');
  buf.writeln('- 3章: 馬番＋馬名／今回の騎手／成績／位置（古い順）。4章: 馬番＋馬名／今回の枠（区分）／成績／位置（古い順）。');
  buf.writeln('- 5章: 枠／馬番＋馬名／内の隣／外の隣／逃げ／2番手以内（近10）／最初のコーナーの番手（近5・古い順）。');
  buf.writeln('- 6章: 区分／頭数／成績（3着以内/頭数・率）／3着以内の年／今回の該当馬。');
  buf.writeln('- 7章: 区分（今回・前走・好走・大敗）／走（日付 レース名 コース 着順（差 勝ち馬との差） 格）／間隔（中n週）／本数（内訳）／期間／坂路4F最速／ウッド6F最速／1週前の坂路4F／1週前のウッド6F／最終追い切り（日付 コース 馬場 時計 脚色 評価 一番時計 併せ）／所属。');
  buf.writeln('- 8章: 組／馬番＋馬名／時計（ラスト1F） 日付（最終追い切りは脚色・併せも）。本数は本数（内訳） 初日。');
  buf.writeln();
}

// ---- 2. 出走馬の照合と騎手・斤量 ----

void _writeEntryChecks(
  StringBuffer buf,
  List<AiPositionRunner> runners,
  List<AiPositionRunner> active,
  List<AiPositionRunner> scratched,
) {
  buf.writeln(aiAfterConfirmHeading2);
  buf.writeln();
  final checks = aiBuildEntryChecks(runners);
  final changed = [
    for (final c in checks)
      if (!c.runner.base.isScratched && c.isContinued == false) c.runner,
  ];
  buf.writeln('- 出走: ${active.length}頭');
  buf.writeln('- 取消: ${scratched.isEmpty ? aiAfterConfirmNoneLabel : '${scratched.length}頭（${_labels(scratched)}）'}');
  buf.writeln('- 前走から乗り替わり: ${changed.length}頭（${_labels(changed)}）');
  buf.writeln();
  buf.writeln('| 枠 | 馬番＋馬名 | 性齢 | 今回の騎手 | 斤量 | 出否 | 前走の騎手 | 継続・乗り替わり（この騎手での騎乗回数） | 前走の斤量→今回（差） |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|');
  for (final c in checks) {
    final r = c.runner;
    buf.writeln('| ${_frameText(r)} | ${_label(r)} | ${_cell(r.base.sexAge)} | ${_cell(r.base.jockey)} '
        '| ${_weightText(r.base.carriedWeight)} | ${c.statusText} | ${_cell(c.previousJockeyText)} '
        '| ${c.jockeyChangeText} | ${c.carriedWeightText} |');
  }
  buf.writeln();
}

// ---- 3. 今回の騎手でのその馬の成績と位置 ----

void _writeJockeyRuns(StringBuffer buf, List<AiPositionRunner> active) {
  buf.writeln(aiAfterConfirmHeading3);
  buf.writeln();
  buf.writeln('| 馬番＋馬名 | 今回の騎手 | 成績 | 位置（古い順） |');
  buf.writeln('|---|---|---|---|');
  for (final r in active) {
    final c = aiCurrentJockeyRunsOf(r);
    buf.writeln('| ${_label(r)} | ${_cell(r.base.jockey)} | ${_cell(c.recordText)} | ${_positionsText(c)} |');
  }
  buf.writeln();
}

// ---- 4. 今回の枠でのその馬の成績と位置 ----

void _writeFrameRuns(StringBuffer buf, List<AiPositionRunner> active) {
  buf.writeln(aiAfterConfirmHeading4);
  buf.writeln();
  buf.writeln('| 馬番＋馬名 | 今回の枠（区分） | 成績 | 位置（古い順） |');
  buf.writeln('|---|---|---|---|');
  for (final r in active) {
    final c = aiCurrentFrameBandRunsOf(r);
    buf.writeln('| ${_label(r)} | ${_frameBandText(r)} | ${_cell(c.recordText)} | ${_positionsText(c)} |');
  }
  buf.writeln();
}

// ---- 5. 今回の並び ----

void _writeLineup(StringBuffer buf, List<AiPositionRunner> runners) {
  buf.writeln(aiAfterConfirmHeading5);
  buf.writeln();
  buf.writeln('| 枠 | 馬番＋馬名 | 内の隣 | 外の隣 | 逃げ | 2番手以内（近10） | 最初のコーナーの番手（近5・古い順） |');
  buf.writeln('|---|---|---|---|---|---|---|');
  for (final row in aiBuildLineup(runners)) {
    buf.writeln('| ${row.frameText} | ${_label(row.runner)} | ${_cell(row.innerText)} | ${_cell(row.outerText)} '
        '| ${row.leadText} | ${row.topTwoRecent10Text} | ${row.recentFirstCornersText} |');
  }
  buf.writeln();
}

// ---- 6. 枠の過去10年の成績 ----

void _writeFrameRecords(StringBuffer buf, List<AiPastHorseRow> pastRows, List<AiPositionRunner> runners) {
  buf.writeln(aiAfterConfirmHeading6);
  buf.writeln();
  if (pastRows.isEmpty) {
    buf.writeln('- $aiAfterConfirmNoneLabel（過去の同じレースの結果が無い）');
    buf.writeln();
    return;
  }
  final records = aiBuildFrameRecords(pastRows, runners);
  buf.writeln('- 過去の同じレース: ${records.yearCount}年・${records.horseCount}頭（取消・除外を除く）');
  buf.writeln();
  void table(String title, String column, List<AiFrameRecordRow> rows) {
    buf.writeln('### $title');
    buf.writeln();
    buf.writeln('| $column | 頭数 | 成績（3着以内/頭数・率） | 3着以内の年 | 今回の該当馬 |');
    buf.writeln('|---|---|---|---|---|');
    for (final row in rows) {
      buf.writeln('| ${row.label} | ${row.count} | ${row.recordText} | ${row.top3YearsText} | ${_cell(row.currentRunnersText)} |');
    }
    buf.writeln();
  }

  table('枠', '枠', records.frames);
  table('枠の区分', '枠の区分', records.frameBands);
  table('馬番の帯', '馬番', records.numberBands);
}

// ---- 7. 今回の調教と過去のレース前の調教 ----

void _writeTraining(StringBuffer buf, List<AiHorseTraining> horses) {
  buf.writeln(aiAfterConfirmHeading7);
  buf.writeln();
  if (horses.isEmpty) {
    buf.writeln('- $aiAfterConfirmNoneLabel');
    buf.writeln();
    return;
  }
  for (final h in horses) {
    buf.writeln('### ${_cell(h.label)}');
    buf.writeln();
    buf.writeln('| 区分 | 走 | 間隔 | 本数（内訳） | 期間 | 坂路4F最速 | ウッド6F最速 | 1週前の坂路4F | 1週前のウッド6F | 最終追い切り | 所属 |');
    buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|');
    for (final row in h.rows) {
      final t = row.training;
      if (t.isEmpty) {
        buf.writeln('| ${row.kindText} | ${_cell(row.runText)} | ${row.intervalText} | ${t.countText} | - | - | - | - | - | - | - |');
        continue;
      }
      buf.writeln('| ${row.kindText} | ${_cell(row.runText)} | ${row.intervalText} | ${t.countText} | ${t.periodText} '
          '| ${t.bestHanro4fText} | ${t.bestWood6fText} | ${t.weekBeforeHanro4fText} | ${t.weekBeforeWood6fText} '
          '| ${_cell(t.finalText)} | ${t.affiliation} |');
    }
    buf.writeln();
  }
}

// ---- 8. 今回の調教の横並び ----

void _writeLineupTable(StringBuffer buf, String title, String groupColumn, String valueColumn, List<AiTrainingLineupRow> rows) {
  buf.writeln('### $title');
  buf.writeln();
  if (rows.isEmpty) {
    buf.writeln('- $aiAfterConfirmNoneLabel');
    buf.writeln();
    return;
  }
  buf.writeln('| $groupColumn | 馬番＋馬名 | $valueColumn |');
  buf.writeln('|---|---|---|');
  for (final r in rows) {
    buf.writeln('| ${_cell(r.group)} | ${_cell(r.label)} | ${_cell(r.text)} |');
  }
  buf.writeln();
}

void _writeTrainingLineup(StringBuffer buf, List<AiHorseTraining> horses) {
  buf.writeln(aiAfterConfirmHeading8);
  buf.writeln();
  final lineup = aiBuildTrainingLineup(horses);
  _writeLineupTable(buf, '1週前の坂路4F最速（所属別）', '所属', '時計（ラスト1F） 日付', lineup.weekBeforeHanro4f);
  _writeLineupTable(buf, '1週前のウッド6F最速（所属別）', '所属', '時計（ラスト1F） 日付', lineup.weekBeforeWood6f);
  _writeLineupTable(buf, '最終追い切り（コース・馬場・距離別）', 'コース・馬場・距離', '全体時計（ラスト1F） 日付 脚色 併せ', lineup.finals);

  buf.writeln('### 乗り込み本数（多い順）');
  buf.writeln();
  final noTraining = [
    for (final h in horses)
      if (h.current.isEmpty) _cell(h.label),
  ];
  buf.writeln('- 今回の調教が無い馬: ${noTraining.isEmpty ? aiAfterConfirmNoneLabel : noTraining.join('、')}');
  buf.writeln();
  if (lineup.counts.isNotEmpty) {
    buf.writeln('| 馬番＋馬名 | 本数（内訳） 初日 |');
    buf.writeln('|---|---|');
    for (final r in lineup.counts) {
      buf.writeln('| ${_cell(r.label)} | ${_cell(r.text)} |');
    }
    buf.writeln();
  }

  buf.writeln('### 最終追い切りの併せ馬に「遅れ」の記録がある馬');
  buf.writeln();
  if (lineup.lateInPartner.isEmpty) {
    buf.writeln('- $aiAfterConfirmNoneLabel');
  } else {
    for (final r in lineup.lateInPartner) {
      buf.writeln('- ${_cell(r.label)}: ${_cell(r.text)}');
    }
  }
  buf.writeln();
}
