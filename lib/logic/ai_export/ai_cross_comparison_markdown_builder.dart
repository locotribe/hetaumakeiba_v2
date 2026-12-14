// lib/logic/ai_export/ai_cross_comparison_markdown_builder.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart' show aiVenueNameOfRaceId;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart' show AiAptitudeRunner;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_head_to_head.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_index_spread.dart';

// [追加] AI集計 段階3 Step3: AIに渡す集計ファイル「集計_横比較と指数」（md）を、横比較（aiBuildHeadToHead）と指数の横並び・大敗した走（aiBuildIndexSpread）から作る。設計書 3章と 13章のとおり (v.2026.12.15+26121508)
// 画面・DB・通信に触れない純粋な関数だけを置く。AIへの依頼文・評価は入れない。今回のオッズ・人気、過去走の人気は出さない。

// ---------------------------------------------------------------------------
// 見出し（テンプレートが見出しで参照するため固定）
// ---------------------------------------------------------------------------

/// 1章の見出し。
const String aiCrossHeading1 = '## 1. この資料の定義';

/// 2章の見出し。
const String aiCrossHeading2 = '## 2. 共通レースの一覧';

/// 3章の見出し。
const String aiCrossHeading3 = '## 3. レースごとの表';

/// 4章の見出し。
const String aiCrossHeading4 = '## 4. ほぼ同じ能力の組';

/// 5章の見出し。
const String aiCrossHeading5 = '## 5. つなぐ比較';

/// 6章の見出し。
const String aiCrossHeading6 = '## 6. 馬ごとの見え方';

/// 7章の見出し。
const String aiCrossHeading7 = '## 7. 横比較に入らない馬';

/// 8章の見出し。
const String aiCrossHeading8 = '## 8. 指数の横並びと偏差';

/// 9章の見出し。
const String aiCrossHeading9 = '## 9. 大敗した走の条件の一覧';

/// 当てはまるものが無いときの書き方。
const String aiCrossNoneLabel = 'なし';

/// ほぼ同じ能力の組が無いときの書き方。
const String aiCrossNoPairLabel = '該当なし';

/// 2頭の差が読めないときの書き方。
const String aiCrossNoMarginLabel = '差なし';

/// タイム指数の差が出せないときの書き方。
const String aiCrossNoIndexLabel = '指数なし';

/// 間に入る馬が2頭以上離れているときの書き方。
const String aiCrossFarApartLabel = '間に2頭以上';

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

/// 日付を「26/10/24」の形にする。
String _shortDate(DateTime d) =>
    '${(d.year % 100).toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

/// 小数1桁（null は「-」）。
String _f1(double? v) => v == null ? '-' : v.toStringAsFixed(1);

/// 小数 [decimals] 桁（null は「-」）。
String _fixed(double? v, int decimals) => v == null ? '-' : v.toStringAsFixed(decimals);

/// 符号つきの整数（+3・0・-2）。null は「-」。
String _signedInt(int? v) {
  if (v == null) return '-';
  return v > 0 ? '+$v' : '$v';
}

/// 10倍した整数を符号つきの小数1桁で書く（+0.2・0.0・-0.4）。null は「-」。
String _signedTenths(int? t) {
  if (t == null) return '-';
  final s = (t.abs() / 10).toStringAsFixed(1);
  if (t > 0) return '+$s';
  if (t < 0) return '-$s';
  return s;
}

/// 「馬番 馬名」。
String _label(AiAptitudeRunner r) => _cell(aiRunnerLabelOf(r));

/// 戦績の表記（空なら「-」）。
String _text(String v) => _cell(v);

/// その走の着順（数字。競走中止・失格は戦績の表記のまま）。
String _finishText(AiHorseRunFact f) => f.finish == null ? _text(f.record.rank) : '${f.finish}';

/// その走の着順と勝ち馬との差（「3着（差0.4）」）。
String _finishMarginText(AiHorseRunFact f) {
  final finish = f.finish == null ? _text(f.record.rank) : '${f.finish}着';
  return '$finish（差${_f1(f.marginToWinner)}）';
}

