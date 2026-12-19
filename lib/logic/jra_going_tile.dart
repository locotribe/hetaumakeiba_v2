// lib/logic/jra_going_tile.dart

// [追加] JRA発表の取り込みと表示 Step4: 出馬表のレース情報タブの天候・馬場タイルに出す JRA 発表の取り出しと、JRA のページを取り直すレースかどうかの判定。純粋な関数だけで、画面・通信・保存には触れない (v.2026.12.19+26121904)

import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';

/// タイルに出す JRA 発表の1項目（値と、その発表の時点の文字）。
class JraTileValue {
  /// 例「晴」「稍重」
  final String value;

  /// 発表の時点の文字。例「12月19日（土曜）8時現在」。読めていなければ空。
  final String asOfText;

  const JraTileValue({required this.value, required this.asOfText});

  /// タイルの小さい行に出す出典と時点。例「JRA 12月19日（土曜）8時現在」。時点が空なら「JRA発表」。
  String get sourceLabel => asOfText.isEmpty ? 'JRA発表' : 'JRA $asOfText';
}

String? _cleanValue(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed == '-') return null;
  return trimmed;
}

/// その開催日の JRA の天候の発表。天候が読めている発表のうち、いちばん新しいもの。無ければ null。
JraTileValue? pickJraWeather(JraBabaMeeting? meeting) {
  if (meeting == null) return null;
  for (final snapshot in meeting.goingSnapshots.reversed) {
    final value = _cleanValue(snapshot.weather);
    if (value != null) {
      return JraTileValue(value: value, asOfText: snapshot.asOfText.trim());
    }
  }
  return null;
}

/// そのレースの面（芝・ダート。障害は芝）の JRA の馬場状態の発表。その面が読めている発表のうち、いちばん新しいもの。
/// 面が分からないとき・発表が無いときは null。
JraTileValue? pickJraGoing(JraBabaMeeting? meeting, String? trackType) {
  if (meeting == null || trackType == null) return null;
  final bool isJump = trackType.contains('障');
  final bool isDirt = !isJump && trackType.contains('ダ');
  final bool isTurf = isJump || trackType.contains('芝');
  if (!isDirt && !isTurf) return null;
  for (final snapshot in meeting.goingSnapshots.reversed) {
    final value = _cleanValue(isDirt ? snapshot.dirt : snapshot.turf);
    if (value != null) {
      return JraTileValue(value: value, asOfText: snapshot.asOfText.trim());
    }
  }
  return null;
}

/// レース日の文字（例「2026年12月19日(土)」「2026-12-19」）を「2026-12-19」の形にする。読めない・存在しない日付は null。
String? jraRaceDateKey(String raceDate) {
  final match = RegExp(r'(\d{4})[^\d]*(\d{1,2})[^\d]*(\d{1,2})').firstMatch(raceDate);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return '${match.group(1)}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// 競馬場コードが JRA（札幌01〜小倉10）かどうか。地方競馬は JRA のページに無いので取りに行かない。
bool isJraVenueCode(String venueCode) {
  const codes = {'01', '02', '03', '04', '05', '06', '07', '08', '09', '10'};
  return codes.contains(venueCode);
}

/// JRA のページを取り直すレースかどうか。レース日（YYYY-MM-DD）が、今日から2日後までのとき true。過去のレース・3日以上先のレースは false（保存済みの値を読むだけ）。
bool shouldRefreshJra(String raceDateKey, DateTime now) {
  final race = DateTime.tryParse(raceDateKey);
  if (race == null) return false;
  final raceDay = DateTime.utc(race.year, race.month, race.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final diff = raceDay.difference(today).inDays;
  return diff >= 0 && diff <= 2;
}
