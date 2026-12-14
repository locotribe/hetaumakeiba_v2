// lib/logic/ai_export/ai_head_to_head.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aggregate_definitions.dart' show aiIntervalDays;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart' show AiAptitudeRunner;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/models/horse_performance_model.dart';

// [追加] AI集計 段階3 Step1: 出走馬どうしの横比較（共通レース・2頭の差・ほぼ同じ能力の組・つなぐ比較・横比較に入らない馬）を、1走ずつの事実（AiHorseRunFacts）から作る。設計書 2-1〜2-7・11章のとおり (v.2026.12.15+26121506)
// 画面・DB・通信に触れない純粋な関数だけを置く。過去の結果（過去10年）と、出走していない馬のレース結果は使わない。

// ---------------------------------------------------------------------------
// 決まり（設計書 2-3・2-5）
// ---------------------------------------------------------------------------

/// 表にするレースの期間（今回の日からの日数。この日数以内なら表にする）。
const int aiHeadToHeadTableDays = 730;

/// ほぼ同じ能力の組の幅（2頭の差の絶対値を10倍した整数。この値以下）。
const int aiNearEqualTenths = 2;

// ---------------------------------------------------------------------------
// 同じレースの判定（設計書 2-2）
// ---------------------------------------------------------------------------

/// 同じレースのキー（日付＋開催の表記＋レース名＋距離の表記。前後の空白は外す）。raceId は使わない。
String aiSameRaceKeyOf(HorseRaceRecord r) =>
    [r.date.trim(), r.venue.trim(), r.raceName.trim(), r.distance.trim()].join('|');

/// 「馬番 馬名」（馬番が未定なら馬名だけ）。
String aiRunnerLabelOf(AiAptitudeRunner r) =>
    r.horseNumber == null ? r.horseName : '${r.horseNumber} ${r.horseName}';

/// 差を10倍した整数（四捨五入）。null は null。
int? _tenthsOf(double? v) => v == null ? null : (v * 10).round();

// ---------------------------------------------------------------------------
// 結果の入れ物
// ---------------------------------------------------------------------------

/// 共通レースに出た出走馬1頭（その走の事実）。
class AiCommonRaceEntry {
  /// 今回の出走馬。
  final AiAptitudeRunner runner;

  /// 出走馬の並び（馬番の順。0から）。
  final int runnerIndex;

  /// その走の事実。
  final AiHorseRunFact fact;

  const AiCommonRaceEntry({required this.runner, required this.runnerIndex, required this.fact});

  /// 「馬番 馬名」（今回の馬番）。
  String get label => aiRunnerLabelOf(runner);

  /// 勝ち馬との差を10倍した整数（読めなければ null）。
  int? get marginTenths => _tenthsOf(fact.marginToWinner);
}

/// 共通レース（今回の出走馬が2頭以上出た同じレース）。
class AiCommonRace {
  /// 同じレースのキー（aiSameRaceKeyOf）。
  final String key;

  /// その走の日付。
  final DateTime date;

  /// 今回の日からの日数。
  final int daysBefore;

  /// 出た出走馬（着順の順。同じ着順は当時の馬番の順。競走中止・失格は後ろ〈出走馬の並びの順〉）。
  final List<AiCommonRaceEntry> entries;

  const AiCommonRace({
    required this.key,
    required this.date,
    required this.daysBefore,
    required this.entries,
  });

  /// 表にするレース（今回の日から730日以内）か。
  bool get isTableRace => daysBefore <= aiHeadToHeadTableDays;

  /// 元の戦績の行（日付・開催・レース名・距離の表記。先頭の馬のもの）。
  HorseRaceRecord get record => entries.first.fact.record;

  /// 面（先頭の馬の事実）。
  String? get surface => entries.first.fact.surface;

  /// 出た出走馬の数。
  int get runnerCount => entries.length;

  /// 先頭の馬から順に見て、最初に値のある事実の値（馬ごとの付帯情報に欠けがあるため）。無ければ null。
  T? firstValue<T>(T? Function(AiHorseRunFact f) of) {
    for (final e in entries) {
      final v = of(e.fact);
      if (v != null) return v;
    }
    return null;
  }

  /// [runner] の走（出ていなければ null）。
  AiCommonRaceEntry? entryOf(AiAptitudeRunner runner) {
    for (final e in entries) {
      if (identical(e.runner, runner)) return e;
    }
    return null;
  }
}