/// その走のコース（例「東京芝1600m」「京都芝外1400m」）。競馬場が分からなければ競馬場を書かない。
String _runCourseText({String? venueName, String? surface, String? inOut, int? distance}) {
  final io = (inOut == '内' || inOut == '外') ? inOut! : '';
  return '${venueName ?? ''}${surface ?? ''}$io${distance ?? '-'}m';
}

/// その日の馬場の値（芝＝クッション値、ダ＝含水率〈ゴール前〉）。無ければ「-」。
String _trackValueText(String? surface, double? cushion, double? moisture) {
  if (surface == '芝') return 'クッション値 ${_f1(cushion)}';
  if (surface == 'ダ') return '含水率 ${moisture == null ? '-' : '${_f1(moisture)}%'}';
  return '-';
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

/// レースの名前（「2026/10/24 アルテミスS(GIII)」）。
String _raceTitle(AiCommonRace race) =>
    '${_text(race.record.date)} ${_text(race.record.raceName)}';

/// レースのコース（先頭の馬から順に見て最初に値のある事実）。
String _raceCourse(AiCommonRace race) => _runCourseText(
      venueName: race.firstValue((f) => f.venueName),
      surface: race.surface,
      inOut: race.firstValue((f) => f.inOut),
      distance: race.firstValue((f) => f.distance),
    );

/// レースの短い名前（「26/10/24 アルテミスS(GIII)」。今回と面が違えば「・芝」「・ダ」を添える）。
String _raceShort(AiCommonRace race, AiCurrentRace current) {
  final surface = race.surface;
  final face = (surface != null && surface != current.surface) ? '・$surface' : '';
  return '${_shortDate(race.date)} ${_text(race.record.raceName)}$face';
}

/// 2頭の差（「+0.2」。読めなければ「差なし」）。
String _diffText(AiPairMargin p) {
  final d = p.diffTenths;
  return d == null ? aiCrossNoMarginLabel : _signedTenths(d);
}

/// タイム指数の差（「指数+3」。出せなければ「指数なし」）。
String _indexDiffText(AiPairMargin p) {
  final d = p.indexDiff;
  return d == null ? aiCrossNoIndexLabel : '指数${_signedInt(d)}';
}

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 「集計_横比較と指数」のmdを組み立てる。
/// - [current] は今回のレース（[runners] の事実を作ったときと同じもの）。[raceName] は今回のレース名。
/// - [runners] は今回の出走馬（集計_適性診断と同じもの。取消の馬は出さない）。並びは馬番の順（馬番の無い馬は後ろに、渡した順のまま）。
/// - [exportedAt] は出力日時。
String aiBuildCrossComparisonMarkdown({
  required AiCurrentRace current,
  required String raceName,
  required List<AiAptitudeRunner> runners,
  required DateTime exportedAt,
}) {
  final h2h = aiBuildHeadToHead(current: current, runners: runners);
  final spread = aiBuildIndexSpread(current: current, runners: runners);
  final buf = StringBuffer();
  buf.writeln('# ${_cell(raceName)} 集計_横比較と指数（出走馬どうしの横比較と指数の横並び）');
  buf.writeln();
  buf.writeln('- raceId: ${_cell(current.raceId)}');
  buf.writeln('- 開催日: ${_formatDate(current.raceDate)}');
  buf.writeln('- 出力日時: ${_formatExportedAt(exportedAt)}');
  buf.writeln();

  _writeDefinitions(buf, current, h2h);
  _writeRaceList(buf, h2h);
  _writeRaceTables(buf, h2h);
  _writeNearEqualPairs(buf, h2h);
  _writeLinkedComparisons(buf, h2h);
  _writeViews(buf, current, h2h);
  _writeNoComparison(buf, current, h2h);
  _writeIndexSpread(buf, spread);
  _writeBigLoss(buf, spread);
  return buf.toString();
}

// ---- 1. この資料の定義 ----

void _writeDefinitions(StringBuffer buf, AiCurrentRace current, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading1);
  buf.writeln();
  buf.writeln('- 対象: ${_formatDate(current.raceDate)} ${_currentCourseText(current)}・${h2h.runners.length}頭（取消を除く）');
  buf.writeln('- 今回のオッズ・人気、過去走の人気は出さない。着順・着差・指数は事実として出す。印・目安・「今回と違う条件」は機械的な目安で、どう読むか（際立つか、評価を下げないか）は決めていない。');
  buf.writeln('- 数える走: 今回の出走馬の、今回のレースの日より前に実際に出走した走（面を問わない。障害の走は入れない）。取消・除外の走は入れない。競走中止・失格は着外として表に出すが、勝ち馬との差が無いので差の計算には使わない。');
  buf.writeln('- 同じレース: 「日付＋開催の表記（例 4東京8）＋レース名＋距離の表記」が同じ走。共通レース＝今回の出走馬が2頭以上出た同じレース。');
  buf.writeln('- 表にするレース: 今回の日から$aiHeadToHeadTableDays日（2年）以内の共通レース。3〜7章はこのレースだけで作る。それより前の共通レースは2章の一覧だけに出す。');
  buf.writeln('- 勝ち馬との差: 1着は0.0、ほかは着差（秒）。');
  buf.writeln('- 2頭の差: 相手の勝ち馬との差−自分の勝ち馬との差（秒。＋＝自分が前、−＝相手が前）。どちらかの差が無ければ「$aiCrossNoMarginLabel」。');
  buf.writeln('- タイム指数の差: 自分のタイム指数−相手のタイム指数（どちらかが無ければ「$aiCrossNoIndexLabel」）。');
  buf.writeln('- ほぼ同じ能力の組（目安）: 同じ表にするレースで、2頭の差が0.$aiNearEqualTenths秒以内の2頭。着順の前の馬を先に書き、2頭の差は前の馬から見た値。同じ2頭が複数のレースで当てはまれば、レースごとに1行。');
  buf.writeln('- グループ: 表にするレースで一緒に走った出走馬どうしを結んだ集まり（2頭以上）。');
  buf.writeln('- つなぐ比較: 同じグループで直接一緒に走っていない2頭（A・B）について、A とも B とも表にするレースで直接走った出走馬（間に入る馬 C）ごとに「A→C の差＋C→B の差」を出す（＋＝A が前）。A→C・C→B は、それぞれ一番新しい差の読めるレース。差の読めるレースが無い向きは「無し」。C が1頭もいない2頭は「$aiCrossFarApartLabel」。出走していない馬を通した比較はしない。');
  buf.writeln('- 馬ごとの見え方: 表にするレースで一緒に走った相手ごとに「2頭の差・タイム指数の差（日付 レース名）」を新しい順に並べる。今回と面が違うレースには「・芝」「・ダ」を添える。');
  buf.writeln('- 横比較に入らない馬: 表にするレースが1つも無い馬。');
  buf.writeln('- 指数: スピード指数（ベスト・近走平均・トレンド・信頼度・走数）、展開指数（テン加速・末脚・スタミナ・脚質）、タイム指数（今回と同じ面の走の最高と、値のある新しい3走の平均。3走に足りなければ順位のあとに「n走」を添える）。スピード指数が無い馬、または計算に使った走数が0の馬は「$aiNoDataLabel」。');
  buf.writeln('- 順位: 値の大きい順（書いた桁で同じ値は同じ順位）。偏差値: 50＋10×(値−平均)÷標準偏差（母標準偏差。値の無い馬は平均・標準偏差に入れない）。値のある馬が$aiIndexMinRunners頭未満、または値が全部同じなら偏差値を出さない。');
  buf.writeln('- 目安の印: 偏差値${aiIndexHighDeviationTenths ~/ 10}以上は「$aiIndexHighLabel」、${aiIndexLowDeviationTenths ~/ 10}以下は「$aiIndexLowLabel」。');
  buf.writeln('- 注記: スピード指数の信頼度が0.6未満、または走数が$aiLowConfidenceMaxRuns以下なら「スピード指数：$aiLowConfidenceLabel」。スピード指数・展開指数が無ければ「$aiNoDataLabel」。');
  buf.writeln('- 大敗: 6着以下、または勝ち馬と1.0秒以上（競走中止・失格は入れない）。9章は今回の日から$aiBigLossDays日以内の大敗した走を、面を問わず全部出す。');
  buf.writeln('- 今回と違う条件（目安。当てはまるものを「・」でつなぐ）: 面が違う／距離が今回と${aiBigLossDistanceWidth}m以上違う／地方・外国／斤量が今回より${aiBigLossWeightTenths ~/ 10}kg以上重い／回りが違う／小回り・大回りが違う／芝の種類が違う（芝の走だけ）／稍重以上。回り・小回り大回り・芝の種類は、どちらかが分からなければ判定しない。当てはまらなければ「$aiNoDifferenceLabel」。');
  buf.writeln();
  buf.writeln('列の意味:');
  buf.writeln();
  buf.writeln('- 3章の表: 着順／馬番＋馬名（今回の馬番）／当時の枠-馬番／騎手（当時）／タイム／勝ち馬との差／通過（戦績の通過のまま）／上り／タイム指数。並びは着順の順（競走中止・失格は後ろ）。');
  buf.writeln('- 3章の条件の行: コース（競馬場＋面＋内外＋距離）・馬場状態・クッション値（芝）または含水率（ダ、ゴール前）・前半3F・後半3F・ペース記号・馬場指数・頭数。値の無いものは「-」。');
  buf.writeln('- 8章の値の表: 値（順位）。タイム指数の近3走平均が3走に足りなければ「値（順位・n走）」。偏差値は別の表で、出さないときは「-」。');
  buf.writeln('- 9章の表: 日付／レース／コース（競馬場＋面＋内外＋距離・回り・小回り/大回り・直線・坂・芝の種類）／着順（勝ち馬との差）／今回との距離の差／馬場（馬場状態・クッション値または含水率）／ペース（前半3F・ペース記号）／主催・格／斤量（今回との差）／間隔（中○週。中10週以上は「休み明け」）／頭数・枠・通過（最初のコーナー→4角）／今回と違う条件。');
  buf.writeln();
}

