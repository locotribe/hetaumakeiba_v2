// lib/models/jra_baba_info_model.dart

// [追加] JRA発表の取り込みと表示 Step1: JRA 馬場情報ページから取った情報（馬場状態・天候の発表、週間情報、作業メモ、芝丈・使用コース・芝の様子、測定ごとの公式の馬場状態）を持つモデルと、端末内の保存の中身。DB・CSV・クラウド同期には触れない。値はJRAの文字のまま持つ (v.2026.12.19+26121901)

/// JRA の馬場状態・天候の発表1回分（例「12月18日（金曜）正午現在」）。
class JraGoingSnapshot {
  /// 発表の時点の文字（かっこは外す。例「12月18日（金曜）正午現在」）。読めなければ空。
  final String asOfText;
  final String? weather;
  final String? turf;
  final String? dirt;

  /// アプリが取得した時刻。
  final DateTime fetchedAt;

  const JraGoingSnapshot({
    required this.asOfText,
    required this.weather,
    required this.turf,
    required this.dirt,
    required this.fetchedAt,
  });

  Map<String, dynamic> toJson() => {
        'asOfText': asOfText,
        'weather': weather,
        'turf': turf,
        'dirt': dirt,
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  factory JraGoingSnapshot.fromJson(Map<String, dynamic> json) {
    return JraGoingSnapshot(
      asOfText: (json['asOfText'] as String?) ?? '',
      weather: json['weather'] as String?,
      turf: json['turf'] as String?,
      dirt: json['dirt'] as String?,
      fetchedAt: DateTime.tryParse((json['fetchedAt'] as String?) ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// 週間情報の1日分。
class JraWeekDay {
  /// 例「12日（土曜）」
  final String label;
  final String? weather;

  /// 雨量（ミリメートル）の文字。例「22.0」。空は null。
  final String? rainMm;

  /// 芝コースの散水の文字。例「なし」。空は null。
  final String? watering;

  const JraWeekDay({
    required this.label,
    required this.weather,
    required this.rainMm,
    required this.watering,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'weather': weather,
        'rainMm': rainMm,
        'watering': watering,
      };

  factory JraWeekDay.fromJson(Map<String, dynamic> json) {
    return JraWeekDay(
      label: (json['label'] as String?) ?? '',
      weather: json['weather'] as String?,
      rainMm: json['rainMm'] as String?,
      watering: json['watering'] as String?,
    );
  }
}

/// 作業メモの1件。
class JraWorkMemo {
  /// 掲載日の文字。例「12月18日」
  final String postedDate;

  /// 例「芝コース」「ダートコース」「障害コース」
  final String course;
  final String text;

  const JraWorkMemo({
    required this.postedDate,
    required this.course,
    required this.text,
  });

  Map<String, dynamic> toJson() => {
        'postedDate': postedDate,
        'course': course,
        'text': text,
      };

  factory JraWorkMemo.fromJson(Map<String, dynamic> json) {
    return JraWorkMemo(
      postedDate: (json['postedDate'] as String?) ?? '',
      course: (json['course'] as String?) ?? '',
      text: (json['text'] as String?) ?? '',
    );
  }
}

/// 芝丈の1行（芝・障害）。文字のまま持つ。
class JraTurfLengthRow {
  /// 例「芝」「障害」
  final String label;

  /// 野芝の芝丈の文字。例「6から8」。
  final String? nojiba;

  /// 洋芝の芝丈の文字。例「10から14」「なし」。
  final String? yoshiba;

  const JraTurfLengthRow({
    required this.label,
    required this.nojiba,
    required this.yoshiba,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'nojiba': nojiba,
        'yoshiba': yoshiba,
      };

  factory JraTurfLengthRow.fromJson(Map<String, dynamic> json) {
    return JraTurfLengthRow(
      label: (json['label'] as String?) ?? '',
      nojiba: json['nojiba'] as String?,
      yoshiba: json['yoshiba'] as String?,
    );
  }
}

/// JRA 馬場情報ページの1開催日分（競馬場ごとのページ）。
class JraBabaMeeting {
  /// 競馬場コード（札幌01〜小倉10）
  final String venueCode;
  final String venueName;
  final int kai;
  final int nichi;

  /// 開催日（YYYY-MM-DD）。ページの見出しの日付。
  final String raceDate;

  /// 馬場状態・天候の発表。古い順。同じ asOfText は1つにまとめる。
  final List<JraGoingSnapshot> goingSnapshots;

  /// 週間情報の期間の文字。例「12月11日（金曜）から12月20日（日曜）」
  final String? weekRangeText;

  /// 週間情報の時点の文字。例「12月19日（土曜）8時現在」
  final String? weekAsOfText;
  final List<JraWeekDay> week;
  final List<JraWorkMemo> memos;
  final List<JraTurfLengthRow> turfLength;

  /// 使用コースの文字。例「Aコース（内柵を最内に設置）」
  final String? courseText;

  /// 芝の状態の文字。
  final String? turfConditionText;

  /// 芝コースの様子の撮影日の文字。例「撮影日：12月16日（水曜）」
  final String? photoDateText;

  /// 最後に保存した時刻。
  final DateTime updatedAt;

  const JraBabaMeeting({
    required this.venueCode,
    required this.venueName,
    required this.kai,
    required this.nichi,
    required this.raceDate,
    required this.goingSnapshots,
    required this.weekRangeText,
    required this.weekAsOfText,
    required this.week,
    required this.memos,
    required this.turfLength,
    required this.courseText,
    required this.turfConditionText,
    required this.photoDateText,
    required this.updatedAt,
  });

  /// いちばん新しい発表（無ければ null）。
  JraGoingSnapshot? get latestGoing =>
      goingSnapshots.isEmpty ? null : goingSnapshots.last;

  JraBabaMeeting copyWithGoingSnapshots(List<JraGoingSnapshot> snapshots) {
    return JraBabaMeeting(
      venueCode: venueCode,
      venueName: venueName,
      kai: kai,
      nichi: nichi,
      raceDate: raceDate,
      goingSnapshots: snapshots,
      weekRangeText: weekRangeText,
      weekAsOfText: weekAsOfText,
      week: week,
      memos: memos,
      turfLength: turfLength,
      courseText: courseText,
      turfConditionText: turfConditionText,
      photoDateText: photoDateText,
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'venueCode': venueCode,
        'venueName': venueName,
        'kai': kai,
        'nichi': nichi,
        'raceDate': raceDate,
        'goingSnapshots': goingSnapshots.map((e) => e.toJson()).toList(),
        'weekRangeText': weekRangeText,
        'weekAsOfText': weekAsOfText,
        'week': week.map((e) => e.toJson()).toList(),
        'memos': memos.map((e) => e.toJson()).toList(),
        'turfLength': turfLength.map((e) => e.toJson()).toList(),
        'courseText': courseText,
        'turfConditionText': turfConditionText,
        'photoDateText': photoDateText,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory JraBabaMeeting.fromJson(Map<String, dynamic> json) {
    List<T> readList<T>(String key, T Function(Map<String, dynamic>) fromJson) {
      final raw = json[key];
      if (raw is! List) return <T>[];
      return raw
          .whereType<Map>()
          .map((e) => fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return JraBabaMeeting(
      venueCode: (json['venueCode'] as String?) ?? '',
      venueName: (json['venueName'] as String?) ?? '',
      kai: (json['kai'] as num?)?.toInt() ?? 0,
      nichi: (json['nichi'] as num?)?.toInt() ?? 0,
      raceDate: (json['raceDate'] as String?) ?? '',
      goingSnapshots: readList('goingSnapshots', JraGoingSnapshot.fromJson),
      weekRangeText: json['weekRangeText'] as String?,
      weekAsOfText: json['weekAsOfText'] as String?,
      week: readList('week', JraWeekDay.fromJson),
      memos: readList('memos', JraWorkMemo.fromJson),
      turfLength: readList('turfLength', JraTurfLengthRow.fromJson),
      courseText: json['courseText'] as String?,
      turfConditionText: json['turfConditionText'] as String?,
      photoDateText: json['photoDateText'] as String?,
      updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// 測定ごとの公式の馬場状態（含水率のマークの位置）。値は hard=良・wet=稍重・soft=重・heavy=不良。
class JraMeasurementState {
  final String venueCode;

  /// 測定日（YYYY-MM-DD）
  final String date;

  /// 測定時刻の文字。例「12月19日（土曜）6時00分」
  final String timeText;
  final String? turfGoal;
  final String? turf4c;
  final String? dirtGoal;
  final String? dirt4c;

  /// 含水率の注記の文字（「特になし」のときは null）。
  final String? cautionText;

  const JraMeasurementState({
    required this.venueCode,
    required this.date,
    required this.timeText,
    required this.turfGoal,
    required this.turf4c,
    required this.dirtGoal,
    required this.dirt4c,
    required this.cautionText,
  });

  /// 芝の公式の馬場状態（ゴール前を優先）。
  String? get turfState => turfGoal ?? turf4c;

  /// ダートの公式の馬場状態（ゴール前を優先）。
  String? get dirtState => dirtGoal ?? dirt4c;

  /// hard/wet/soft/heavy を「良・稍重・重・不良」にする。それ以外は null。
  static String? stateLabel(String? state) {
    switch (state) {
      case 'hard':
        return '良';
      case 'wet':
        return '稍重';
      case 'soft':
        return '重';
      case 'heavy':
        return '不良';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'venueCode': venueCode,
        'date': date,
        'timeText': timeText,
        'turfGoal': turfGoal,
        'turf4c': turf4c,
        'dirtGoal': dirtGoal,
        'dirt4c': dirt4c,
        'cautionText': cautionText,
      };

  factory JraMeasurementState.fromJson(Map<String, dynamic> json) {
    return JraMeasurementState(
      venueCode: (json['venueCode'] as String?) ?? '',
      date: (json['date'] as String?) ?? '',
      timeText: (json['timeText'] as String?) ?? '',
      turfGoal: json['turfGoal'] as String?,
      turf4c: json['turf4c'] as String?,
      dirtGoal: json['dirtGoal'] as String?,
      dirt4c: json['dirt4c'] as String?,
      cautionText: json['cautionText'] as String?,
    );
  }
}

/// 端末内（shared_preferences の1キー）に保存する中身。変更のたびに新しいインスタンスを返す。
class JraBabaStoreData {
  /// キー「競馬場コード_開催日」
  final Map<String, JraBabaMeeting> meetings;

  /// キー「競馬場コード_測定日」
  final Map<String, JraMeasurementState> states;
  final DateTime? lastFetchedAt;

  const JraBabaStoreData({
    this.meetings = const {},
    this.states = const {},
    this.lastFetchedAt,
  });

  static String meetingKey(String venueCode, String raceDate) =>
      '${venueCode}_$raceDate';

  static String stateKey(String venueCode, String date) =>
      '${venueCode}_$date';

  /// 開催日の情報を足す。同じ競馬場・開催日があれば、馬場状態・天候の発表は古いものと合わせる
  /// （同じ時点の文字は新しいほうにし、古い順に並べる）。そのほかの項目は新しいもので置き換える。
  JraBabaStoreData withMeeting(JraBabaMeeting incoming) {
    final key = meetingKey(incoming.venueCode, incoming.raceDate);
    final existing = meetings[key];
    var merged = incoming;
    if (existing != null) {
      final byAsOf = <String, JraGoingSnapshot>{
        for (final s in existing.goingSnapshots) s.asOfText: s,
      };
      for (final s in incoming.goingSnapshots) {
        byAsOf[s.asOfText] = s;
      }
      final list = byAsOf.values.toList()
        ..sort((a, b) => a.fetchedAt.compareTo(b.fetchedAt));
      merged = incoming.copyWithGoingSnapshots(list);
    }
    return JraBabaStoreData(
      meetings: {...meetings, key: merged},
      states: states,
      lastFetchedAt: lastFetchedAt,
    );
  }

  /// 測定ごとの公式の馬場状態を足す。同じ競馬場・測定日は新しいもので置き換える。
  JraBabaStoreData withStates(List<JraMeasurementState> incoming) {
    final next = {...states};
    for (final s in incoming) {
      next[stateKey(s.venueCode, s.date)] = s;
    }
    return JraBabaStoreData(
      meetings: meetings,
      states: next,
      lastFetchedAt: lastFetchedAt,
    );
  }

  JraBabaStoreData withLastFetchedAt(DateTime time) {
    return JraBabaStoreData(
      meetings: meetings,
      states: states,
      lastFetchedAt: time,
    );
  }

  /// 開催日・測定日が [keepDays] 日より前のものを消す。日付が読めないものも消す。
  JraBabaStoreData pruned(DateTime now, {int keepDays = 45}) {
    final limit = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: keepDays));
    bool keep(String ymd) {
      final d = DateTime.tryParse(ymd);
      return d != null && !d.isBefore(limit);
    }

    return JraBabaStoreData(
      meetings: {
        for (final e in meetings.entries)
          if (keep(e.value.raceDate)) e.key: e.value,
      },
      states: {
        for (final e in states.entries)
          if (keep(e.value.date)) e.key: e.value,
      },
      lastFetchedAt: lastFetchedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'meetings': {for (final e in meetings.entries) e.key: e.value.toJson()},
        'states': {for (final e in states.entries) e.key: e.value.toJson()},
        'lastFetchedAt': lastFetchedAt?.toIso8601String(),
      };

  /// 壊れた中身や古い形でも例外にせず、読める分だけ読む。
  factory JraBabaStoreData.fromJson(Map<String, dynamic> json) {
    final meetings = <String, JraBabaMeeting>{};
    final rawMeetings = json['meetings'];
    if (rawMeetings is Map) {
      rawMeetings.forEach((key, value) {
        if (key is String && value is Map) {
          try {
            meetings[key] =
                JraBabaMeeting.fromJson(Map<String, dynamic>.from(value));
          } catch (_) {}
        }
      });
    }
    final states = <String, JraMeasurementState>{};
    final rawStates = json['states'];
    if (rawStates is Map) {
      rawStates.forEach((key, value) {
        if (key is String && value is Map) {
          try {
            states[key] =
                JraMeasurementState.fromJson(Map<String, dynamic>.from(value));
          } catch (_) {}
        }
      });
    }
    return JraBabaStoreData(
      meetings: meetings,
      states: states,
      lastFetchedAt: DateTime.tryParse((json['lastFetchedAt'] as String?) ?? ''),
    );
  }
}
