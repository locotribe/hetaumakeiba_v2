// lib/logic/ai_export/ai_training_summary.dart

import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart' show AiAptitudeRunner;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_confirmed_entries.dart' show aiEntryRunCourseText;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_head_to_head.dart' show aiRunnerLabelOf;
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart';
import 'package:hetaumakeiba_v2/logic/analysis/horse_record_stats.dart' show isCountedStart;
import 'package:hetaumakeiba_v2/models/horse_performance_model.dart';
import 'package:hetaumakeiba_v2/models/netkeiba_training_model.dart';
import 'package:hetaumakeiba_v2/models/training_time_model.dart';
import 'package:hetaumakeiba_v2/utils/training_course_utils.dart';

// [追加] AI集計 段階4 Step2: 調教（netkeiba の追い切りと pakara の調教タイム）を次走に結び付け、1つのレースの調教の要約（本数・坂路4F最速・ウッド6F最速・1週前・最終追い切り・所属）、並べる走（今回・前走・好走・大敗）、今回の調教の横並びを作る。設計書 3-4・13章のとおり (v.2026.12.16+26121602)
// 画面・DB・通信に触れない純粋な関数だけを置く。調教評価のランク・短評・厩舎コメントは扱わない（読むのはAI）。

// ---------------------------------------------------------------------------
// 表記と定義（設計書 3-4・13章）
// ---------------------------------------------------------------------------

/// pakara の坂路の表記。
const String aiTrainingHanroType = '坂路';

/// pakara のウッドの表記。
const String aiTrainingWoodType = 'ウッド';

/// 並べる走の区分：今回。次走の結び付けの「今回」も同じ表記。
const String aiTrainingKindCurrent = '今回';

/// 並べる走の区分：前走。
const String aiTrainingKindPrevious = '前走';

/// 並べる走の区分：好走（3着以内、または勝ち馬と0.3秒以内）。
const String aiTrainingKindGood = '好走';

/// 並べる走の区分：大敗（6着以下、または勝ち馬と1.0秒以上）。
const String aiTrainingKindBigLoss = '大敗';

/// 好走した走を並べる数（新しい順）。
const int aiTrainingMaxGoodRuns = 5;

/// 大敗した走を並べる数（新しい順）。
const int aiTrainingMaxBigLossRuns = 5;

/// 1週前の幅（レースの日の何日前から）。
const int aiTrainingWeekBeforeFromDays = 7;

/// 1週前の幅（レースの日の何日前まで）。
const int aiTrainingWeekBeforeToDays = 13;

/// 調教が1本も結び付かない走。
const String aiTrainingNoDataLabel = '調教データなし';

/// 最速・1週前の時計が無い。
const String aiTrainingNoneLabel = 'なし';

/// 最終追い切り（netkeiba）が無い。
const String aiTrainingNoFinalLabel = '記録なし';

/// 所属が決まらない。
const String aiTrainingUnknownAffiliation = '不明';

/// 所属の並び（横並びの表の順）。
const List<String> aiTrainingAffiliations = ['栗東', '美浦'];

// ---------------------------------------------------------------------------
// 小さな書き方
// ---------------------------------------------------------------------------

/// 日付の数字だけを8桁で（「2026/06/07」「20260607」「2026-06-07」→「20260607」）。読めなければ null。
/// 全データの md の調教の行の「→ 次走」（ai_race_full_markdown_builder.dart の _ymdDigits）と同じ読み方。
String? aiTrainingDayOf(String? date) {
  if (date == null) return null;
  final m = RegExp(r'^\s*(\d{4})[/\-.]?(\d{1,2})[/\-.]?(\d{1,2})').firstMatch(date);
  if (m == null) return null;
  return '${m.group(1)}${m.group(2)!.padLeft(2, '0')}${m.group(3)!.padLeft(2, '0')}';
}

/// 8桁の日付を「2026/12/09」に。読めなければ元の文字（空なら「-」）。
String aiTrainingDayText(String? date) {
  final day = aiTrainingDayOf(date);
  if (day == null) {
    final t = (date ?? '').trim();
    return t.isEmpty ? '-' : t;
  }
  return '${day.substring(0, 4)}/${day.substring(4, 6)}/${day.substring(6, 8)}';
}