// ---- 2. 共通レースの一覧 ----

void _writeRaceList(StringBuffer buf, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading2);
  buf.writeln();
  buf.writeln('### 表にするレース（今回の日から2年以内・${h2h.tableRaces.length}レース）');
  buf.writeln();
  if (h2h.tableRaces.isEmpty) {
    buf.writeln('- $aiCrossNoneLabel');
  } else {
    for (final race in h2h.tableRaces) {
      buf.writeln('- ${_raceTitle(race)} ${_raceCourse(race)}（出走馬${race.runnerCount}頭）');
    }
  }
  buf.writeln();
  buf.writeln('### それより前の共通レース（${h2h.olderRaces.length}レース。一覧だけ）');
  buf.writeln();
  if (h2h.olderRaces.isEmpty) {
    buf.writeln('- $aiCrossNoneLabel');
  } else {
    for (final race in h2h.olderRaces) {
      final entries = [
        for (final e in race.entries) '${_label(e.runner)} ${_finishMarginText(e.fact)}',
      ].join('／');
      buf.writeln('- ${_raceTitle(race)} ${_raceCourse(race)}: $entries');
    }
  }
  buf.writeln();
}

// ---- 3. レースごとの表 ----

void _writeRaceTables(StringBuffer buf, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading3);
  buf.writeln();
  if (h2h.tableRaces.isEmpty) {
    buf.writeln('- $aiCrossNoneLabel');
    buf.writeln();
    return;
  }
  for (final race in h2h.tableRaces) {
    final surface = race.surface;
    final going = race.firstValue((f) => f.going);
    final cushion = race.firstValue((f) => f.cushion);
    final moisture = race.firstValue((f) => f.moistureGoal);
    final first3f = race.firstValue((f) => f.first3f);
    final last3f = race.firstValue((f) => f.last3f);
    final paceMark = race.firstValue((f) => f.paceMark);
    final trackIndex = race.firstValue((f) => f.trackIndex);
    final fieldSize = race.firstValue((f) => f.fieldSize);
    buf.writeln('### ${_raceTitle(race)}');
    buf.writeln();
    buf.writeln('- ${_raceCourse(race)}・馬場 ${going ?? '-'}・${_trackValueText(surface, cushion, moisture)}'
        '・前半3F ${_f1(first3f)}・後半3F ${_f1(last3f)}・ペース ${paceMark ?? '-'}'
        '・馬場指数 ${_signedInt(trackIndex)}・${fieldSize ?? '-'}頭');
    buf.writeln();
    buf.writeln('| 着順 | 馬番＋馬名 | 当時の枠-馬番 | 騎手（当時） | タイム | 勝ち馬との差 | 通過 | 上り | タイム指数 |');
    buf.writeln('|---|---|---|---|---|---|---|---|---|');
    for (final e in race.entries) {
      final f = e.fact;
      buf.writeln('| ${_finishText(f)} | ${_label(e.runner)} | ${f.frame ?? '-'}-${f.horseNumber ?? '-'} '
          '| ${_text(f.jockey)} | ${_text(f.record.time)} | ${_f1(f.marginToWinner)} '
          '| ${_text(f.record.cornerPassage)} | ${_f1(f.agari)} | ${f.timeIndex ?? '-'} |');
    }
    buf.writeln();
  }
}

