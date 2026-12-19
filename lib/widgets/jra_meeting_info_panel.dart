// lib/widgets/jra_meeting_info_panel.dart

// [追加] JRA発表の取り込みと表示 Step2: 馬場状態ページの各カードの下に出す折りたたみ「開催の情報」。JRA の週間情報（天候・雨量・芝コースの散水）・作業メモ・芝丈・使用コース・芝の様子・撮影日を、取得した文字のまま表示する (v.2026.12.19+26121902)

import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';

class JraMeetingInfoPanel extends StatelessWidget {
  final JraBabaMeeting meeting;
  final DateTime today;

  const JraMeetingInfoPanel({
    super.key,
    required this.meeting,
    required this.today,
  });

  static const Color _cardColor = Color(0xFF1E1E1E);
  static const double _headColumnWidth = 72.0;
  static const double _dayColumnWidth = 54.0;

  // 開催日（YYYY-MM-DD）を「12月19日」の形にする。読めなければ元の文字
  String _raceDateLabel() {
    final DateTime? date = DateTime.tryParse(meeting.raceDate);
    if (date == null) return meeting.raceDate;
    return '${date.month}月${date.day}日';
  }

  // 週間情報の表で、今日にあたる列の位置（無ければ null）。開催日から前後9日より離れていれば、日付だけでは決められないので null
  int? _todayIndex() {
    final DateTime? raceDate = DateTime.tryParse(meeting.raceDate);
    if (raceDate == null) return null;
    final DateTime todayDate = DateTime(today.year, today.month, today.day);
    final DateTime raceDay = DateTime(
      raceDate.year,
      raceDate.month,
      raceDate.day,
    );
    if (todayDate.difference(raceDay).inDays.abs() > 9) return null;
    final String prefix = '${today.day}日';
    for (int i = 0; i < meeting.week.length; i++) {
      if (meeting.week[i].label.startsWith(prefix)) return i;
    }
    return null;
  }

  // 芝丈の表の「芝」の行。無ければ最初の行
  JraTurfLengthRow? _turfRow() {
    if (meeting.turfLength.isEmpty) return null;
    for (final JraTurfLengthRow row in meeting.turfLength) {
      if (row.label == '芝') return row;
    }
    return meeting.turfLength.first;
  }

  // 折りたたんだときの1行の要約（今日の芝コースの散水・使用コース・芝丈）
  String _summaryText(int? todayIndex) {
    final List<String> parts = <String>[];
    if (todayIndex != null) {
      final String? watering = meeting.week[todayIndex].watering;
      if (watering != null) parts.add('今日の散水 $watering');
    }
    final String? course = meeting.courseText;
    if (course != null) parts.add(course.split('（').first);
    final JraTurfLengthRow? turf = _turfRow();
    if (turf != null) {
      final List<String> lengths = <String>[];
      if (turf.nojiba != null) lengths.add('野芝${turf.nojiba}');
      if (turf.yoshiba != null) lengths.add('洋芝${turf.yoshiba}');
      if (lengths.isNotEmpty) parts.add('芝丈 ${lengths.join('・')}cm');
    }
    return parts.join(' ／ ');
  }

  String _fetchedLabel() {
    final DateTime t = meeting.updatedAt;
    final String hh = t.hour.toString().padLeft(2, '0');
    final String mm = t.minute.toString().padLeft(2, '0');
    return 'JRAのページを取得した日時: ${t.month}/${t.day} $hh:$mm';
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 14.0, bottom: 6.0),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _smallText(String text) {
    return Text(
      text,
      style: const TextStyle(color: Colors.white54, fontSize: 11),
    );
  }

