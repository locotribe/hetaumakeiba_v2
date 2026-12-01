// lib/models/horse_race_lap_model.dart

// [追加] 各馬ラップ（JRA公式PDF） Step1: JRA 公式の各馬ラップ（PDF から読んだ値）1頭分と、レースごとの取得の状態 (v.2026.12.2+26120201)

/// JRA 公式の各馬ラップ（1レース × 1頭）。horse_race_laps テーブルの1行に対応する。
/// 区間ラップと最高速度だけを持ち、前半3F・上がり3F などは区間ラップから計算する。
class HorseRaceLap {
  /// レースID（netkeiba の12桁）
  final String raceId;

  /// 馬番
  final String horseNumber;

  /// 馬ID（レース結果から）
  final String horseId;

  /// 着順
  final int finishRank;

  /// 区間の終わりの地点（m）。例: [200, 400, …, 2400]。2500m なら [100, 300, …, 2500]
  final List<int> distances;

  /// 区間ラップ（秒）。distances と同じ数
  final List<double> laps;

  /// 前半最高速度（km/h）。読めなければ null
  final double? firstMaxSpeed;

  /// 後半最高速度（km/h）。読めなければ null
  final double? lastMaxSpeed;

  /// 区間ラップの合計がレース結果の走破タイムと合ったか
  final bool checkOk;

  /// 出どころ（'jra_pdf'）
  final String source;

  /// 取り込んだ PDF の URL
  final String pdfUrl;

  /// 取り込んだ日時（ISO 8601）
  final String fetchedAt;

  const HorseRaceLap({
    required this.raceId,
    required this.horseNumber,
    required this.horseId,
    required this.finishRank,
    required this.distances,
    required this.laps,
    this.firstMaxSpeed,
    this.lastMaxSpeed,
    required this.checkOk,
    this.source = 'jra_pdf',
    required this.pdfUrl,
    required this.fetchedAt,
  });

  /// 区間がすべて 200m か（最初の区間が 200m で始まるか）。違う距離（2500m など）は前半の値を出さない。
  bool get startsAt200 => distances.isNotEmpty && distances.first == 200;

  /// 先頭から n 区間の合計（0.1秒単位で丸める）。区間が足りなければ null。
  double? _sumFirst(int n) {
    if (laps.length < n) return null;
    return _round1(laps.take(n).fold<double>(0, (a, b) => a + b));
  }

  /// 最後の n 区間の合計（0.1秒単位で丸める）。区間が足りなければ null。
  double? _sumLast(int n) {
    if (laps.length < n) return null;
    return _round1(laps.skip(laps.length - n).fold<double>(0, (a, b) => a + b));
  }

  static double _round1(double v) => (v * 10).round() / 10;

  /// 走破タイム（区間ラップの合計・秒）
  double get totalTime => _round1(laps.fold<double>(0, (a, b) => a + b));

  /// 前半3F（最初の3区間）。最初の区間が 200m でなければ null
  double? get first3f => startsAt200 ? _sumFirst(3) : null;

  /// 前半5F＝1000m 通過（最初の5区間）。最初の区間が 200m でなければ null
  double? get first5f => startsAt200 ? _sumFirst(5) : null;

  /// 上がり4F（最後の4区間）
  double? get last4f => _sumLast(4);

  /// 上がり3F（最後の3区間）
  double? get last3f => _sumLast(3);

  /// 上がり2F（最後の2区間）
  double? get last2f => _sumLast(2);

  /// 上がり5F（最後の5区間）
  double? get last5f => _sumLast(5);

  /// horse_race_laps テーブルの1行にする。
  Map<String, Object?> toMap() {
    return {
      'race_id': raceId,
      'horse_number': horseNumber,
      'horse_id': horseId,
      'finish_rank': finishRank,
      'distances': distances.join(','),
      'laps': laps.map((v) => v.toStringAsFixed(1)).join(','),
      'first_max_speed': firstMaxSpeed,
      'last_max_speed': lastMaxSpeed,
      'check_ok': checkOk ? 1 : 0,
      'source': source,
      'pdf_url': pdfUrl,
      'fetched_at': fetchedAt,
    };
  }