// ---- 4. ほぼ同じ能力の組 ----

void _writeNearEqualPairs(StringBuffer buf, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading4);
  buf.writeln();
  if (h2h.nearEqualPairs.isEmpty) {
    buf.writeln('- $aiCrossNoPairLabel');
    buf.writeln();
    return;
  }
  buf.writeln('| 組 | レース | 着順 | 2頭の差 | タイム指数（差） | ペース・馬場 | 通過 | 上り |');
  buf.writeln('|---|---|---|---|---|---|---|---|');
  for (final p in h2h.nearEqualPairs) {
    final race = p.race;
    final s = p.self.fact;
    final o = p.other.fact;
    final index = (s.timeIndex == null && o.timeIndex == null)
        ? aiCrossNoIndexLabel
        : '${s.timeIndex ?? '-'}・${o.timeIndex ?? '-'}（${p.indexDiff == null ? aiCrossNoIndexLabel : _signedInt(p.indexDiff)}）';
    final pace = '${race.firstValue((f) => f.paceMark) ?? '-'}（前半3F ${_f1(race.firstValue((f) => f.first3f))}）'
        '・${race.firstValue((f) => f.going) ?? '-'}';
    buf.writeln('| ${_label(p.self.runner)}・${_label(p.other.runner)} '
        '| ${_raceTitle(race)}（${_raceCourse(race)}） '
        '| ${_finishText(s)}・${_finishText(o)} '
        '| ${_diffText(p)} '
        '| $index '
        '| $pace '
        '| ${_text(s.record.cornerPassage)}・${_text(o.record.cornerPassage)} '
        '| ${_f1(s.agari)}・${_f1(o.agari)} |');
  }
  buf.writeln();
}