  Widget _bodyText(String text) {
    return Text(
      text,
      style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4),
    );
  }

  Widget _tableCell(
    String text, {
    bool bold = false,
    bool highlight = false,
    TextAlign align = TextAlign.center,
  }) {
    return Container(
      color: highlight ? Colors.greenAccent.withValues(alpha: 0.18) : null,
      padding: const EdgeInsets.symmetric(vertical: 6.0, horizontal: 3.0),
      child: Text(
        text,
        textAlign: align,
        style: TextStyle(
          color: bold ? Colors.white : Colors.white70,
          fontSize: 11,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }

  // 週間情報の表（日付 × 天候・雨量・芝コースの散水）。今日の列を強調する
  Widget _buildWeekTable(int? todayIndex) {
    final List<JraWeekDay> days = meeting.week;
    if (days.isEmpty) return const SizedBox.shrink();

    TableRow buildRow(
      String head,
      String Function(JraWeekDay day) pick, {
      bool bold = false,
    }) {
      final List<Widget> cells = <Widget>[
        _tableCell(head, bold: true, align: TextAlign.left),
      ];
      for (int i = 0; i < days.length; i++) {
        cells.add(
          _tableCell(pick(days[i]), bold: bold, highlight: i == todayIndex),
        );
      }
      return TableRow(children: cells);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const FixedColumnWidth(_dayColumnWidth),
        columnWidths: const <int, TableColumnWidth>{
          0: FixedColumnWidth(_headColumnWidth),
        },
        border: const TableBorder(
          horizontalInside: BorderSide(color: Colors.white12, width: 1),
          bottom: BorderSide(color: Colors.white12, width: 1),
        ),
        children: <TableRow>[
          buildRow(
            '日付',
            (day) => day.label.replaceFirst('（', '\n（'),
            bold: true,
          ),
          buildRow('天候', (day) => day.weather ?? '-'),
          buildRow('雨量(mm)', (day) => day.rainMm ?? '-'),
          buildRow('芝の散水', (day) => day.watering ?? '-'),
        ],
      ),
    );
  }

  Widget _buildMemos() {
    final List<Widget> items = <Widget>[];
    for (final JraWorkMemo memo in meeting.memos) {
      items.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${memo.postedDate}  ${memo.course}',
                style: const TextStyle(color: Colors.greenAccent, fontSize: 11),
              ),
              const SizedBox(height: 2),
              _bodyText(memo.text),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items,
    );
  }

  List<Widget> _buildTurfInfo() {
    final List<Widget> children = <Widget>[];
    for (final JraTurfLengthRow row in meeting.turfLength) {
      final List<String> lengths = <String>[];
      if (row.nojiba != null) lengths.add('野芝 ${row.nojiba}');
      if (row.yoshiba != null) lengths.add('洋芝 ${row.yoshiba}');
      if (lengths.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4.0),
          child: _bodyText('${row.label}の芝丈（センチメートル）: ${lengths.join(' ／ ')}'),
        ),
      );
    }
    final String? course = meeting.courseText;
    if (course != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4.0),
          child: _bodyText('使用コース: $course'),
        ),
      );
    }
    final String? condition = meeting.turfConditionText;
    if (condition != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4.0),
          child: _bodyText('芝の状態: $condition'),
        ),
      );
    }
    final String? photo = meeting.photoDateText;
    if (photo != null) {
      children.add(_smallText('芝コースの様子 $photo'));
    }
    return children;
  }

  @override
  Widget build(BuildContext context) {
    final int? todayIndex = _todayIndex();
    final String summary = _summaryText(todayIndex);
    final String? weekRange = meeting.weekRangeText;
    final String? weekAsOf = meeting.weekAsOfText;
    final List<Widget> turfInfo = _buildTurfInfo();

    return Card(
      margin: const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 8.0),
      elevation: 4,
      color: _cardColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          iconColor: Colors.white70,
          collapsedIconColor: Colors.white70,
          textColor: Colors.white,
          collapsedTextColor: Colors.white,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16.0),
          childrenPadding: const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 16.0),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(
            '開催の情報（第${meeting.kai}回${meeting.venueName}${meeting.nichi}日・${_raceDateLabel()}）',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          ),
          subtitle: summary.isEmpty
              ? null
              : Text(
                  summary,
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                ),
          children: <Widget>[
            if (meeting.week.isNotEmpty) ...<Widget>[
              _sectionTitle('週間情報'),
              if (weekRange != null) _smallText(weekRange),
              if (weekAsOf != null) _smallText(weekAsOf),
              const SizedBox(height: 6),
              _buildWeekTable(todayIndex),
            ],
            if (meeting.memos.isNotEmpty) ...<Widget>[
              _sectionTitle('作業メモ'),
              _buildMemos(),
            ],
            if (turfInfo.isNotEmpty) ...<Widget>[
              _sectionTitle('芝丈・使用コース・芝の様子'),
              ...turfInfo,
            ],
            const SizedBox(height: 10),
            _smallText(_fetchedLabel()),
          ],
        ),
      ),
    );
  }
}
