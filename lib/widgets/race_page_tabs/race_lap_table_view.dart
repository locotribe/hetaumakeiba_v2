// lib/widgets/race_page_tabs/race_lap_table_view.dart

// [追加] 各馬ラップ（JRA公式PDF） Step4: レース詳細タブのラップ表（下に引っ張ると JRA の各馬ラップを取り込む） (v.2026.12.2+26120203)

import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_race_lap_repository.dart';
import 'package:hetaumakeiba_v2/logic/jra_lap/jra_lap_result_matcher.dart';
import 'package:hetaumakeiba_v2/models/horse_race_lap_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/services/jra_lap_service.dart';
import 'package:hetaumakeiba_v2/services/race_result_scraper_service.dart';
import 'package:hetaumakeiba_v2/utils/gate_color_utils.dart';
import 'package:hetaumakeiba_v2/utils/url_generator.dart';

/// ラップ表。上にレース全体のラップ、下に各馬の区間ラップ（区間ごとに速い値ほど赤）。
/// 下に引っ張ると、レース結果を取り直してから JRA の各馬ラップ（PDF）を取り込む。
class RaceLapTableView extends StatefulWidget {
  final String raceId;
  final RaceResult? raceResult;

  /// 引っ張ってレース結果を取り直したときに呼ぶ（レースページの結果を差し替える）
  final ValueChanged<RaceResult>? onRaceResultUpdated;

  // [追加] 各馬ラップ（JRA公式PDF） Step5: ポジションマップで取り込んだときもラップ表を読み直すため (v.2026.12.2+26120204)
  /// 各馬ラップを取り込んだあとに呼ぶ（ポジションマップにも読み直させる）
  final VoidCallback? onLapsSaved;

  /// この数が変わったら、保存済みの各馬ラップを読み直す
  final int lapsRevision;

  const RaceLapTableView({
    super.key,
    required this.raceId,
    this.raceResult,
    this.onRaceResultUpdated,
    this.onLapsSaved,
    this.lapsRevision = 0,
  });

  @override
  State<RaceLapTableView> createState() => _RaceLapTableViewState();
}

class _RaceLapTableViewState extends State<RaceLapTableView> {
  static const Color _cardBorder = Color(0xFFD6E2D3);
  static const Color _headerBg = Color(0xFFEEF4EC);
  static const Color _headerText = Color(0xFF3D5A3D);
  static const Color _subText = Color(0xFF5B6B5B);
  static const Color _fastest = Color(0xFFF6B9B4);
  static const Color _fast = Color(0xFFFBD9D5);
  static const double _rowHeight = 30;