// ---- 5. つなぐ比較 ----

/// 1つの向きの差（「+0.2（26/10/24 アルテミスS(GIII)）」。無ければ「無し」）。
String _linkText(AiPairMargin? p, AiCurrentRace current) =>
    p == null ? '無し' : '${_diffText(p)}（${_raceShort(p.race, current)}）';

void _writeLinkedComparisons(StringBuffer buf, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading5);
  buf.writeln();
  if (h2h.groups.isEmpty) {
    buf.writeln('- $aiCrossNoneLabel（表にするレースで一緒に走った出走馬がいない）');
    buf.writeln();
    return;
  }
  if (h2h.groups.length >= 2) {
    buf.writeln('- グループが${h2h.groups.length}つある。グループどうしをつなぐレースは無い（グループの違う2頭は比べられない）。');
    buf.writeln();
  }
  final current = h2h.current;
  for (var i = 0; i < h2h.groups.length; i++) {
    final g = h2h.groups[i];
    buf.writeln('### グループ${i + 1}（${g.runners.length}頭）');
    buf.writeln();
    buf.writeln('- 馬: ${g.runners.map(_label).join('・')}');
    buf.writeln('- グループの中の表にするレース: ${g.races.length}レース');
    if (g.linkedComparisons.isEmpty) {
      buf.writeln('- 直接一緒に走っていない2頭: $aiCrossNoneLabel');
      buf.writeln();
      continue;
    }
    final far = g.linkedComparisons.where((c) => c.isFarApart).length;
    buf.writeln('- 直接一緒に走っていない2頭: ${g.linkedComparisons.length}組（うち「$aiCrossFarApartLabel」$far組）');
    buf.writeln();
    buf.writeln('| A・B | 間に入る馬 | A→間に入る馬 | 間に入る馬→B | 合計 |');
    buf.writeln('|---|---|---|---|---|');
    for (final c in g.linkedComparisons) {
      final pair = '${_label(c.a)}・${_label(c.b)}（間に入る馬${c.viaCount}頭）';
      if (c.isFarApart) {
        buf.writeln('| ${_label(c.a)}・${_label(c.b)} | $aiCrossFarApartLabel | - | - | - |');
        continue;
      }
      for (final v in c.vias) {
        buf.writeln('| $pair | ${_label(v.via)} | ${_linkText(v.aToVia, current)} '
            '| ${_linkText(v.viaToB, current)} | ${_signedTenths(v.sumTenths)} |');
      }
    }
    buf.writeln();
  }
}

