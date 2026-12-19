// lib/logic/jra_baba_info_parser.dart

// [追加] JRA発表の取り込みと表示 Step1: JRA 馬場情報ページ（index.html〜index4.html と _data_moist.html）のHTMLの文字を読む純粋関数。通信・保存・画面には触れない。読めない項目は null か空で返し、例外にしない (v.2026.12.19+26121901)

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;
import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';

/// 競馬場名 → 競馬場コード（トラックの馬場IDと同じ。札幌01〜小倉10）。
const Map<String, String> kJraVenueCodes = {
  '札幌': '01',
  '函館': '02',
  '福島': '03',
  '新潟': '04',
  '東京': '05',
  '中山': '06',
  '中京': '07',
  '京都': '08',
  '阪神': '09',
  '小倉': '10',
};

String _clean(String? text) =>
    (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

String? _orNull(String? text) {
  final cleaned = _clean(text);
  return cleaned.isEmpty ? null : cleaned;
}

String? _textOf(dom.Element? element) => _orNull(element?.text);

/// 「（12月18日（金曜）正午現在）」のように全体がかっこで囲まれていれば、外側のかっこを外す。
String _stripOuterParens(String text) {
  final cleaned = _clean(text);
  if (cleaned.startsWith('（') && cleaned.endsWith('）') && cleaned.length >= 2) {
    return cleaned.substring(1, cleaned.length - 1).trim();
  }
  return cleaned;
}

/// 馬場状態の欄（`.cell.turf` など）から、見出しが [label] の項目の値を読む。見出しが合う項目が無ければ最初の項目。
String? _goingValueOf(dom.Element? cell, String label) {
  if (cell == null) return null;
  final units = cell.querySelectorAll('.data_list_unit');
  if (units.isEmpty) return null;
  dom.Element unit = units.first;
  for (final u in units) {
    if (_clean(u.querySelector('.head')?.text) == label) {
      unit = u;
      break;
    }
  }
  return _textOf(unit.querySelector('.content p'));
}

/// 馬場情報ページの `#baba` の `data-current-course`（A・B・C…）から、含水率のデータファイルのブロックID（rcA…）を作る。読めなければ null。
String? parseJraBabaBlockId(String html) {
  final baba = parser.parse(html).querySelector('#baba');
  final course = _orNull(baba?.attributes['data-current-course']);
  if (course == null) return null;
  return 'rc$course';
}

/// 馬場情報ページ（競馬場1つ分）のHTMLから、開催日の情報を読む。
/// `#baba`・見出し（第N回○○競馬第N日と日付）・競馬場名が読めなければ null。
/// 馬場状態・天候の発表は、取得時刻 [fetchedAt] をつけた1件だけ入れる（ページに発表の欄が無ければ空）。
JraBabaMeeting? parseJraBabaIndex(String html, {required DateTime fetchedAt}) {
  final doc = parser.parse(html);
  if (doc.querySelector('#baba') == null) return null;

  final heading = _clean(doc.querySelector('#condition .contents_header h2')?.text);
  final nameMatch =
      RegExp(r'第\s*(\d+)\s*回\s*(.+?)\s*競馬\s*第\s*(\d+)\s*日').firstMatch(heading);
  final dateMatch = RegExp(r'(\d{4})年(\d{1,2})月(\d{1,2})日').firstMatch(heading);
  if (nameMatch == null || dateMatch == null) return null;

  final venueName = nameMatch.group(2)!.trim();
  final venueCode = kJraVenueCodes[venueName];
  if (venueCode == null) return null;
  final raceDate =
      '${dateMatch.group(1)}-${dateMatch.group(2)!.padLeft(2, '0')}-${dateMatch.group(3)!.padLeft(2, '0')}';

  // 馬場状態・天候の発表
  final goingSnapshots = <JraGoingSnapshot>[];
  final conditionBlock = doc.querySelector('#course_condition');
  if (conditionBlock != null) {
    final asOfText =
        _stripOuterParens(conditionBlock.querySelector('.block_header .time')?.text ?? '');
    final weather =
        _textOf(conditionBlock.querySelector('.cell.weather')?.querySelector('strong'));
    final turf = _goingValueOf(conditionBlock.querySelector('.cell.turf'), '芝');
    final dirt = _goingValueOf(conditionBlock.querySelector('.cell.dirt'), 'ダート');
    if (asOfText.isNotEmpty || weather != null || turf != null || dirt != null) {
      goingSnapshots.add(JraGoingSnapshot(
        asOfText: asOfText,
        weather: weather,
        turf: turf,
        dirt: dirt,
        fetchedAt: fetchedAt,
      ));
    }
  }

  // 週間情報
  String? weekRangeText;
  String? weekAsOfText;
  final week = <JraWeekDay>[];
  final weekTable = doc.querySelector('#week_info table');
  if (weekTable != null) {
    weekRangeText = _textOf(weekTable.querySelector('caption .main'));
    weekAsOfText = _textOf(weekTable.querySelector('caption .opt'));
    final headerCells = weekTable.querySelectorAll('thead th');
    final labels = <String>[
      for (final th in headerCells.skip(1)) _clean(th.text),
    ];
    List<String?> rowValues(String rowClass) {
      final row = weekTable.querySelector('tbody tr.$rowClass');
      if (row == null) return const <String?>[];
      return [
        for (final cell in row.children.skip(1)) _orNull(cell.text),
      ];
    }

    final weatherRow = rowValues('weather');
    final rainRow = rowValues('rain');
    final waterRow = rowValues('water');
    String? at(List<String?> list, int i) => i < list.length ? list[i] : null;
    for (var i = 0; i < labels.length; i++) {
      if (labels[i].isEmpty) continue;
      week.add(JraWeekDay(
        label: labels[i],
        weather: at(weatherRow, i),
        rainMm: at(rainRow, i),
        watering: at(waterRow, i),
      ));
    }
  }

  // 作業メモ
  final memos = <JraWorkMemo>[];
  for (final li in doc.querySelectorAll('#week_info .memo li')) {
    final text = _textOf(li.querySelector('.cell.right p'));
    if (text == null) continue;
    memos.add(JraWorkMemo(
      postedDate: _clean(li.querySelector('.cell.date')?.text),
      course: _clean(li.querySelector('.cell.type span')?.text),
      text: text,
    ));
  }

  // 芝丈・使用コース・芝の状態・撮影日
  final turfLength = <JraTurfLengthRow>[];
  for (final row in doc.querySelectorAll('#turf_info .turf_length tbody tr')) {
    final label = _clean(row.querySelector('th')?.text);
    final cells = row.querySelectorAll('td');
    if (label.isEmpty || cells.isEmpty) continue;
    turfLength.add(JraTurfLengthRow(
      label: label,
      nojiba: _textOf(cells.first),
      yoshiba: cells.length >= 2 ? _textOf(cells[1]) : null,
    ));
  }
  final courseText = _textOf(doc.querySelector('#turf_info .course .content'));
  final turfConditionText =
      _textOf(doc.querySelector('#turf_info .turf_condition .content p'));
  final photoDateText =
      _textOf(doc.querySelector('#turf_info .block_header_line .cell.opt'));

  return JraBabaMeeting(
    venueCode: venueCode,
    venueName: venueName,
    kai: int.parse(nameMatch.group(1)!),
    nichi: int.parse(nameMatch.group(3)!),
    raceDate: raceDate,
    goingSnapshots: goingSnapshots,
    weekRangeText: weekRangeText,
    weekAsOfText: weekAsOfText,
    week: week,
    memos: memos,
    turfLength: turfLength,
    courseText: courseText,
    turfConditionText: turfConditionText,
    photoDateText: photoDateText,
    updatedAt: fetchedAt,
  );
}

String? _validState(String? raw) {
  final value = _orNull(raw);
  if (value == 'hard' || value == 'wet' || value == 'soft' || value == 'heavy') {
    return value;
  }
  return null;
}

/// 含水率のデータファイル（_data_moist.html）の、競馬場1つ分のブロック [blockId]（例 rcA）から、測定ごとの公式の馬場状態を読む。
/// 時刻の文字（「12月19日（土曜）6時00分」）には年が無いので、[meetingDate]（その競馬場のページの開催日）の年を使う。
/// 開催日の月より6か月以上先の月の測定は、前の年とする（年をまたぐ開催）。
List<JraMeasurementState> parseJraMoistStates(
  String html, {
  required String blockId,
  required String venueCode,
  required DateTime meetingDate,
}) {
  final block = parser.parse(html).getElementById(blockId);
  if (block == null) return const <JraMeasurementState>[];

  final result = <JraMeasurementState>[];
  for (final unit in block.children) {
    if (!unit.classes.contains('unit')) continue;
    final timeText = _clean(unit.querySelector('.time')?.text);
    final dateMatch = RegExp(r'(\d{1,2})月(\d{1,2})日').firstMatch(timeText);
    if (dateMatch == null) continue;
    final month = int.parse(dateMatch.group(1)!);
    final day = int.parse(dateMatch.group(2)!);
    var year = meetingDate.year;
    if (month > meetingDate.month + 6) year -= 1;
    final date =
        '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

    final caution = _orNull(unit.querySelector('.moist_caution li')?.text);
    result.add(JraMeasurementState(
      venueCode: venueCode,
      date: date,
      timeText: timeText,
      turfGoal: _validState(unit.querySelector('.turf .mg')?.attributes['data-condition']),
      turf4c: _validState(unit.querySelector('.turf .m4c')?.attributes['data-condition']),
      dirtGoal: _validState(unit.querySelector('.dirt .mg')?.attributes['data-condition']),
      dirt4c: _validState(unit.querySelector('.dirt .m4c')?.attributes['data-condition']),
      cautionText: (caution == null || caution.contains('特になし')) ? null : caution,
    ));
  }
  return result;
}
