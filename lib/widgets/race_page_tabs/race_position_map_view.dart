// lib/widgets/race_page_tabs/race_position_map_view.dart

// [追加] 各馬ラップ（JRA公式PDF） Step5: レース詳細タブのポジションマップ（200m ごとの隊列と、先頭からのタイム差の折れ線。下に引っ張ると JRA の各馬ラップを取り込む） (v.2026.12.2+26120204)

import 'dart:async';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_race_lap_repository.dart';
import 'package:hetaumakeiba_v2/models/horse_race_lap_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/services/jra_lap_service.dart';
import 'package:hetaumakeiba_v2/services/race_result_scraper_service.dart';
import 'package:hetaumakeiba_v2/utils/gate_color_utils.dart';
import 'package:hetaumakeiba_v2/utils/url_generator.dart';
import 'package:hetaumakeiba_v2/widgets/race_page_tabs/race_detail_tab.dart';

/// 各地点での、先頭からのタイム差（秒）。区間ラップの積み上げから作る。通信も DB もしない。
class PositionMapData {
  /// 地点（m）
  final List<int> distances;

  /// 馬（着順の順） → 地点ごとの先頭からの差（秒・0.1 秒単位に丸める）
  final Map<HorseRaceLap, List<double>> gaps;

  PositionMapData._(this.distances, this.gaps);

  /// 区間の数がそろった馬だけで作る。1頭もいなければ null。
  static PositionMapData? fromLaps(List<HorseRaceLap> laps) {
    if (laps.isEmpty) return null;
    final distances = laps.first.distances;
    final usable = laps.where((l) => l.laps.length == distances.length).toList();
    if (usable.isEmpty) return null;
    final cumulative = <HorseRaceLap, List<double>>{};
    for (final l in usable) {
      double t = 0;
      cumulative[l] = [for (final v in l.laps) t += v];
    }
    final gaps = <HorseRaceLap, List<double>>{};
    for (final l in usable) {
      gaps[l] = [
        for (int i = 0; i < distances.length; i++)
          ((cumulative[l]![i] - cumulative.values.map((c) => c[i]).reduce(math.min)) * 10).round() / 10,
      ];
    }
    return PositionMapData._(distances, gaps);
  }

  /// 一番大きい差（秒）
  double get maxGap => gaps.values.expand((g) => g).fold<double>(0, math.max);

  /// 地点 [index] での隊列の段（重ならないように上から詰める）。[pxPerSecond] 秒あたりの幅、[markerWidth] 丸の幅。
  /// 戻り値は 馬 → 段（0 から）。先頭に近い馬から順に、同じ段の馬と [markerWidth] 以上離れる一番上の段に置く。
  Map<HorseRaceLap, int> rowsAt(int index, {double pxPerSecond = 70, double markerWidth = 26}) {
    final order = gaps.keys.toList()
      ..sort((a, b) {
        final c = gaps[a]![index].compareTo(gaps[b]![index]);
        return c != 0 ? c : a.finishRank.compareTo(b.finishRank);
      });
    final placed = <int, List<double>>{};
    final rows = <HorseRaceLap, int>{};
    for (final h in order) {
      final x = gaps[h]![index] * pxPerSecond;
      int row = 0;
      while ((placed[row] ?? const <double>[]).any((p) => (p - x).abs() < markerWidth)) {
        row++;
      }
      placed.putIfAbsent(row, () => []).add(x);
      rows[h] = row;
    }
    return rows;
  }

  /// すべての地点を通して、一番多い段の数。
  int maxRows({double pxPerSecond = 70, double markerWidth = 26}) {
    int result = 1;
    for (int i = 0; i < distances.length; i++) {
      final rows = rowsAt(i, pxPerSecond: pxPerSecond, markerWidth: markerWidth);
      if (rows.isNotEmpty) result = math.max(result, rows.values.reduce(math.max) + 1);
    }
    return result;
  }
}

/// ポジションマップ。上に 200m ごとの隊列（スライダーと再生ボタン）、下に先頭からのタイム差の折れ線。
/// 下に引っ張ると、レース結果を取り直してから JRA の各馬ラップ（PDF）を取り込む（ラップ表と同じ）。
class RacePositionMapView extends StatefulWidget {
  final String raceId;
  final RaceResult? raceResult;