// ---- 6. 馬ごとの見え方 ----

void _writeViews(StringBuffer buf, AiCurrentRace current, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading6);
  buf.writeln();
  buf.writeln('| 馬番＋馬名 | 相手ごとの差（新しい順） |');
  buf.writeln('|---|---|');
  for (final r in h2h.runners) {
    final pairs = h2h.pairMarginsOf(r);
    if (pairs.isEmpty) {
      buf.writeln('| ${_label(r)} | 表にするレースなし（7章） |');
      continue;
    }
    // 相手ごと（出走馬の並びの順）に、新しい順でまとめる。
    final byOther = <AiAptitudeRunner, List<AiPairMargin>>{};
    for (final p in pairs) {
      byOther.putIfAbsent(p.other.runner, () => <AiPairMargin>[]).add(p);
    }
    final others = [for (final o in h2h.runners) if (byOther.containsKey(o)) o];
    final text = [
      for (final o in others)
        '${_label(o)}：${byOther[o]!.map((p) => '${_diffText(p)}・${_indexDiffText(p)}（${_raceShort(p.race, current)}）').join('、')}',
    ].join(' / ');
    buf.writeln('| ${_label(r)} | $text |');
  }
  buf.writeln();
}

// ---- 7. 横比較に入らない馬 ----

void _writeNoComparison(StringBuffer buf, AiCurrentRace current, AiHeadToHead h2h) {
  buf.writeln(aiCrossHeading7);
  buf.writeln();
  if (h2h.noComparisonRunners.isEmpty) {
    buf.writeln('- $aiCrossNoneLabel（全頭が表にするレースに入っている）');
    buf.writeln();
    return;
  }
  final other = current.surface == '芝' ? 'ダ' : '芝';
  buf.writeln('| 馬番＋馬名 | 今回と同じ面（${current.surface}）の走数 | もう一方の面（$other）の走数 | 2年より前の共通レース |');
  buf.writeln('|---|---|---|---|');
  for (final n in h2h.noComparisonRunners) {
    buf.writeln('| ${_label(n.runner)} | ${n.sameSurfaceRunCount} | ${n.otherSurfaceRunCount} | ${n.olderCommonRaceCount} |');
  }
  buf.writeln();
}

// ---- 8. 指数の横並びと偏差 ----

