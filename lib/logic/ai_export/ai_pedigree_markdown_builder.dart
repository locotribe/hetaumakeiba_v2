// lib/logic/ai_export/ai_pedigree_markdown_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_yardstick_builder.dart';
import 'package:hetaumakeiba_v2/logic/analysis/past_race_lift.dart' show pedigreeNameKey;
import 'package:hetaumakeiba_v2/models/horse_profile_model.dart';

// [追加] AI集計 段階2 Step4: AIに渡す集計ファイル「集計_血統」（md）を、過去の全馬の行（aiBuildPastHorseRows）と血統（HorseProfile）から作る。設計書 6章・2-11・14章のとおり (v.2026.12.15+26121504)
// 画面・DB・通信に触れない純粋な関数だけを置く。数え方は過去データの父別・母父別の表（buildPedigreeLiftTable）と同じ。倍率・回収率は出さない。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiPedigreeHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiPedigreeHeading2 = '## 2. 出走馬の一覧';

/// 3章の見出し。
const String aiPedigreeHeading3 = '## 3. 父ごとの成績';

/// 4章の見出し。
const String aiPedigreeHeading4 = '## 4. 母父ごとの成績';

/// 5章の見出し。
const String aiPedigreeHeading5 = '## 5. 父父ごとの成績';

/// 6章の見出し。
const String aiPedigreeHeading6 = '## 6. 過去10回の3着以内の馬の血統';

/// 血統をアプリに取り込んでいない馬の書き方。
const String aiNoPedigreeLabel = '血統未取得';

/// 過去に同じ名前の馬が1頭も出ていないときの書き方。
const String aiNoPastStartLabel = '出走なし';

// ---------------------------------------------------------------------------
// 血統の名前
// ---------------------------------------------------------------------------

/// 数える血統の種類。
enum AiPedigreeLine {
  /// 父。
  father('父'),

  /// 母父。
  damSire('母父'),

  /// 父父。
  fatherFather('父父');

  const AiPedigreeLine(this.label);

  /// 表の名前（父・母父・父父）。
  final String label;
}

/// 血統を取り込んでいる馬か（プロフィールがあり、父の名前が空でない。buildPedigreeLiftTable と同じ）。
bool aiHasPedigree(HorseProfile? profile) =>
    profile != null && profile.fatherName.trim().isNotEmpty;

/// [profile] の [line] の名前（末尾の生産国の括弧を外したもの。pedigreeNameKey）。
/// 血統を取り込んでいない馬、その名前が空の馬は null（数えない）。
String? aiPedigreeNameOf(HorseProfile? profile, AiPedigreeLine line) {
  if (!aiHasPedigree(profile)) return null;
  final raw = switch (line) {
    AiPedigreeLine.father => profile!.fatherName,
    AiPedigreeLine.damSire => profile!.mfName,
    AiPedigreeLine.fatherFather => profile!.ffName,
  };
  final name = pedigreeNameKey(raw);
  return name.isEmpty ? null : name;
}

/// 名前1つの行（過去の出走馬と今回の該当馬）。
class AiPedigreeGroup {
  /// 名前（pedigreeNameKey で外したもの）。
  final String name;

  /// 過去の出走馬の行（延べ。年の新しい順、着順の順）。
  final List<AiPastHorseRow> rows;

  /// 今回の該当馬（「馬番 馬名」。渡した順）。
  final List<String> currentLabels;

  const AiPedigreeGroup({
    required this.name,
    required this.rows,
    required this.currentLabels,
  });

  /// 3着以内の馬の行。
  List<AiPastHorseRow> get top3Rows => [
        for (final r in rows)
          if (r.isTop3) r,
      ];
}

