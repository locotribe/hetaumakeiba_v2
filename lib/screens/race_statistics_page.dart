// lib/screens/race_statistics_page.dart

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/db/repositories/race_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/race_statistics_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/shutuba_table_cache_repository.dart';
import 'package:hetaumakeiba_v2/models/race_data.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/models/race_statistics_model.dart';
import 'package:hetaumakeiba_v2/services/past_race_id_fetcher_service.dart';
import 'package:hetaumakeiba_v2/services/statistics_service.dart';
import 'package:hetaumakeiba_v2/widgets/analyzed_races_tab.dart';
import 'package:hetaumakeiba_v2/widgets/detailed_analysis_tab.dart';
import 'package:hetaumakeiba_v2/widgets/past_race_selection_dialog.dart';
import 'package:intl/intl.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_analysis_tab.dart';

import 'package:hetaumakeiba_v2/logic/combination_calculator.dart';

// [追加] ファクター別「今回の該当馬」選出ロジックと表示カード (v.2026.9.5+26090506)
import 'package:hetaumakeiba_v2/logic/analysis/factor_candidate_selector.dart';
import 'package:hetaumakeiba_v2/widgets/factor_candidates_card.dart';

// [追加] 子タブ共通の分析データバンドル（フェーズ2） (v.2026.9.5+26090506)
import 'package:hetaumakeiba_v2/logic/analysis/bundle_factor_selector.dart';
// [修正] 全出走馬の取得と読み込み Step2: 血統だけの取得（horse_profile_scraper_service）を、過去の全出走馬の戦績・血統の取得に替えた (v.2026.10.16+26101609)
import 'package:hetaumakeiba_v2/logic/past_race_horse_data.dart';
import 'package:hetaumakeiba_v2/services/past_race_horse_fetch_service.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/past_race_horse_fetch_card.dart';
// [追加] ローテ・血統タブのリフト化 Step3: 路線・父・母父ごとの表のカード (v.2026.10.16+26101613)
import 'package:hetaumakeiba_v2/widgets/volatility_components/past_race_lift_table_card.dart';
// [追加] ローテ・血統タブの見た目の調整 Step4: 折りたたみの部品 (v.2026.10.19+26101909)
import 'package:hetaumakeiba_v2/widgets/volatility_components/collapsible_card_section.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/lap_time_chart_card.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/pedigree_cross_analysis_card.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/track_condition_trend_card.dart';
import 'package:hetaumakeiba_v2/logic/analysis/race_analysis_bundle_loader.dart';
import 'package:hetaumakeiba_v2/models/race_analysis_bundle.dart';
import 'package:hetaumakeiba_v2/logic/race_class_grade.dart';

// ★追加：各カードウィジェットとアナライザーのインポート
import 'package:hetaumakeiba_v2/logic/analysis/volatility_analyzer.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/payout_comparison_card.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/popularity_chart_card.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/frame_chart_card.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/leg_style_chart_card.dart';
import 'package:hetaumakeiba_v2/widgets/volatility_components/horse_weight_card.dart';
// [追加] 性別（牡・牝・セ）別の入線分布カード (v.2026.9.9+26090904)
import 'package:hetaumakeiba_v2/widgets/volatility_components/gender_chart_card.dart';
// [追加] 年齢（3歳〜7歳以上）別の入線分布カードと、性齢から年齢を読む関数 (v.2026.10.30+26103002)
import 'package:hetaumakeiba_v2/widgets/volatility_components/age_chart_card.dart';
import 'package:hetaumakeiba_v2/logic/analysis/age_category.dart';
// [追加] 過去データ共有の移動: 総合タブの上のボタンから「過去データを共有」を出す（出馬表の馬詳細タブのメニューから移した） (v.2026.12.17+26121701)
import 'package:hetaumakeiba_v2/widgets/memo/horse_memo_parts.dart' show exportPastRaceDataAsMarkdown;

class RaceStatisticsPage extends StatefulWidget {
  final String raceId;
  final String raceName;
  // [追加] クラス判定の共通化 Step2: 人気妙味の基準にする今回のクラス。出馬表（race_page）で raceClassGradeOfCurrentRace から作って渡す (v.2026.10.16+26101602)
  final RaceClassGrade currentRaceClass;
  // [追加] 過去データ共有の移動: 「過去データを共有」に渡す出馬表データ。出馬表（race_page）が持つもの（馬詳細タブのメニューで使っていたものと同じデータ）を渡す (v.2026.12.17+26121701)
  final PredictionRaceData predictionRaceData;

  const RaceStatisticsPage({
    super.key,
    required this.raceId,
    required this.raceName,
    required this.currentRaceClass,
    required this.predictionRaceData,
  });

  @override
  State<RaceStatisticsPage> createState() => _RaceStatisticsPageState();
}

class _RaceStatisticsPageState extends State<RaceStatisticsPage> {
  final StatisticsService _statisticsService = StatisticsService();
  final PastRaceIdFetcherService _pastRaceIdFetcher = PastRaceIdFetcherService();
  final RaceRepository _raceRepo = RaceRepository();
  final RaceStatisticsRepository _raceStatsRepo = RaceStatisticsRepository();
  final ShutubaTableCacheRepository _shutubaTableCacheRepository = ShutubaTableCacheRepository();

  Future<RaceStatistics?>? _statisticsFuture;
  List<PredictionHorseDetail> _horses = [];
  // [追加] 過去レース詳細検索の初期値(開催場/馬場/距離)に使う出馬表データ (v.2026.9.9+26090903)
  PredictionRaceData? _currentRaceData;

  // [削除] 結果分析タブの廃止 Step1: 結果分析タブ専用の「結果から作った馬」（_resultHorses）と、タブを出すかどうか（_showResultTab）を削除した (v.2026.10.19+26101901)
  bool _hasCacheData = false;

  // ★追加：グラフ描画のために過去レース(RaceResult)のリストを保持する変数
  List<RaceResult> _pastRaces = [];

  // [追加] 子タブ共通の分析データ。親で1回だけ読み込み、各子タブへ渡す (v.2026.9.5+26090506)
  RaceAnalysisBundle? _analysisBundle;
  List<String> _targetRaceIds = [];
  bool _isBundleLoading = false;
  String? _loadedBundleKey;

  // [追加] バンドル由来5ファクターの該当馬。バンドル読み込み時に1回だけ算出して保持する (v.2026.9.5+26090506)
  Map<String, FactorCandidateResult> _bundleFactors = const {};