/// 日付（年月日だけ）の 8桁。
String _dayOfDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

/// 8桁の日付から [raceDate] までの日数（レースの日より前なら正）。読めなければ null。
int? _daysBefore(String? trainingDate, DateTime raceDate) {
  final day = aiTrainingDayOf(trainingDate);
  if (day == null) return null;
  final t = DateTime.utc(int.parse(day.substring(0, 4)), int.parse(day.substring(4, 6)), int.parse(day.substring(6, 8)));
  final r = DateTime.utc(raceDate.year, raceDate.month, raceDate.day);
  return r.difference(t).inDays;
}

/// 秒の表記（小数1桁）。null は「-」。
String aiTrainingSecondsText(double? v) => v == null ? '-' : v.toStringAsFixed(1);

/// 中○週の表記（0 は「連闘」。null は「-」）。
String aiTrainingIntervalText(int? weeks) {
  if (weeks == null) return '-';
  if (weeks == 0) return '連闘';
  return '中$weeks週';
}

/// 表の1セルに入れる文字（「|」と改行を外す）。
String _cell(String v) => v.replaceAll('|', '／').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

/// 空なら「-」。
String _orDash(String? v) {
  final t = (v ?? '').trim();
  return t.isEmpty ? '-' : _cell(t);
}

// ---------------------------------------------------------------------------
// 次走の結び付け（設計書 3-4）
// ---------------------------------------------------------------------------

/// 調教の次走（今回のレース、または過去の走）。
class AiTrainingNextRun {
  /// 今回のレースか。
  final bool isCurrent;

  /// 過去の走の戦績（今回なら null）。
  final HorseRaceRecord? record;

  const AiTrainingNextRun.current()
      : isCurrent = true,
        record = null;

  const AiTrainingNextRun.past(HorseRaceRecord this.record) : isCurrent = false;

  /// 全データの md の「→ 次走」の後ろと同じ表記（「今回」「2026/08/30 中京2歳S(GIII)」）。取消・除外の注記は付けない。
  String get text => isCurrent ? aiTrainingKindCurrent : '${record!.date.trim()} ${record!.raceName.trim()}';
}

/// 調教の次走。全データの md の「→ 次走」（ai_race_full_markdown_builder.dart の _trainingNextRunText）と同じ規則。
/// - 次走＝調教の日（[trainingDate]）より後の日付で、いちばん早く出走した走（取消・除外・着順が空欄の走は飛ばす＝[isCountedStart]）。
/// - その走が今回のレース（[currentRaceId]）、または後に出走した走が無く調教の日が今回のレースの日以前なら「今回」。
/// - 調教の日が読めないときと、今回のレースより後の調教で次走が無いときは null（結び付けない）。
/// [records] はその馬の戦績（取消・除外を含む全部。並び順は問わない）。
AiTrainingNextRun? aiTrainingNextRunOf(
  String trainingDate,
  List<HorseRaceRecord> records, {
  required String currentRaceId,
  required DateTime currentRaceDate,
}) {
  final trainingDay = aiTrainingDayOf(trainingDate);
  if (trainingDay == null) return null;
  HorseRaceRecord? next;
  String? nextDay;
  for (final r in records) {
    if (!isCountedStart(r.rank)) continue;
    final day = aiTrainingDayOf(r.date);
    if (day == null || day.compareTo(trainingDay) <= 0) continue;
    if (nextDay == null || day.compareTo(nextDay) < 0) {
      next = r;
      nextDay = day;
    }
  }
  if (next != null && next.raceId != currentRaceId) return AiTrainingNextRun.past(next);
  final raceDay = _dayOfDate(currentRaceDate);
  if (next != null || trainingDay.compareTo(raceDay) <= 0) return const AiTrainingNextRun.current();
  return null;
}

/// 過去の走を結び付けるときのキー（日付・レースID・レース名）。
String _runKeyOf(HorseRaceRecord r) => '${aiTrainingDayOf(r.date) ?? r.date.trim()}|${r.raceId}|${r.raceName.trim()}';

// ---------------------------------------------------------------------------
// 1本の調教の書き方
// ---------------------------------------------------------------------------