/// 2頭の差（同じレースの中で、自分と相手）。
class AiPairMargin {
  /// レース。
  final AiCommonRace race;

  /// 自分。
  final AiCommonRaceEntry self;

  /// 相手。
  final AiCommonRaceEntry other;

  const AiPairMargin({required this.race, required this.self, required this.other});

  /// 2頭の差を10倍した整数（相手の勝ち馬との差−自分の勝ち馬との差。プラス＝自分が前）。どちらかの差が無ければ null。
  int? get diffTenths {
    final s = self.marginTenths;
    final o = other.marginTenths;
    if (s == null || o == null) return null;
    return o - s;
  }

  /// 指数の差（自分のタイム指数−相手のタイム指数）。どちらかが無ければ null。
  int? get indexDiff {
    final s = self.fact.timeIndex;
    final o = other.fact.timeIndex;
    if (s == null || o == null) return null;
    return s - o;
  }
}

/// グループ（表にするレースで一緒に走った出走馬をつないだ集まり。2頭以上）。
class AiHeadToHeadGroup {
  /// 馬（出走馬の並びの順）。
  final List<AiAptitudeRunner> runners;

  /// グループの中の表にするレース（新しい順）。
  final List<AiCommonRace> races;

  /// 直接一緒に走っていない2頭のつなぐ比較（出走馬の並びで A が前。A の順、B の順）。
  final List<AiLinkedComparison> linkedComparisons;

  const AiHeadToHeadGroup({
    required this.runners,
    required this.races,
    required this.linkedComparisons,
  });
}

/// つなぐ比較の、間に入る1頭（C）。
class AiLinkVia {
  /// 間に入る馬。
  final AiAptitudeRunner via;

  /// A→C の差（A と C が出た表にするレースのうち、一番新しい差の読めるレース。無ければ null）。
  final AiPairMargin? aToVia;

  /// C→B の差（C と B が出た表にするレースのうち、一番新しい差の読めるレース。無ければ null）。
  final AiPairMargin? viaToB;

  const AiLinkVia({required this.via, required this.aToVia, required this.viaToB});

  /// 合計を10倍した整数（A→C の差＋C→B の差。プラス＝A が前）。どちらかが無ければ null。
  int? get sumTenths {
    final x = aToVia?.diffTenths;
    final y = viaToB?.diffTenths;
    if (x == null || y == null) return null;
    return x + y;
  }
}

/// 直接一緒に走っていない2頭（同じグループ）のつなぐ比較。
class AiLinkedComparison {
  /// A（出走馬の並びで前の馬）。
  final AiAptitudeRunner a;

  /// B。
  final AiAptitudeRunner b;

  /// 間に入る馬ごとの差（出走馬の並びの順）。空なら「間に2頭以上」。
  final List<AiLinkVia> vias;

  const AiLinkedComparison({required this.a, required this.b, required this.vias});

  /// 間に入る馬の数。
  int get viaCount => vias.length;

  /// 間に入る馬が2頭以上離れている（C が1頭では結べない）か。
  bool get isFarApart => vias.isEmpty;
}

/// 横比較に入らない馬（表にするレースが1つも無い馬）。
class AiNoComparisonRunner {
  /// 馬。
  final AiAptitudeRunner runner;

  /// 今回と同じ面の走数。
  final int sameSurfaceRunCount;

  /// もう一方の面の走数。
  final int otherSurfaceRunCount;

  /// 2年より前の共通レースの数。
  final int olderCommonRaceCount;

  const AiNoComparisonRunner({
    required this.runner,
    required this.sameSurfaceRunCount,
    required this.otherSurfaceRunCount,
    required this.olderCommonRaceCount,
  });
}

/// 出走馬どうしの横比較の結果。
class AiHeadToHead {
  /// 今回のレース。
  final AiCurrentRace current;

  /// 出走馬（取消を除く。馬番の順、馬番が未定なら渡した順で後ろ）。
  final List<AiAptitudeRunner> runners;

  /// 表にするレース（今回の日から730日以内の共通レース。新しい順）。
  final List<AiCommonRace> tableRaces;

  /// それより前の共通レース（新しい順）。
  final List<AiCommonRace> olderRaces;

