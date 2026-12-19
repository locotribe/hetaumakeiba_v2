// lib/logic/jra_same_day_parser.dart

// [追加] JRA発表の取り込みと表示 Step6: JRA 馬場情報ページの「当日の発表」（天候・芝・ダートの馬場状態）を読む純粋関数。ページの文字には前日の発表しか無く、当日の発表はページを開いたあとに JavaScript が別のデータ（POST /JRADB/accessJ.html の JSON）から書き込むため、そのデータを読む。通信・保存・画面には触れない。読めないときは null か元のまま返し、例外にしない (v.2026.12.19+26121906)

import 'dart:convert';

import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';

const List<String> _kJraWeekdayNames = ['月', '火', '水', '木', '金', '土', '日'];

String? _cleanValue(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed == '-') return null;
  return trimmed;
}

/// 当日の発表のデータ（JSON の文字）から、馬場 [course]（A・B・C…。ページの `data-current-course`）・開催日 [raceDate]（YYYY-MM-DD）の発表を1件読む。
/// 該当する項目が無い・天候も芝もダートも空・JSON が読めないときは null。
/// 発表の時点の文字は「12月19日（土曜）当日」の形にする。
JraGoingSnapshot? parseJraSameDaySnapshot(
  String? json, {
  required String course,
  required String raceDate,
  required DateTime fetchedAt,
}) {
  if (json == null || json.trim().isEmpty || course.isEmpty) return null;
  final ymd = raceDate.replaceAll('-', '');
  if (ymd.length != 8) return null;
  try {
    final decoded = jsonDecode(json);
    if (decoded is! Map) return null;
    final list = decoded['kaisai_info'];
    if (list is! List) return null;
    for (final item in list) {
      if (item is! Map) continue;
      if (item['sort'] != course) continue;
      if (item['kaisai_ymd'] != ymd) continue;
      final weather = _cleanValue(item['weather']);
      final turf = _cleanValue(item['ba_s']);
      final dirt = _cleanValue(item['ba_d']);
      if (weather == null && turf == null && dirt == null) return null;
      final date = DateTime(
        int.parse(ymd.substring(0, 4)),
        int.parse(ymd.substring(4, 6)),
        int.parse(ymd.substring(6, 8)),
      );
      final weekday = _kJraWeekdayNames[date.weekday - 1];
      return JraGoingSnapshot(
        asOfText: '${date.month}月${date.day}日（$weekday曜）当日',
        weather: weather,
        turf: turf,
        dirt: dirt,
        fetchedAt: fetchedAt,
      );
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// 開催日の情報 [meeting]（ページの文字から読んだもの）に、当日の発表を足して返す。
/// [blockId] はページの含水率のブロックID（rcA など。先頭の rc を外したものが course）。読めない・該当が無いときは [meeting] をそのまま返す。
/// 足した発表は、発表の一覧の最後（いちばん新しい）になる。
JraBabaMeeting addJraSameDaySnapshot(
  JraBabaMeeting meeting,
  String? json, {
  required String? blockId,
  required DateTime fetchedAt,
}) {
  if (blockId == null || !blockId.startsWith('rc')) return meeting;
  final snapshot = parseJraSameDaySnapshot(
    json,
    course: blockId.substring(2),
    raceDate: meeting.raceDate,
    fetchedAt: fetchedAt,
  );
  if (snapshot == null) return meeting;
  return meeting.copyWithGoingSnapshots([...meeting.goingSnapshots, snapshot]);
}