  /// 引っ張ってレース結果を取り直したときに呼ぶ（レースページの結果を差し替える）
  final ValueChanged<RaceResult>? onRaceResultUpdated;

  /// 各馬ラップを取り込んだあとに呼ぶ（ラップ表にも読み直させる）
  final VoidCallback? onLapsSaved;

  /// この数が変わったら、保存済みの各馬ラップを読み直す
  final int lapsRevision;

  const RacePositionMapView({
    super.key,
    required this.raceId,
    this.raceResult,
    this.onRaceResultUpdated,
    this.onLapsSaved,
    this.lapsRevision = 0,
  });

  @override
  State<RacePositionMapView> createState() => _RacePositionMapViewState();
}

class _RacePositionMapViewState extends State<RacePositionMapView> {
  static const double _pxPerSecond = 70; // 0.1 秒 ≒ 7px
  static const double _pitch = 28; // 段の間隔
  static const double _startY = 32; // 地点の札のぶん
  static const double _sidePadding = 40;
  static const Color _subText = Color(0xFF5B6B5B);
  static const Color _cardBorder = Color(0xFFD6E2D3);
  static const List<Color> _top3Colors = [Color(0xFF8A5A2B), Color(0xFFB07A3A), Color(0xFFC99A5A)];
  static const Color _otherLine = Color(0xFFB7C2B4);
  static const Color _selectedLine = Color(0xFF1565C0);

