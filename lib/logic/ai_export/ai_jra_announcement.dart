// lib/logic/ai_export/ai_jra_announcement.dart

// [追加] JRA発表の取り込みと表示 Step5: 追加データ・全データ・集計_当日に出す、JRA 発表の行と章、アプリの予報・計算の行を作る純粋な関数。値は JRA の文字のまま。画面・通信・保存には触れない (v.2026.12.19+26121905)

import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';
import 'package:hetaumakeiba_v2/utils/track_constants.dart';

/// JRA の発表が取れていないときの文字。
const String aiJraNotFetchedLabel = '未発表（JRAの発表をまだ取れていない）';

/// 表のセル・行の中に入れる文字を整える（縦線は全角の斜線に、改行は空白に）。
String _cell(String? v) {
  if (v == null) return '-';
  final s = v.replaceAll('|', '／').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  return s.isEmpty ? '-' : s;
}

String? _clean(String? v) {
  if (v == null) return null;
  final s = v.trim();
  return (s.isEmpty || s == '-') ? null : s;
}

String _atText(String asOfText) {
  final s = asOfText.trim();
  return s.isEmpty ? '' : '（$s）';
}

String _f1(double? v) => v == null ? '-' : v.toStringAsFixed(1);

String _two(int v) => v.toString().padLeft(2, '0');

String _dateTimeText(DateTime t) =>
    '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';

/// 発表1回分の1行の文字（例「12月18日（金曜）正午現在 天候 曇 / 芝 稍重 / ダート 重」）。
String _snapshotText(JraGoingSnapshot s) {
  final asOf = s.asOfText.trim().isEmpty ? '時点不明' : s.asOfText.trim();
  return '$asOf 天候 ${_cell(_clean(s.weather))} / 芝 ${_cell(_clean(s.turf))} / ダート ${_cell(_clean(s.dirt))}';
}

/// 「天候（JRA発表）」の行。天候が読めている発表のうちいちばん新しいもの。無ければ未発表の文字。
String aiJraWeatherLine(JraBabaMeeting? meeting, {String label = '天候（JRA発表）'}) {
  if (meeting != null) {
    for (final s in meeting.goingSnapshots.reversed) {
      final w = _clean(s.weather);
      if (w != null) return '- $label: ${_cell(w)}${_atText(s.asOfText)}';
    }
  }
  return '- $label: $aiJraNotFetchedLabel';
}

/// 「馬場（JRA発表）」の行。芝・ダートの両方を出す。どちらかが読めている発表のうちいちばん新しいもの。
String aiJraGoingLine(JraBabaMeeting? meeting, {String label = '馬場（JRA発表）'}) {
  if (meeting != null) {
    for (final s in meeting.goingSnapshots.reversed) {
      final turf = _clean(s.turf);
      final dirt = _clean(s.dirt);
      if (turf == null && dirt == null) continue;
      return '- $label: 芝 ${_cell(turf)} / ダート ${_cell(dirt)}${_atText(s.asOfText)}';
    }
  }
  return '- $label: $aiJraNotFetchedLabel';
}

/// 最新より前の発表の行（古い順に1行ずつ）。発表が1回だけ・無いときは空。
List<String> aiJraEarlierLines(JraBabaMeeting? meeting) {
  if (meeting == null || meeting.goingSnapshots.length < 2) return const [];
  final earlier = meeting.goingSnapshots.sublist(0, meeting.goingSnapshots.length - 1);
  return [for (final s in earlier) '- 前の発表: ${_snapshotText(s)}'];
}

/// レース概要に足す JRA 発表の行（天候・馬場・前の発表）。
List<String> aiJraOverviewLines(JraBabaMeeting? meeting) => [
      aiJraWeatherLine(meeting),
      aiJraGoingLine(meeting),
      ...aiJraEarlierLines(meeting),
    ];

/// 集計_当日に足す JRA 発表の行。そのレースの面（[surface]＝「芝」「ダ」）の馬場状態だけを出す。
/// 今回の馬場状態（4章・6章で使う値）の注記は、JRA の馬場状態が読めているときだけ付く。
List<String> aiJraTodayLines(JraBabaMeeting? meeting, String surface) {
  final isDirt = surface.contains('ダ');
  String? going;
  String goingAt = '';
  if (meeting != null) {
    for (final s in meeting.goingSnapshots.reversed) {
      final v = _clean(isDirt ? s.dirt : s.turf);
      if (v != null) {
        going = v;
        goingAt = _atText(s.asOfText);
        break;
      }
    }
  }
  final goingLabel = isDirt ? '馬場状態（JRA発表・ダート）' : '馬場状態（JRA発表・芝）';
  return [
    '- $goingLabel: ${going == null ? aiJraNotFetchedLabel : '${_cell(going)}$goingAt'}',
    aiJraWeatherLine(meeting),
    if (going != null) '- 今回の馬場状態（4章・6章で使う値）: ${_cell(going)}（JRA発表を使う）',
  ];
}

/// 集計_当日の4章・6章に使う、JRA の今回の面の馬場状態（芝は芝、ダートはダート）。読めなければ null。
String? aiJraGoingForSurface(JraBabaMeeting? meeting, String surface) {
  if (meeting == null) return null;
  final isDirt = surface.contains('ダ');
  for (final s in meeting.goingSnapshots.reversed) {
    final v = _clean(isDirt ? s.dirt : s.turf);
    if (v != null) return v;
  }
  return null;
}