/// [rows]（過去の全馬の行）を [line] の名前ごとに数える。
/// 過去に1頭も出ていない名前は入れない（今回の該当馬だけの名前は行にしない）。
/// 並びは出走頭数の多い順、同じなら3着以内の多い順、同じなら名前の順（buildPedigreeLiftTable と同じ）。
List<AiPedigreeGroup> aiPedigreeGroups({
  required List<AiPastHorseRow> rows,
  required Map<String, HorseProfile> profileByHorseId,
  required Map<String, String> currentHorseLabelById,
  required AiPedigreeLine line,
}) {
  final rowsByName = <String, List<AiPastHorseRow>>{};
  for (final r in rows) {
    final name = aiPedigreeNameOf(_profileOf(profileByHorseId, r.horseId), line);
    if (name == null) continue;
    rowsByName.putIfAbsent(name, () => <AiPastHorseRow>[]).add(r);
  }
  final currentByName = <String, List<String>>{};
  for (final entry in currentHorseLabelById.entries) {
    final name = aiPedigreeNameOf(_profileOf(profileByHorseId, entry.key), line);
    if (name == null || !rowsByName.containsKey(name)) continue;
    currentByName.putIfAbsent(name, () => <String>[]).add(entry.value);
  }
  final groups = [
    for (final e in rowsByName.entries)
      AiPedigreeGroup(
        name: e.key,
        rows: e.value,
        currentLabels: currentByName[e.key] ?? const <String>[],
      ),
  ];
  groups.sort((a, b) {
    final byTotal = b.rows.length.compareTo(a.rows.length);
    if (byTotal != 0) return byTotal;
    final byTop3 = b.top3Rows.length.compareTo(a.top3Rows.length);
    if (byTop3 != 0) return byTop3;
    return a.name.compareTo(b.name);
  });
  return groups;
}

HorseProfile? _profileOf(Map<String, HorseProfile> profileByHorseId, String horseId) =>
    horseId.isEmpty ? null : profileByHorseId[horseId];

// ---------------------------------------------------------------------------
// 書き方
// ---------------------------------------------------------------------------

/// 表のセルに入れる文字（「|」と改行を置き換える）。空は「-」。
String _cell(String v) {
  final s = v.replaceAll('|', '／').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  return s.isEmpty ? '-' : s;
}

/// 日時を「2026-12-15 06:58」の形にする。
String _formatExportedAt(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 年の表記（代替開催の年は「2020（代替開催・京都）」）。
String _yearLabel(AiPastHorseRow r) =>
    r.isAlternateVenue ? '${r.year}（代替開催・${r.venue}）' : '${r.year}';

/// 着順の表記（中止・失格は着順表の表記）。
String _finishLabel(AiPastHorseRow r) => r.finish?.toString() ?? r.finishText;

/// 数の表記。null は「-」。
String _intText(int? v) => v?.toString() ?? '-';

/// 3着以内の馬1頭「2025 1着 スターアニス（人気 2・4角 7・上り順位 2）」。
String _top3HorseText(AiPastHorseRow r) =>
    '${_yearLabel(r)} ${_finishLabel(r)}着 ${r.horseName.trim()}（人気 ${_intText(r.popularity)}・4角 ${_intText(r.corner4)}・上り順位 ${_intText(r.agariRank)}）';

// ---------------------------------------------------------------------------
// md
// ---------------------------------------------------------------------------

/// 集計_血統（md）を作る。
///
/// - [rows] は過去の全馬の行（`aiBuildPastHorseRows` の結果をそのまま。集計_過去の全馬・集計_レースと物差しと同じもの）。
/// - [profileByHorseId] は馬ID → プロフィール（血統）。過去の出走馬と今回の出走馬の両方（過去データの md と同じもの）。
/// - [currentHorseLabelById] は今回の出走馬（取消を除く）の馬ID → 「馬番 馬名」。2章はこの順で出す。
String aiBuildPedigreeMarkdown({
  required String raceId,
  required String raceName,
  required String raceDate,
  required List<AiPastHorseRow> rows,
  required Map<String, HorseProfile> profileByHorseId,
  required Map<String, String> currentHorseLabelById,
  required DateTime exportedAt,
}) {
  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_血統（過去の同じレースの出走馬の血統）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(raceId)}');
  buf.writeln('- 開催日: ${_cell(raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  final groupsByLine = {
    for (final line in AiPedigreeLine.values)
      line: aiPedigreeGroups(
        rows: rows,
        profileByHorseId: profileByHorseId,
        currentHorseLabelById: currentHorseLabelById,
        line: line,
      ),
  };

  _writeDefinitions(buf, rows, profileByHorseId, groupsByLine);
  if (rows.isEmpty) {
    buf.writeln('（過去のレース結果なし）');
    return buf.toString();
  }
  _writeRunners(buf, profileByHorseId, currentHorseLabelById, groupsByLine);
  _writeGroups(buf, aiPedigreeHeading3, AiPedigreeLine.father, groupsByLine[AiPedigreeLine.father]!);
  _writeGroups(buf, aiPedigreeHeading4, AiPedigreeLine.damSire, groupsByLine[AiPedigreeLine.damSire]!);
  _writeGroups(buf, aiPedigreeHeading5, AiPedigreeLine.fatherFather, groupsByLine[AiPedigreeLine.fatherFather]!);
  _writeTop3Pedigrees(buf, rows, profileByHorseId);
  return buf.toString();
}

