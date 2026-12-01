// lib/logic/jra_lap/jra_lap_result_matcher.dart

// [追加] 各馬ラップ（JRA公式PDF） Step3: 読み取った表の行とレース結果の馬を結び付け、答え合わせをして保存する形にする (v.2026.12.2+26120203)

import 'package:hetaumakeiba_v2/models/horse_past_race_extra_model.dart';
import 'package:hetaumakeiba_v2/models/horse_race_lap_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';

/// 完走した馬1頭（着順の順に並べて表の行と結び付ける）。
class JraLapFinisher {
  final int rank;
  final String horseNumber;
  final String horseId;

  /// 走破タイム（秒）。読めなければ null
  final double? time;

  const JraLapFinisher(this.rank, this.horseNumber, this.horseId, this.time);
}

/// 表の行とレース結果の結び付け・答え合わせ。通信も OCR もしない。
class JraLapResultMatcher {
  JraLapResultMatcher._();

  /// 答え合わせの許し幅（秒）。区間ラップの合計と走破タイムがこれ以内なら合格。
  static const double tolerance = 0.05;

  /// レース情報（例: 「芝左2400m / …」「15:40発走 / 芝2400m 左 C / 良 / …」）から距離（m）を読む。読めなければ null。
  static int? distanceOf(String raceInfo) {
    final m = RegExp(r'(\d{3,4})m').firstMatch(raceInfo);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  /// 「2:22.7」「58.9」を秒にする。読めなければ null。
  static double? parseTime(String text) {
    final t = text.trim();
    final m = RegExp(r'^(\d+):(\d{1,2}(?:\.\d)?)$').firstMatch(t);
    if (m != null) return int.parse(m.group(1)!) * 60 + double.parse(m.group(2)!);
    return double.tryParse(t);
  }

  /// 着順が数字の馬だけを、着順の順に返す（中止・除外・取消は入れない）。
  static List<JraLapFinisher> finishersOf(RaceResult result) {
    final list = <JraLapFinisher>[];
    for (final h in result.horseResults) {
      final rank = int.tryParse(h.rank.trim());
      if (rank == null) continue;
      list.add(JraLapFinisher(rank, h.horseNumber.trim(), h.horseId, parseTime(h.time)));
    }
    list.sort((a, b) => a.rank.compareTo(b.rank));
    return list;
  }

  /// 区間ラップの合計と走破タイムが合うか。
  static bool totalMatches(List<double> laps, double? time) {
    if (time == null || laps.isEmpty) return false;
    final total = laps.fold<double>(0, (a, b) => a + b);
    return (total - time).abs() <= tolerance + 1e-9;
  }

  /// 表の行（上から）を完走馬（着順の順）と結び付け、保存する形にする。
  /// 区間が1つでも読めなかった行は入れない。合計が走破タイムと合わない行は checkOk=false で入れる。
  static List<HorseRaceLap> buildLaps({
    required String raceId,
    required List<List<double?>> tableLaps,
    required List<double?> firstSpeeds,
    required List<double?> lastSpeeds,
    required List<JraLapFinisher> finishers,
    required List<int> distances,
    required String pdfUrl,
    required String fetchedAt,
  }) {
    final result = <HorseRaceLap>[];
    final n = tableLaps.length < finishers.length ? tableLaps.length : finishers.length;
    for (int i = 0; i < n; i++) {
      final row = tableLaps[i];
      if (row.length != distances.length || row.any((v) => v == null)) continue;
      final laps = row.cast<double>();
      final f = finishers[i];
      result.add(HorseRaceLap(
        raceId: raceId,
        horseNumber: f.horseNumber,
        horseId: f.horseId,
        finishRank: f.rank,
        distances: distances,
        laps: laps,
        firstMaxSpeed: i < firstSpeeds.length ? firstSpeeds[i] : null,
        lastMaxSpeed: i < lastSpeeds.length ? lastSpeeds[i] : null,
        checkOk: totalMatches(laps, f.time),
        pdfUrl: pdfUrl,
        fetchedAt: fetchedAt,
      ));
    }
    return result;
  }

  /// レース結果の「ラップ:」の行からレース全体のラップを読む。無ければ null。
  static List<double>? raceLapsOf(RaceResult result) {
    for (final line in result.lapTimes) {
      final t = line.trim();
      if (!t.startsWith('ラップ')) continue;
      final values = t
          .split(':')
          .last
          .split('-')
          .map((s) => double.tryParse(s.trim()))
          .whereType<double>()
          .toList();
      if (values.isNotEmpty) return values;
    }
    return null;
  }

  /// 答え合わせに通った馬だけ、過去走の追加情報（netkeiba の個別ラップと同じ欄）の形にする。JRA の値を優先して上書きする。
  static List<HorsePastRaceExtra> pastRaceExtrasOf(List<HorseRaceLap> laps, RaceResult result) {
    final raceLaps = raceLapsOf(result);
    return [
      for (final lap in laps)
        if (lap.checkOk && lap.horseId.isNotEmpty)
          HorsePastRaceExtra(
            horseId: lap.horseId,
            raceId: lap.raceId,
            individualLaps: lap.laps,
            raceLaps: raceLaps,
            individualFirst3f: lap.first3f,
            individualLast3f: lap.last3f,
            individualFirst5f: lap.first5f,
            individualLast5f: lap.last5f,
            lapPageFetchedAt: lap.fetchedAt,
          ),
    ];
  }
}
