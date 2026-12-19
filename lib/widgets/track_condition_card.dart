import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/utils/track_constants.dart';
// [追加] 色分け案A: JRA が出した公式の馬場状態を点の色に使う (v.2026.12.19+26121903)
import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';
// [追加] JRA発表の取り込みと表示 Step7: カード上部の JRA 発表・含水率からの2行の文字づくり (v.2026.12.19+26121907)
import 'package:hetaumakeiba_v2/logic/track_condition_header.dart';

enum ChartType { cushion, turfMoisture, dirtMoisture }

class TrackConditionCard extends StatefulWidget {
  final List<TrackConditionRecord> meetingHistory;
  final String lastUpdatedTime;
  // [追加] 測定日（YYYY-MM-DD）→ JRA が出した公式の馬場状態。クッション値のグラフの点の色に使う。無い日は含水率からの判定色（薄い点） (v.2026.12.19+26121903)
  final Map<String, JraMeasurementState> officialStates;
  // [追加] JRA発表の取り込みと表示 Step7: 開催日（YYYY-MM-DD）→ JRA 発表の芝・ダートの馬場状態。カード上部の「JRA発表」の行に使う。無い日は officialStates で補う (v.2026.12.19+26121907)
  final Map<String, JraDayGoing> jraDayGoings;

  const TrackConditionCard({
    super.key,
    required this.meetingHistory,
    required this.lastUpdatedTime,
    this.officialStates = const <String, JraMeasurementState>{},
    this.jraDayGoings = const <String, JraDayGoing>{},
  });

  @override
  State<TrackConditionCard> createState() => _TrackConditionCardState();
}

class _TrackConditionCardState extends State<TrackConditionCard> {
  ChartType _currentChartType = ChartType.cushion;
  // [追加] グラフでタップして選んだ日（meetingHistory の位置）。null は最新の日。ページやアプリを開き直すと最新に戻る (v.2026.12.2+26120207)
  int? _selectedIndex;