/// 値（順位）。[note] があれば順位のあとに「・」で添える（例「72.0（14位・1走）」）。値が無ければ「データなし」。
String _valueRankText(AiIndexValue v, int decimals, {String? note}) {
  if (v.value == null) return aiNoDataLabel;
  return '${_fixed(v.value, decimals)}（${v.rank}位${note == null ? '' : '・$note'}）';
}

/// 偏差値（小数1桁）。出さないときは「-」。
String _deviationText(AiIndexValue v) => v.deviation == null ? '-' : _f1(v.deviation);

void _writeIndexSpread(StringBuffer buf, AiIndexSpread spread) {
  buf.writeln(aiCrossHeading8);
  buf.writeln();

  // 値と順位。
  buf.writeln('### 指数の値（順位）');
  buf.writeln();
  buf.writeln('| 馬番＋馬名 | ベスト | 近走平均 | トレンド | 信頼度（走数） | テン加速 | 末脚 | スタミナ | 脚質 | タイム指数の最高 | タイム指数の近3走平均 | 芝の走/ダの走 | 注記 |');
  buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|---|');
  for (final row in spread.rows) {
    String v(AiSpreadIndex k) => _valueRankText(row.valueOf(k), k.decimals);
    final s = row.speedIndex;
    final p = row.simulationParams;
    final recentCount = row.timeIndexRecentCount;
    final recent = _valueRankText(
      row.valueOf(AiSpreadIndex.timeIndexRecentAverage),
      AiSpreadIndex.timeIndexRecentAverage.decimals,
      note: (recentCount > 0 && recentCount < aiTimeIndexRecentRuns) ? '$recentCount走' : null,
    );
    final notes = row.notes.isEmpty ? '-' : row.notes.join('・');
    buf.writeln('| ${_label(row.runner)} '
        '| ${v(AiSpreadIndex.speedBest)} | ${v(AiSpreadIndex.speedRecentAverage)} | ${v(AiSpreadIndex.speedTrend)} '
        '| ${s == null ? aiNoDataLabel : '${s.confidence.toStringAsFixed(2)}（${s.sampleCount}）'} '
        '| ${v(AiSpreadIndex.tenAccel)} | ${v(AiSpreadIndex.finishingPower)} | ${v(AiSpreadIndex.stamina)} '
        '| ${p == null ? aiNoDataLabel : _cell(p.legStyle)} '
        '| ${v(AiSpreadIndex.timeIndexBest)} | $recent '
        '| ${row.turfRunCount}/${row.dirtRunCount} | $notes |');
  }
  buf.writeln();

  // 偏差値。
  buf.writeln('### 偏差値');
  buf.writeln();
  buf.writeln('| 馬番＋馬名 | ${[for (final k in AiSpreadIndex.values) k.label].join(' | ')} |');
  buf.writeln('|---|${[for (final _ in AiSpreadIndex.values) '---'].join('|')}|');
  for (final row in spread.rows) {
    buf.writeln('| ${_label(row.runner)} | ${[for (final k in AiSpreadIndex.values) _deviationText(row.valueOf(k))].join(' | ')} |');
  }
  buf.writeln();

  // 平均と標準偏差。
  buf.writeln('### 指数ごとの平均と標準偏差');
  buf.writeln();
  buf.writeln('| 指数 | 値のある馬 | 平均 | 標準偏差 | 偏差値 |');
  buf.writeln('|---|---|---|---|---|');
  for (final c in spread.columns) {
    final digits = c.kind.decimals + 1;
    buf.writeln('| ${c.kind.label} | ${c.count}頭 | ${_fixed(c.mean, digits)} | ${_fixed(c.standardDeviation, digits)} '
        '| ${c.hasDeviation ? '出す' : '出さない（値のある馬が$aiIndexMinRunners頭未満、または値が全部同じ）'} |');
  }
  buf.writeln();

  // 目安の印。
  buf.writeln('### 目安の印の付いた馬');
  buf.writeln();
  if (spread.marks.isEmpty) {
    buf.writeln('- $aiCrossNoPairLabel');
    buf.writeln();
    return;
  }
  buf.writeln('| 指数 | 馬番＋馬名 | 値（順位） | 偏差値 | 目安の印 | 注記 |');
  buf.writeln('|---|---|---|---|---|---|');
  for (final m in spread.marks) {
    final v = m.value;
    buf.writeln('| ${m.kind.label} | ${_label(m.row.runner)} | ${_valueRankText(v, m.kind.decimals)} '
        '| ${_deviationText(v)} | ${v.markLabel} | ${m.row.notes.isEmpty ? '-' : m.row.notes.join('・')} |');
  }
  buf.writeln();
}