  /// ほぼ同じ能力の組（表にするレースの新しい順、レースの中は着順の順。self が着順の前の馬）。
  final List<AiPairMargin> nearEqualPairs;

  /// グループ（2頭以上。先頭の馬の並びの順）。
  final List<AiHeadToHeadGroup> groups;

  /// 横比較に入らない馬（出走馬の並びの順）。
  final List<AiNoComparisonRunner> noComparisonRunners;

  const AiHeadToHead({
    required this.current,
    required this.runners,
    required this.tableRaces,
    required this.olderRaces,
    required this.nearEqualPairs,
    required this.groups,
    required this.noComparisonRunners,
  });

  /// [runner] から見た2頭の差（表にするレースの新しい順、レースの中は相手の着順の順）。差の読めない相手も入れる。
  List<AiPairMargin> pairMarginsOf(AiAptitudeRunner runner) {
    final out = <AiPairMargin>[];
    for (final race in tableRaces) {
      final self = race.entryOf(runner);
      if (self == null) continue;
      for (final other in race.entries) {
        if (identical(other.runner, runner)) continue;
        out.add(AiPairMargin(race: race, self: self, other: other));
      }
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// 組み立て
// ---------------------------------------------------------------------------

/// 出走馬どうしの横比較を作る（設計書 2-1〜2-7）。
///
/// - [current] は今回のレース（日付だけを使う）。
/// - [runners] は今回の出走馬（集計_適性診断と同じもの）。取消の馬は入れない。
AiHeadToHead aiBuildHeadToHead({
  required AiCurrentRace current,
  required List<AiAptitudeRunner> runners,
}) {
  final sorted = _sortedRunners(runners);

  // 同じレースのキーごとに、出た出走馬の走を集める（障害の走は入れない）。
  final factsByKey = <String, List<AiCommonRaceEntry>>{};
  for (var i = 0; i < sorted.length; i++) {
    final r = sorted[i];
    final seenKeys = <String>{};
    for (final f in r.facts.runs) {
      if (f.surface == '障') continue;
      final key = aiSameRaceKeyOf(f.record);
      if (!seenKeys.add(key)) continue;
      factsByKey.putIfAbsent(key, () => <AiCommonRaceEntry>[]).add(
            AiCommonRaceEntry(runner: r, runnerIndex: i, fact: f),
          );
    }
  }

  final races = <AiCommonRace>[];
  for (final e in factsByKey.entries) {
    if (e.value.length < 2) continue;
    final entries = [...e.value]..sort(_compareEntries);
    final date = entries.first.fact.date;
    races.add(AiCommonRace(
      key: e.key,
      date: date,
      daysBefore: aiIntervalDays(current.raceDate, date),
      entries: entries,
    ));
  }
  races.sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    if (byDate != 0) return byDate;
    return a.key.compareTo(b.key);
  });
  final tableRaces = [for (final r in races) if (r.isTableRace) r];
  final olderRaces = [for (final r in races) if (!r.isTableRace) r];

  // ほぼ同じ能力の組（設計書 2-5）。
  final nearEqual = <AiPairMargin>[];
  for (final race in tableRaces) {
    for (var i = 0; i < race.entries.length; i++) {
      for (var j = i + 1; j < race.entries.length; j++) {
        final p = AiPairMargin(race: race, self: race.entries[i], other: race.entries[j]);
        final d = p.diffTenths;
        if (d != null && d.abs() <= aiNearEqualTenths) nearEqual.add(p);
      }
    }
  }

  // 直接一緒に走った2頭（表にするレース）と、グループ（設計書 2-6）。
  final n = sorted.length;
  final direct = List.generate(n, (_) => List<bool>.filled(n, false));
  final parent = List<int>.generate(n, (i) => i);
  int find(int x) {
    while (parent[x] != x) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }

  for (final race in tableRaces) {
    for (var i = 0; i < race.entries.length; i++) {
      for (var j = i + 1; j < race.entries.length; j++) {
        final a = race.entries[i].runnerIndex;
        final b = race.entries[j].runnerIndex;
        direct[a][b] = true;
        direct[b][a] = true;
        final ra = find(a);
        final rb = find(b);
        if (ra != rb) parent[ra > rb ? ra : rb] = ra > rb ? rb : ra;
      }
    }
  }

  final membersByRoot = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    membersByRoot.putIfAbsent(find(i), () => <int>[]).add(i);
  }
  final groups = <AiHeadToHeadGroup>[];
  for (final members in membersByRoot.values) {
    if (members.length < 2) continue;
    final memberSet = members.toSet();
    final groupRaces = [
      for (final race in tableRaces)
        if (memberSet.contains(race.entries.first.runnerIndex)) race,
    ];
    final linked = <AiLinkedComparison>[];
    for (var x = 0; x < members.length; x++) {
      for (var y = x + 1; y < members.length; y++) {
        final a = members[x];
        final b = members[y];
        if (direct[a][b]) continue;
        final vias = <AiLinkVia>[];
        for (final c in members) {
          if (c == a || c == b || !direct[a][c] || !direct[c][b]) continue;
          vias.add(AiLinkVia(
            via: sorted[c],
            aToVia: _latestReadablePair(tableRaces, sorted[a], sorted[c]),
            viaToB: _latestReadablePair(tableRaces, sorted[c], sorted[b]),
          ));
        }
        linked.add(AiLinkedComparison(a: sorted[a], b: sorted[b], vias: vias));
      }
    }
    groups.add(AiHeadToHeadGroup(
      runners: [for (final m in members) sorted[m]],
      races: groupRaces,
      linkedComparisons: linked,
    ));
  }