  List<HorseRaceLap> _laps = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  // [追加] 各馬ラップ（JRA公式PDF） Step5: ポジションマップで取り込んだら読み直す (v.2026.12.2+26120204)
  @override
  void didUpdateWidget(covariant RaceLapTableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lapsRevision != widget.lapsRevision) _load();
  }

  Future<void> _load() async {
    final laps = await HorseRaceLapRepository().getForRace(widget.raceId);
    if (mounted) setState(() => _laps = laps);
  }

  Future<void> _refresh() async {
    RaceResult? result = widget.raceResult;
    try {
      final fresh = await RaceResultScraperService.scrapeRaceDetails(generateRaceResultUrl(widget.raceId));
      result = fresh;
      widget.onRaceResultUpdated?.call(fresh);
    } catch (e) {
      debugPrint('RaceLapTableView: レース結果の取り直しに失敗 (${widget.raceId}): $e');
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
        // [追加] 各馬ラップ（JRA公式PDF） Step5: ポジションマップにも読み直させる (v.2026.12.2+26120204)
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

  @override
  Widget build(BuildContext context) {
    final result = widget.raceResult;
    final raceLaps = result == null ? null : JraLapResultMatcher.raceLapsOf(result);
    final distance = result == null ? null : JraLapResultMatcher.distanceOf(result.raceInfo);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          if (raceLaps != null) _buildRaceCard(raceLaps, distance),
          if (raceLaps != null) const SizedBox(height: 12),
          if (_laps.isNotEmpty)
            _buildHorseTable(result)
          else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Icon(Icons.downloading, size: 32, color: _subText),
            ),
        ],
      ),
    );
  }

  BoxDecoration get _cardDecoration => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _cardBorder),
      );

  /// 区間の地点（m）。距離が読めない・数が合わないときは null。
  List<int>? _distancesFor(int? distance, int count) {
    if (distance == null) return null;
    final d = HorseRaceLap.distancesFor(distance);
    return d.length == count ? d : null;
  }

  static double _sum(List<double> values) => values.fold<double>(0, (a, b) => a + b);

  Widget _buildRaceCard(List<double> raceLaps, int? distance) {
    final distances = _distancesFor(distance, raceLaps.length);
    final n = raceLaps.length;
    final firstIs200 = distances != null && distances.first == 200;
    final summary = <String>[
      if (firstIs200 && n >= 3) '前半3F ${_sum(raceLaps.sublist(0, 3)).toStringAsFixed(1)}',
      if (n >= 3) '後半3F ${_sum(raceLaps.sublist(n - 3)).toStringAsFixed(1)}',
      if (n >= 4) '4F ${_sum(raceLaps.sublist(n - 4)).toStringAsFixed(1)}',
    ];
    return Container(
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text('レース全体', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(
              children: [
                for (int i = 0; i < n; i++)
                  SizedBox(
                    width: 36,
                    child: Column(
                      children: [
                        Text(distances == null ? '' : '${distances[i]}',
                            style: const TextStyle(fontSize: 10, color: _subText)),
                        Text(raceLaps[i].toStringAsFixed(1),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Wrap(
              spacing: 16,
              children: [for (final s in summary) Text(s, style: const TextStyle(fontSize: 12))],
            ),
          ),
        ],
      ),
    );
  }

  /// 区間ごとに、速い（小さい）ほうから3番目までの値と7番目までの値。
  List<List<double>> _thresholds(int columns) {
    final result = <List<double>>[];
    for (int c = 0; c < columns; c++) {
      final values = [for (final l in _laps) if (c < l.laps.length) l.laps[c]]..sort();
      if (values.isEmpty) {
        result.add([0, 0]);
        continue;
      }
      result.add([values[(values.length > 3 ? 3 : values.length) - 1], values[(values.length > 7 ? 7 : values.length) - 1]]);
    }
    return result;
  }

  Widget _cell(String text, double width, {Color? background, bool bold = false}) {
    return Container(
      width: width,
      height: _rowHeight,
      alignment: Alignment.center,
      color: background,
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
    );
  }

  Widget _headerCell(String text, double width) {
    return Container(
      width: width,
      height: _rowHeight,
      alignment: Alignment.center,
      color: _headerBg,
      child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _headerText)),
    );
  }

  Widget _marker(String horseNumber, String frameNumber) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: frameNumber.gateBackgroundColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black54, width: 1),
      ),
      child: Text(horseNumber,
          style: TextStyle(
              color: frameNumber.gateTextColor, fontSize: 11, fontWeight: FontWeight.bold, height: 1.0)),
    );
  }

  Widget _buildHorseTable(RaceResult? result) {
    final frames = <String, String>{
      for (final h in result?.horseResults ?? const <HorseResult>[]) h.horseNumber.trim(): h.frameNumber.trim(),
    };
    final distances = _laps.first.distances;
    final columns = distances.length;
    final thresholds = _thresholds(columns);
    const rankWidth = 40.0, horseWidth = 34.0, lapWidth = 42.0, sumWidth = 44.0;

    final left = Column(
      children: [
        Row(children: [_headerCell('着', rankWidth), _headerCell('馬', horseWidth)]),
        for (final lap in _laps)
          Row(
            children: [
              SizedBox(
                width: rankWidth,
                height: _rowHeight,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${lap.finishRank}', style: const TextStyle(fontSize: 12)),
                    if (!lap.checkOk) const Icon(Icons.priority_high, size: 12, color: Colors.orange),
                  ],
                ),
              ),
              SizedBox(
                width: horseWidth,
                height: _rowHeight,
                child: Center(child: _marker(lap.horseNumber, frames[lap.horseNumber] ?? '')),
              ),
            ],
          ),
      ],
    );

    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          for (final d in distances) _headerCell('$d', lapWidth),
          _headerCell('前3F', sumWidth),
          _headerCell('上3F', sumWidth),
          _headerCell('後速', sumWidth),
        ]),
        for (final lap in _laps)
          Row(children: [
            for (int c = 0; c < columns; c++)
              _cell(
                c < lap.laps.length ? lap.laps[c].toStringAsFixed(1) : '',
                lapWidth,
                background: c >= lap.laps.length
                    ? null
                    : lap.laps[c] <= thresholds[c][0]
                        ? _fastest
                        : lap.laps[c] <= thresholds[c][1]
                            ? _fast
                            : null,
              ),
            _cell(lap.first3f?.toStringAsFixed(1) ?? '', sumWidth),
            _cell(lap.last3f?.toStringAsFixed(1) ?? '', sumWidth, bold: true),
            _cell(lap.lastMaxSpeed?.toStringAsFixed(1) ?? '', sumWidth),
          ]),
      ],
    );

    return Container(
      decoration: _cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          left,
          Expanded(
            child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: right),
          ),
        ],
      ),
    );
  }
}
