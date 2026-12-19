// lib/logic/track_condition_header.dart

// [追加] JRA発表の取り込みと表示 Step7: 馬場状態ページのカード上部に出す JRA 発表の馬場状態の文字と、出馬表のレース情報に出すアプリ予測の馬場の文字をつくる純粋関数。画面・通信・保存には触れない (v.2026.12.19+26121907)

import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';

/// ある開催日の、JRA 発表の芝・ダートの馬場状態。読めていない面は null。
class JraDayGoing {
  final String? turf;
  final String? dirt;

  const JraDayGoing({required this.turf, required this.dirt});
}

String? _cleanValue(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed == '-') return null;
  return trimmed;
}

/// 開催日（YYYY-MM-DD）→ JRA 発表の芝・ダートの馬場状態。[meetings] のうち競馬場コードが [venueCode] のものだけを使う。
/// 発表が複数あるときは、芝・ダートそれぞれ、読めている発表のうちいちばん新しいものを使う。どちらも読めない開催日は入れない。
Map<String, JraDayGoing> latestJraGoingByDate(
  Iterable<JraBabaMeeting> meetings,
  String venueCode,
) {
  final result = <String, JraDayGoing>{};
  for (final meeting in meetings) {
    if (meeting.venueCode != venueCode) continue;
    String? turf;
    String? dirt;
    for (final s in meeting.goingSnapshots.reversed) {
      turf ??= _cleanValue(s.turf);
      dirt ??= _cleanValue(s.dirt);
      if (turf != null && dirt != null) break;
    }
    if (turf == null && dirt == null) continue;
    result[meeting.raceDate] = JraDayGoing(turf: turf, dirt: dirt);
  }
  return result;
}

/// 馬場状態ページのカード上部の文字（例「芝: 良 ダ: 稍重」）。JRA 発表の値だけを使う。
/// [announced]（その日の開催の発表）を先に使い、読めていない面は [officialTurf]・[officialDirt]（その日の測定の公式の馬場状態）で補う。それも無い面は「-」。
String buildTrackConditionHeaderText({
  required JraDayGoing? announced,
  required String? officialTurf,
  required String? officialDirt,
}) {
  final turf = _cleanValue(announced?.turf) ?? _cleanValue(officialTurf) ?? '-';
  final dirt = _cleanValue(announced?.dirt) ?? _cleanValue(officialDirt) ?? '-';
  return '芝: $turf ダ: $dirt';
}

/// アプリ予測の馬場の文字（例「良（稍重寄り）」）。[leaning] は予測の寄り（「(稍重寄り)」の形。無ければ空）。
String formatAppPredictedGoing(String condition, String leaning) {
  final c = condition.trim();
  final l = leaning.replaceAll(RegExp(r'[()（）]'), '').trim();
  if (l.isEmpty) return c;
  return '$c（$l）';
}