// ---- 9. 大敗した走の条件の一覧 ----

/// 9章のコースの列（「中山ダ1200m・右・小回り・直線 短い・坂 あり・野芝」）。
String _bigLossCourseText(AiHorseRunFact f) {
  final shape = f.courseShape;
  final parts = <String>[
    _runCourseText(venueName: f.venueName, surface: f.surface, inOut: f.inOut, distance: f.distance),
    f.direction ?? '回り-',
    if (shape != null) ...[shape.turnSize, '直線 ${shape.straightLengthLabel}', '坂 ${shape.slopeLabel}'],
    if (f.turfType != null) f.turfType!,
  ];
  return parts.join('・');
}

/// 9章の間隔の列（「中3週」「中12週（休み明け）」）。
String _intervalText(AiBigLossRun run) {
  final w = run.fact.intervalWeeks;
  if (w == null) return '-';
  return '中$w週${run.isLongRest ? '（休み明け）' : ''}';
}

/// 9章の斤量の列（「59（今回+2）」）。
String _weightText(AiBigLossRun run) {
  final w = run.fact.carriedWeight;
  if (w == null) return '-';
  final t = run.carriedWeightDiffTenths;
  final text = (w * 10).round() % 10 == 0 ? w.toStringAsFixed(0) : w.toStringAsFixed(1);
  return t == null ? text : '$text（今回${_signedTenthsKg(t)}）';
}

/// kg の差（10倍した整数）を符号つきで書く（端数が無ければ整数）。
String _signedTenthsKg(int t) {
  final abs = t.abs();
  final s = abs % 10 == 0 ? '${abs ~/ 10}' : '${abs ~/ 10}.${abs % 10}';
  if (t > 0) return '+$s';
  if (t < 0) return '-$s';
  return '±0';
}

void _writeBigLoss(StringBuffer buf, AiIndexSpread spread) {
  buf.writeln(aiCrossHeading9);
  buf.writeln();
  for (final b in spread.bigLossRunners) {
    buf.writeln('### ${_label(b.runner)}');
    buf.writeln();
    if (b.hasNoTarget) {
      buf.writeln('- $aiNoBigLossLabel');
      buf.writeln();
      continue;
    }
    buf.writeln('| 日付 | レース | コース | 着順 | 今回との距離の差 | 馬場 | ペース | 主催・格 | 斤量 | 間隔 | 頭数・枠・通過 | 今回と違う条件 |');
    buf.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|');
    for (final run in b.runs) {
      final f = run.fact;
      final distanceDiff = run.distanceDiff == null ? '-' : '${_signedInt(run.distanceDiff)}m';
      final track = '${f.going ?? '-'}・${_trackValueText(f.surface, f.cushion, f.moistureGoal)}';
      final pace = '前半3F ${_f1(f.first3f)}・${f.paceMark ?? '-'}';
      final passing = '${f.firstCorner ?? '-'}→${f.corner4 ?? '-'}';
      buf.writeln('| ${_text(f.record.date)} | ${_text(f.record.raceName)} | ${_bigLossCourseText(f)} '
          '| ${_finishMarginText(f)} | $distanceDiff | $track | $pace | ${f.source}・${f.classLabel} '
          '| ${_weightText(run)} | ${_intervalText(run)} | ${f.fieldSize ?? '-'}頭・${f.frame ?? '-'}枠・$passing '
          '| ${run.differenceText} |');
    }
    buf.writeln();
  }
}