  // [修正] 全出走馬の取得と読み込み Step2: 血統だけの取得の進み具合（_isFetchingPedigree など）は PastRaceHorseFetchService.instance.progress に移した。
  // ここでは取る必要がある頭数と、このレースを取得中だったか（終わったら読み直すため）だけを持つ (v.2026.10.16+26101609)
  PastRaceHorseFetchPlan? _pastRaceHorsePlan;
  bool _wasFetchingPastRaceHorses = false;

  // [追加] ローテ・血統タブのリフト化 Step3: ローテ・父・母父の表。分析データを読み込んだときに1回だけ作り、該当馬の選出とタブの表の両方で使う (v.2026.10.16+26101613)
  BundleLiftTables? _liftTables;

  @override
  void initState() {
    super.initState();
    // [追加] 全出走馬の取得と読み込み Step2: 画面を閉じても取得は続くので、開いたときに取得中かを見て、終わったら読み直す (v.2026.10.16+26101609)
    _wasFetchingPastRaceHorses =
        PastRaceHorseFetchService.instance.progress.value.isRunningFor(widget.raceId);
    PastRaceHorseFetchService.instance.progress.addListener(_onPastRaceHorseFetchChanged);
    _checkAndLoadStatistics();
    _loadShutubaData();
  }

  // [追加] 全出走馬の取得と読み込み Step2: 画面を閉じても取得は止めず、進み具合を見るのだけをやめる (v.2026.10.16+26101609)
  @override
  void dispose() {
    PastRaceHorseFetchService.instance.progress.removeListener(_onPastRaceHorseFetchChanged);
    super.dispose();
  }

  // 出馬表データの読み込み
  Future<void> _loadShutubaData() async {
    try {
      final cache = await _shutubaTableCacheRepository.getShutubaTableCache(widget.raceId);
      if (cache != null) {
        _horses = cache.predictionRaceData.horses;
        // [追加] 過去レース詳細検索の初期値に使うため保持する (v.2026.9.9+26090903)
        _currentRaceData = cache.predictionRaceData;
        _hasCacheData = true;
      } else {
        _hasCacheData = false;
      }

      // [修正] 結果分析タブの廃止 Step1: レース結果は、出馬表のキャッシュが無いときに結果から馬を作るためだけに読む (v.2026.10.19+26101901)
      final RaceResult? result = await _raceRepo.getRaceResult(widget.raceId);
      if (result != null && !_hasCacheData) {
        _horses = _convertResultsToDetails(result.horseResults);
      }

      if (mounted) {
        setState(() {});
      }

      // [追加] 出馬表が揃ったので分析データの読み込みを試みる (v.2026.9.5+26090506)
      await _maybeLoadAnalysisBundle();
    } catch (e) {
      debugPrint('Error loading shutuba data: $e');
    }
  }

  // [追加] 出馬表と分析対象レースが揃った時点で、子タブ共通の分析データを1回だけ読み込む (v.2026.9.5+26090506)
  //
  // 従来は StatsMatchTab が同じ読み込みを自前で行っていた。
  // 子タブを分割するとタブの数だけ同じ読み込みが走ってしまうため、親で1回にまとめる。
  Future<void> _maybeLoadAnalysisBundle() async {
    // 出馬表と分析対象レースの両方が揃うまでは何もしない。
    // どちらが先に揃うかは実行タイミング次第なので、両方の完了時から呼び出す。
    if (!mounted) return;
    if (_horses.isEmpty || _targetRaceIds.isEmpty) return;

    final String key = '${_targetRaceIds.join(",")}|${_horses.length}';
    if (_isBundleLoading) return;
    if (_loadedBundleKey == key && _analysisBundle != null) return;

    _isBundleLoading = true;
    try {
      final bundle = await RaceAnalysisBundleLoader().load(
        raceId: widget.raceId,
        raceName: widget.raceName,
        currentRaceClass: widget.currentRaceClass,
        horses: _horses,
        targetRaceIds: _targetRaceIds,
      );
      if (!mounted) return;
      setState(() {
        _analysisBundle = bundle;
        _loadedBundleKey = key;
        // [追加] ローテ・血統タブのリフト化 Step3: ローテ・父・母父の表をここで1回だけ作る (v.2026.10.16+26101613)
        _liftTables = bundle == null
            ? null
            : BundleFactorSelector.liftTablesOf(bundle, _horses);
        // タブを開くたびに再計算しないよう、ここで1回だけ選出しておく
        _bundleFactors = bundle == null
            ? const {}
            : BundleFactorSelector.selectAll(
                bundle: bundle,
                horses: _horses,
                liftTables: _liftTables,
              );
      });
      // [追加] 全出走馬の取得と読み込み Step2: 取る必要がある戦績・血統の頭数を数え直す（ローテタブ・血統タブの上のカードに出す） (v.2026.10.16+26101609)
      final plan = await PastRaceHorseFetchService.instance.loadPlan(_targetRaceIds);
      if (!mounted) return;
      setState(() => _pastRaceHorsePlan = plan);
    } catch (e) {
      debugPrint('[RaceAnalysisBundle] 読み込みに失敗しました: $e');
      if (mounted) _loadedBundleKey = key;
    } finally {
      _isBundleLoading = false;
    }

    // 読み込み中に分析対象レースが差し替わっていた場合のみ、新しい条件で読み直す。
    // 読み込み結果がnull（過去レース0件）だった場合はキーが一致するので再試行しない。
    if (!mounted) return;
    final String latestKey = '${_targetRaceIds.join(",")}|${_horses.length}';
    if (latestKey != _loadedBundleKey) {
      await _maybeLoadAnalysisBundle();
    }
  }