// ---- 1. この資料の定義 ----

void _writeDefinitions(
  StringBuffer buf,
  List<AiPastHorseRow> rows,
  Map<String, HorseProfile> profileByHorseId,
  Map<AiPedigreeLine, List<AiPedigreeGroup>> groupsByLine,
) {
  buf.writeln(aiPedigreeHeading1);
  final years = <String>[];
  final seenRaceIds = <String>{};
  for (final r in rows) {
    if (seenRaceIds.add(r.raceId)) years.add(_yearLabel(r));
  }
  final noPedigree = [
    for (final r in rows)
      if (!aiHasPedigree(_profileOf(profileByHorseId, r.horseId))) r,
  ];
  int countedOf(AiPedigreeLine line) =>
      groupsByLine[line]!.fold(0, (sum, g) => sum + g.rows.length);
  final counted = rows.length - noPedigree.length;

  buf.writeln('- 対象: 過去の同じレースのうちアプリに結果がある${years.length}年（${years.isEmpty ? 'なし' : years.join('、')}）。');
  buf.writeln('- 過去の出走馬: 延べ${rows.length}頭（取消・除外は数えない。競走中止・失格は着外として数える。降着は確定の着順。同じ馬が複数の年に出ていれば、その数だけ数える）。');
  buf.writeln('- 血統未取得: 延べ${noPedigree.length}頭（アプリに血統を取り込んでいない馬。どの表にも数えない）。');
  final lineCounts = [
    for (final line in AiPedigreeLine.values) '${line.label} 延べ${countedOf(line)}頭',
  ].join(' / ');
  buf.writeln('- 数えた頭数: $lineCounts（血統を取り込んでいる 延べ$counted頭のうち、その名前がある馬）。');
  buf.writeln('- 数え方: 過去データの「父別・母父別の成績」（アプリの過去分析「ローテ・血統」タブの血統の表）と同じ。名前は末尾の生産国の括弧（例「(米)」「(独)」）を外して比べ、表もその名前で出す。');
  buf.writeln('- 父父は、系統の代わりの機械的な束ね（系統〈サンデーサイレンス系など〉には分けていない）。');
  buf.writeln('- 成績の書き方: 勝-2着-3着-着外（3着以内/頭数・3着以内の率%）。「3着以内の年」は3着以内の馬がいた年（西暦の下2桁）。好走＝3着以内。倍率・回収率は出さない。');
  buf.writeln('- 人気は過去の年の人気。4角＝着順表の「通過」の最後の値。上り順位＝その年の数えた馬のうち、上りが読める馬の中の順位（集計_レースと物差しと同じ）。');
  buf.writeln('- 今回の該当馬: 今回の出走馬（取消を除く）のうち同じ名前の馬（馬番 馬名）。「$aiNoPastStartLabel」＝過去に同じ名前の馬が0頭。「$aiNoPedigreeLabel」＝今回の出走馬の血統がアプリに無い。「-」は不明・該当なし。');
  buf.writeln();
}

// ---- 2. 出走馬の一覧 ----