  // 横比較に入らない馬（設計書 2-7）。
  final inTable = <int>{
    for (final race in tableRaces)
      for (final e in race.entries) e.runnerIndex,
  };
  final noComparison = <AiNoComparisonRunner>[];
  for (var i = 0; i < n; i++) {
    if (inTable.contains(i)) continue;
    final r = sorted[i];
    var older = 0;
    for (final race in olderRaces) {
      if (race.entryOf(r) != null) older++;
    }
    noComparison.add(AiNoComparisonRunner(
      runner: r,
      sameSurfaceRunCount: r.facts.sameSurfaceRuns.length,
      otherSurfaceRunCount: r.facts.otherSurfaceRuns.length,
      olderCommonRaceCount: older,
    ));
  }

  return AiHeadToHead(
    current: current,
    runners: sorted,
    tableRaces: tableRaces,
    olderRaces: olderRaces,
    nearEqualPairs: nearEqual,
    groups: groups,
    noComparisonRunners: noComparison,
  );
}

/// 取消を除き、馬番の順に並べる（馬番が未定の馬は渡した順で後ろ。集計_適性診断と同じ）。
List<AiAptitudeRunner> _sortedRunners(List<AiAptitudeRunner> runners) {
  final indexed = [
    for (var i = 0; i < runners.length; i++)
      if (!runners[i].isScratched) (i, runners[i]),
  ];
  indexed.sort((a, b) {
    final na = a.$2.horseNumber;
    final nb = b.$2.horseNumber;
    if (na != null && nb != null && na != nb) return na.compareTo(nb);
    if (na != null && nb == null) return -1;
    if (na == null && nb != null) return 1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// レースの中の並び：着順の順（同じ着順は当時の馬番の順）。競走中止・失格は後ろ（出走馬の並びの順）。
int _compareEntries(AiCommonRaceEntry a, AiCommonRaceEntry b) {
  final fa = a.fact.finish;
  final fb = b.fact.finish;
  if (fa != null && fb != null && fa != fb) return fa.compareTo(fb);
  if (fa != null && fb == null) return -1;
  if (fa == null && fb != null) return 1;
  final ha = a.fact.horseNumber;
  final hb = b.fact.horseNumber;
  if (fa != null && ha != null && hb != null && ha != hb) return ha.compareTo(hb);
  return a.runnerIndex.compareTo(b.runnerIndex);
}

/// [from] と [to] が出た表にするレースのうち、一番新しい差の読めるレースの2頭の差（[from] から見た向き）。無ければ null。
AiPairMargin? _latestReadablePair(List<AiCommonRace> tableRaces, AiAptitudeRunner from, AiAptitudeRunner to) {
  for (final race in tableRaces) {
    final s = race.entryOf(from);
    final o = race.entryOf(to);
    if (s == null || o == null) continue;
    final p = AiPairMargin(race: race, self: s, other: o);
    if (p.diffTenths != null) return p;
  }
  return null;
}