  // [修正] 結果分析タブの廃止 Step1: 人気の欄に着順を入れる使い方（結果分析タブ専用）をやめ、人気はいつも結果の人気にした (v.2026.10.19+26101901)
  List<PredictionHorseDetail> _convertResultsToDetails(List<HorseResult> results) {
    return results.map((res) {
      final int hNum = int.tryParse(res.horseNumber) ?? 0;
      final int fNum = int.tryParse(res.frameNumber) ?? 0;
      final double weight = double.tryParse(res.weightCarried) ?? 57.0;
      final double? oddsVal = double.tryParse(res.odds);

      final int? popVal = int.tryParse(res.popularity);

      final bool isScratched = int.tryParse(res.rank) == null;

      return PredictionHorseDetail(
        horseId: res.horseId,
        horseNumber: hNum,
        gateNumber: fNum,
        horseName: res.horseName,
        sexAndAge: res.sexAndAge,
        jockey: res.jockeyName,
        jockeyId: res.jockeyId,
        carriedWeight: weight,
        trainerName: res.trainerName,
        trainerAffiliation: res.trainerAffiliation,
        horseWeight: res.horseWeight,
        odds: oddsVal,
        popularity: popVal,
        isScratched: isScratched,
        userMark: null,
        userMemo: res.userMemo,
        ownerName: res.ownerName,
      );
    }).toList();
  }

  // [追加] 馬体重増減別を7区分にしたため、保存済みの旧区分（5区分）の統計は、読み込み済みの過去レース結果から7区分で集計し直して差し替える（DBの保存分は書き換えない。過去レースを選び直すと保存分も7区分になる） (v.2026.10.30+26103001)
  void _replaceStaleWeightChangeStats(dynamic data) {
    if (data is! Map) return;
    final current = data['horseWeightChangeStats'];
    if (current is! Map || current.isEmpty) return;
    if (current.keys.every((k) => StatisticsService.weightChangeCategories.contains(k))) return;
    if (_pastRaces.isEmpty) return;
    data['horseWeightChangeStats'] = StatisticsService.recalcHorseWeightChangeStats(_pastRaces);
  }

  // [追加] 年齢別成績（ageStats）が無い保存済みの統計は、読み込み済みの過去レース結果から集計し直して差し込む（DBの保存分は書き換えない。過去レースを選び直すと保存分にも年齢別が入る）。キーがあれば（空でも）触らない (v.2026.10.30+26103002)
  void _fillMissingAgeStats(dynamic data) {
    if (data is! Map) return;
    if (data.containsKey('ageStats')) return;
    if (_pastRaces.isEmpty) return;
    data['ageStats'] = StatisticsService.recalcAgeStats(_pastRaces);
  }

  // 統計データの読み込みと、グラフ描画に必要な過去レース詳細の取得
  void _checkAndLoadStatistics() {
    setState(() {
      _statisticsFuture = _raceStatsRepo.getRaceStatistics(widget.raceId).then((stats) async {
        if (stats != null) {
          // statsに記録されている分析対象のRaceIDリストを使ってRaceResultを取得
          final pastIds = stats.analyzedRacesList.map((e) => e['raceId'] as String).toList();
          if (pastIds.isNotEmpty) {
            final resultsMap = await _raceRepo.getMultipleRaceResults(pastIds);
            _pastRaces = resultsMap.values.toList();
          }
          // [追加] 分析対象レースが確定したので分析データの読み込みを開始する (v.2026.9.5+26090506)
          // ここで await すると統計タブ全体の表示が分析データの完了待ちになるため、待たずに走らせる。
          _targetRaceIds = pastIds;
          unawaited(_maybeLoadAnalysisBundle());
        }
        return stats;
      });
    });
  }

