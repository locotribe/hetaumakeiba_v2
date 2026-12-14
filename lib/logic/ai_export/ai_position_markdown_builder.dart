// lib/logic/ai_export/ai_position_markdown_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_yardstick_builder.dart';
import 'package:hetaumakeiba_v2/logic/analysis/leg_style_analyzer.dart';

// [追加] AI集計 段階2 Step3: AIに渡す集計ファイル「集計_位置取り」（md）を、1走ずつの事実（aiBuildHorseRunFacts）と過去の全馬の行（aiBuildPastHorseRows）から作る。設計書 4章と 13章のとおり (v.2026.12.15+26121503)
// 画面・DB・通信に触れない純粋な関数だけを置く。着順・着差・タイム指数・スピード指数・評価、今回のオッズ・人気、過去走の人気は出さない（展開指数のテン加速だけは位置の材料として出す。設計書 4章の2）。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiPositionHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiPositionHeading2 = '## 2. 全頭の位置の表';

/// 3章の見出し。
const String aiPositionHeading3 = '## 3. 近5走の通過と上り';

/// 4章の見出し。
const String aiPositionHeading4 = '## 4. 逃げ・先行の候補とハナの走';

/// 5章の見出し。
const String aiPositionHeading5 = '## 5. 今回の騎手が乗ったときの位置';

/// 6章の見出し。
const String aiPositionHeading6 = '## 6. 過去10年の参考';

/// 7章の見出し。
const String aiPositionHeading7 = '## 7. 集計_適性診断の列の意味';

/// 過去の結果が無いときの書き方。
const String aiNoPastDataText = '過去のデータなし（「過去分析」タブで過去のレースを取得すると出る）';

/// 近5走・近10走の数（設計書 2-10）。
const int aiRecentRuns5 = 5;
const int aiRecentRuns10 = 10;

/// 外枠のハナに数える枠（設計書 2-10。6〜8枠）。
const int aiOuterFrameFrom = 6;

/// 15頭以上のハナに数える頭数（設計書 2-10）。
const int aiHanaLargeFieldSize = 15;

/// 脚質の内訳の順（出馬表の脚質詳細と同じ）。
const List<String> aiLegStyleOrder = ['逃げ', '先行', '差し', '追込'];

// ---------------------------------------------------------------------------
// 今回の出走馬
// ---------------------------------------------------------------------------

/// 集計_位置取りの1頭の材料。
class AiPositionRunner {
  /// 集計_適性診断と同じ材料（馬番・馬名・今回の騎手と騎手ID・取消・1走ずつの事実・展開指数）。
  final AiAptitudeRunner base;

  /// 今回の枠（出馬表に枠が無ければ null）。
  final int? frameNumber;

  /// 脚質の内訳（出馬表の脚質詳細と同じ値。PredictionHorseDetail.legStyleProfile。無ければ null）。
  final LegStyleProfile? legStyleProfile;

  const AiPositionRunner({
    required this.base,
    this.frameNumber,
    this.legStyleProfile,
  });
}

// ---------------------------------------------------------------------------
// 位置の材料（設計書 2-10）
// ---------------------------------------------------------------------------

/// [runs]（新しい順）のうち、通過順のある走（最初のコーナーの値がある走）。新しい順のまま。
List<AiHorseRunFact> aiRunsWithPassing(Iterable<AiHorseRunFact> runs) => [
      for (final f in runs)
        if (f.firstCorner != null) f,
    ];

/// 逃げ（最初のコーナー1番手）か。
bool aiIsLeadRun(AiHorseRunFact f) => f.firstCorner == 1;

/// 2番手以内（最初のコーナー2番手以内）か。
bool aiIsTopTwoRun(AiHorseRunFact f) => f.firstCorner != null && f.firstCorner! <= 2;