  List<HorseRaceLap> _laps = const [];
  PositionMapData? _data;
  int _index = 0;
  Timer? _timer;
  String? _selected; // 強調する馬番

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RacePositionMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lapsRevision != widget.lapsRevision) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final laps = await HorseRaceLapRepository().getForRace(widget.raceId);
    if (!mounted) return;
    final data = PositionMapData.fromLaps(laps);
    setState(() {
      _laps = laps;
      _data = data;
      if (data == null || _index >= data.distances.length) _index = 0;
    });
  }

  Future<void> _refresh() async {
    _stop();
    RaceResult? result = widget.raceResult;
    try {
      final fresh = await RaceResultScraperService.scrapeRaceDetails(generateRaceResultUrl(widget.raceId));
      result = fresh;
      widget.onRaceResultUpdated?.call(fresh);
    } catch (e) {
      debugPrint('RacePositionMapView: レース結果の取り直しに失敗 (${widget.raceId}): $e');
    }
    if (result == null) {
      _showMessage('レース結果がありません');
      return;
    }
    final force = _laps.any((l) => !l.checkOk);
    final outcome = await JraLapService().fetchAndSave(result, force: force);
    await _load();
    switch (outcome.result) {
      case JraLapFetchResult.saved:
        widget.onLapsSaved?.call();
        _showMessage('各馬ラップを取り込みました（${outcome.okCount}/${outcome.finisherCount}頭）');
        break;
      case JraLapFetchResult.alreadySaved:
        break;
      case JraLapFetchResult.notListed:
        _showMessage('JRA の各馬ラップはありません');
        break;
      case JraLapFetchResult.failed:
        _showMessage('各馬ラップを読み取れませんでした');
        break;
      case JraLapFetchResult.notTarget:
        _showMessage('各馬ラップの対象外のレースです');
        break;
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _togglePlay() {
    final data = _data;
    if (data == null) return;
    if (_timer != null) {
      setState(_stop);
      return;
    }
    setState(() {
      if (_index >= data.distances.length - 1) _index = 0;
      _timer = Timer.periodic(const Duration(milliseconds: 700), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() {
          if (_index < data.distances.length - 1) _index++;
          if (_index >= data.distances.length - 1) _stop();
        });
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: data == null
            ? const [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Icon(Icons.downloading, size: 32, color: _subText),
                ),
              ]
            : [
                _buildFormation(context, data),
                const SizedBox(height: 8),
                _buildControls(data),
                const SizedBox(height: 8),
                _buildChart(data),
                const SizedBox(height: 10),
                _buildHorseButtons(data),
              ],
      ),
    );
  }

  String get _direction => widget.raceResult?.raceInfo ?? '';

  String _frameOf(String horseNumber) {
    for (final h in widget.raceResult?.horseResults ?? const <HorseResult>[]) {
      if (h.horseNumber.trim() == horseNumber) return h.frameNumber.trim();
    }
    return '';
  }

  Widget _marker(String horseNumber, {double size = 24, double fontSize = 12}) {
    final frame = _frameOf(horseNumber);
    final hasBorder = frame == '1' || frame == '8' || frame.isEmpty;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: frame.gateBackgroundColor,
        shape: BoxShape.circle,
        border: hasBorder ? Border.all(color: Colors.black26, width: 1) : null,
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(1, 1))],
      ),
      child: Text(horseNumber,
          style: TextStyle(color: frame.gateTextColor, fontSize: fontSize, fontWeight: FontWeight.bold, height: 1.0)),
    );
  }

  /// 隊列（コーナー順位と同じ芝の帯1本。左回りは先頭を右に寄せる）
  Widget _buildFormation(BuildContext context, PositionMapData data) {
    final isLeft = _direction.contains('左');
    final rowsCount = data.maxRows(pxPerSecond: _pxPerSecond);
    final height = math.max(_startY + rowsCount * _pitch + 8, 80.0);
    final screenWidth = MediaQuery.of(context).size.width - 32;
    final trackWidth = math.max(data.maxGap * _pxPerSecond + 30 + _sidePadding * 2, screenWidth);
    final rows = data.rowsAt(_index, pxPerSecond: _pxPerSecond);

    final markers = <Widget>[];
    for (final h in data.gaps.keys) {
      double size = 24, fontSize = 12;
      if (h.finishRank == 1) {
        size = 30;
        fontSize = 15;
      } else if (h.finishRank <= 3) {
        size = 28;
        fontSize = 14;
      }
      final adjust = (size - 24) / 2;
      final x = _sidePadding + data.gaps[h]![_index] * _pxPerSecond - adjust;
      final y = _startY + rows[h]! * _pitch - adjust;
      final marker = h.finishRank == 1
          ? BlinkingRedHorseMarker(horseNum: h.horseNumber, frameNum: _frameOf(h.horseNumber), size: size, fontSize: fontSize)
          : _marker(h.horseNumber, size: size, fontSize: fontSize);
      markers.add(AnimatedPositioned(
        key: ValueKey('pos_${h.horseNumber}'),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
        left: isLeft ? null : x,
        right: isLeft ? x : null,
        top: y,
        child: marker,
      ));
    }

    final d = data.distances[_index];
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment(0.08, 0.0),
          colors: [Color(0xFF8BC34A), Color(0xFF8BC34A), Color(0xFF7CB342), Color(0xFF7CB342)],
          stops: [0.0, 0.5, 0.5, 1.0],
          tileMode: TileMode.repeated,
        ),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: isLeft,
            physics: const ClampingScrollPhysics(),
            child: SizedBox(
              width: trackWidth,
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Positioned.fill(child: CustomPaint(painter: GrassTexturePainter())),
                  ...markers,
                ],
              ),
            ),
          ),
          Positioned(
            top: 6,
            left: isLeft ? null : 6,
            right: isLeft ? 6 : null,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(isLeft ? '${d}m ⇨' : '⇦ ${d}m',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls(PositionMapData data) {
    final primary = Theme.of(context).primaryColor;
    final last = data.distances.length - 1;
    return Row(
      children: [
        SizedBox(
          width: 44,
          height: 44,
          child: OutlinedButton(
            onPressed: _togglePlay,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              shape: const CircleBorder(),
              side: BorderSide(color: primary),
              foregroundColor: primary,
              backgroundColor: Colors.white,
            ),
            child: Icon(_timer != null ? Icons.pause : Icons.play_arrow,
                size: 22, semanticLabel: _timer != null ? '止める' : '再生'),
          ),
        ),
        Expanded(
          child: Slider(
            value: _index.toDouble(),
            min: 0,
            max: math.max(last, 1).toDouble(),
            divisions: math.max(last, 1),
            onChanged: last < 1
                ? null
                : (v) => setState(() {
                      _stop();
                      _index = v.round();
                    }),
          ),
        ),
        SizedBox(
          width: 56,
          child: Text('${data.distances[_index]}m',
              textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Color? _lineColor(HorseRaceLap h) {
    if (h.horseNumber == _selected) return _selectedLine;
    if (h.finishRank >= 1 && h.finishRank <= 3) return _top3Colors[h.finishRank - 1];
    return null;
  }

  /// 先頭からのタイム差の折れ線（横＝距離、縦＝差。上が先頭）
  Widget _buildChart(PositionMapData data) {
    final maxY = math.max(1, data.maxGap.ceil()).toDouble();
    LineChartBarData line(HorseRaceLap h) {
      final color = _lineColor(h);
      final spots = [
        for (int i = 0; i < data.distances.length; i++) FlSpot(data.distances[i].toDouble(), -data.gaps[h]![i]),
      ];
      return LineChartBarData(
        spots: spots,
        isCurved: false,
        color: color ?? _otherLine,
        barWidth: h.horseNumber == _selected ? 3 : (color != null ? 2.5 : 1),
        dashArray: color == null ? const [3, 3] : null,
        dotData: FlDotData(
          show: color != null,
          checkToShowDot: (spot, bar) => spot.x == data.distances.last.toDouble(),
          getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(radius: 3.5, color: color ?? _otherLine, strokeWidth: 0),
        ),
      );
    }

    final horses = data.gaps.keys.toList();
    final ordered = [
      ...horses.where((h) => _lineColor(h) == null),
      ...horses.where((h) => _lineColor(h) != null && h.horseNumber != _selected).toList().reversed,
      ...horses.where((h) => h.horseNumber == _selected),
    ];
    final minX = data.distances.first.toDouble();
    final maxX = data.distances.last.toDouble();
    const labelStyle = TextStyle(fontSize: 11, color: _subText);

    return Container(
      height: 250,
      padding: const EdgeInsets.fromLTRB(4, 16, 14, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _cardBorder),
      ),
      child: LineChart(
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: -maxY,
          maxY: 0,
          lineBarsData: [for (final h in ordered) line(h)],
          lineTouchData: const LineTouchData(enabled: false),
          clipData: const FlClipData.all(),
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            show: true,
            horizontalInterval: 1,
            verticalInterval: 200,
            getDrawingHorizontalLine: (v) => const FlLine(color: Color(0xFFE2E8DF), strokeWidth: 1),
            getDrawingVerticalLine: (v) => const FlLine(color: Color(0xFFF0F3EE), strokeWidth: 1),
          ),
          extraLinesData: ExtraLinesData(verticalLines: [
            VerticalLine(
              x: data.distances[_index].toDouble(),
              color: Theme.of(context).primaryColor.withValues(alpha: 0.5),
              strokeWidth: 1.5,
              dashArray: const [4, 3],
            ),
          ]),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final v = (-value).round();
                  if ((value + v).abs() > 0.01) return const SizedBox.shrink();
                  return SideTitleWidget(
                      axisSide: meta.axisSide, space: 4, child: Text(v == 0 ? '0' : '+$v', style: labelStyle));
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: 200,
                getTitlesWidget: (value, meta) {
                  final d = value.round();
                  if (d % 400 != 0 || value < minX || value > maxX) return const SizedBox.shrink();
                  return SideTitleWidget(axisSide: meta.axisSide, space: 4, child: Text('$d', style: labelStyle));
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 馬番の丸（着順の順）。押すとその馬の折れ線を強調し、もう一度押すと戻す。
  Widget _buildHorseButtons(PositionMapData data) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final h in data.gaps.keys)
          Semantics(
            button: true,
            label: '${h.horseNumber}番',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => setState(() => _selected = _selected == h.horseNumber ? null : h.horseNumber),
              child: SizedBox(
                width: 36,
                height: 36,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: _lineColor(h) != null ? Border.all(color: _lineColor(h)!, width: 2) : null,
                      ),
                    ),
                    _marker(h.horseNumber, size: 28, fontSize: 12),
                    if (!h.checkOk)
                      const Positioned(
                        top: -2,
                        right: -2,
                        child: Icon(Icons.priority_high, size: 12, color: Colors.orange),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