/// pakara の1本の時計（坂路は4F、ウッドは6F）と、その日・ラスト1F・所属。
class AiTrainingTime {
  /// pakara の1本。
  final TrainingTimeModel time;

  /// 比べる時計（坂路は4F、ウッドは6F）。
  final double seconds;

  const AiTrainingTime(this.time, this.seconds);

  /// 所属（pakara の表記。栗東・美浦）。
  String get location => time.location.trim();

  /// 日付（「2026/12/02」）。
  String get dayText => aiTrainingDayText(time.trainingDate);

  /// 「2026/12/02 51.4（13.7）」（日付 時計（ラスト1F））。
  String get text => '$dayText ${aiTrainingSecondsText(seconds)}（${aiTrainingSecondsText(time.f1)}）';

  /// 「51.4（13.7） 2026/12/02」（時計（ラスト1F） 日付。横並びの表に使う）。
  String get timeFirstText => '${aiTrainingSecondsText(seconds)}（${aiTrainingSecondsText(time.f1)}） $dayText';
}

/// 追い切り（netkeiba）の時計を「ハロン数→時計」にしたもの（[slotsToFurlongs] と同じ読み方）。
Map<int, double> aiTrainingSessionFurlongs(NetkeibaTrainingSession s) => slotsToFurlongs(s.courseRaw, s.slots);

/// 追い切りの時計の表記（「6F80.7・5F65.1・4F50.6・3F37.4・1F11.4」。値のあるハロンだけを長い順）。無ければ「時計なし」。
String aiTrainingSessionTimesText(NetkeibaTrainingSession s) {
  final f = aiTrainingSessionFurlongs(s);
  if (f.isEmpty) return '時計なし';
  final keys = f.keys.toList()..sort((a, b) => b.compareTo(a));
  return keys.map((k) => '${k}F${aiTrainingSecondsText(f[k])}').join('・');
}

/// 追い切りの全体時計（値のある一番長いハロンの時計。「6F80.7」）。無ければ null。
({int furlongs, double seconds})? aiTrainingSessionOverall(NetkeibaTrainingSession s) {
  final f = aiTrainingSessionFurlongs(s);
  if (f.isEmpty) return null;
  final longest = f.keys.reduce((a, b) => a > b ? a : b);
  return (furlongs: longest, seconds: f[longest]!);
}

/// 追い切りのラスト1F。無ければ null。
double? aiTrainingSessionLast1f(NetkeibaTrainingSession s) => aiTrainingSessionFurlongs(s)[1];

/// 追い切りの併せ馬（全データの md と同じ「相手(内容)」を「、」でつなぐ）。無ければ空文字。
String aiTrainingPartnersText(NetkeibaTrainingSession s) {
  final p = s.partners;
  if (p == null || p.isEmpty) return '';
  return p.map((e) => '${_orDash(e.name)}(${_orDash(e.text)})').join('、');
}

/// 追い切りの併せ馬に「遅れ」の記録があるか。
bool aiTrainingSessionHasLate(NetkeibaTrainingSession s) =>
    (s.partners ?? const <TrainingPartner>[]).any((p) => p.text.contains('遅れ'));

/// 追い切り1本の表記（「2026/12/09 ＤＰ 良 6F80.7・…・1F11.4 脚色:馬也 評価:B 一番時計 併せ:相手(内容)」）。
String aiTrainingSessionText(NetkeibaTrainingSession s) {
  final best = s.isBestTime == true ? ' 一番時計' : '';
  final partners = aiTrainingPartnersText(s);
  return '${aiTrainingDayText(s.trainingDate)} ${_orDash(s.courseRaw)} ${_orDash(s.trackCondition)} '
      '${aiTrainingSessionTimesText(s)} 脚色:${_orDash(s.trainingLoad)} 評価:${_orDash(s.rank)}$best'
      '${partners.isEmpty ? '' : ' 併せ:$partners'}';
}

/// 追い切りのコースの所属（栗坂・ＣＷ＝栗東、美坂・美Ｗ・南Ｗ＝美浦）。決まらなければ空文字。
String _sessionLocationOf(NetkeibaTrainingSession s) {
  final location = classifyTrainingCourse(s.courseRaw).location;
  if (location.isNotEmpty) return location;
  return normalizeCourseText(s.courseRaw).startsWith('南') ? '美浦' : '';
}