  void _startFetchingProcess() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return const Center(child: CircularProgressIndicator());
      },
    );

    final PastRaceIdResult result = await _pastRaceIdFetcher.fetchPastRaceIds(widget.raceId, widget.raceName);

    if (mounted) Navigator.of(context).pop();

    if (result.status == FetchStatus.temporaryError) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('エラーが発生しました: ${result.message}')),
        );
      }
      return;
    }

    if (mounted) {
      final List<PastRaceItem>? selectedItems = await showDialog<List<PastRaceItem>>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PastRaceSelectionDialog(
          initialResult: result,
          defaultSearchText: widget.raceName,
          // [追加] 詳細検索の初期値 (v.2026.9.9+26090903)
          location: _currentRaceData?.venue,
          trackType: _currentRaceData?.trackType,
          distance: _currentRaceData?.distanceValue?.toString(),
        ),
      );

      if (selectedItems != null && selectedItems.isNotEmpty) {
        final List<String> idsToFetch = selectedItems.map((e) => e.raceId).toList();

        setState(() {
          _statisticsFuture = _statisticsService.processAndSaveRaceStatisticsByIds(
            raceId: widget.raceId,
            raceName: widget.raceName,
            pastRaceIds: idsToFetch,
          ).then((stats) async {
            if (stats != null) {
              final resultsMap = await _raceRepo.getMultipleRaceResults(idsToFetch);
              _pastRaces = resultsMap.values.toList();
              // [追加] 分析対象レースが入れ替わったので分析データを作り直す (v.2026.9.5+26090506)
              // ここも await すると統計タブの表示が待たされるため、待たずに走らせる。
              _targetRaceIds = idsToFetch;
              _analysisBundle = null;
              _loadedBundleKey = null;
              _bundleFactors = const {};
              unawaited(_maybeLoadAnalysisBundle());
            }
            return stats;
          });
        });
      }
    }
  }

  // [追加] 過去データ共有の移動: 総合タブの「過去データを共有」。中身は馬詳細タブのメニューにあったときと同じ（過去レースは押したときにDBから読み直す） (v.2026.12.17+26121701)
  Future<void> _sharePastData() async {
    await exportPastRaceDataAsMarkdown(
      context,
      raceId: widget.raceId,
      raceData: widget.predictionRaceData,
    );
  }

  void _refetchDetailedData() {
    _startFetchingProcess();
  }

  Widget _buildRefetchView(String title) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange),
          const SizedBox(height: 16),
          Text(
            '$titleを表示するための\n詳細データが保存されていません。',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _refetchDetailedData,
            icon: const Icon(Icons.refresh),
            label: const Text('詳細データを再取得して更新'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '※再取得時に不要なレースのチェックを外すことで除外できます',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      // [修正] 結果分析タブの廃止 Step1: タブの数は結果の有無によらず16にした（結果の有無でタブを作り直すための key も外した） (v.2026.10.19+26101901)
      // [修正] 年齢タブを追加し、タブの数を17にした (v.2026.10.30+26103002)
      length: 17,
      child: Scaffold(
        body: Column(
          children: [
            Container(
              color: Theme.of(context).primaryColor,
              child: TabBar(
                isScrollable: true,
                indicatorColor: Colors.white,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                tabs: [
                  const Tab(text: '総合'),
                  const Tab(text: '配当'),
                  const Tab(text: '人気'),
                  const Tab(text: '枠番'),
                  const Tab(text: '脚質'),
                  const Tab(text: '馬体重'),
                  // [追加] 性別（牡・牝・セ）傾向タブ (v.2026.9.9+26090904)
                  const Tab(text: '性別'),
                  // [追加] 年齢（3〜7歳以上）傾向タブ (v.2026.10.30+26103002)
                  const Tab(text: '年齢'),
                  const Tab(text: '騎手'),
                  const Tab(text: '調教師'),
                  // [追加] 傾向分析タブから切り出した5ファクター (v.2026.9.5+26090506)
                  const Tab(text: 'ペース'),
                  const Tab(text: '馬場'),
                  const Tab(text: '血統'),
                  const Tab(text: 'ローテ'),
                  const Tab(text: '人気妙味'),
                  const Tab(text: '人気分析'),
                  // [削除] 結果分析タブの廃止 Step1: 「結果分析」のタブを外した（下の TabBarView の2か所と同じ順番で外す） (v.2026.10.19+26101901)
                  const Tab(text: '分析対象'),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<RaceStatistics?>(
                future: _statisticsFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting && snapshot.data == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(child: Text('エラーが発生しました: ${snapshot.error}'));
                  }

                  final stats = snapshot.data;
                  if (stats == null) {
                    return TabBarView(
                      // [修正] 年齢タブを追加し、タブの数を17にした (v.2026.10.30+26103002)
                      children: List.generate(17, (index) => _buildInitialView()),
                    );
                  }

                  final data = json.decode(stats.statisticsJson);
                  // [追加] 保存済みの旧区分（5区分）の馬体重増減別を7区分に差し替える (v.2026.10.30+26103001)
                  _replaceStaleWeightChangeStats(data);
                  // [追加] 年齢別成績が無い保存済みの統計に、年齢別を集計して足す（該当馬の選出より前に行う） (v.2026.10.30+26103002)
                  _fillMissingAgeStats(data);

                  // [追加] 過去傾向と今回の出走メンバーを突き合わせて各ファクターの該当馬を選出 (v.2026.9.5+26090506)
                  final Map<String, FactorCandidateResult> factorCandidates =
                      _horses.isEmpty
                          ? const {}
                          : FactorCandidateSelector.selectAll(
                              data: Map<String, dynamic>.from(data as Map),
                              horses: _horses,
                            );

                  return TabBarView(
                    children: [
                      // 総合
                      // [修正] 過去データ共有の移動: 総合タブの上に「過去データを共有」のボタンを置き、スクロールしても上に残す（分析対象タブの「再選択・更新」ボタンと同じ置き方） (v.2026.12.17+26121701)
                      Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _sharePastData,
                                icon: const Icon(Icons.share),
                                label: const Text('過去データを共有'),
                              ),
                            ),
                          ),
                          Expanded(
                            child: VolatilityAnalysisTab(
                              targetRaceIds: stats.analyzedRacesList.map((e) => e['raceId'] as String).toList(),
                              // [修正] 統計由来7 + バンドル由来5 の計12ファクターを横断集計 (v.2026.9.5+26090506)
                              headerWidget: factorCandidates.isEmpty
                                  ? null
                                  : FactorHitMatrixCard(
                                      results: {
                                        ...factorCandidates,
                                        ..._bundleFactors,
                                      },
                                      factorOrder: const [
                                        ...FactorCandidateSelector.factorKeys,
                                        ...BundleFactorSelector.factorKeys,
                                      ],
                                      factorLabels: const {
                                        ...FactorCandidateSelector.factorLabels,
                                        ...BundleFactorSelector.factorLabels,
                                      },
                                    ),
                            ),
                          ),
                        ],
                      ),
                      // 1. 配当
                      _buildTabContent(child: Column(children: [
                        // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                        if (factorCandidates['payout'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['payout']!),
                          const SizedBox(height: 16),
                        ],
                        if (_pastRaces.isNotEmpty) PayoutComparisonCard(result: PayoutAnalyzer().analyze(_pastRaces)),
                        const SizedBox(height: 16),
                        _buildPayoutTable(data['payoutStats'] ?? const {}),
                      ])),
                      // 2. 人気
                      _buildTabContent(child: Column(children: [
                        // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                        if (factorCandidates['popularity'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['popularity']!),
                          const SizedBox(height: 16),
                        ],
                        if (_pastRaces.isNotEmpty) PopularityChartCard(result: PopularityAnalyzer().analyze(_pastRaces)),
                        const SizedBox(height: 16),
                        _buildPopularityTable(data['popularityStats'] ?? const {}),
                      ])),
                      // 3. 枠番
                      _buildTabContent(child: Column(children: [
                        // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                        if (factorCandidates['frame'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['frame']!),
                          const SizedBox(height: 16),
                        ],
                        if (_pastRaces.isNotEmpty) FrameChartCard(result: FrameAnalyzer().analyze(_pastRaces)),
                        const SizedBox(height: 16),
                        _buildFrameStatsCard(data['frameStats'] ?? const {}),
                      ])),
                      // 4. 脚質
                      _buildTabContent(child: Column(children: [
                        // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                        if (factorCandidates['legStyle'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['legStyle']!),
                          const SizedBox(height: 16),
                        ],
                        if (_pastRaces.isNotEmpty) LegStyleChartCard(result: LegStyleAnalyzer().analyze(_pastRaces)),
                        const SizedBox(height: 16),
                        _buildLegStyleStatsCard(data['legStyleStats'] ?? const {}),
                      ])),
                      // 5. 馬体重
                      _buildTabContent(child: Column(children: [
                        // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                        if (factorCandidates['horseWeight'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['horseWeight']!),
                          const SizedBox(height: 16),
                        ],
                        if (_pastRaces.isNotEmpty) HorseWeightCard(result: HorseWeightAnalyzer().analyze(_pastRaces)),
                        const SizedBox(height: 16),
                        _buildHorseWeightStatsCard(
                            data['horseWeightChangeStats'] ?? const {},
                            (data['avgWinningHorseWeight'] ?? 0.0).toDouble()
                        ),
                      ])),
                      // [追加] 6. 性別（牡・牝・セ） (v.2026.9.9+26090904)
                      _buildTabContent(child: Column(children: [
                        // 牝馬限定戦の警告
                        if (_isFemaleOnlyRace()) ...[
                          Card(
                            color: Colors.orange.shade50,
                            child: const Padding(
                              padding: EdgeInsets.all(12.0),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.info_outline, size: 18, color: Colors.orange),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '※当レースは牝馬限定戦のため、性別による有利不利の判定は適用されません。',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        // このタブの傾向に合う今回の出走馬
                        if (factorCandidates['gender'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['gender']!),
                          const SizedBox(height: 16),
                        ],
                        GenderChartCard(
                          genderStats: Map<String, dynamic>.from(
                              (data['genderStats'] ?? const {}) as Map),
                        ),
                        const SizedBox(height: 16),
                        _buildGenderStatsCard(data['genderStats'] ?? const {}),
                      ])),
                      // [追加] 7. 年齢（3〜7歳以上） (v.2026.10.30+26103002)
                      _buildTabContent(child: Column(children: [
                        // 同世代戦（出走馬がすべて同じ年齢）の警告
                        if (_isSameAgeRace()) ...[
                          Card(
                            color: Colors.orange.shade50,
                            child: const Padding(
                              padding: EdgeInsets.all(12.0),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.info_outline, size: 18, color: Colors.orange),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '※当レースは出走馬がすべて同じ年齢（同世代戦）のため、年齢による有利不利の判定は適用されません。',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        // このタブの傾向に合う今回の出走馬
                        if (factorCandidates['age'] != null) ...[
                          FactorCandidatesCard(result: factorCandidates['age']!),
                          const SizedBox(height: 16),
                        ],
                        AgeChartCard(
                          ageStats: Map<String, dynamic>.from(
                              (data['ageStats'] ?? const {}) as Map),
                        ),
                        const SizedBox(height: 16),
                        _buildAgeStatsCard(data['ageStats'] ?? const {}),
                      ])),
                      // 6. 騎手
                      _buildTabContent(
                        child: Column(
                          // [追加] 既存テーブルの横幅を従来どおり画面幅いっぱいに保つ (v.2026.9.5+26090506)
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                            if (factorCandidates['jockey'] != null) ...[
                              FactorCandidatesCard(result: factorCandidates['jockey']!),
                              const SizedBox(height: 16),
                            ],
                            _buildJockeyStatsTable(data['jockeyStats'] ?? const {}),
                          ],
                        ),
                      ),
                      // 7. 調教師
                      _buildTabContent(
                        child: Column(
                          // [追加] 既存テーブルの横幅を従来どおり画面幅いっぱいに保つ (v.2026.9.5+26090506)
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // [追加] このタブの傾向に合う今回の出走馬 (v.2026.9.5+26090506)
                            if (factorCandidates['trainer'] != null) ...[
                              FactorCandidatesCard(result: factorCandidates['trainer']!),
                              const SizedBox(height: 16),
                            ],
                            _buildTrainerStatsTable(data['trainerStats'] ?? const {}),
                          ],
                        ),
                      ),
                      // [追加] 傾向分析タブから切り出した5ファクター (v.2026.9.5+26090506)
                      // ペース
                      _buildBundleFactorTab('pace'),
                      // 馬場状態
                      _buildBundleFactorTab('trackCondition'),
                      // 血統
                      _buildBundleFactorTab('pedigree'),
                      // ローテーション
                      _buildBundleFactorTab('rotation'),
                      // 人気妙味
                      _buildBundleFactorTab('popularityValue'),

                      // 8. 詳細分析
                      stats.analyzedRacesList.isEmpty
                          ? const Center(child: Text('分析データがありません。'))
                          : DetailedAnalysisTab(
                        raceId: widget.raceId,
                        raceName: widget.raceName,
                        horses: _horses,
                        targetRaceIds: stats.analyzedRacesList.map((e) => e['raceId'] as String).toList(),
                      ),
                      // [削除] 結果分析タブの廃止 Step1: 結果分析タブ（StatsMatchTab）を外した。結果と予想・印の見比べは、レース結果ページに新しい結果分析ページとして作り直す (v.2026.10.19+26101901)

                      // 10. 分析対象
                      stats.analyzedRacesList.isEmpty
                          ? _buildRefetchView('分析対象レース一覧')
                          : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _refetchDetailedData,
                                icon: const Icon(Icons.edit),
                                label: const Text('分析対象レースを再選択・更新'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.orange.shade100,
                                  foregroundColor: Colors.brown,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: AnalyzedRacesTab(
                              analyzedRaces: stats.analyzedRacesList,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInitialView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.history, size: 80, color: Colors.grey),
            const SizedBox(height: 24),
            const Text(
              '過去10年分のレースデータを取得しますか？',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('データ取得を開始'),
              onPressed: _startFetchingProcess,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // [修正] 全出走馬の取得と読み込み Step2: 1〜3着の血統だけを画面の中で取る処理（_fetchMissingPedigreeData）を、過去の全出走馬の戦績・血統を取る共通の取得（PastRaceHorseFetchService）に替えた。
  // ローテタブ・血統タブの上のカードと、血統クロスカードのボタンの3か所から呼ぶ (v.2026.10.16+26101609)
  void _startPastRaceHorseFetch() {
    if (_targetRaceIds.isEmpty) return;
    final started = PastRaceHorseFetchService.instance.start(
      raceId: widget.raceId,
      pastRaceIds: _targetRaceIds,
    );
    if (!started && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('別のレースの過去の出走馬を取得中です。終わってからもう一度押してください。')),
      );
    }
  }

  // [追加] 全出走馬の取得と読み込み Step2: このレースの取得が終わったら、取れた戦績・血統を反映するため分析データを作り直す (v.2026.10.16+26101609)
  void _onPastRaceHorseFetchChanged() {
    final isFetching =
        PastRaceHorseFetchService.instance.progress.value.isRunningFor(widget.raceId);
    final finished = _wasFetchingPastRaceHorses && !isFetching;
    _wasFetchingPastRaceHorses = isFetching;
    if (!finished || !mounted) return;
    _analysisBundle = null;
    _loadedBundleKey = null;
    _bundleFactors = const {};
    unawaited(_maybeLoadAnalysisBundle());
  }

  // [追加] バンドル由来ファクター（ペース/馬場/血統/ローテ/人気妙味）のタブ本体 (v.2026.9.5+26090506)
  Widget _buildBundleFactorTab(String factorKey) {
    if (_horses.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Text(
            '出馬表データが見つかりません。\n先にレース詳細画面を開いてください。',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final result = _bundleFactors[factorKey];
    if (result == null) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('分析データを読み込んでいます...', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    // [追加] ローテ・血統タブの見た目の調整 Step4: ローテ・血統タブは該当馬カードを一番上に置き、残りを折りたたむ並びにする。取得の進み具合が変わったらタブ全体を描き直す (v.2026.10.19+26101909)
    if (factorKey == 'rotation' || factorKey == 'pedigree') {
      return _buildTabContent(
        child: ValueListenableBuilder<PastRaceHorseFetchProgress>(
          valueListenable: PastRaceHorseFetchService.instance.progress,
          builder: (context, progress, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _buildLiftTabChildren(factorKey, result, progress),
          ),
        ),
      );
    }

    // ファクターごとに、対応する「過去傾向カード」を該当馬カードの上に置く
    final Widget? trendCard = _buildBundleTrendCard(factorKey);

    return _buildTabContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // [削除] ローテ・血統タブの見た目の調整 Step4: ローテ・血統タブの取得カード・表・母父の該当馬は _buildLiftTabChildren へ移した (v.2026.10.19+26101909)
          if (trendCard != null) ...[
            trendCard,
            const SizedBox(height: 16),
          ],
          FactorCandidatesCard(result: result),
        ],
      ),
    );
  }

  // [追加] 総合タブから移設した過去傾向カードを、ファクターごとに返す (v.2026.9.5+26090506)
  Widget? _buildBundleTrendCard(String factorKey) {
    final bundle = _analysisBundle;
    if (bundle == null) return null;

    switch (factorKey) {
      case 'pace':
        final lap = bundle.lapTimeResult;
        return lap == null ? null : LapTimeChartCard(result: lap);
      case 'trackCondition':
        return TrackConditionTrendCard(result: bundle.trackConditionTrendResult);
      case 'pedigree':
        // [修正] 総合シンクロ率と血統クロス Step4: 血統クロスカードは着度数の表示だけ。取得は上の取得カードで行うので、カードの取得ボタン・進み具合と「1〜3着の血統が欠けると隠す」作りはやめた (v.2026.10.16+26101617)
        return PedigreeCrossAnalysisCard(result: bundle.pedigreeCrossResult);
      default:
        return null;
    }
  }

  // [追加] 全出走馬の取得と読み込み Step2: ローテタブ・血統タブの上の取得カード。進み具合が変わったらカードだけを描き直す (v.2026.10.16+26101609)
  Widget _buildPastRaceHorseFetchCard() {
    return ValueListenableBuilder<PastRaceHorseFetchProgress>(
      valueListenable: PastRaceHorseFetchService.instance.progress,
      builder: (context, progress, _) => PastRaceHorseFetchCard(
        raceId: widget.raceId,
        plan: _pastRaceHorsePlan,
        progress: progress,
        onStart: _startPastRaceHorseFetch,
      ),
    );
  }

  // [追加] ローテ・血統タブの見た目の調整 Step4: ローテ・血統タブの並び。該当馬カードを一番上に置き、それ以外は閉じた見出しにする。
  // 過去の出走馬のデータに未取得が残る（または数えている途中・取得中）ときだけ、取得カードを折りたたまずに一番上に置く (v.2026.10.19+26101909)
  List<Widget> _buildLiftTabChildren(
    String factorKey,
    FactorCandidateResult result,
    PastRaceHorseFetchProgress progress,
  ) {
    final plan = _pastRaceHorsePlan;
    final needsFetch =
        plan == null || !plan.isComplete || progress.isRunningFor(widget.raceId);

    final sections = <Widget>[];
    if (needsFetch) {
      sections.add(_buildPastRaceHorseFetchCard());
    }
    sections.add(FactorCandidatesCard(result: result));
    if (factorKey == 'pedigree' &&
        _bundleFactors[BundleFactorSelector.damSireKey] != null) {
      sections.add(
          FactorCandidatesCard(result: _bundleFactors[BundleFactorSelector.damSireKey]!));
    }
    if (!needsFetch) {
      sections.add(CollapsibleCardSection(
        key: const ValueKey('fetchSection'),
        title: '過去の全出走馬のデータ',
        child: _buildPastRaceHorseFetchCard(),
      ));
    }
    final trendCard = _buildBundleTrendCard(factorKey);
    if (trendCard != null) {
      sections.add(CollapsibleCardSection(
        key: const ValueKey('trendSection'),
        title: '過去レース 血統分析（馬場別）',
        child: trendCard,
      ));
    }
    sections.addAll(_buildLiftTableCards(factorKey));

    final children = <Widget>[];
    for (var i = 0; i < sections.length; i++) {
      if (i > 0) children.add(const SizedBox(height: 16));
      children.add(sections[i]);
    }
    return children;
  }

  // [修正] ローテ・血統タブの見た目の調整 Step4: 表のカードを閉じた見出しで包んで返す（間の余白は _buildLiftTabChildren が入れる）。表がまだ無ければ何も返さない (v.2026.10.19+26101909)
  List<Widget> _buildLiftTableCards(String factorKey) {
    final tables = _liftTables;
    if (tables == null) return const [];
    final horseNames = {for (final h in _horses) h.horseId: h.horseName};
    switch (factorKey) {
      case 'rotation':
        return [
          CollapsibleCardSection(
            key: const ValueKey('rotationTable'),
            title: '過去の出走馬の前走（路線別）',
            child: PastRaceLiftTableCard(
              title: '過去の出走馬の前走（路線別）',
              rowHeader: '路線',
              table: tables.rotation,
              horseNames: horseNames,
              noPastLabel: '過去に例の無い路線から来た馬',
            ),
          ),
        ];
      case 'pedigree':
        return [
          CollapsibleCardSection(
            key: const ValueKey('sireTable'),
            title: '過去の出走馬の父',
            child: PastRaceLiftTableCard(
              title: '過去の出走馬の父',
              rowHeader: '父',
              table: tables.sire,
              horseNames: horseNames,
              noPastLabel: '過去に出走例の無い父の馬',
            ),
          ),
          CollapsibleCardSection(
            key: const ValueKey('damSireTable'),
            title: '過去の出走馬の母父',
            child: PastRaceLiftTableCard(
              title: '過去の出走馬の母父',
              rowHeader: '母父',
              table: tables.damSire,
              horseNames: horseNames,
              noPastLabel: '過去に出走例の無い母父の馬',
            ),
          ),
        ];
      default:
        return const [];
    }
  }

  // [追加] 今回の出走馬が牝馬のみか判定する (v.2026.9.9+26090904)
  bool _isFemaleOnlyRace() {
    // [修正] 枠順確定前は馬番が全頭0になり判定できず、カード側の判定と食い違うため馬番の条件を外す (v.2026.9.9+26090905)
    final active = _horses.where((h) => !h.isScratched);
    if (active.isEmpty) return false;
    return !active.any((h) {
      if (h.sexAndAge.isEmpty) return false;
      final s = h.sexAndAge.substring(0, 1);
      return s == '牡' || s == 'セ';
    });
  }

  // [追加] 今回の出走馬（取消を除く）の年齢が1種類だけの同世代戦か (v.2026.10.30+26103002)
  bool _isSameAgeRace() {
    final active = _horses.where((h) => !h.isScratched);
    final Set<int> ages = {};
    for (final h in active) {
      final age = ageOfSexAndAge(h.sexAndAge);
      if (age != null) ages.add(age);
    }
    return ages.length == 1;
  }

  Widget _buildTabContent({required Widget child}) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: child,
    );
  }

  Widget _buildPayoutTable(Map<String, dynamic> stats) {
    final currencyFormatter = NumberFormat.decimalPattern('ja');
    final rows = <DataRow>[];

    bettingDict.forEach((key, value) {
      if (stats.containsKey(value)) {
        final data = stats[value];
        rows.add(DataRow(
          cells: [
            DataCell(Text(value, style: const TextStyle(fontWeight: FontWeight.bold))),
            DataCell(Text('${currencyFormatter.format(data['average'])}円')),
            DataCell(Text('${currencyFormatter.format(data['max'])}円')),
            DataCell(Text('${currencyFormatter.format(data['min'])}円')),
          ],
        ));
      }
    });

    if (rows.isEmpty) return const Text('データがありません');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('配当傾向', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 24.0,
                columns: const [
                  DataColumn(label: Text('馬券種')),
                  DataColumn(label: Text('平均'), numeric: true),
                  DataColumn(label: Text('最高'), numeric: true),
                  DataColumn(label: Text('最低'), numeric: true),
                ],
                rows: rows,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPopularityTable(Map<String, dynamic> stats) {
    final rows = <DataRow>[];
    final sortedKeys = stats.keys.toList()..sort((a, b) => int.parse(a).compareTo(int.parse(b)));

    for (final key in sortedKeys) {
      if ((stats[key]['total'] as int) > 0) {
        final data = stats[key] as Map<String, dynamic>;
        final total = data['total'] as int;
        final win = data['win'] as int;
        final place = data['place'] as int;
        final show = data['show'] as int;

        rows.add(DataRow(
          cells: [
            DataCell(Text(key)),
            DataCell(Text('${(win / total * 100).toStringAsFixed(1)}% ($win/$total)')),
            DataCell(Text('${(place / total * 100).toStringAsFixed(1)}% ($place/$total)')),
            DataCell(Text('${(show / total * 100).toStringAsFixed(1)}% ($show/$total)')),
          ],
        ));
      }
    }

    if (rows.isEmpty) return const Text('データがありません');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('人気別成績', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 8.0,
                columns: const [
                  DataColumn(label: Text('人気')),
                  DataColumn(label: Text('勝率'), numeric: true),
                  DataColumn(label: Text('連対率'), numeric: true),
                  DataColumn(label: Text('複勝率'), numeric: true),
                ],
                rows: rows,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFrameStatsCard(Map<String, dynamic> stats) {
    final sortedKeys = stats.keys.toList()..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
    if (sortedKeys.isEmpty) return const Text('データがありません');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('枠番別成績', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...sortedKeys.map((key) {
              final data = stats[key];
              final total = data['total'] as int;
              if (total == 0) return const SizedBox.shrink();
              final winRate = (data['win'] / total * 100);
              final placeRate = (data['place'] / total * 100);
              final showRate = (data['show'] / total * 100);
              return ListTile(
                leading: Text('$key枠', style: const TextStyle(fontWeight: FontWeight.bold)),
                title: Text('勝率 ${winRate.toStringAsFixed(1)}% / 連対率 ${placeRate.toStringAsFixed(1)}% / 複勝率 ${showRate.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 13)),
                subtitle: Text('($total回)'),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildLegStyleStatsCard(Map<String, dynamic> stats) {
    final order = ['逃げ', '先行', '差し', '追込'];
    final sortedKeys = stats.keys.toList()..sort((a, b) {
      final indexA = order.indexOf(a);
      final indexB = order.indexOf(b);
      if (indexA == -1) return 1;
      if (indexB == -1) return -1;
      return indexA.compareTo(indexB);
    });

    if (sortedKeys.isEmpty) return const Text('データがありません');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('脚質別成績 (最終コーナー位置)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...sortedKeys.map((key) {
              final data = stats[key];
              final total = data['total'] as int;
              if (total == 0) return const SizedBox.shrink();
              final winRate = (data['win'] / total * 100);
              final placeRate = (data['place'] / total * 100);
              final showRate = (data['show'] / total * 100);
              return ListTile(
                title: Text(key, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('勝率 ${winRate.toStringAsFixed(1)}% / 連対率 ${placeRate.toStringAsFixed(1)}% / 複勝率 ${showRate.toStringAsFixed(1)}%\n($total頭)'),
              );
            }),
          ],
        ),
      ),
    );
  }

  // [追加] 性別別成績カード（混合戦のみ集計） (v.2026.9.9+26090904)
  Widget _buildGenderStatsCard(Map<String, dynamic> stats) {
    const order = ['牡', '牝', 'セ'];
    final keys = order.where((k) {
      final data = stats[k];
      if (data is! Map) return false;
      final total = data['total'];
      return total is num && total > 0;
    }).toList();

    if (keys.isEmpty) return const Text('データがありません（混合戦の過去データが見つかりません）');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('性別別成績 (混合戦のみ)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...keys.map((key) {
              final data = stats[key] as Map;
              final total = (data['total'] as num).toInt();
              final winRate = ((data['win'] as num) / total * 100);
              final placeRate = ((data['place'] as num) / total * 100);
              final showRate = ((data['show'] as num) / total * 100);
              return ListTile(
                title: Text(key, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('勝率 ${winRate.toStringAsFixed(1)}% / 連対率 ${placeRate.toStringAsFixed(1)}% / 複勝率 ${showRate.toStringAsFixed(1)}%\n($total頭)'),
              );
            }),
            const SizedBox(height: 8),
            const Text(
              '※牝と牡・セが両方出走した混合戦のみを集計対象としています（牝馬限定戦などは除外）。\n'
              '※夏開催の牝馬は斤量減の恩恵も含まれるため、馬体重タブや各馬の斤量と合わせて判断してください。',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  // [追加] 年齢別成績カード（年齢混合戦のみ集計） (v.2026.10.30+26103002)
  Widget _buildAgeStatsCard(Map<String, dynamic> stats) {
    final keys = kAgeCategories.where((k) {
      final data = stats[k];
      if (data is! Map) return false;
      final total = data['total'];
      return total is num && total > 0;
    }).toList();

    if (keys.isEmpty) return const Text('データがありません（年齢混合戦の過去データが見つかりません）');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('年齢別成績 (年齢混合戦のみ)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...keys.map((key) {
              final data = stats[key] as Map;
              final total = (data['total'] as num).toInt();
              final winRate = ((data['win'] as num) / total * 100);
              final placeRate = ((data['place'] as num) / total * 100);
              final showRate = ((data['show'] as num) / total * 100);
              return ListTile(
                title: Text(key, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('勝率 ${winRate.toStringAsFixed(1)}% / 連対率 ${placeRate.toStringAsFixed(1)}% / 複勝率 ${showRate.toStringAsFixed(1)}%\n($total頭)'),
              );
            }),
            const SizedBox(height: 8),
            const Text(
              '※出走馬に複数の年齢が含まれる過去レースのみを集計対象としています（2歳戦・3歳限定戦など同世代戦は除外）。\n'
              '※3歳馬は古馬との斤量差（馬齢による斤量減）の恩恵も含まれた成績です。各馬の斤量と合わせて判断してください。',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHorseWeightStatsCard(Map<String, dynamic> stats, double avgWeight) {
    // [修正] 馬体重増減別を7区分に変更 (v.2026.10.30+26103001)
    final categories = StatisticsService.weightChangeCategories;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // [修正] 見出しを「馬体重増減別成績」に変更し、勝ち馬の平均馬体重の行を削除（平均・中央値は上の「勝ち馬の馬体重傾向」カードにある） (v.2026.10.30+26103001)
            Text('馬体重増減別成績', style: Theme.of(context).textTheme.titleMedium),
            const Divider(),
            ...categories.where((cat) => stats.containsKey(cat) && (stats[cat]['total'] as int) > 0).map((key) {
              final data = stats[key];
              final total = data['total'] as int;
              final winRate = (data['win'] / total * 100);
              final placeRate = (data['place'] / total * 100);
              final showRate = (data['show'] / total * 100);
              return ListTile(
                title: Text(key, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('勝率 ${winRate.toStringAsFixed(1)}% / 連対率 ${placeRate.toStringAsFixed(1)}% / 複勝率 ${showRate.toStringAsFixed(1)}% \n($total頭)'),
              );
            }),
            if (stats.isEmpty) const Text('データがありません'),
          ],
        ),
      ),
    );
  }

  Widget _buildJockeyStatsTable(Map<String, dynamic> stats) {
    final sortedJockeys = stats.entries.where((e) => e.value['total'] > 1).toList()
      ..sort((a, b) => (b.value['show'] / b.value['total']).compareTo(a.value['show'] / a.value['total']));

    if (sortedJockeys.isEmpty) return const Text('データがありません (2回以上騎乗のみ表示)');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('騎手別成績 (2回以上騎乗)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16.0,
                columns: const [
                  DataColumn(label: Text('騎手')),
                  DataColumn(label: Text('勝率'), numeric: true),
                  DataColumn(label: Text('連対率'), numeric: true),
                  DataColumn(label: Text('複勝率'), numeric: true),
                  DataColumn(label: Text('度数')),
                ],
                rows: sortedJockeys.take(20).map((entry) {
                  final data = entry.value;
                  final total = data['total'] as int;
                  final winRate = (data['win'] / total * 100);
                  final placeRate = (data['place'] / total * 100);
                  final showRate = (data['show'] / total * 100);
                  return DataRow(cells: [
                    // [修正] 騎手集計がIDキーになったため、表示名は値の name を使う。
                    // 旧形式（名前キー）では name が無いのでキーをそのまま表示する (v.2026.9.9+26090905)
                    DataCell(Text(
                        (data['name'] is String &&
                                (data['name'] as String).isNotEmpty)
                            ? data['name'] as String
                            : entry.key)),
                    DataCell(Text('${winRate.toStringAsFixed(1)}%')),
                    DataCell(Text('${placeRate.toStringAsFixed(1)}%')),
                    DataCell(Text('${showRate.toStringAsFixed(1)}%')),
                    DataCell(Text('(${data['win']}-${data['place']-data['win']}-${data['show']-data['place']}-${total-data['show']})')),
                  ]);
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrainerStatsTable(Map<String, dynamic> stats) {
    final sortedTrainers = stats.entries.where((e) => e.value['total'] > 1).toList()
      ..sort((a, b) => (b.value['show'] / b.value['total']).compareTo(a.value['show'] / a.value['total']));

    if (sortedTrainers.isEmpty) return const Text('データがありません (2回以上出走のみ表示)');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('調教師別成績 (2回以上出走)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16.0,
                columns: const [
                  DataColumn(label: Text('調教師')),
                  DataColumn(label: Text('勝率'), numeric: true),
                  DataColumn(label: Text('連対率'), numeric: true),
                  DataColumn(label: Text('複勝率'), numeric: true),
                  DataColumn(label: Text('度数')),
                ],
                rows: sortedTrainers.take(20).map((entry) {
                  final data = entry.value;
                  final total = data['total'] as int;
                  final winRate = (data['win'] / total * 100);
                  final placeRate = (data['place'] / total * 100);
                  final showRate = (data['show'] / total * 100);
                  return DataRow(cells: [
                    DataCell(Text(entry.key)),
                    DataCell(Text('${winRate.toStringAsFixed(1)}%')),
                    DataCell(Text('${placeRate.toStringAsFixed(1)}%')),
                    DataCell(Text('${showRate.toStringAsFixed(1)}%')),
                    DataCell(Text('(${data['win']}-${data['place']-data['win']}-${data['show']-data['place']}-${total-data['show']})')),
                  ]);
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}