  // [追加] 履歴が読み直されたら最新の日に戻す (v.2026.12.2+26120207)
  @override
  void didUpdateWidget(covariant TrackConditionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.meetingHistory, widget.meetingHistory)) {
      _selectedIndex = null;
    }
  }

  // [追加] カード上部に出す日の位置（選んだ日。選んでいなければ最新の日） (v.2026.12.2+26120207)
  int get _displayIndex {
    final int last = widget.meetingHistory.length - 1;
    final int? selected = _selectedIndex;
    if (selected == null || selected < 0 || selected > last) return last;
    return selected;
  }

  String _getCourseName(int id) {
    String idStr = id.toString();
    if (idStr.length < 6) return "不明";
    String cc = idStr.substring(4, 6);
    final Map<String, String> codes = {
      '01': '札幌', '02': '函館', '03': '福島', '04': '新潟', '05': '東京',
      '06': '中山', '07': '中京', '08': '京都', '09': '阪神', '10': '小倉',
    };
    return codes[cc] ?? "他";
  }

  String _getJapaneseWeekday(String weekDayCode) {
    final Map<String, String> weekdays = {
      'mo': '月', 'tu': '火', 'we': '水', 'th': '木',
      'fr': '金', 'sa': '土', 'su': '日',
    };
    return weekdays[weekDayCode.toLowerCase()] ?? "";
  }

  String _getVenueCode(int id) {
    String idStr = id.toString();
    return idStr.length < 6 ? "00" : idStr.substring(4, 6);
  }

  double _getInterval(double minY, double maxY) {
    double diff = maxY - minY;
    if (diff <= 1.0) return 0.2;
    if (diff <= 3.0) return 0.5;
    if (diff <= 6.0) return 1.0;
    return (diff / 4).ceilToDouble();
  }

  // [追加] 色分け案A: 馬場状態の色（JRA の含水率表と同じ色） (v.2026.12.19+26121903)
  static const Color _goodColor = Color(0xFFBEE3E6);
  static const Color _slightlyHeavyColor = Color(0xFF4C9FD8);
  static const Color _heavyColor = Color(0xFF0A61AE);
  static const Color _badColor = Color(0xFF143260);

  // [追加] 色分け案A: 馬場状態の文字（良・稍重・重・不良）に対応する色。それ以外は灰色 (v.2026.12.19+26121903)
  Color _conditionColor(String label) {
    switch (label) {
      case '良':
        return _goodColor;
      case '稍重':
        return _slightlyHeavyColor;
      case '重':
        return _heavyColor;
      case '不良':
        return _badColor;
      default:
        return Colors.white54;
    }
  }

  // [追加] 色分け案A: その日の JRA 公式の芝の馬場状態（良・稍重・重・不良）。取れていなければ null (v.2026.12.19+26121903)
  String? _officialTurfLabel(TrackConditionRecord record) {
    final JraMeasurementState? state = widget.officialStates[record.date];
    return JraMeasurementState.stateLabel(state?.turfState);
  }

  // [追加] 色分け案A: 含水率から判定した芝の馬場状態（カード上部と同じ判定）。含水率が無ければ null (v.2026.12.19+26121903)
  String? _estimatedTurfLabel(TrackConditionRecord record) {
    final double maxTurf = math.max(record.moistureTurfGoal ?? 0.0, record.moistureTurf4c ?? 0.0);
    if (maxTurf <= 0) return null;
    return TrackConstants.evaluateTrackCondition(_getVenueCode(record.trackConditionId), '芝', maxTurf);
  }

  // [追加] 色分け案A: クッション値のグラフの点。公式の馬場状態の色で塗り、公式が無い日は含水率からの判定色を薄くする。重・不良は白い縁を付ける (v.2026.12.19+26121903)
  FlDotPainter _cushionDotPainter(int index, int displayIndex) {
    final double radius = index == displayIndex ? 5 : 3;
    if (index < 0 || index >= widget.meetingHistory.length) {
      return FlDotCirclePainter(radius: radius, color: Colors.white54, strokeWidth: 0);
    }
    final TrackConditionRecord record = widget.meetingHistory[index];
    final String? official = _officialTurfLabel(record);
    final String? label = official ?? _estimatedTurfLabel(record);
    if (label == null || label == '不明') {
      return FlDotCirclePainter(radius: radius, color: Colors.white54, strokeWidth: 0);
    }
    final Color base = _conditionColor(label);
    final bool heavy = label == '重' || label == '不良';
    return FlDotCirclePainter(
      radius: radius,
      color: official != null ? base : base.withValues(alpha: 0.45),
      strokeWidth: heavy ? 1.0 : 0,
      strokeColor: Colors.white,
    );
  }

  // [追加] 色分け案A: グラフの背景の横帯。クッション値は全場共通の5区分、含水率はその場（ダートは全場共通）の区分の範囲。見えている範囲（minY〜maxY）の中だけ描く。重なる範囲は色が重なって濃く見える (v.2026.12.19+26121903)
  RangeAnnotations _buildRangeAnnotations(double minY, double maxY) {
    final List<HorizontalRangeAnnotation> bands = <HorizontalRangeAnnotation>[];
    void addBand(double lower, double upper, Color color) {
      final double y1 = math.max(lower, minY);
      final double y2 = math.min(upper, maxY);
      if (y2 <= y1) return;
      bands.add(HorizontalRangeAnnotation(y1: y1, y2: y2, color: color));
    }

    if (_currentChartType == ChartType.cushion) {
      const Color teal = Color(0xFF00796B);
      const Color lightTeal = Color(0xFFB2DFDB);
      const Color pale = Color(0xFFEAF8F7);
      addBand(12.0, 100.0, teal.withValues(alpha: 0.30)); // 硬め
      addBand(10.0, 12.0, lightTeal.withValues(alpha: 0.18)); // やや硬め
      addBand(8.0, 10.0, pale.withValues(alpha: 0.10)); // 標準
      addBand(7.0, 8.0, lightTeal.withValues(alpha: 0.18)); // やや軟らかめ
      addBand(-100.0, 7.0, teal.withValues(alpha: 0.30)); // 軟らかめ
    } else if (widget.meetingHistory.isNotEmpty) {
      final String venueCode = _getVenueCode(widget.meetingHistory.last.trackConditionId);
      final List<List<double>>? ranges = TrackConstants.moistureBands(venueCode, isDirt: _currentChartType == ChartType.dirtMoisture);
      if (ranges != null && ranges.length == 4) {
        addBand(ranges[0][0], ranges[0][1], _goodColor.withValues(alpha: 0.18));
        addBand(ranges[1][0], ranges[1][1], _slightlyHeavyColor.withValues(alpha: 0.22));
        addBand(ranges[2][0], ranges[2][1], _heavyColor.withValues(alpha: 0.35));
        addBand(ranges[3][0], ranges[3][1], _badColor.withValues(alpha: 0.50));
      }
    }
    return RangeAnnotations(horizontalRangeAnnotations: bands);
  }

  // [追加] 色分け案A: グラフの色の凡例（1行。入りきらなければ折り返す） (v.2026.12.19+26121903)
  Widget _buildColorLegend() {
    Widget item(Color color, String text, {bool outline = false}) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: outline ? Border.all(color: Colors.white, width: 1) : null,
            ),
          ),
          const SizedBox(width: 3),
          Text(text, style: const TextStyle(color: Colors.white70, fontSize: 10)),
        ],
      );
    }

    final bool cushion = _currentChartType == ChartType.cushion;
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        item(_goodColor, '良'),
        item(_slightlyHeavyColor, '稍重'),
        item(_heavyColor, '重', outline: true),
        item(_badColor, '不良', outline: true),
        Text(
          cushion ? '点=JRA発表の芝の馬場状態（薄い点は含水率からの推定）／背景の帯=クッション値の区分' : '背景の帯=JRAの含水率の目安（隣と重なる範囲あり）',
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildSummaryItem(String title, Widget valueWidget, Widget? evaluationWidget) {
    return Expanded(
      child: Column(
        children: [
          Text(title, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: valueWidget),
          if (evaluationWidget != null) ...[const SizedBox(height: 2), evaluationWidget]
        ],
      ),
    );
  }

  Widget _bottomTitleWidgets(double value, TitleMeta meta) {
    // [修正] 両端の余白の位置（整数でない値）にはラベルを出さない (v.2026.12.2+26120206)
    if ((value - value.roundToDouble()).abs() > 0.001) return const SizedBox.shrink();
    int index = value.round();
    if (index < 0 || index >= widget.meetingHistory.length) return const SizedBox.shrink();
    final record = widget.meetingHistory[index];
    final parts = record.date.split('-');
    final dateStr = parts.length == 3 ? '${parts[1]}/${parts[2]}' : record.date;
    // [修正] 日付の下の数値・評価は出さない（その日の値はタップしてカード上部に出す）。カード上部に出している日は白の太字にする (v.2026.12.2+26120207)
    final bool isDisplayed = index == _displayIndex;
    return SideTitleWidget(
      axisSide: meta.axisSide,
      space: 4,
      child: Text(
        dateStr,
        style: TextStyle(
          color: isDisplayed ? Colors.white : Colors.white54,
          fontSize: 10,
          fontWeight: isDisplayed ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.meetingHistory.isEmpty) return const SizedBox.shrink();

    // [修正] カード上部（会場名の行の日付・芝/ダの馬場状態・クッション値・含水率）は、グラフで選んだ日の値を出す。選んでいなければ最新の日 (v.2026.12.2+26120207)
    final latestRecord = widget.meetingHistory[_displayIndex];
    final courseName = _getCourseName(latestRecord.trackConditionId);
    final jpWeekday = _getJapaneseWeekday(latestRecord.weekDay);
    final dateFull = latestRecord.date.replaceAll("-", "/");
    String cushionEval = latestRecord.cushionValue != null ? TrackConstants.getCushionEvaluation(latestRecord.cushionValue!) : '';
    // [修正] JRA発表の取り込みと表示 Step7: カード上部は JRA 発表の値だけを出す（JRA 発表＝その日の開催の発表。無ければその日の測定の公式の馬場状態。どちらも無い面は「-」）。含水率からの判定は出さない (v.2026.12.19+26121907)
    final JraMeasurementState? officialOfDay = widget.officialStates[latestRecord.date];
    final String headerText = buildTrackConditionHeaderText(
      announced: widget.jraDayGoings[latestRecord.date],
      officialTurf: JraMeasurementState.stateLabel(officialOfDay?.turfState),
      officialDirt: JraMeasurementState.stateLabel(officialOfDay?.dirtState),
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      elevation: 4,
      color: const Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('$courseName競馬場', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                // [修正] JRA発表の取り込みと表示 Step7: 見出しは今までの形（「芝: ○ ダ: ○」の1行）のまま、値を JRA 発表にした (v.2026.12.19+26121907)
                Expanded(child: Center(child: Text(headerText, style: const TextStyle(color: Colors.greenAccent, fontSize: 12, fontWeight: FontWeight.bold)))),
                Text('$dateFull $jpWeekday', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSummaryItem('クッション値', Text('${latestRecord.cushionValue ?? "-"}', style: const TextStyle(color: Colors.greenAccent, fontSize: 26, fontWeight: FontWeight.bold, fontFamily: 'monospace')), cushionEval.isNotEmpty ? Text('($cushionEval)', style: const TextStyle(color: Colors.white70, fontSize: 10)) : null),
                _buildSummaryItem('芝含水率', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const Text('G:', style: TextStyle(color: Colors.greenAccent, fontSize: 14, fontFamily: 'monospace')), const SizedBox(width: 4), Text('${latestRecord.moistureTurfGoal ?? "-"}%', style: const TextStyle(color: Colors.greenAccent, fontSize: 14, fontFamily: 'monospace'))]),
                  const SizedBox(height: 4),
                  Row(children: [const Text('4C:', style: TextStyle(color: Colors.greenAccent, fontSize: 14, fontFamily: 'monospace')), const SizedBox(width: 4), Text('${latestRecord.moistureTurf4c ?? "-"}%', style: const TextStyle(color: Colors.greenAccent, fontSize: 14, fontFamily: 'monospace'))]),
                ]), null),
                _buildSummaryItem('ダ含水率', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const Text('G:', style: TextStyle(color: Colors.orangeAccent, fontSize: 14, fontFamily: 'monospace')), const SizedBox(width: 4), Text('${latestRecord.moistureDirtGoal ?? "-"}%', style: const TextStyle(color: Colors.orangeAccent, fontSize: 14, fontFamily: 'monospace'))]),
                  const SizedBox(height: 4),
                  Row(children: [const Text('4C:', style: TextStyle(color: Colors.orangeAccent, fontSize: 14, fontFamily: 'monospace')), const SizedBox(width: 4), Text('${latestRecord.moistureDirt4c ?? "-"}%', style: const TextStyle(color: Colors.orangeAccent, fontSize: 14, fontFamily: 'monospace'))]),
                ]), null),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(color: Colors.white24),
            if (widget.meetingHistory.length > 1) ...[
              const SizedBox(height: 8),
              Center(
                child: SegmentedButton<ChartType>(
                  segments: const [
                    ButtonSegment(value: ChartType.cushion, label: Text('クッション値', style: TextStyle(fontSize: 11))),
                    ButtonSegment(value: ChartType.turfMoisture, label: Text('芝含水率', style: TextStyle(fontSize: 11))),
                    ButtonSegment(value: ChartType.dirtMoisture, label: Text('ダ含水率', style: TextStyle(fontSize: 11))),
                  ],
                  selected: {_currentChartType},
                  onSelectionChanged: (Set<ChartType> newSelection) { setState(() { _currentChartType = newSelection.first; }); },
                  style: SegmentedButton.styleFrom(
                    backgroundColor: Colors.transparent, foregroundColor: Colors.white70, selectedForegroundColor: Colors.white,
                    selectedBackgroundColor: Colors.green.withOpacity(0.3), side: const BorderSide(color: Colors.white24), padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_currentChartType != ChartType.cushion)
                Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Container(width: 12, height: 2, color: _currentChartType == ChartType.turfMoisture ? Colors.greenAccent : Colors.orangeAccent),
                    const SizedBox(width: 4),
                    const Text('ゴール前', style: TextStyle(color: Colors.white70, fontSize: 10)),
                    const SizedBox(width: 12),
                    Container(width: 12, height: 2, decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _currentChartType == ChartType.turfMoisture ? Colors.green.shade400 : Colors.deepOrange.shade300, width: 2, style: BorderStyle.solid)))),
                    const SizedBox(width: 4),
                    const Text('4コーナー', style: TextStyle(color: Colors.white70, fontSize: 10)),
                  ],
                ),
              // [追加] 色分け案A: グラフの色の凡例 (v.2026.12.19+26121903)
              const SizedBox(height: 6),
              _buildColorLegend(),
              const SizedBox(height: 16),
              // [修正] 日付の下の数値・評価をやめた分（下のラベル欄 60→22）だけ低くする。線の部分の高さ（140）は変えない (v.2026.12.2+26120207)
              SizedBox(height: 162, child: _buildChart()),
            ]
          ],
        ),
      ),
    );
  }

  // [修正] グラフの表示を最大6地点に制限し、超過分は横スクロールで確認できるように変更 (v.2026.11.17+26111702)
  Widget _buildChart() {
    List<FlSpot> spots1 = [], spots2 = [];
    double minY = double.infinity, maxY = double.negativeInfinity;

    for (int i = 0; i < widget.meetingHistory.length; i++) {
      final record = widget.meetingHistory[i];
      double? val1, val2;
      if (_currentChartType == ChartType.cushion) { val1 = record.cushionValue; }
      else if (_currentChartType == ChartType.turfMoisture) { val1 = record.moistureTurfGoal; val2 = record.moistureTurf4c; }
      else { val1 = record.moistureDirtGoal; val2 = record.moistureDirt4c; }

      if (val1 != null) { spots1.add(FlSpot(i.toDouble(), val1)); if (val1 < minY) minY = val1; if (val1 > maxY) maxY = val1; }
      else { spots1.add(FlSpot.nullSpot); }

      if (_currentChartType != ChartType.cushion) {
        if (val2 != null) { spots2.add(FlSpot(i.toDouble(), val2)); if (val2 < minY) minY = val2; if (val2 > maxY) maxY = val2; }
        else { spots2.add(FlSpot.nullSpot); }
      }
    }

    if (minY == double.infinity) { minY = 0; maxY = 10; }
    else {
      double padding = (maxY - minY) * 0.1;
      if (padding == 0) padding = 1.0;
      minY = math.max(0, minY - padding);
      maxY = maxY + padding;
    }

    final interval = _getInterval(minY, maxY);
    List<LineChartBarData> lineBarsData = [];

    // [修正] カード上部に出している日の点を少し大きくする（半径 3→5） (v.2026.12.2+26120207)
    final int displayIndex = _displayIndex;
    if (_currentChartType == ChartType.cushion) {
      // [修正] クッション値の点は、その日の JRA 公式の芝の馬場状態の色にする（公式が無い日は含水率からの判定色を薄く）。線の色・点の大きさは今まで通り (v.2026.12.19+26121903)
      lineBarsData.add(LineChartBarData(spots: spots1, isCurved: false, color: Colors.greenAccent, barWidth: 2, isStrokeCapRound: true, dotData: FlDotData(show: true, getDotPainter: (spot, percent, barData, index) => _cushionDotPainter(index, displayIndex))));
    } else {
      Color c1 = _currentChartType == ChartType.turfMoisture ? Colors.greenAccent : Colors.orangeAccent;
      Color c2 = _currentChartType == ChartType.turfMoisture ? Colors.green.shade400 : Colors.deepOrange.shade300;
      lineBarsData.add(LineChartBarData(spots: spots1, isCurved: false, color: c1, barWidth: 2, isStrokeCapRound: true, dotData: FlDotData(show: true, getDotPainter: (spot, percent, barData, index) => FlDotCirclePainter(radius: index == displayIndex ? 5 : 3, color: c1, strokeWidth: 0))));
      lineBarsData.add(LineChartBarData(spots: spots2, isCurved: false, color: c2, barWidth: 2, isStrokeCapRound: true, dashArray: [4, 4], dotData: FlDotData(show: true, getDotPainter: (spot, percent, barData, index) => FlDotCirclePainter(radius: index == displayIndex ? 5 : 3, color: c2, strokeWidth: 0))));
    }

    // [修正] 6地点以下は横スクロールなしで全地点を表示。7地点以上は6地点分の幅を1画面として横スクロール表示 (v.2026.12.2+26120206)
    // [修正] 左右の端の点の日付・数値・評価が切れないよう、両端の点からグラフの端まで edgeMargin の余白を取る (v.2026.12.2+26120206)
    const int maxVisiblePoints = 6;
    const double edgeMargin = 32.0; // 両端の点からグラフの端までの幅(px)。下のラベルの半分の幅より広くする
    const double axisWidth = 36.0; // Y軸の幅(leftTitlesのreservedSizeと同じ)
    final int count = widget.meetingHistory.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double plotWidth = math.max(0.0, constraints.maxWidth - axisWidth);

        if (count <= maxVisiblePoints) {
          final double spacing = math.max(1.0, (plotWidth - edgeMargin * 2) / (count - 1));
          final double marginX = edgeMargin / spacing;
          return _buildLineChart(lineBarsData, minY, maxY, interval, -marginX, (count - 1) + marginX, showLeftTitles: true);
        }

        final double spacing = math.max(1.0, (plotWidth - edgeMargin * 2) / (maxVisiblePoints - 1));
        final double marginX = edgeMargin / spacing;
        final double chartWidth = spacing * (count - 1) + edgeMargin * 2;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: axisWidth, child: _buildFixedYAxis(minY, maxY, interval)),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true, // 初期表示は最新(右端)。左へスクロールすると過去分を確認できる
                child: SizedBox(
                  width: chartWidth,
                  child: _buildLineChart(lineBarsData, minY, maxY, interval, -marginX, (count - 1) + marginX, showLeftTitles: false),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // [修正] 横軸の範囲(minX〜maxX)を受け取り、両端の点の外側に余白を取れるようにする (v.2026.12.2+26120206)
  LineChart _buildLineChart(List<LineChartBarData> lineBarsData, double minY, double maxY, double interval, double minX, double maxX, {required bool showLeftTitles}) {
    return LineChart(
      LineChartData(
        minX: minX, maxX: maxX, minY: minY, maxY: maxY,
        lineBarsData: lineBarsData,
        // [追加] 色分け案A: 背景の横帯 (v.2026.12.19+26121903)
        rangeAnnotations: _buildRangeAnnotations(minY, maxY),
        titlesData: FlTitlesData(
          show: true,
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)), topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          // [修正] 下のラベルは日付1行だけにしたので欄の高さを 60→22 にする（_buildFixedYAxis の bottomReserved と同じ値） (v.2026.12.2+26120207)
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 22, interval: 1, getTitlesWidget: _bottomTitleWidgets)),
          // [修正] 横スクロール時はY軸ラベルをチャート外(固定側)に表示するため非表示にする (v.2026.11.17+26111702)
          leftTitles: showLeftTitles
              ? AxisTitles(sideTitles: SideTitles(showTitles: true, interval: interval, reservedSize: 36, getTitlesWidget: (value, meta) => Text(value.toStringAsFixed(1), style: const TextStyle(color: Colors.white54, fontSize: 10), textAlign: TextAlign.center)))
              : const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        gridData: FlGridData(show: true, drawVerticalLine: false, horizontalInterval: interval, getDrawingHorizontalLine: (value) => const FlLine(color: Colors.white10, strokeWidth: 1)),
        borderData: FlBorderData(show: true, border: Border(bottom: const BorderSide(color: Colors.white24, width: 1), left: showLeftTitles ? const BorderSide(color: Colors.white24, width: 1) : BorderSide.none, right: BorderSide.none, top: BorderSide.none)),
        // [修正] 吹き出しはやめる。タップを離した位置に横方向でいちばん近い日を選び、その日の値をカード上部に出す。横スクロールのドラッグでは選ばない (v.2026.12.2+26120207)
        lineTouchData: LineTouchData(
          handleBuiltInTouches: false,
          touchSpotThreshold: 10000.0,
          touchCallback: (FlTouchEvent event, LineTouchResponse? response) {
            if (event is! FlTapUpEvent) return;
            final spots = response?.lineBarSpots;
            if (spots == null || spots.isEmpty) return;
            final int index = spots.first.x.round();
            if (index < 0 || index >= widget.meetingHistory.length) return;
            setState(() {
              _selectedIndex = index;
            });
          },
        ),
      ),
    );
  }

  // [修正] 横スクロール時に画面左へ固定表示するY軸ラベル (v.2026.11.17+26111702)
  Widget _buildFixedYAxis(double minY, double maxY, double interval) {
    // [修正] 下のラベル欄の高さを 60→22 にしたのに合わせる (v.2026.12.2+26120207)
    const double bottomReserved = 22.0; // bottomTitlesのreservedSizeと一致させてプロット領域の高さを合わせる
    return LayoutBuilder(
      builder: (context, constraints) {
        final double plotHeight = math.max(0.0, constraints.maxHeight - bottomReserved);
        final double range = maxY - minY;
        final List<Widget> children = [
          Positioned(top: 0, bottom: bottomReserved, right: 0, child: Container(width: 1, color: Colors.white24)),
        ];
        if (range > 0 && plotHeight > 0) {
          for (double v = (minY / interval).ceilToDouble() * interval; v <= maxY + 1e-9; v += interval) {
            final double top = (maxY - v) / range * plotHeight - 6;
            children.add(Positioned(
              top: top.clamp(0.0, math.max(0.0, plotHeight - 12)),
              right: 4,
              child: Text(v.toStringAsFixed(1), style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ));
          }
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}