/// 新しい順（日付の8桁の降順。同じ日は元の並び）。
List<T> _newestFirst<T>(List<T> xs, String Function(T) dateOf) {
  final indexed = [for (var i = 0; i < xs.length; i++) (i, xs[i])];
  indexed.sort((a, b) {
    final c = (aiTrainingDayOf(dateOf(b.$2)) ?? '').compareTo(aiTrainingDayOf(dateOf(a.$2)) ?? '');
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

// ---------------------------------------------------------------------------
// 1つのレースの調教の要約（設計書 3-4）
// ---------------------------------------------------------------------------

/// 1つのレースに結び付いた調教（追い切りと pakara）の要約。
class AiRaceTraining {
  /// そのレースの日。
  final DateTime raceDate;

  /// 結び付いた pakara（新しい順）。
  final List<TrainingTimeModel> times;

  /// 結び付いた追い切り（新しい順）。
  final List<NetkeibaTrainingSession> sessions;

  AiRaceTraining({
    required this.raceDate,
    required List<TrainingTimeModel> times,
    required List<NetkeibaTrainingSession> sessions,
  })  : times = _newestFirst(times, (t) => t.trainingDate),
        sessions = _newestFirst(sessions, (s) => s.trainingDate);

  /// 調教が1本も無いか。
  bool get isEmpty => times.isEmpty && sessions.isEmpty;

  /// pakara のある日（8桁）。
  Set<String> get _timeDays => {for (final t in times) aiTrainingDayOf(t.trainingDate) ?? t.trainingDate};

  /// 同じ日の pakara が無い追い切り（本数に足す）。
  List<NetkeibaTrainingSession> get sessionOnly {
    final days = _timeDays;
    return [for (final s in sessions) if (!days.contains(aiTrainingDayOf(s.trainingDate) ?? s.trainingDate)) s];
  }

  /// 坂路の本数（pakara）。
  int get hanroCount => times.where((t) => t.trackType.trim() == aiTrainingHanroType).length;

  /// ウッドの本数（pakara）。
  int get woodCount => times.where((t) => t.trackType.trim() == aiTrainingWoodType).length;

  /// その他の本数（pakara の坂路・ウッド以外と、同じ日の pakara が無い追い切り）。
  int get otherCount => times.length - hanroCount - woodCount + sessionOnly.length;

  /// 本数（pakara の本数＋同じ日の pakara が無い追い切りの本数）。
  int get totalCount => times.length + sessionOnly.length;

  /// 調教の日（8桁。読めない日は入れない）を古い順に。
  List<String> get _sortedDays {
    final days = <String>[];
    for (final d in [...times.map((t) => t.trainingDate), ...sessions.map((s) => s.trainingDate)]) {
      final day = aiTrainingDayOf(d);
      if (day != null) days.add(day);
    }
    return days..sort();
  }

  /// 初日（8桁）。調教が無ければ null。
  String? get firstDay {
    final days = _sortedDays;
    return days.isEmpty ? null : days.first;
  }

  /// 末日（8桁）。調教が無ければ null。
  String? get lastDay {
    final days = _sortedDays;
    return days.isEmpty ? null : days.last;
  }

  /// [type] の pakara で、[valueOf] の時計の一番速い1本（同じ時計なら新しい日）。[fromDays]〜[toDays] はレースの日の何日前か（両端を含む。null は制限なし）。
  AiTrainingTime? _best(String type, double? Function(TrainingTimeModel) valueOf, {int? fromDays, int? toDays}) {
    AiTrainingTime? best;
    for (final t in times) {
      if (t.trackType.trim() != type) continue;
      final v = valueOf(t);
      if (v == null) continue;
      if (fromDays != null || toDays != null) {
        final d = _daysBefore(t.trainingDate, raceDate);
        if (d == null) continue;
        if (fromDays != null && d < fromDays) continue;
        if (toDays != null && d > toDays) continue;
      }
      if (best == null || v < best.seconds) best = AiTrainingTime(t, v);
    }
    return best;
  }

  /// 坂路4F最速（pakara の f4）。
  AiTrainingTime? get bestHanro4f => _best(aiTrainingHanroType, (t) => t.f4);

  /// ウッド6F最速（pakara の f6）。
  AiTrainingTime? get bestWood6f => _best(aiTrainingWoodType, (t) => t.f6);

  /// 1週前（レースの日の7〜13日前）の坂路4F最速。
  AiTrainingTime? get weekBeforeHanro4f => _best(aiTrainingHanroType, (t) => t.f4,
      fromDays: aiTrainingWeekBeforeFromDays, toDays: aiTrainingWeekBeforeToDays);

  /// 1週前（レースの日の7〜13日前）のウッド6F最速。
  AiTrainingTime? get weekBeforeWood6f => _best(aiTrainingWoodType, (t) => t.f6,
      fromDays: aiTrainingWeekBeforeFromDays, toDays: aiTrainingWeekBeforeToDays);

  /// 最終追い切り（結び付いた追い切りのうち日付が一番新しい日の全部。元の並び）。無ければ空。
  List<NetkeibaTrainingSession> get finalSessions {
    String? last;
    for (final s in sessions) {
      final d = aiTrainingDayOf(s.trainingDate);
      if (d != null && (last == null || d.compareTo(last) > 0)) last = d;
    }
    if (last == null) return const [];
    return [for (final s in sessions) if (aiTrainingDayOf(s.trainingDate) == last) s];
  }

  /// 所属（pakara の所属の多い方。同じ数なら新しい pakara の所属。pakara が無ければ追い切りのコースから同じ決め方。決まらなければ「不明」）。
  String get affiliation {
    final fromTimes = _majority([for (final t in times) t.location.trim()]);
    if (fromTimes != null) return fromTimes;
    return _majority([for (final s in sessions) _sessionLocationOf(s)]) ?? aiTrainingUnknownAffiliation;
  }

  /// 新しい順の所属のリストから、多い方（同じ数なら先に出た方＝新しい方）。空文字は数えない。
  static String? _majority(List<String> newestFirst) {
    final counts = <String, int>{};
    for (final l in newestFirst) {
      if (l.isEmpty) continue;
      counts[l] = (counts[l] ?? 0) + 1;
    }
    String? best;
    for (final l in newestFirst) {
      if (l.isEmpty) continue;
      if (best == null || counts[l]! > counts[best]!) best = l;
    }
    return best;
  }

  /// 本数の表記（「23本（坂路20・ウッド3・その他0）」）。調教が無ければ「調教データなし」。
  String get countText =>
      isEmpty ? aiTrainingNoDataLabel : '$totalCount本（坂路$hanroCount・ウッド$woodCount・その他$otherCount）';

  /// 期間の表記（「2026/11/08〜2026/12/11」。1日だけなら「2026/12/09」）。調教が無ければ「-」。
  String get periodText {
    final f = firstDay;
    final l = lastDay;
    if (f == null || l == null) return '-';
    return f == l ? aiTrainingDayText(f) : '${aiTrainingDayText(f)}〜${aiTrainingDayText(l)}';
  }

  /// 坂路4F最速の表記（「2026/11/26 51.5（12.4）」）。無ければ「なし」。
  String get bestHanro4fText => bestHanro4f?.text ?? aiTrainingNoneLabel;

  /// ウッド6F最速の表記。無ければ「なし」。
  String get bestWood6fText => bestWood6f?.text ?? aiTrainingNoneLabel;

  /// 1週前の坂路4F最速の表記。無ければ「なし」。
  String get weekBeforeHanro4fText => weekBeforeHanro4f?.text ?? aiTrainingNoneLabel;

  /// 1週前のウッド6F最速の表記。無ければ「なし」。
  String get weekBeforeWood6fText => weekBeforeWood6f?.text ?? aiTrainingNoneLabel;

  /// 最終追い切りの表記（同じ日が複数なら「 ／ 」でつなぐ）。無ければ「記録なし」。
  String get finalText {
    final f = finalSessions;
    if (f.isEmpty) return aiTrainingNoFinalLabel;
    return f.map(aiTrainingSessionText).join(' ／ ');
  }
}

// ---------------------------------------------------------------------------
// 並べる走（設計書 3-4・★D）
// ---------------------------------------------------------------------------

/// 調教の材料つきの出走馬1頭。
class AiTrainingRunner {
  /// 今回の出走馬（馬番・馬名・取消・1走ずつの事実）。
  final AiAptitudeRunner base;

  /// その馬の戦績（取消・除外を含む全部。調教の次走の結び付けに使う）。
  final List<HorseRaceRecord> records;

  /// 追い切り（netkeiba。AiHorseData.trainingSessions）。
  final List<NetkeibaTrainingSession> sessions;

  /// 調教タイム（pakara。AiHorseData.trainingTimes）。
  final List<TrainingTimeModel> times;

  const AiTrainingRunner({
    required this.base,
    required this.records,
    this.sessions = const [],
    this.times = const [],
  });
}

/// 調教を並べる1行（今回、または過去の1走）。
class AiTrainingRunRow {
  /// 区分（「今回」、または「前走」「好走」「大敗」のうち当たるもの。この順）。
  final List<String> kinds;

  /// 過去の走（今回なら null）。
  final AiHorseRunFact? run;

  /// その走に結び付いた調教。
  final AiRaceTraining training;

  /// 間隔（中○週。今回は今回の間隔。前の走が無ければ null）。
  final int? intervalWeeks;

  const AiTrainingRunRow({
    required this.kinds,
    required this.run,
    required this.training,
    required this.intervalWeeks,
  });

  /// 今回の行か。
  bool get isCurrent => run == null;

  /// 区分の表記（「前走・好走」）。
  String get kindText => kinds.join('・');

  /// 走の表記（「2026/08/30 中京2歳S(GIII) 中京芝1400m 1着（差-0.3） G3」）。今回は「今回」。
  String get runText {
    final f = run;
    if (f == null) return aiTrainingKindCurrent;
    final finish = f.finish == null ? _orDash(f.record.rank) : '${f.finish}着';
    return '${_orDash(f.record.date)} ${_orDash(f.record.raceName)} ${aiEntryRunCourseText(f)} '
        '$finish（差${aiTrainingSecondsText(f.marginToWinner)}） ${_orDash(f.classLabel)}';
  }

  /// 間隔の表記（「中8週」「連闘」。分からなければ「-」）。
  String get intervalText => aiTrainingIntervalText(intervalWeeks);
}

/// 1頭の調教（並べる走と今回の調教）。
class AiHorseTraining {
  /// 出走馬。
  final AiTrainingRunner runner;

  /// 並べる走（今回の行が先頭。過去の走は新しい順）。
  final List<AiTrainingRunRow> rows;

  const AiHorseTraining({required this.runner, required this.rows});

  /// 今回の調教。
  AiRaceTraining get current => rows.first.training;

  /// 「馬番 馬名」（馬番が未定なら馬名）。
  String get label => aiRunnerLabelOf(runner.base);
}

/// 1頭の調教を次走に結び付け、並べる走（今回・前走・好走〈新しい順に最大5〉・大敗〈新しい順に最大5〉）を作る。
/// - 過去の走は 1走ずつの事実（`facts.runs`。取消・除外は入らない）の、障害を除く走。面は問わない。
/// - 前走は `facts.runs` の一番新しい走（障害なら前走の行は出さない）。
/// - 1つの走が複数の区分に当たるときは1行にして区分を併記する。
/// - 今回の行は調教が無くても出す（「調教データなし」）。
AiHorseTraining aiBuildHorseTraining(AiTrainingRunner runner) {
  final facts = runner.base.facts;
  final current = facts.current;
  final timesByKey = <String, List<TrainingTimeModel>>{};
  final sessionsByKey = <String, List<NetkeibaTrainingSession>>{};
  for (final t in runner.times) {
    final link = aiTrainingNextRunOf(t.trainingDate, runner.records,
        currentRaceId: current.raceId, currentRaceDate: current.raceDate);
    if (link == null) continue;
    final key = link.isCurrent ? aiTrainingKindCurrent : _runKeyOf(link.record!);
    (timesByKey[key] ??= []).add(t);
  }
  for (final s in runner.sessions) {
    final link = aiTrainingNextRunOf(s.trainingDate, runner.records,
        currentRaceId: current.raceId, currentRaceDate: current.raceDate);
    if (link == null) continue;
    final key = link.isCurrent ? aiTrainingKindCurrent : _runKeyOf(link.record!);
    (sessionsByKey[key] ??= []).add(s);
  }

  AiRaceTraining trainingOf(String key, DateTime raceDate) => AiRaceTraining(
        raceDate: raceDate,
        times: timesByKey[key] ?? const [],
        sessions: sessionsByKey[key] ?? const [],
      );

  final rows = <AiTrainingRunRow>[
    AiTrainingRunRow(
      kinds: const [aiTrainingKindCurrent],
      run: null,
      training: trainingOf(aiTrainingKindCurrent, current.raceDate),
      intervalWeeks: facts.currentIntervalWeeks,
    ),
  ];

  final candidates = [for (final f in facts.runs) if (f.surface != '障') f];
  final previous = facts.previousRun;
  final good = candidates.where((f) => f.isGoodRun).take(aiTrainingMaxGoodRuns).toSet();
  final bigLoss = candidates.where((f) => f.isBigLoss).take(aiTrainingMaxBigLossRuns).toSet();
  for (final f in candidates) {
    final kinds = <String>[
      if (identical(f, previous)) aiTrainingKindPrevious,
      if (good.contains(f)) aiTrainingKindGood,
      if (bigLoss.contains(f)) aiTrainingKindBigLoss,
    ];
    if (kinds.isEmpty) continue;
    rows.add(AiTrainingRunRow(
      kinds: kinds,
      run: f,
      training: trainingOf(_runKeyOf(f.record), f.date),
      intervalWeeks: f.intervalWeeks,
    ));
  }
  return AiHorseTraining(runner: runner, rows: rows);
}

// ---------------------------------------------------------------------------
// 今回の調教の横並び（設計書 3-4）
// ---------------------------------------------------------------------------

/// 横並びの表の1行。
class AiTrainingLineupRow {
  /// その馬の調教。
  final AiHorseTraining horse;

  /// 分けた組（所属、または「コース・馬場・距離」）。
  final String group;

  /// 並べる時計（速い順に並べる。無ければ null）。本数の表では本数。
  final double? sortValue;

  /// 表に入れる中身。
  final String text;

  const AiTrainingLineupRow({
    required this.horse,
    required this.group,
    required this.sortValue,
    required this.text,
  });

  /// 「馬番 馬名」。
  String get label => horse.label;
}

/// 今回の調教の横並び（取消の馬は入れない）。
class AiTrainingLineup {
  /// 1週前の坂路4F最速（所属別。速い順、同じなら馬番順）。
  final List<AiTrainingLineupRow> weekBeforeHanro4f;

  /// 1週前のウッド6F最速（所属別。速い順、同じなら馬番順）。
  final List<AiTrainingLineupRow> weekBeforeWood6f;

  /// 最終追い切り（コース・馬場・全体時計の距離別。全体時計の速い順、同じなら馬番順）。
  final List<AiTrainingLineupRow> finals;

  /// 乗り込み本数（多い順、同じなら馬番順）。調教が無い馬は入れない。
  final List<AiTrainingLineupRow> counts;

  /// 最終追い切りの併せ馬に「遅れ」の記録がある馬（馬番順）。
  final List<AiTrainingLineupRow> lateInPartner;

  const AiTrainingLineup({
    required this.weekBeforeHanro4f,
    required this.weekBeforeWood6f,
    required this.finals,
    required this.counts,
    required this.lateInPartner,
  });
}

/// 馬番の順（馬番の無い馬は後ろ）。
int _byNumber(AiHorseTraining a, AiHorseTraining b) {
  final x = a.runner.base.horseNumber;
  final y = b.runner.base.horseNumber;
  if (x == null && y == null) return 0;
  if (x == null) return 1;
  if (y == null) return -1;
  return x.compareTo(y);
}

/// 所属の並び（栗東・美浦・ほか）。
int _affiliationOrder(String g) {
  final i = aiTrainingAffiliations.indexOf(g);
  return i < 0 ? aiTrainingAffiliations.length : i;
}

/// 組ごとに、時計の速い順（少ない順。[descending] なら多い順）、同じなら馬番順に並べる。組は [groupOrder] の順。
List<AiTrainingLineupRow> _sortRows(
  List<AiTrainingLineupRow> rows,
  int Function(String a, String b) groupOrder, {
  bool descending = false,
}) {
  final sorted = [...rows];
  sorted.sort((a, b) {
    final g = groupOrder(a.group, b.group);
    if (g != 0) return g;
    final x = a.sortValue;
    final y = b.sortValue;
    if (x != null && y != null && x != y) return descending ? y.compareTo(x) : x.compareTo(y);
    if (x == null && y != null) return 1;
    if (x != null && y == null) return -1;
    return _byNumber(a.horse, b.horse);
  });
  return sorted;
}

/// 今回の調教の横並び（設計書 3-4 の1〜5）。[horses] は [aiBuildHorseTraining] の結果。取消の馬は入れない。
AiTrainingLineup aiBuildTrainingLineup(List<AiHorseTraining> horses) {
  final active = [for (final h in horses) if (!h.runner.base.isScratched) h]..sort(_byNumber);

  final hanro = <AiTrainingLineupRow>[];
  final wood = <AiTrainingLineupRow>[];
  final finals = <AiTrainingLineupRow>[];
  final counts = <AiTrainingLineupRow>[];
  final late = <AiTrainingLineupRow>[];
  for (final h in active) {
    final c = h.current;
    final wh = c.weekBeforeHanro4f;
    if (wh != null) {
      hanro.add(AiTrainingLineupRow(horse: h, group: wh.location, sortValue: wh.seconds, text: wh.timeFirstText));
    }
    final ww = c.weekBeforeWood6f;
    if (ww != null) {
      wood.add(AiTrainingLineupRow(horse: h, group: ww.location, sortValue: ww.seconds, text: ww.timeFirstText));
    }
    for (final s in c.finalSessions) {
      final overall = aiTrainingSessionOverall(s);
      final partners = aiTrainingPartnersText(s);
      final group = '${_orDash(s.courseRaw)}・${_orDash(s.trackCondition)}・${overall == null ? '時計なし' : '${overall.furlongs}F'}';
      finals.add(AiTrainingLineupRow(
        horse: h,
        group: group,
        sortValue: overall?.seconds,
        text: '${overall == null ? '-' : aiTrainingSecondsText(overall.seconds)}'
            '（${aiTrainingSecondsText(aiTrainingSessionLast1f(s))}） ${aiTrainingDayText(s.trainingDate)} '
            '脚色:${_orDash(s.trainingLoad)}${partners.isEmpty ? '' : ' 併せ:$partners'}',
      ));
      if (aiTrainingSessionHasLate(s)) {
        late.add(AiTrainingLineupRow(
          horse: h,
          group: '',
          sortValue: null,
          text: '${aiTrainingDayText(s.trainingDate)} ${_orDash(s.courseRaw)} 併せ:$partners',
        ));
      }
    }
    if (!c.isEmpty) {
      counts.add(AiTrainingLineupRow(
        horse: h,
        group: '',
        sortValue: c.totalCount.toDouble(),
        text: '${c.countText} 初日${c.firstDay == null ? '-' : aiTrainingDayText(c.firstDay)}',
      ));
    }
  }

  int byAffiliation(String a, String b) {
    final x = _affiliationOrder(a);
    final y = _affiliationOrder(b);
    return x != y ? x.compareTo(y) : a.compareTo(b);
  }

  // 最終追い切りの組は、頭数の多い組から（同じ頭数なら組の名前の順）。
  final groupSizes = <String, int>{};
  for (final r in finals) {
    groupSizes[r.group] = (groupSizes[r.group] ?? 0) + 1;
  }
  int bySize(String a, String b) {
    final c = groupSizes[b]!.compareTo(groupSizes[a]!);
    return c != 0 ? c : a.compareTo(b);
  }

  return AiTrainingLineup(
    weekBeforeHanro4f: _sortRows(hanro, byAffiliation),
    weekBeforeWood6f: _sortRows(wood, byAffiliation),
    finals: _sortRows(finals, bySize),
    counts: _sortRows(counts, (a, b) => 0, descending: true),
    lateInPartner: late,
  );
}