void _writeRunners(
  StringBuffer buf,
  Map<String, HorseProfile> profileByHorseId,
  Map<String, String> currentHorseLabelById,
  Map<AiPedigreeLine, List<AiPedigreeGroup>> groupsByLine,
) {
  buf.writeln(aiPedigreeHeading2);
  buf.writeln();
  if (currentHorseLabelById.isEmpty) {
    buf.writeln('（今回の出走馬なし）');
    buf.writeln();
    return;
  }
  const order = [AiPedigreeLine.father, AiPedigreeLine.fatherFather, AiPedigreeLine.damSire];
  buf.writeln('| 馬 | 父 | 父父 | 母父 | 父の成績 | 父の3着以内の年 | 父父の成績 | 父父の3着以内の年 | 母父の成績 | 母父の3着以内の年 |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|---|');
  for (final entry in currentHorseLabelById.entries) {
    final profile = _profileOf(profileByHorseId, entry.key);
    if (!aiHasPedigree(profile)) {
      buf.writeln('| ${_cell(entry.value)} | $aiNoPedigreeLabel | $aiNoPedigreeLabel | $aiNoPedigreeLabel | - | - | - | - | - | - |');
      continue;
    }
    final names = <String>[];
    final records = <String>[];
    for (final line in order) {
      final name = aiPedigreeNameOf(profile, line);
      names.add(_cell(name ?? ''));
      if (name == null) {
        records.add('- | -');
        continue;
      }
      AiPedigreeGroup? group;
      for (final g in groupsByLine[line]!) {
        if (g.name == name) {
          group = g;
          break;
        }
      }
      if (group == null) {
        records.add('$aiNoPastStartLabel | -');
      } else {
        records.add('${aiRecordText(group.rows)} | ${aiTop3YearsText(group.rows)}');
      }
    }
    buf.writeln('| ${_cell(entry.value)} | ${names.join(' | ')} | ${records.join(' | ')} |');
  }
  buf.writeln();
}

// ---- 3〜5. 父・母父・父父ごとの成績 ----

void _writeGroups(StringBuffer buf, String heading, AiPedigreeLine line, List<AiPedigreeGroup> groups) {
  buf.writeln(heading);
  buf.writeln();
  if (groups.isEmpty) {
    buf.writeln('（数えられる過去の出走馬なし）');
    buf.writeln();
    return;
  }
  buf.writeln('| ${line.label} | 成績 | 3着以内の年 | 3着以内の馬（年・着順・馬名・人気・4角・上り順位） | 今回の該当馬 |');
  buf.writeln('|---|---|---|---|---|');
  for (final g in groups) {
    final top3 = g.top3Rows;
    final top3Text = top3.isEmpty ? '-' : top3.map(_top3HorseText).join(' / ');
    final current = g.currentLabels.isEmpty ? '-' : g.currentLabels.join('、');
    buf.writeln('| ${_cell(g.name)} | ${aiRecordText(g.rows)} | ${aiTop3YearsText(g.rows)} | ${_cell(top3Text)} | ${_cell(current)} |');
  }
  buf.writeln();
}

// ---- 6. 過去10回の3着以内の馬の血統 ----

void _writeTop3Pedigrees(StringBuffer buf, List<AiPastHorseRow> rows, Map<String, HorseProfile> profileByHorseId) {
  buf.writeln(aiPedigreeHeading6);
  buf.writeln();
  final top3 = [
    for (final r in rows)
      if (r.isTop3) r,
  ];
  if (top3.isEmpty) {
    buf.writeln('（3着以内の馬なし）');
    buf.writeln();
    return;
  }
  buf.writeln('| 年 | 着順 | 馬名 | 人気 | 4角 | 上り順位 | 父 | 父父 | 母父 |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|');
  for (final r in top3) {
    final profile = _profileOf(profileByHorseId, r.horseId);
    final pedigree = aiHasPedigree(profile)
        ? [
            for (final line in const [AiPedigreeLine.father, AiPedigreeLine.fatherFather, AiPedigreeLine.damSire])
              _cell(aiPedigreeNameOf(profile, line) ?? ''),
          ].join(' | ')
        : '$aiNoPedigreeLabel | $aiNoPedigreeLabel | $aiNoPedigreeLabel';
    buf.writeln('| ${_cell(_yearLabel(r))} | ${_cell(_finishLabel(r))} | ${_cell(r.horseName)} | ${_intText(r.popularity)} | ${_intText(r.corner4)} | ${_intText(r.agariRank)} | $pedigree |');
  }
  buf.writeln();
}