  /// horse_race_laps テーブルの1行を読む。読めなければ null。
  static HorseRaceLap? fromMap(Map<String, Object?> map) {
    final raceId = map['race_id'];
    final horseNumber = map['horse_number'];
    final horseId = map['horse_id'];
    final finishRank = map['finish_rank'];
    final distancesText = map['distances'];
    final lapsText = map['laps'];
    if (raceId is! String ||
        horseNumber is! String ||
        horseId is! String ||
        finishRank is! int ||
        distancesText is! String ||
        lapsText is! String) {
      return null;
    }
    final distances = <int>[];
    for (final part in distancesText.split(',')) {
      final v = int.tryParse(part.trim());
      if (v == null) return null;
      distances.add(v);
    }
    final laps = <double>[];
    for (final part in lapsText.split(',')) {
      final v = double.tryParse(part.trim());
      if (v == null) return null;
      laps.add(v);
    }
    if (laps.isEmpty || laps.length != distances.length) return null;
    return HorseRaceLap(
      raceId: raceId,
      horseNumber: horseNumber,
      horseId: horseId,
      finishRank: finishRank,
      distances: distances,
      laps: laps,
      firstMaxSpeed: (map['first_max_speed'] as num?)?.toDouble(),
      lastMaxSpeed: (map['last_max_speed'] as num?)?.toDouble(),
      checkOk: map['check_ok'] == 1,
      source: (map['source'] as String?) ?? 'jra_pdf',
      pdfUrl: (map['pdf_url'] as String?) ?? '',
      fetchedAt: (map['fetched_at'] as String?) ?? '',
    );
  }

  /// 距離（m）から区間の終わりの地点を作る。最後が距離で、そこから 200m ずつ戻る。
  /// 例: 2400 → [200, …, 2400]、2500 → [100, 300, …, 2500]。距離が 0 以下なら空。
  static List<int> distancesFor(int distance) {
    if (distance <= 0) return const [];
    final result = <int>[];
    for (int d = distance; d > 0; d -= 200) {
      result.insert(0, d);
    }
    return result;
  }
}

/// JRA の各馬ラップの取得の状態。
enum JraLapFetchState {
  /// 取り込んだ
  done,

  /// 一覧ページにこのレースの PDF が無かった
  noPdf,

  /// 取りに行ったが、読み取りなどに失敗した
  failed,
}

/// レースごとの JRA の各馬ラップの取得の状態。jra_lap_fetch_status テーブルの1行に対応する。
class JraLapFetchStatus {
  /// レースID
  final String raceId;

  /// 状態
  final JraLapFetchState state;

  /// 失敗した回数
  final int tries;

  /// 最後に確かめた日時（ISO 8601）
  final String checkedAt;

  /// 失敗の理由など（短く）。無ければ空
  final String note;

  const JraLapFetchStatus({
    required this.raceId,
    required this.state,
    this.tries = 0,
    required this.checkedAt,
    this.note = '',
  });

  static String _stateToText(JraLapFetchState state) {
    switch (state) {
      case JraLapFetchState.done:
        return 'done';
      case JraLapFetchState.noPdf:
        return 'no_pdf';
      case JraLapFetchState.failed:
        return 'failed';
    }
  }

  static JraLapFetchState? _stateFromText(Object? text) {
    switch (text) {
      case 'done':
        return JraLapFetchState.done;
      case 'no_pdf':
        return JraLapFetchState.noPdf;
      case 'failed':
        return JraLapFetchState.failed;
      default:
        return null;
    }
  }

  /// jra_lap_fetch_status テーブルの1行にする。
  Map<String, Object?> toMap() {
    return {
      'race_id': raceId,
      'state': _stateToText(state),
      'tries': tries,
      'checked_at': checkedAt,
      'note': note,
    };
  }

  /// jra_lap_fetch_status テーブルの1行を読む。読めなければ null。
  static JraLapFetchStatus? fromMap(Map<String, Object?> map) {
    final raceId = map['race_id'];
    final state = _stateFromText(map['state']);
    final checkedAt = map['checked_at'];
    if (raceId is! String || state == null || checkedAt is! String) return null;
    return JraLapFetchStatus(
      raceId: raceId,
      state: state,
      tries: (map['tries'] as int?) ?? 0,
      checkedAt: checkedAt,
      note: (map['note'] as String?) ?? '',
    );
  }
}