/// 逃げ・先行の候補か（設計書 2-10）：今回と同じ面で逃げた走が1回以上、または近5走（同じ面で通過順のある走）に2番手以内の走が1回以上。
bool aiIsFrontRunnerCandidate(AiHorseRunFacts facts) {
  final passing = aiRunsWithPassing(facts.sameSurfaceRuns);
  if (passing.any(aiIsLeadRun)) return true;
  return passing.take(aiRecentRuns5).any(aiIsTopTwoRun);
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

/// 符号つきの整数（+3・0・-2）。null は「-」。
String _signedInt(int? v) {
  if (v == null) return '-';
  return v > 0 ? '+$v' : '$v';
}

/// 小数1桁。
String _f1(double v) => v.toStringAsFixed(1);

/// その走のコース（例「阪神芝外1600m」「中京芝1400m」）。競馬場が分からなければ競馬場を書かない。
String _runCourseText(AiHorseRunFact f) {
  final inOut = (f.inOut == '内' || f.inOut == '外') ? f.inOut! : '';
  return '${f.venueName ?? ''}${f.surface ?? ''}$inOut${f.distance ?? '-'}m';
}

/// 頭数と枠（例「18頭・3枠」）。
String _fieldFrameText(AiHorseRunFact f) => '${f.fieldSize ?? '-'}頭・${f.frame ?? '-'}枠';

/// 通過の表記（戦績の通過をそのまま。無ければ「-」）。
String _passingText(AiHorseRunFact f) {
  final p = f.record.cornerPassage.trim();
  return p.isEmpty ? '-' : p;
}

/// 前半3Fの表記（無ければ「-」）。
String _first3fText(AiHorseRunFact f) => f.first3f == null ? '-' : _f1(f.first3f!);

/// 走の並び（古い順）を「→」でつなぐ。値の無い走は「-」。
String _arrowJoin(Iterable<AiHorseRunFact> runsOldestFirst, String Function(AiHorseRunFact f) text) {
  final list = runsOldestFirst.toList();
  if (list.isEmpty) return aiNoDataLabel;
  return list.map(text).join('→');
}

/// 回数/走数（例「1/4」）。
String _countOf(Iterable<AiHorseRunFact> runs, bool Function(AiHorseRunFact f) test) {
  final list = runs.toList();
  return '${list.where(test).length}/${list.length}';
}

/// 1走の表記（近5走の通過と上り）。
/// 「日付 競馬場＋芝ダ＋内外＋距離（頭数・枠） 騎手 通過 上り 上げ下げ 前半3F ペース記号」。
String _runLine(AiHorseRunFact f) {
  final agari = f.agari == null ? '-' : _f1(f.agari!);
  return '${f.record.date.trim()} ${_runCourseText(f)}（${_fieldFrameText(f)}） ${f.jockey.trim()} '
      '通過${_passingText(f)} 上り$agari 上げ下げ${_signedInt(f.cornerMove)} 前半3F${_first3fText(f)} ${f.paceMark ?? '-'}';
}

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 「集計_位置取り」のmdを組み立てる。
/// - [current] は今回のレース（[runners] の事実を作ったときと同じもの）。[raceName] は今回のレース名。
/// - [runners] は今回の出走馬（取消の馬は出さない）。並びは馬番の順（馬番の無い馬は後ろに、渡した順のまま）。
/// - [pastRows] は過去の同じレースの全馬の行（aiBuildPastHorseRows）。無ければ空（目安と6章は「過去のデータなし」）。
/// - [exportedAt] は出力日時。
String aiBuildPositionMarkdown({
  required AiCurrentRace current,
  required String raceName,
  required List<AiPositionRunner> runners,
  required DateTime exportedAt,
  List<AiPastHorseRow> pastRows = const [],
}) {
  final sorted = _sortedRunners(runners);
  final isDirt = current.surface == 'ダ';
  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_位置取り（今回の出走馬の位置の事実）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(current.raceId)}');
  buf.writeln('- 開催日: ${_formatDate(current.raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  _writeDefinitions(buf, current, sorted, pastRows);
  _writePositionTable(buf, current, sorted, pastRows);
  _writeRecentRuns(buf, current, sorted);
  _writeCandidates(buf, sorted);
  _writeCurrentJockey(buf, sorted);
  _writePastReference(buf, pastRows);
  _writeColumnMeanings(buf, isDirt);
  return buf.toString();
}

/// 取消を除き、馬番の順に並べる（馬番の無い馬は後ろに、渡した順のまま）。
List<AiPositionRunner> _sortedRunners(List<AiPositionRunner> runners) {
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

// ---- 1. この資料の定義 ----

void _writeDefinitions(
  StringBuffer buf,
  AiCurrentRace current,
  List<AiPositionRunner> runners,
  List<AiPastHorseRow> pastRows,
) {
  final years = <int>{for (final r in pastRows) r.year};
  buf.writeln(aiPositionHeading1);
  buf.writeln();
  buf.writeln('- 対象: ${_currentCourseText(current)}・${runners.length}頭（取消を除く）');
  buf.writeln('- 着順・着差・タイム指数・スピード指数・評価は入れない（位置の事実だけ。展開指数のテン加速だけは位置の材料として入れる）。今回のオッズ・人気、過去走の人気も出さない。');
  buf.writeln('- 数える走: 今回の出走馬の、今回のレースの日より前に実際に出走した走のうち、今回と同じ面（${current.surface}）で通過順のある走。取消・除外の走は数えない。');
  buf.writeln('- 位置の読み方: 通過（例 `8-7`、`2-2-3-3`）の最初の値＝最初のコーナー、最後の値＝4角、最後から2番目の値＝3角（値が1つだけなら3角は無し）。');
  buf.writeln('- 近5走・近10走: 今回と同じ面で、通過順のある走の新しい順の5走・10走。表の並びは古い順。');
  buf.writeln('- 逃げ＝最初のコーナー1番手。2番手以内＝最初のコーナー2番手以内。回数は「回数/走数」。');
  buf.writeln('- 3→4角の上げ下げ: 3角の順位−4角の順位（プラス＝上げた）。');
  buf.writeln('- 逃げ・先行の候補: 同じ面で逃げた走が1回以上ある馬、または近5走に2番手以内の走が1回以上ある馬。');
  buf.writeln('- ハナの走: 同じ面で最初のコーナー1番手の走。15頭以上・重賞（G1・G2・G3）・外枠（6〜8枠）でのハナを「ハナの回数/該当する走数」で数える。');
  buf.writeln('- 脚質の内訳: 出馬表の脚質詳細と同じ値（アプリの脚質の判定。全部の面の走）。');
  buf.writeln('- このレースの最初のコーナーの目安: 集計_レースと物差しの6章「位置の補正表」と同じ数え方。過去10年のこのレースの出走馬を、前走の距離の組（前走の距離と今回の距離の比較：延長・同距離・短縮）×前走の最初のコーナーの区分（1〜2番手／3〜5番手／6〜9番手／10番手以下）に分けたセルの、今回の最初のコーナーの中央値。今回の出走馬の前走（面を問わない、実際に出走した一番新しい走）の距離と最初のコーナーで当てはめる。表記は「6番手（同距離×1〜2番手・22頭）」。セルが0頭なら「該当なし」。');
  buf.writeln('- 過去10年の参考: ${years.isEmpty ? aiNoPastDataText : '${years.length}年・${pastRows.length}頭'}');
  buf.writeln();
}

// ---- 2. 全頭の位置の表 ----

/// 脚質の内訳（「逃げ 0.0% / 先行 50.0% / 差し 50.0% / 追込 0.0%」。マクリの走があれば「（マクリ n回）」）。
String _legStyleText(LegStyleProfile? p) {
  if (p == null || p.styleDistribution.isEmpty) return aiNoDataLabel;
  final parts = [
    for (final s in aiLegStyleOrder) '$s ${((p.styleDistribution[s] ?? 0.0) * 100).toStringAsFixed(1)}%',
  ];
  final makuri = p.styleRecordCounts['マクリ'];
  final makuriCount = makuri == null ? 0 : makuri.fold<int>(0, (a, b) => a + b);
  return '${parts.join(' / ')}${makuriCount > 0 ? '（マクリ $makuriCount回）' : ''}';
}

/// 前走の距離の組と前走の最初のコーナー（例「延長（芝1400m→芝1600m）・前走6番手（6〜9番手）」）。
String _previousText(AiHorseRunFacts facts) {
  final prev = facts.previousRun;
  if (prev == null) return aiFirstStartLabel;
  final course = '${prev.surface ?? ''}${prev.distance ?? '-'}m→${facts.current.surface}${facts.current.distance}m';
  final group = facts.currentDistanceChange;
  if (group == null) return '組なし（$course）';
  final position = prev.firstCorner == null
      ? '前走の位置なし'
      : '前走${prev.firstCorner}番手（${aiPositionBandOf(prev.firstCorner)}）';
  return '$group（$course）・$position';
}

/// このレースの最初のコーナーの目安（補正表。設計書 4章の2）。
String _correctionText(AiHorseRunFacts facts, List<AiPastHorseRow> pastRows) {
  final prev = facts.previousRun;
  if (prev == null) return aiFirstStartLabel;
  if (pastRows.isEmpty) return '過去のデータなし';
  final group = facts.currentDistanceChange;
  if (group == null) return '組なし';
  final band = aiPositionBandOf(prev.firstCorner);
  if (band == null) return '前走の位置なし';
  final c = aiPositionCorrectionOf(pastRows, distanceGroup: group, prevFirstCornerBand: band);
  if (c == null) return '該当なし（$group×$band）';
  return '${aiYardstickNumText(c.median)}番手（$group×$band・${c.count}頭）';
}

/// 騎手ごとの最初のコーナー（今回の騎手を先頭に、ほかは走数の多い順→新しい走がある順→名前の順。騎手ごとに古い順）。
String _jockeyCornersText(AiAptitudeRunner r, List<AiHorseRunFact> passing) {
  if (passing.isEmpty) return aiNoDataLabel;
  bool rodeByCurrent(AiHorseRunFact f) => aiIsSameJockey(
        currentJockeyId: r.jockeyId,
        currentJockeyName: r.jockey,
        runJockeyId: f.record.jockeyId,
        runJockeyName: f.record.jockey,
      );
  final groups = <String, List<AiHorseRunFact>>{};
  const currentKey = '\u0000今回';
  for (final f in passing) {
    final key = rodeByCurrent(f) ? currentKey : (f.jockeyKey ?? f.jockey.trim());
    groups.putIfAbsent(key, () => []).add(f);
  }
  final keys = groups.keys.toList()
    ..sort((a, b) {
      if (a == currentKey) return -1;
      if (b == currentKey) return 1;
      final c = groups[b]!.length.compareTo(groups[a]!.length);
      if (c != 0) return c;
      final d = groups[b]!.first.date.compareTo(groups[a]!.first.date);
      if (d != 0) return d;
      return a.compareTo(b);
    });
  return [
    for (final k in keys)
      '${groups[k]!.first.jockey.trim()}${k == currentKey ? '（今回）' : ''}: '
          '${groups[k]!.reversed.map((f) => '${f.firstCorner}').join('→')}',
  ].join(' / ');
}

void _writePositionTable(
  StringBuffer buf,
  AiCurrentRace current,
  List<AiPositionRunner> runners,
  List<AiPastHorseRow> pastRows,
) {
  buf.writeln(aiPositionHeading2);
  buf.writeln();
  buf.writeln('今回と同じ面（${current.surface}）で通過順のある走だけ。近5走・近10走は新しい順に数え、並びは古い順。');
  buf.writeln();
  buf.writeln('| 馬 | 今回の枠 | 今回の騎手 | テン加速 | 脚質の内訳 | 同じ面の走数 | 逃げ（全体・近10・近5） | 2番手以内（近10・近5） | 近5走の最初のコーナーの平均 | 4角の位置（近5走） | 3→4角の上げ下げ（近5走） | 前走の距離の組と前走の最初のコーナー | このレースの最初のコーナーの目安（補正表） | 騎手ごとの最初のコーナー |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|');
  for (final p in runners) {
    final r = p.base;
    final same = r.facts.sameSurfaceRuns;
    final passing = aiRunsWithPassing(same);
    final recent10 = passing.take(aiRecentRuns10).toList();
    final recent5 = passing.take(aiRecentRuns5).toList();
    final oldest5 = recent5.reversed.toList();
    final sim = r.simulationParams;
    final mean5 = recent5.isEmpty
        ? aiNoDataLabel
        : '${_f1(recent5.map((f) => f.firstCorner!).fold<int>(0, (a, b) => a + b) / recent5.length)}'
            '${recent5.length < aiRecentRuns5 ? '（${recent5.length}走）' : ''}';
    final cells = [
      _horseLabel(r),
      p.frameNumber == null ? '未定' : '${p.frameNumber}',
      r.jockey.trim(),
      sim == null ? aiNoDataLabel : sim.tenAccelIndex.toStringAsFixed(2),
      _legStyleText(p.legStyleProfile),
      '${same.length}走（通過順あり ${passing.length}走）',
      passing.isEmpty
          ? aiNoDataLabel
          : '${_countOf(passing, aiIsLeadRun)}・${_countOf(recent10, aiIsLeadRun)}・${_countOf(recent5, aiIsLeadRun)}',
      passing.isEmpty ? aiNoDataLabel : '${_countOf(recent10, aiIsTopTwoRun)}・${_countOf(recent5, aiIsTopTwoRun)}',
      mean5,
      _arrowJoin(oldest5, (f) => f.corner4 == null ? '-' : '${f.corner4}'),
      _arrowJoin(oldest5, (f) => _signedInt(f.cornerMove)),
      _previousText(r.facts),
      _correctionText(r.facts, pastRows),
      _jockeyCornersText(r, passing),
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();

  final others = [
    for (final p in runners)
      if (p.base.facts.otherSurfaceRuns.isNotEmpty) p,
  ];
  if (others.isNotEmpty) {
    final otherSurface = current.surface == '芝' ? 'ダ' : '芝';
    buf.writeln('### もう一方の面（$otherSurface）の走');
    buf.writeln();
    buf.writeln('| 馬 | $otherSurfaceの走数 | 最初のコーナー（近5走） | 4角の位置（近5走） |');
    buf.writeln('|---|---|---|---|');
    for (final p in others) {
      final runs = p.base.facts.otherSurfaceRuns;
      final passing = aiRunsWithPassing(runs);
      final oldest5 = passing.take(aiRecentRuns5).toList().reversed.toList();
      final cells = [
        _horseLabel(p.base),
        '${runs.length}走（通過順あり ${passing.length}走）',
        _arrowJoin(oldest5, (f) => '${f.firstCorner}'),
        _arrowJoin(oldest5, (f) => f.corner4 == null ? '-' : '${f.corner4}'),
      ];
      buf.writeln('| ${cells.map(_cell).join(' | ')} |');
    }
    buf.writeln();
  }
}

// ---- 3. 近5走の通過と上り ----

void _writeRecentRuns(StringBuffer buf, AiCurrentRace current, List<AiPositionRunner> runners) {
  buf.writeln(aiPositionHeading3);
  buf.writeln();
  buf.writeln('今回と同じ面で通過順のある走の新しい5走を古い順に並べる。各走は「日付 競馬場＋芝ダ＋内外＋距離（頭数・枠） 騎手 通過 上り 上げ下げ 前半3F ペース記号」（値の無いところは「-」）。');
  buf.writeln();
  buf.writeln('| 馬 | 近5走（古い順） |');
  buf.writeln('|---|---|');
  for (final p in runners) {
    final passing = aiRunsWithPassing(p.base.facts.sameSurfaceRuns);
    final oldest5 = passing.take(aiRecentRuns5).toList().reversed;
    final text = oldest5.isEmpty ? aiNoDataLabel : oldest5.map((f) => _cell(_runLine(f))).join('<br>');
    buf.writeln('| ${_cell(_horseLabel(p.base))} | $text |');
  }
  buf.writeln();

  final others = [
    for (final p in runners)
      if (p.base.facts.otherSurfaceRuns.isNotEmpty) p,
  ];
  if (others.isNotEmpty) {
    final otherSurface = current.surface == '芝' ? 'ダ' : '芝';
    buf.writeln('### もう一方の面（$otherSurface）の走');
    buf.writeln();
    buf.writeln('| 馬 | 近5走（古い順） |');
    buf.writeln('|---|---|');
    for (final p in others) {
      final passing = aiRunsWithPassing(p.base.facts.otherSurfaceRuns);
      final oldest5 = passing.take(aiRecentRuns5).toList().reversed;
      final text = oldest5.isEmpty ? '通過順のある走なし' : oldest5.map((f) => _cell(_runLine(f))).join('<br>');
      buf.writeln('| ${_cell(_horseLabel(p.base))} | $text |');
    }
    buf.writeln();
  }
}

// ---- 4. 逃げ・先行の候補とハナの走 ----

/// ハナの走の例（「日付 コース・枠/頭数・前半3F」）。
String _hanaExample(AiHorseRunFact f) =>
    '${f.record.date.trim()} ${_runCourseText(f)}・${f.frame ?? '-'}枠/${f.fieldSize ?? '-'}頭・前半3F${_first3fText(f)}';

void _writeCandidates(StringBuffer buf, List<AiPositionRunner> runners) {
  buf.writeln(aiPositionHeading4);
  buf.writeln();
  final candidates = [
    for (final p in runners)
      if (aiIsFrontRunnerCandidate(p.base.facts)) p,
  ];
  if (candidates.isEmpty) {
    buf.writeln('該当なし（同じ面で逃げた走も、近5走で2番手以内の走も無い）');
    buf.writeln();
    return;
  }
  buf.writeln('逃げ・先行の候補だけ。回数は「ハナの回数/該当する走数」（同じ面で通過順のある走）。');
  buf.writeln();
  buf.writeln('| 馬 | ハナの回数/同じ面の走数 | 15頭以上でのハナ | 重賞でのハナ | 外枠（6〜8枠）でのハナ | ハナの走の前半3F（新しい順） | 直近のハナの例 | 直近の2番手以下の例 |');
  buf.writeln('|---|---|---|---|---|---|---|---|');
  for (final p in candidates) {
    final passing = aiRunsWithPassing(p.base.facts.sameSurfaceRuns);
    final hana = passing.where(aiIsLeadRun).toList();
    final large = passing.where((f) => f.fieldSize != null && f.fieldSize! >= aiHanaLargeFieldSize);
    final graded = passing.where((f) => f.isGraded);
    final outer = passing.where((f) => f.frame != null && f.frame! >= aiOuterFrameFrom);
    final notLead = passing.where((f) => !aiIsLeadRun(f));
    final cells = [
      _horseLabel(p.base),
      _countOf(passing, aiIsLeadRun),
      _countOf(large, aiIsLeadRun),
      _countOf(graded, aiIsLeadRun),
      _countOf(outer, aiIsLeadRun),
      hana.isEmpty ? 'なし' : hana.map(_first3fText).join('・'),
      hana.isEmpty ? 'なし' : _hanaExample(hana.first),
      notLead.isEmpty ? 'なし' : '${_hanaExample(notLead.first)}・最初のコーナー${notLead.first.firstCorner}番手',
    ];
    buf.writeln('| ${cells.map(_cell).join(' | ')} |');
  }
  buf.writeln();
}

// ---- 5. 今回の騎手が乗ったときの位置 ----

void _writeCurrentJockey(StringBuffer buf, List<AiPositionRunner> runners) {
  buf.writeln(aiPositionHeading5);
  buf.writeln();
  buf.writeln('今回の騎手がこの馬に乗った走（面を問わない）の通過順を古い順に並べる（「日付 コース（頭数・枠） 通過」。通過順の無い走は「-」）。乗った走が無ければ「初騎乗」。騎手の照合は集計_適性診断の「今回の騎手」と同じ（騎手ID、無ければ名前の頭）。');
  buf.writeln();
  buf.writeln('| 馬 | 今回の騎手 | その騎手で乗った走の通過順（古い順） |');
  buf.writeln('|---|---|---|');
  for (final p in runners) {
    final r = p.base;
    final String text;
    if (r.facts.runs.isEmpty) {
      text = aiFirstStartLabel;
    } else {
      final rode = [
        for (final f in r.facts.runs)
          if (aiIsSameJockey(
            currentJockeyId: r.jockeyId,
            currentJockeyName: r.jockey,
            runJockeyId: f.record.jockeyId,
            runJockeyName: f.record.jockey,
          ))
            f,
      ].reversed.toList();
      text = rode.isEmpty
          ? '初騎乗'
          : rode
              .map((f) => '${f.record.date.trim()} ${_runCourseText(f)}（${_fieldFrameText(f)}） ${_passingText(f)}')
              .join(' / ');
    }
    buf.writeln('| ${_cell(_horseLabel(r))} | ${_cell(r.jockey.trim())} | ${_cell(text)} |');
  }
  buf.writeln();
}

// ---- 6. 過去10年の参考 ----

void _writePastReference(StringBuffer buf, List<AiPastHorseRow> rows) {
  buf.writeln(aiPositionHeading6);
  buf.writeln();
  if (rows.isEmpty) {
    buf.writeln(aiNoPastDataText);
    buf.writeln();
    return;
  }
  final years = <int>{for (final r in rows) r.year};
  buf.writeln('過去10年のこのレースの出走馬（${years.length}年・${rows.length}頭。取消・除外を除く）。集計_レースと物差しの6章と同じ数え方（着順は入れない）。');
  buf.writeln();

  // 6-1 前走で逃げた馬・2番手以内だった馬の、今回の最初のコーナー・4角
  final prevRows = <(String, List<AiPastHorseRow>)>[
    ('前走で逃げた馬（前走の最初のコーナー1番手）', [
      for (final r in rows)
        if (r.prevFirstCorner == 1) r,
    ]),
    ('前走2番手以内だった馬', [
      for (final r in rows)
        if (r.prevFirstCorner != null && r.prevFirstCorner! <= 2) r,
    ]),
  ];
  String median(Iterable<int> values) {
    final m = aiYardstickMedian(values);
    return m == null ? '-' : '${aiYardstickNumText(m)}番手';
  }

  buf.writeln('### 前走で逃げた馬・2番手以内だった馬の、今回の最初のコーナー（頭数）');
  buf.writeln();
  buf.writeln('| 前走 | ${aiPositionBands.map((b) => '今回$b').join(' | ')} | 今回の値なし | 計 | 中央値 |');
  buf.writeln('|---|${'---|' * (aiPositionBands.length + 3)}');
  for (final (label, rs) in prevRows) {
    final counts = [for (final b in aiPositionBands) rs.where((r) => r.firstCornerBand == b).length];
    buf.writeln('| $label | ${counts.join(' | ')} | ${rs.where((r) => r.firstCornerBand == null).length} | ${rs.length} | '
        '${median([for (final r in rs) if (r.firstCorner != null) r.firstCorner!])} |');
  }
  buf.writeln();
  buf.writeln('### 同じ馬の、今回の4角（頭数）');
  buf.writeln();
  buf.writeln('| 前走 | ${aiCorner4Bands.map((b) => '4角$b').join(' | ')} | 今回の値なし | 計 | 中央値 |');
  buf.writeln('|---|${'---|' * (aiCorner4Bands.length + 3)}');
  for (final (label, rs) in prevRows) {
    final counts = [for (final b in aiCorner4Bands) rs.where((r) => r.corner4Band == b).length];
    buf.writeln('| $label | ${counts.join(' | ')} | ${rs.where((r) => r.corner4Band == null).length} | ${rs.length} | '
        '${median([for (final r in rs) if (r.corner4 != null) r.corner4!])} |');
  }
  buf.writeln();

  // 6-2 前走の距離の組ごとの中央値
  buf.writeln('### 前走の距離の組ごとの中央値');
  buf.writeln();
  buf.writeln('前走で逃げた馬・2番手以内だった馬の、今回の最初のコーナーと4角の中央値（頭数）。');
  buf.writeln();
  buf.writeln('| 前走の距離の組 | 前走で逃げた馬の今回の最初のコーナー | 同じ馬の今回の4角 | 前走2番手以内だった馬の今回の最初のコーナー | 同じ馬の今回の4角 |');
  buf.writeln('|---|---|---|---|---|');
  String medianWithCount(Iterable<int> values) {
    final list = values.toList();
    if (list.isEmpty) return '該当なし';
    return '${median(list)}（${list.length}頭）';
  }

  for (final group in aiDistanceGroups) {
    final cells = <String>[];
    for (final (_, rs) in prevRows) {
      final inGroup = [
        for (final r in rs)
          if (r.distanceGroup == group) r,
      ];
      cells.add(medianWithCount([for (final r in inGroup) if (r.firstCorner != null) r.firstCorner!]));
      cells.add(medianWithCount([for (final r in inGroup) if (r.corner4 != null) r.corner4!]));
    }
    buf.writeln('| $group | ${cells.join(' | ')} |');
  }
  buf.writeln();

  // 6-3 位置の補正表
  buf.writeln('### 位置の補正表');
  buf.writeln();
  buf.writeln('行＝前走の最初のコーナーの区分、列＝距離の組。セルは今回の最初のコーナーの中央値（25〜75%の範囲・頭数）。2章の目安はこの表から引く。');
  buf.writeln();
  buf.writeln('| 前走の最初のコーナー | ${aiDistanceGroups.join(' | ')} |');
  buf.writeln('|---|${'---|' * aiDistanceGroups.length}');
  for (final band in aiPositionBands) {
    final cells = [
      for (final group in aiDistanceGroups)
        () {
          final c = aiPositionCorrectionOf(rows, distanceGroup: group, prevFirstCornerBand: band);
          if (c == null) return '該当なし';
          return '${aiYardstickNumText(c.median)}（${aiYardstickNumText(c.q25)}〜${aiYardstickNumText(c.q75)}・${c.count}頭）';
        }(),
    ];
    buf.writeln('| $band | ${cells.join(' | ')} |');
  }
  buf.writeln();
}

// ---- 7. 集計_適性診断の列の意味 ----

void _writeColumnMeanings(StringBuffer buf, bool isDirt) {
  buf.writeln(aiPositionHeading7);
  buf.writeln();
  buf.writeln('同じ「全データを共有」で渡す集計_適性診断（CSV。1行＝今回の出走馬1頭）の列ごとの意味と区分。列の名前の「（…）」は、レースごとに中身が変わる部分。');
  buf.writeln();
  buf.writeln('| 列 | 意味 |');
  buf.writeln('|---|---|');
  for (final m in aiAptitudeColumnMeanings(isDirt: isDirt)) {
    buf.writeln('| ${_cell(m.column)} | ${_cell(m.meaning)} |');
  }
  buf.writeln();
}