/// 「天候（アプリ予報）」の行。発走時刻の予報の天気と取得時刻。取れていなければ理由つきの未取得の文字。
String aiAppForecastLine({
  required String? forecastWeatherText,
  required String? forecastFetchedAt,
  required String? startTime,
  required String? unavailableReason,
}) {
  final weather = _clean(forecastWeatherText);
  if (weather == null) {
    final reason = _clean(unavailableReason) ?? '未取得';
    return '- 天候（アプリ予報）: $reason';
  }
  final start = _clean(startTime);
  final fetched = _clean(forecastFetchedAt);
  return '- 天候（アプリ予報）: 発走${start == null ? '' : ' $start'} の予報 ${_cell(weather)}${fetched == null ? '' : '（取得 $fetched）'}';
}

/// 「馬場（アプリ計算）」の行。「含水率から ○○」（当日の測定の含水率から判定した馬場。障害は判定しない）と「予測 ○○」（予測のJRA基準）を並べる。
/// [measuredGoal]・[measured4c] は、そのレースの面の当日の含水率（ゴール前・4角）。当日の測定が無ければ null。
String aiAppGoingLine({
  required String venueCode,
  required bool isDirt,
  required bool isJump,
  required double? measuredGoal,
  required double? measured4c,
  required String? predictedCondition,
  required String? predictedLeaning,
  required double? predictedMoisture,
}) {
  final String measuredText;
  if (isJump) {
    measuredText = '含水率から: 障害のため判定しない';
  } else {
    final goal = measuredGoal ?? 0.0;
    final c4 = measured4c ?? 0.0;
    final moisture = goal > c4 ? goal : c4;
    if (moisture <= 0) {
      measuredText = '含水率から: 当日の測定なし';
    } else {
      final going = TrackConstants.evaluateTrackCondition(venueCode, isDirt ? 'ダ' : '芝', moisture);
      final surface = isDirt ? 'ダ' : '芝';
      measuredText = going == '不明'
          ? '含水率から: 判定できない'
          : '含水率から $going（当日の測定 ${surface}G ${_f1(measuredGoal)}% / 4C ${_f1(measured4c)}%）';
    }
  }
  final condition = _clean(predictedCondition);
  final String predictedText = (condition == null || predictedMoisture == null)
      ? '予測: 計算できない'
      : '予測 $condition${_clean(predictedLeaning) ?? ''}（予測含水率 ${_f1(predictedMoisture)}%）';
  return '- 馬場（アプリ計算）: $measuredText ／ $predictedText';
}

/// 追加データ・全データの章「JRA発表の開催情報」の行。取れていなければ「取得なし」の1行。
List<String> aiJraMeetingSectionLines(JraBabaMeeting? meeting) {
  final out = <String>['## JRA発表の開催情報（JRAの馬場情報ページ）'];
  if (meeting == null) {
    out.add('- 取得なし（JRAのページから取れていない）');
    out.add('');
    return out;
  }
  out.add('- 開催: ${_cell(meeting.venueName)} ${meeting.kai}回${meeting.nichi}日目（${_cell(meeting.raceDate)}）');
  out.add('- 取得: ${_dateTimeText(meeting.updatedAt)}（アプリがJRAのページを保存した時刻）');

  if (meeting.goingSnapshots.isNotEmpty) {
    out.add('');
    out.add('**馬場状態・天候の発表（古い順）**');
    out.add('| 発表の時点 | 天候 | 芝 | ダート |');
    out.add('|---|---|---|---|');
    for (final s in meeting.goingSnapshots) {
      out.add('| ${_cell(s.asOfText)} | ${_cell(_clean(s.weather))} | ${_cell(_clean(s.turf))} | ${_cell(_clean(s.dirt))} |');
    }
  }

  if (meeting.week.isNotEmpty) {
    final heads = [
      if (_clean(meeting.weekRangeText) != null) _cell(meeting.weekRangeText),
      if (_clean(meeting.weekAsOfText) != null) _cell(meeting.weekAsOfText),
    ];
    out.add('');
    out.add('**週間情報${heads.isEmpty ? '' : '（${heads.join('・')}）'}**');
    out.add('| 日付 | 天候 | 雨量(mm) | 芝コースの散水 |');
    out.add('|---|---|---|---|');
    for (final d in meeting.week) {
      out.add('| ${_cell(d.label)} | ${_cell(_clean(d.weather))} | ${_cell(_clean(d.rainMm))} | ${_cell(_clean(d.watering))} |');
    }
  }

  if (meeting.memos.isNotEmpty) {
    out.add('');
    out.add('**作業メモ**');
    for (final m in meeting.memos) {
      out.add('- ${_cell(m.postedDate)} ${_cell(m.course)}: ${_cell(m.text)}');
    }
  }

  final info = <String>[
    if (_clean(meeting.courseText) != null) '- 使用コース: ${_cell(meeting.courseText)}',
    if (meeting.turfLength.isNotEmpty)
      '- 芝丈（cm）: ${meeting.turfLength.map((r) => '${_cell(r.label)} 野芝 ${_cell(_clean(r.nojiba))} / 洋芝 ${_cell(_clean(r.yoshiba))}').join(' ／ ')}',
    if (_clean(meeting.turfConditionText) != null) '- 芝の状態: ${_cell(meeting.turfConditionText)}',
    if (_clean(meeting.photoDateText) != null) '- 芝コースの様子の撮影日: ${_cell(meeting.photoDateText)}',
  ];
  if (info.isNotEmpty) {
    out.add('');
    out.add('**芝丈・使用コース・芝の様子**');
    out.addAll(info);
  }
  out.add('');
  return out;
}
