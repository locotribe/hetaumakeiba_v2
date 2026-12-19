// lib/screens/shutuba_table_page.dart

import 'dart:async';

import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_repository.dart';
// [追加] 個別ラップ取得Step2: 出馬表を開いたときに前走の個別ラップを取りに行く (v.2026.9.23+26092304)
import 'package:hetaumakeiba_v2/services/horse_laptime_service.dart';
import 'package:hetaumakeiba_v2/db/repositories/race_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/shutuba_table_cache_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/track_condition_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/user_repository.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/services/jma_weather_service.dart';
import 'package:hetaumakeiba_v2/services/open_meteo_service.dart';
// [追加] 馬場予測の天気材料の見直し Step3: 起点の測定から発走までの雨（アメダスの実測＋予報）を用意する (v.2026.11.18+26111803)
import 'package:hetaumakeiba_v2/services/track_rain_service.dart';
// [追加] JRA発表の取り込みと表示 Step4: レース情報タブの天候・馬場のタイルに出す JRA の馬場情報の取得と読み出し (v.2026.12.19+26121904)
import 'package:hetaumakeiba_v2/logic/jra_going_tile.dart';
import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';
import 'package:hetaumakeiba_v2/services/jra_baba_info_service.dart';
import 'package:hetaumakeiba_v2/logic/analysis/horse_record_asof_filter.dart';
// [追加] 前走と路線の部品 Step2: 前走騎手・前走馬体重の前走を共通の部品で決める (v.2026.10.16+26101606)
import 'package:hetaumakeiba_v2/logic/previous_race.dart';
import 'package:hetaumakeiba_v2/logic/analysis/leg_style_analyzer.dart';
import 'package:hetaumakeiba_v2/logic/analysis/race_analyzer.dart';
import 'package:hetaumakeiba_v2/logic/analysis/simulation_params_calculator.dart';
import 'package:hetaumakeiba_v2/logic/analysis/speed_index_calculator.dart';
import 'package:hetaumakeiba_v2/logic/analysis/stats_analyzer.dart';
import 'package:hetaumakeiba_v2/logic/horse_stats_analyzer.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_simulation_params_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_speed_index_repository.dart';
import 'package:hetaumakeiba_v2/logic/parse.dart';
import 'package:hetaumakeiba_v2/logic/race_info_parser.dart';
import 'package:hetaumakeiba_v2/services/user_session.dart';
import 'package:hetaumakeiba_v2/models/horse_memo_model.dart';
import 'package:hetaumakeiba_v2/models/horse_performance_model.dart';
import 'package:hetaumakeiba_v2/models/jockey_combo_stats_model.dart';
import 'package:hetaumakeiba_v2/models/race_data.dart';
import 'package:hetaumakeiba_v2/models/race_preparation_status_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/models/shutuba_table_cache_model.dart';
import 'package:hetaumakeiba_v2/models/user_mark_model.dart';
import 'package:hetaumakeiba_v2/services/horse_profile_sync_service.dart';
import 'package:hetaumakeiba_v2/services/race_preparation_service.dart';
// [追加] 出走の意味 調教の行 Step4: 調教・近況が変わった知らせ (v.2026.10.24+26102404)
import 'package:hetaumakeiba_v2/services/training_data_events.dart';
import 'package:hetaumakeiba_v2/services/shutuba_table_scraper_service.dart';
import 'package:hetaumakeiba_v2/utils/gate_color_utils.dart';
import 'package:hetaumakeiba_v2/utils/speed_index_date_parser.dart';
import 'package:hetaumakeiba_v2/widgets/shutuba_tabs/performance_tab.dart';
import 'package:hetaumakeiba_v2/widgets/shutuba_tabs/starters_tab.dart';
// [修正] 馬詳細タブStep3: メモタブ・調教タブを廃止し、馬詳細タブにまとめた (v.2026.9.23+26092308)
import 'package:hetaumakeiba_v2/widgets/shutuba_tabs/horse_detail_tab.dart';
// [追加] 陣営の本気度指数 実施順6: 出走の意味の計算・保存 (v.2026.10.3+26100308)
import 'package:hetaumakeiba_v2/logic/entry_meaning_snapshot.dart';
import 'package:hetaumakeiba_v2/services/entry_meaning_service.dart';
// [追加] 基本情報整理と本賞金照合 Step4: 本賞金が無い過去の重賞の出馬表を、スクレイピングの順番待ちで1件ずつ取る (v.2026.10.15+26101507)
import 'package:hetaumakeiba_v2/services/scraping_manager.dart';
import 'package:hetaumakeiba_v2/widgets/shutuba_tabs/user_mark_dropdown.dart';
import 'package:hetaumakeiba_v2/widgets/themed_tab_bar.dart';
import 'package:hetaumakeiba_v2/widgets/shutuba_tabs/race_info_tab.dart'; // ▼ 追加
import 'package:hetaumakeiba_v2/widgets/shutuba_tabs/race_simulation_tab.dart'; // ▼ 追加: 展開シミュタブ

enum SortableColumn {
  gateNumber,
  horseNumber,
  horseName,
  popularity,
  odds,
  carriedWeight,
  horseWeight,
  bestTime,
  fastestAgari,
  legStyle,
  trainer,
  owner,
}

class ShutubaTablePage extends StatefulWidget {
  final String raceId;
  final RaceResult? raceResult;
  final PredictionRaceData? predictionRaceData;
  final Function(PredictionRaceData)? onDataRefreshed;

  const ShutubaTablePage({super.key, required this.raceId, this.raceResult,
    this.predictionRaceData, this.onDataRefreshed, });

  @override
  State<ShutubaTablePage> createState() => _ShutubaTablePageState();
}

class _ShutubaTablePageState extends State<ShutubaTablePage> with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  PredictionRaceData? _predictionRaceData;
  bool _isLoading = true;
  final ShutubaTableScraperService _scraperService = ShutubaTableScraperService();

  final RaceRepository _raceRepo = RaceRepository();
  final ShutubaTableCacheRepository _shutubaTableCacheRepository = ShutubaTableCacheRepository();
  final HorseRepository _horseRepo = HorseRepository();
  final UserRepository _userRepo = UserRepository();
  final HorseProfileSyncService _horseProfileSyncService = HorseProfileSyncService();

  final TrackConditionRepository _trackConditionRepo = TrackConditionRepository();

  // [追加] 0-9b-1 天気/馬場データ取得をrace_info_tab.dartから引き上げ（展開シミュタブと共有し二重取得を防ぐ） (v.2026.7.27+26072704)
  Future<TrackConditionRecord?>? _trackConditionFuture;
  // [追加] 馬場予測の起点（レース当日より前で一番新しい計測）。当日の計測が入っても動かない (v.2026.10.31+26103102)
  Future<TrackConditionRecord?>? _predictionBaseFuture;
  Future<Map<String, String>?>? _jmaWeatherFuture;
  Future<Map<String, dynamic>?>? _pinpointWeatherFuture;
  // [追加] 馬場予測の天気材料の見直し Step3: 馬場予測の材料（起点の測定と雨）。レース情報タブと展開シミュで共有する (v.2026.11.18+26111803)
  Future<TrackPredictionInputs>? _trackPredictionFuture;
  // [追加] JRA発表の取り込みと表示 Step4: JRA の馬場情報（このレースの開催日の分）。レース情報タブの天候・馬場のタイルで使う (v.2026.12.19+26121904)
  Future<JraBabaMeeting?>? _jraInfoFuture;
  TrackConditionRecord? _currentTrackRecord;
  TrackConditionRecord? _cachedPrevRecord;

  final Map<String, String> _mfNameCache = {};
  final Map<String, JockeyComboStats> _jockeyComboCache = {};

  SortableColumn _sortColumn = SortableColumn.horseNumber;
  bool _isAscending = true;
  late TabController _tabController;
  String? _highlightedRaceId;

  bool _isCourseOnlyMode = true;

  // [追加] Phase 4-D: RacePreparationServiceの完了通知を購読し、戦績取得完了時に
  // 分析をローカル再計算するために保持する (v.2026.9.5+26090504)
  StreamSubscription<RacePreparationStepCompleted>? _preparationStepSubscription;
  // [追加] 出走の意味 調教の行 Step4: 調教・近況が変わった知らせ（取得ボタン・馬を開いたときの取得・直前の取り直し）の購読 (v.2026.10.24+26102404)
  StreamSubscription<String>? _trainingEventsSubscription;

  // [追加] 陣営の本気度指数 実施順6: 出走の意味の計算結果と、計算の重なりを防ぐ印 (v.2026.10.3+26100308)
  final EntryMeaningService _entryMeaningService = EntryMeaningService();
  EntryMeaningSnapshot? _entryMeaningSnapshot;
  bool _entryMeaningLoaded = false;
  bool _entryMeaningRunning = false;
  bool _entryMeaningRerun = false;

  // [追加] 基本情報整理と本賞金照合 Step4: この画面で本賞金の取得を積んだレースID（失敗しても同じ画面では積み直さない） (v.2026.10.15+26101507)
  final Set<String> _basePrizeRequestedRaceIds = {};

  @override
  bool get wantKeepAlive => true;


  @override
  void initState() {
    super.initState();
    // [修正] 馬詳細タブStep3: タブを6→5（メモ・調教を馬詳細にまとめた） (v.2026.9.23+26092308)
    _tabController = TabController(length: 5, vsync: this);
    _loadShutubaData();

    // [追加] Phase 4-D: horsePerformance/pastRaceResultsの完了を受けて、
    // このレースのキャッシュ済み分析をスクレイプ無しでローカル再計算する (v.2026.9.5+26090504)
    _preparationStepSubscription =
        RacePreparationService.stepCompletedStream.listen((event) {
      if (event.raceId != widget.raceId) return;
      // [追加] 出走の意味 調教の行 Step4: 調教・調教の遡りの完了では、調教・近況が変わったときだけ出走の意味を計算し直す (v.2026.10.24+26102404)
      if (event.step == PreparationStep.training ||
          event.step == PreparationStep.trainingHistory) {
        unawaited(_refreshEntryMeaningsIfTrainingChanged());
        return;
      }
      if (event.step != PreparationStep.horsePerformance &&
          event.step != PreparationStep.pastRaceResults) {
        return;
      }
      _recomputeAnalysisFromCache();
    });
    // [追加] 出走の意味 調教の行 Step4 (v.2026.10.24+26102404)
    _trainingEventsSubscription = TrainingDataEvents.updated.listen((raceId) {
      if (raceId != widget.raceId) return;
      unawaited(_refreshEntryMeaningsIfTrainingChanged());
    });
  }

  // [追加] 0-9b-1 race_info_tab.dartから引き上げ（レース情報タブと展開シミュタブで天気/馬場取得を共有） (v.2026.7.27+26072704)
  bool _isWeatherLocked() {
    if (_predictionRaceData == null) return true;
    try {
      int year = DateTime.now().year;
      int month = DateTime.now().month;
      int day = DateTime.now().day;
      final dateMatch = RegExp(r'(\d{4})[^\d]*(\d{1,2})[^\d]*(\d{1,2})').firstMatch(_predictionRaceData!.raceDate);
      if (dateMatch != null) {
        year = int.parse(dateMatch.group(1)!);
        month = int.parse(dateMatch.group(2)!);
        day = int.parse(dateMatch.group(3)!);
      } else {
        return true;
      }
      final timeStr = _predictionRaceData!.startTime ?? "15:00";
      final timeParts = timeStr.split(':');
      int hour = 15;
      int minute = 0;
      if (timeParts.length >= 2) {
        hour = int.tryParse(timeParts[0]) ?? 15;
        minute = int.tryParse(timeParts[1]) ?? 0;
      }
      final raceDateTime = DateTime(year, month, day, hour, minute);
      final lockTime = raceDateTime.add(const Duration(hours: 1));
      return DateTime.now().isAfter(lockTime);
    } catch (e) {
      return true;
    }
  }

  // [追加] 0-9b-1 race_info_tab.dartから引き上げ (v.2026.7.27+26072704)
  void _loadWeatherAndTrackData({bool forceRefresh = false}) {
    if (_predictionRaceData == null) return;
    _loadTrackCondition();
    setState(() {
      final venue = _predictionRaceData!.venue;
      final raceId = _predictionRaceData!.raceId;
      final isLocked = _isWeatherLocked();

      _jmaWeatherFuture = JmaWeatherService.fetchWeatherAndPop(
          venue,
          raceId,
          forceRefresh: forceRefresh,
          isPastRace: isLocked
      );

      _pinpointWeatherFuture = OpenMeteoService.fetchDetailedWeather(
          venue,
          _predictionRaceData!.raceDate,
          _predictionRaceData!.startTime ?? "15:00",
          raceId,
          forceRefresh: forceRefresh,
          isPastRace: isLocked
      );

      // [追加] 馬場予測の天気材料の見直し Step3: 起点の測定とピンポイント天気がそろったら、起点から発走までの雨を用意する (v.2026.11.18+26111803)
      _trackPredictionFuture = _loadTrackPrediction(
        baseFuture: _predictionBaseFuture ?? _trackConditionFuture,
        pinpointFuture: _pinpointWeatherFuture,
        raceId: raceId,
        raceDate: _predictionRaceData!.raceDate,
        startTime: _predictionRaceData!.startTime,
        isLocked: isLocked,
      );
      // [追加] JRA発表の取り込みと表示 Step4: 天候・馬場のタイルに出す JRA の馬場情報を用意する（出馬表を開いたとき・更新のとき） (v.2026.12.19+26121904)
      _jraInfoFuture = _loadJraInfo(race: _predictionRaceData!, forceRefresh: forceRefresh);
    });
  }

  // [追加] JRA発表の取り込みと表示 Step4: このレースの開催日の JRA の馬場情報を用意する。レース日が今日から2日後までのときだけ JRA のページを取り直し（[forceRefresh] なら10分以内でも取る）、過去のレースなどは保存済みの値を読むだけ。JRA 以外の競馬場・日付が読めない・取れない・失敗のときは null（タイルは今までの表示のまま）。例外は出さない (v.2026.12.19+26121904)
  Future<JraBabaMeeting?> _loadJraInfo({required PredictionRaceData race, required bool forceRefresh}) async {
    if (race.raceId.length < 6) return null;
    final venueCode = race.raceId.substring(4, 6);
    if (!isJraVenueCode(venueCode)) return null;
    final raceDateKey = jraRaceDateKey(race.raceDate);
    if (raceDateKey == null) return null;
    try {
      if (shouldRefreshJra(raceDateKey, DateTime.now())) {
        await JraBabaInfoService.refresh(force: forceRefresh);
      }
      return await JraBabaInfoService.loadMeeting(venueCode, raceDateKey);
    } catch (_) {
      return null;
    }
  }

  // [追加] 馬場予測の天気材料の見直し Step3: 馬場予測の材料を用意する。起点やピンポイント天気が取れなくても、例外にせず取れた分で返す (v.2026.11.18+26111803)
  Future<TrackPredictionInputs> _loadTrackPrediction({
    required Future<TrackConditionRecord?>? baseFuture,
    required Future<Map<String, dynamic>?>? pinpointFuture,
    required String raceId,
    required String raceDate,
    required String? startTime,
    required bool isLocked,
  }) async {
    TrackConditionRecord? baseline;
    try {
      baseline = baseFuture == null ? null : await baseFuture;
    } catch (_) {
      baseline = null;
    }
    Map<String, dynamic>? pinpoint;
    try {
      pinpoint = pinpointFuture == null ? null : await pinpointFuture;
    } catch (_) {
      pinpoint = null;
    }
    final rain = await TrackRainService.load(
      raceId: raceId,
      baseline: baseline,
      raceDate: raceDate,
      startTime: startTime,
      pinpoint: pinpoint,
      isLocked: isLocked,
    );
    return TrackPredictionInputs(baseline: baseline, rain: rain);
  }

  // [追加] 0-9b-1 race_info_tab.dartから引き上げ (v.2026.7.27+26072704)
  void _loadTrackCondition() {
    if (_predictionRaceData == null || _predictionRaceData!.raceId.length < 6) return;
    final venueCode = _predictionRaceData!.raceId.substring(4, 6);
    setState(() {
      _trackConditionFuture = _trackConditionRepo.getLatestTrackConditionsForEachCourse().then((records) {
        try {
          final newRecord = records.firstWhere((r) {
            final idStr = r.trackConditionId.toString();
            if (idStr.length >= 6) {
              return idStr.substring(4, 6) == venueCode;
            }
            return false;
          });

          if (_currentTrackRecord != null && _currentTrackRecord!.trackConditionId != newRecord.trackConditionId) {
            _cachedPrevRecord = _currentTrackRecord;
          }
          _currentTrackRecord = newRecord;

          return newRecord;
        } catch (e) {
          return null;
        }
      });
      // [追加] 馬場予測の起点を取る。レース当日より前の計測が無いときだけ最新の計測を使う (v.2026.10.31+26103102)
      final predictionRaceId = _predictionRaceData!.raceId;
      final predictionRaceDate = _predictionRaceData!.raceDate;
      _predictionBaseFuture = _trackConditionFuture!.then((latest) async {
        final before = await _trackConditionRepo.getLatestTrackConditionBeforeRaceDay(
          raceId: predictionRaceId,
          raceDate: predictionRaceDate,
        );
        return before ?? latest;
      });
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    // [追加] Phase 4-D: RacePreparationServiceの完了通知の購読を解除する (v.2026.9.5+26090504)
    _preparationStepSubscription?.cancel();
    // [追加] 出走の意味 調教の行 Step4 (v.2026.10.24+26102404)
    _trainingEventsSubscription?.cancel();
    super.dispose();
  }

  Future<PredictionRaceData?> _getShutubaDataWithProfile(String raceId) async {
    final cache = await _shutubaTableCacheRepository.getShutubaTableCache(raceId);
    if (cache != null) {
      var data = cache.predictionRaceData;
      final List<PredictionHorseDetail> updatedHorses = [];

      for (var horse in data.horses) {
        final profile = await _horseRepo.getHorseProfile(horse.horseId);
        if (profile != null) {
          _mfNameCache[horse.horseId] = profile.mfName;
          updatedHorses.add(PredictionHorseDetail(
            horseId: horse.horseId,
            horseNumber: horse.horseNumber,
            gateNumber: horse.gateNumber,
            horseName: horse.horseName,
            sexAndAge: horse.sexAndAge,
            jockey: horse.jockey,
            jockeyId: horse.jockeyId,
            carriedWeight: horse.carriedWeight,
            trainerName: horse.trainerName,
            trainerAffiliation: horse.trainerAffiliation,
            odds: horse.odds,
            effectiveOdds: horse.effectiveOdds,
            popularity: horse.popularity,
            horseWeight: horse.horseWeight,
            userMark: horse.userMark,
            userMemo: horse.userMemo,
            isScratched: horse.isScratched,
            predictionScore: horse.predictionScore,
            conditionFit: horse.conditionFit,
            distanceCourseAptitudeStats: horse.distanceCourseAptitudeStats,
            trackAptitudeLabel: horse.trackAptitudeLabel,
            bestTimeStats: horse.bestTimeStats,
            fastestAgariStats: horse.fastestAgariStats,
            bestCourseTimeStats: horse.bestCourseTimeStats, // ▼ 追加
            fastestCourseAgariStats: horse.fastestCourseAgariStats, // ▼ 追加
            overallScore: horse.overallScore,
            expectedValue: horse.expectedValue,
            legStyleProfile: horse.legStyleProfile,
            previousHorseWeight: horse.previousHorseWeight,
            previousJockey: horse.previousJockey,
            // [追加] 再構築で前走騎手IDが失われると乗り替わり判定が名前比較に戻るため引き継ぐ (v.2026.9.21+26092102)
            previousJockeyId: horse.previousJockeyId,
            ownerName: (profile.ownerName.isNotEmpty) ? profile.ownerName : horse.ownerName,
            ownerId: (profile.ownerId.isNotEmpty) ? profile.ownerId : horse.ownerId,
            ownerImageLocalPath: (profile.ownerImageLocalPath.isNotEmpty) ? profile.ownerImageLocalPath : horse.ownerImageLocalPath,
            breederName: (profile.breederName.isNotEmpty) ? profile.breederName : horse.breederName,
            fatherName: (profile.fatherName.isNotEmpty) ? profile.fatherName : horse.fatherName,
            motherName: (profile.motherName.isNotEmpty) ? profile.motherName : horse.motherName,
            mfName: (profile.mfName.isNotEmpty) ? profile.mfName : horse.mfName,
            jockeyComboStats: horse.jockeyComboStats,
            // ▼ [修正] 再構築時に競馬新聞マークが false にリセットされる不具合を修正 (v.2026.7.28+26072805)
            isBlinker: horse.isBlinker,
            isFirstBlinker: horse.isFirstBlinker,
            isMaruGai: horse.isMaruGai,
            isMaruChi: horse.isMaruChi,
            // ▲ [修正]
          ));
        } else {
          updatedHorses.add(horse);
        }
      }

      return PredictionRaceData(
        raceId: data.raceId,
        raceName: data.raceName,
        raceDate: data.raceDate,
        venue: data.venue,
        raceNumber: data.raceNumber,
        shutubaTableUrl: data.shutubaTableUrl,
        raceGrade: data.raceGrade,
        raceDetails1: data.raceDetails1,
        horses: updatedHorses,
        racePacePrediction: data.racePacePrediction,
        trackType: data.trackType,
        distanceValue: data.distanceValue,
        direction: data.direction,
        courseInOut: data.courseInOut,
        weather: data.weather,
        trackCondition: data.trackCondition,
        holdingTimes: data.holdingTimes,
        holdingDays: data.holdingDays,
        raceCategory: data.raceCategory,
        horseCount: data.horseCount,
        startTime: data.startTime,
        basePrize1st: data.basePrize1st,
        basePrize2nd: data.basePrize2nd,
        basePrize3rd: data.basePrize3rd,
        basePrize4th: data.basePrize4th,
        basePrize5th: data.basePrize5th,
      );
    }
    return null;
  }
  int _tableUpdateKey = DateTime.now().millisecondsSinceEpoch;
  Future<void> _loadShutubaData({bool refresh = false}) async {
    if (!refresh) {
      setState(() {
        _isLoading = true;
      });
    }

    try {
      PredictionRaceData? data;

      if (!refresh) {
        data = await _getShutubaDataWithProfile(widget.raceId);
      }

      if (data == null && widget.predictionRaceData != null && !refresh) {
        data = widget.predictionRaceData;
      }
      else if (data == null && widget.raceResult != null && !refresh) {
        data = _createPredictionDataFromRaceResult(widget.raceResult!);
      }

      if (data == null || refresh) {
        data = await _fetchDataWithUserMarks();
        if (data != null) {
          final cache = ShutubaTableCache(
            raceId: data.raceId,
            predictionRaceData: data,
            lastUpdatedAt: DateTime.now(),
          );
          await _shutubaTableCacheRepository.insertOrUpdateShutubaTableCache(cache);
          final enrichedData = await _getShutubaDataWithProfile(widget.raceId);
          if (enrichedData != null) {
            data = enrichedData;
          }
        }
      }

      if (data != null && widget.raceResult != null) {
        for (var horse in data.horses) {
          try {
            final resultHorse = widget.raceResult!.horseResults.firstWhere(
                  (hr) => hr.horseId == horse.horseId,
            );
            if (resultHorse.horseWeight.isNotEmpty && resultHorse.horseWeight != '--') {
              // 増減込みの馬体重をそのまま上書きする（例: "480(+2)"）
              horse.horseWeight = resultHorse.horseWeight;
            }
          } catch (_) {}
        }
      }

      if (mounted) {
        if (data != null) {
          if (widget.onDataRefreshed != null) {
            widget.onDataRefreshed!(data);
          }
        }
        if (mounted) {
          setState(() {
            _predictionRaceData = data;
            _tableUpdateKey = DateTime.now().millisecondsSinceEpoch; // 追加
            _isLoading = false;
          });
        }

        // [追加] 0-9b-1 レース識別後、天気/馬場データを1回だけ取得（raceIdは不変のためレース単位で1回） (v.2026.7.27+26072704)
        if (data != null && _jmaWeatherFuture == null) {
          _loadWeatherAndTrackData();
        }

        // [追加] 陣営の本気度指数 実施順6: 出馬表を読み終えたら出走の意味を出す（初回・更新ボタン） (v.2026.10.3+26100308)
        if (data != null) {
          unawaited(_refreshEntryMeanings());
        }

        if (data != null) {
          _horseProfileSyncService.syncMissingHorseProfiles(data.horses, (updatedHorseId) async {
            if (!mounted) return;

            final updatedData = await _getShutubaDataWithProfile(widget.raceId);
            if (updatedData != null && mounted) {
              setState(() {
                _predictionRaceData = updatedData;
              });
              // [追加] 陣営の本気度指数 実施順6: プロフィールが届いたら出走の意味を計算し直す（同じ馬主の判定） (v.2026.10.3+26100308)
              unawaited(_refreshEntryMeanings());
            }
          });

          // [追加] Phase 4-C: レース準備の残りステップを自動でバックグラウンド投入 (v.2026.9.5+26090503)
          if (widget.raceResult == null) {
            unawaited(RacePreparationService().enqueuePreparation(
              raceId: widget.raceId,
              raceDate: data.raceDate,
              horseIds: data.horses.map((h) => h.horseId).toList(),
              raceName: data.raceName,
            ).catchError((e) {
              debugPrint('RacePreparationService.enqueuePreparation failed: $e');
            }));
          }

          // [追加] 個別ラップ取得Step2: 前走の個別ラップが未取得の馬だけ取りに行く。
          // レース準備が既に done のレース（過去に開いたレース）でも動くようにするため (v.2026.9.23+26092304)
          unawaited(HorseLapTimeService()
              .fetchAndSaveForHorses(
                  data.horses.map((h) => h.horseId).toList())
              .catchError((e) {
            debugPrint('HorseLapTimeService.fetchAndSaveForHorses failed: $e');
          }));
        }
      }
    } catch (e) {
      debugPrint('出馬表データの読み込みに失敗: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
      rethrow; // ▼ 握りつぶさずに上位に投げる
    }
  }

  Future<void> _updateMarkAndSaveInBackground(UserMark mark) async {
    await _userRepo.insertOrUpdateUserMark(mark);
    if (_predictionRaceData != null) {
      final newCache = ShutubaTableCache(
        raceId: widget.raceId,
        predictionRaceData: _predictionRaceData!,
        lastUpdatedAt: DateTime.now(),
      );
      await _shutubaTableCacheRepository.insertOrUpdateShutubaTableCache(newCache);
    }
  }

  Future<void> _deleteMarkAndSaveInBackground(PredictionHorseDetail horse) async {
    final userId = UserSession().localUserId;
    if (userId == null) return;

    await _userRepo.deleteUserMark(userId, widget.raceId, horse.horseId);
    if (_predictionRaceData != null) {
      final newCache = ShutubaTableCache(
        raceId: widget.raceId,
        predictionRaceData: _predictionRaceData!,
        lastUpdatedAt: DateTime.now(),
      );
      await _shutubaTableCacheRepository.insertOrUpdateShutubaTableCache(newCache);
    }
  }

  PredictionRaceData _createPredictionDataFromRaceResult(RaceResult raceResult) {
    final horses = raceResult.horseResults.map((hr) {
      final weightMatch = RegExp(r'(\d+)\((.*?)\)').firstMatch(hr.horseWeight);
      final trainerName = hr.trainerName;
      final trainerAffiliation = hr.trainerAffiliation;

      return PredictionHorseDetail(
        horseId: hr.horseId,
        horseNumber: int.tryParse(hr.horseNumber) ?? 0,
        gateNumber: int.tryParse(hr.frameNumber) ?? 0,
        horseName: hr.horseName,
        sexAndAge: hr.sexAndAge,
        jockey: hr.jockeyName,
        jockeyId: hr.jockeyId,
        carriedWeight: double.tryParse(hr.weightCarried) ?? 0.0,
        trainerName: trainerName,
        trainerAffiliation: trainerAffiliation,
        odds: double.tryParse(hr.odds),
        popularity: int.tryParse(hr.popularity),
        horseWeight: weightMatch?.group(1),
        isScratched: int.tryParse(hr.rank) == null,
      );
    }).toList();

    final raceNumber = raceResult.raceId.length >= 2
        ? int.tryParse(raceResult.raceId.substring(raceResult.raceId.length - 2))?.toString() ?? ''
        : '';

    // [追加] raceInfoからコース情報(トラック種別/距離/方向/内外回り)を復元 (v.13.41.1)
    final courseInfo = RaceInfoParser.parse(raceResult.raceInfo);

    return PredictionRaceData(
      raceId: raceResult.raceId,
      raceName: raceResult.raceTitle,
      raceDate: raceResult.raceDate,
      venue: racecourseDict.entries.firstWhere((e) => raceResult.raceInfo.contains(e.value), orElse: () => const MapEntry("", "")).value,
      raceNumber: raceNumber,
      shutubaTableUrl: 'https://db.netkeiba.com/race/${raceResult.raceId}',
      raceGrade: raceResult.raceGrade,
      raceDetails1: raceResult.raceInfo,
      horses: horses,
      trackType: courseInfo.trackType,
      distanceValue: courseInfo.distanceValue,
      direction: courseInfo.direction,
      courseInOut: courseInfo.courseInOut,
    );
  }

  Future<void> _updateDynamicData() async {
    if (widget.raceResult != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('レース結果確定後はオッズを更新できません。')));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('最新情報を取得中...')));
    try {
      await _loadShutubaData(refresh: true);

      if(mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('情報を更新しました。')));
      }

    } catch (e) {
      if(mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('情報の更新に失敗しました: $e')));
      }
    }
  }

  Future<PredictionRaceData?> _fetchDataWithUserMarks() async {
    final raceData = await _scraperService.scrapeAllData(widget.raceId);
    await _applyAnalysisToRaceData(raceData);
    return raceData;
  }

  // [追加] Phase 4-D: _fetchDataWithUserMarks()から分析処理のみを抽出。
  // スクレイプ結果とキャッシュからの再計算(_recomputeAnalysisFromCache)の両方から
  // 呼べるようにする。挙動は抽出前と完全に同一（計算式・条件分岐・呼び出し順序・
  // 引数を一切変更していない） (v.2026.9.5+26090504)
  Future<void> _applyAnalysisToRaceData(PredictionRaceData raceData) async {
    final userId = UserSession().localUserId;
    if (userId == null) {
      return;
    }

    final results = await Future.wait([
      _userRepo.getAllUserMarksForRace(userId, widget.raceId),
      _horseRepo.getMemosForRace(userId, widget.raceId),
    ]);

    final userMarks = results[0] as List<UserMark>;
    final userMemos = results[1] as List<HorseMemo>;

    final marksMap = {for (var mark in userMarks) mark.horseId: mark};
    final memosMap = {for (var memo in userMemos) memo.horseId: memo};

    // [修正] 過去レースで未来の成績が分析に混入するリークを防止 (v.2026.9.4+26090404)
    final DateTime? asOfForRecords = parseRaceDateForSpeedIndex(raceData.raceDate);

    final Map<String, List<HorseRaceRecord>> allPastRecords = {};
    final Set<String> pastRaceIdsToFetch = {};
    // [追加] 前走と路線の部品 Step2: 馬ID → 前走（実際に出走した一番新しい走） (v.2026.10.16+26101606)
    final Map<String, HorseRaceRecord> previousRecordsByHorse = {};

    for (var horse in raceData.horses) {
      if (marksMap.containsKey(horse.horseId)) {
        horse.userMark = marksMap[horse.horseId];
      }
      if (memosMap.containsKey(horse.horseId)) {
        horse.userMemo = memosMap[horse.horseId];
        // ▼ 変更: スクレイピングでオッズが取れなかった時だけメモのオッズを参考値として入れる
        if (horse.odds == null && memosMap[horse.horseId]!.odds != null) {
          horse.odds = memosMap[horse.horseId]!.odds;
        }
        if (horse.popularity == null && memosMap[horse.horseId]!.popularity != null) {
          horse.popularity = memosMap[horse.horseId]!.popularity;
        }
      }
      // [修正] 過去レースで未来の成績が分析に混入するリークを防止。asOfForRecordsが
      // パース不能な場合は現行動作を維持しフィルタしない (v.2026.9.4+26090404)
      final allRecordsForHorse =
          await _horseRepo.getHorsePerformanceRecords(horse.horseId);
      final pastRecords = asOfForRecords != null
          ? filterRecordsBeforeAsOf(
              allRecordsForHorse,
              asOf: asOfForRecords,
              excludeRaceId: widget.raceId,
            )
          : allRecordsForHorse;
      allPastRecords[horse.horseId] = pastRecords;

      // [修正] 前走と路線の部品 Step2: 前走は取消・除外・着順が空欄の行を飛ばした、実際に出走した一番新しい走にする（本気度の「出走の意味」と同じ決め方）。asOfForRecords が読めないときは日付で絞らない (v.2026.10.16+26101606)
      final previousRecord = previousStartOf(pastRecords, asOfForRecords);
      if (previousRecord != null) {
        previousRecordsByHorse[horse.horseId] = previousRecord;
        final previousRaceId = previousRecord.raceId;
        if (previousRaceId.isNotEmpty) {
          pastRaceIdsToFetch.add(previousRaceId);
        }
      }
    }

    final pastRaceResults = await _raceRepo.getMultipleRaceResults(pastRaceIdsToFetch.toList());

    for (var horse in raceData.horses) {
      final pastRecords = allPastRecords[horse.horseId] ?? [];

      // [修正] 前走と路線の部品 Step2: 上のループで決めた前走を使う (v.2026.10.16+26101606)
      final previousRecord = previousRecordsByHorse[horse.horseId];
      if (previousRecord != null) {
        horse.previousJockey = previousRecord.jockey;
        // [追加] 乗り替わり判定をIDで行うため、前走騎手IDも保持する (v.2026.9.21+26092102)
        horse.previousJockeyId = previousRecord.jockeyId;
        horse.previousHorseWeight = previousRecord.horseWeight;

        final previousRaceResult = pastRaceResults[previousRecord.raceId];
        if (previousRaceResult != null) {
          try {
            final horseResult = previousRaceResult.horseResults.firstWhere((hr) => hr.horseId == horse.horseId);
            horse.ownerName = horseResult.ownerName;
          } catch (e) {
          }
        }
      }
      _jockeyComboCache[horse.horseId] = HorseStatsAnalyzer.analyzeJockeyCombo(
        currentJockeyId: horse.jockeyId,
        performanceRecords: pastRecords,
        raceResults: pastRaceResults,
      );
      horse.legStyleProfile = LegStyleAnalyzer.getRunningStyle(pastRecords);
      horse.jockeyComboStats = HorseStatsAnalyzer.analyzeJockeyCombo(
        currentJockeyId: horse.jockeyId,
        performanceRecords: pastRecords,
        raceResults: pastRaceResults,
      );
      horse.distanceCourseAptitudeStats = StatsAnalyzer.analyzeDistanceCourseAptitude(
        raceData: raceData,
        pastRecords: pastRecords,
      );
      horse.trackAptitudeLabel = StatsAnalyzer.analyzeTrackAptitude(
        pastRecords: pastRecords,
      );

      // 1. 持ち時計（全成績）
      horse.bestTimeStats = StatsAnalyzer.analyzeBestTime(
        raceData: raceData,
        pastRecords: pastRecords,
      );
      if (horse.bestTimeStats?.sourceRaceId != null && horse.bestTimeStats!.sourceRaceId!.length >= 10) {
        // [修正] 先頭10桁一致ではなく競馬場コード＋開催日で照合 (v.2026.9.19+26091901)
        final trackCondition = await _trackConditionRepo.getTrackConditionForRace(
          raceId: horse.bestTimeStats!.sourceRaceId!,
          raceDate: horse.bestTimeStats!.date,
        );
        if (trackCondition != null) {
          final isDirt = horse.bestTimeStats!.venueAndDistance?.contains('ダ') ?? false;
          horse.bestTimeStats = horse.bestTimeStats!.copyWithTrackCondition(
            cushionValue: trackCondition.cushionValue,
            moistureGoal: isDirt ? trackCondition.moistureDirtGoal : trackCondition.moistureTurfGoal,
            moisture4c: isDirt ? trackCondition.moistureDirt4c : trackCondition.moistureTurf4c,
          );
        }
      }

      // 2. 持ち時計（同コース限定）
      horse.bestCourseTimeStats = StatsAnalyzer.analyzeBestCourseTime(
        raceData: raceData,
        pastRecords: pastRecords,
      );
      if (horse.bestCourseTimeStats?.sourceRaceId != null && horse.bestCourseTimeStats!.sourceRaceId!.length >= 10) {
        // [修正] 先頭10桁一致ではなく競馬場コード＋開催日で照合 (v.2026.9.19+26091901)
        final trackCondition = await _trackConditionRepo.getTrackConditionForRace(
          raceId: horse.bestCourseTimeStats!.sourceRaceId!,
          raceDate: horse.bestCourseTimeStats!.date,
        );
        if (trackCondition != null) {
          final isDirt = horse.bestCourseTimeStats!.venueAndDistance?.contains('ダ') ?? false;
          horse.bestCourseTimeStats = horse.bestCourseTimeStats!.copyWithTrackCondition(
            cushionValue: trackCondition.cushionValue,
            moistureGoal: isDirt ? trackCondition.moistureDirtGoal : trackCondition.moistureTurfGoal,
            moisture4c: isDirt ? trackCondition.moistureDirt4c : trackCondition.moistureTurf4c,
          );
        }
      }

      // 3. 上がり最速（全成績）
      horse.fastestAgariStats = StatsAnalyzer.analyzeFastestAgari(
        pastRecords: pastRecords,
      );
      if (horse.fastestAgariStats?.sourceRaceId != null && horse.fastestAgariStats!.sourceRaceId!.length >= 10) {
        // [修正] 先頭10桁一致ではなく競馬場コード＋開催日で照合 (v.2026.9.19+26091901)
        final trackCondition = await _trackConditionRepo.getTrackConditionForRace(
          raceId: horse.fastestAgariStats!.sourceRaceId!,
          raceDate: horse.fastestAgariStats!.date,
        );
        if (trackCondition != null) {
          final isDirt = horse.fastestAgariStats!.venueAndDistance?.contains('ダ') ?? false;
          horse.fastestAgariStats = horse.fastestAgariStats!.copyWithTrackCondition(
            cushionValue: trackCondition.cushionValue,
            moistureGoal: isDirt ? trackCondition.moistureDirtGoal : trackCondition.moistureTurfGoal,
            moisture4c: isDirt ? trackCondition.moistureDirt4c : trackCondition.moistureTurf4c,
          );
        }
      }

      // 4. 上がり最速（同コース限定）
      horse.fastestCourseAgariStats = StatsAnalyzer.analyzeFastestCourseAgari(
        raceData: raceData,
        pastRecords: pastRecords,
      );
      if (horse.fastestCourseAgariStats?.sourceRaceId != null && horse.fastestCourseAgariStats!.sourceRaceId!.length >= 10) {
        // [修正] 先頭10桁一致ではなく競馬場コード＋開催日で照合 (v.2026.9.19+26091901)
        final trackCondition = await _trackConditionRepo.getTrackConditionForRace(
          raceId: horse.fastestCourseAgariStats!.sourceRaceId!,
          raceDate: horse.fastestCourseAgariStats!.date,
        );
        if (trackCondition != null) {
          final isDirt = horse.fastestCourseAgariStats!.venueAndDistance?.contains('ダ') ?? false;
          horse.fastestCourseAgariStats = horse.fastestCourseAgariStats!.copyWithTrackCondition(
            cushionValue: trackCondition.cushionValue,
            moistureGoal: isDirt ? trackCondition.moistureDirtGoal : trackCondition.moistureTurfGoal,
            moisture4c: isDirt ? trackCondition.moistureDirt4c : trackCondition.moistureTurf4c,
          );
        }
      }
    }

    // [追加] 展開シミュ用パラメータを全馬分算出してDBに保存 (v.13.43.0)
    final simulationParamsList = raceData.horses.map((horse) {
      final records = allPastRecords[horse.horseId] ?? [];
      return SimulationParamsCalculator.calculate(horse.horseId, records);
    }).toList();
    await HorseSimulationParamsRepository().upsertBatch(simulationParamsList);

    // [追加] スピード指数を全馬分算出してDBに保存 (v.2026.7.28+26072811)
    // confidenceの久々判定用に対象レース日付をasOfとして渡す。パース不能な場合はnull(中立)で算出する。
    final DateTime? raceDateForSpeedIndex =
        parseRaceDateForSpeedIndex(raceData.raceDate);
    final speedIndexList = raceData.horses.map((horse) {
      final records = allPastRecords[horse.horseId] ?? [];
      return SpeedIndexCalculator.calculate(
        horse.horseId,
        records,
        asOf: raceDateForSpeedIndex,
      );
    }).toList();
    await HorseSpeedIndexRepository().upsertBatch(speedIndexList);

    raceData.racePacePrediction = RaceAnalyzer.predictRacePace(
        raceData.horses, allPastRecords, []);
  }

  // [追加] Phase 4-D: RacePreparationServiceの完了通知(horsePerformance/pastRaceResults)
  // を受けて、スクレイプ無しでキャッシュ済み出馬表データに対する分析だけを
  // ローカル再計算する (v.2026.9.5+26090504)
  Future<void> _recomputeAnalysisFromCache() async {
    try {
      final cache = await _shutubaTableCacheRepository.getShutubaTableCache(widget.raceId);
      if (cache == null) return;

      final raceData = cache.predictionRaceData;
      await _applyAnalysisToRaceData(raceData);

      final updatedCache = ShutubaTableCache(
        raceId: raceData.raceId,
        predictionRaceData: raceData,
        lastUpdatedAt: DateTime.now(),
      );
      await _shutubaTableCacheRepository.insertOrUpdateShutubaTableCache(updatedCache);

      final enrichedData = await _getShutubaDataWithProfile(widget.raceId);
      if (enrichedData != null && mounted) {
        setState(() {
          _predictionRaceData = enrichedData;
          _tableUpdateKey = DateTime.now().millisecondsSinceEpoch;
        });
        if (widget.onDataRefreshed != null) {
          widget.onDataRefreshed!(enrichedData);
        }
        // [追加] 陣営の本気度指数 実施順6: 過去走の取り直しが終わったら出走の意味を計算し直す (v.2026.10.3+26100308)
        unawaited(_refreshEntryMeanings());
      }
    } catch (e) {
      debugPrint('分析の再計算に失敗: $e');
    }
  }

  // [追加] 出走の意味 調教の行 Step4: 調教・近況が、今の出走の意味を計算したときから変わっていれば計算し直す。
  // レース結果があるレースは保存分だけを使うので何もしない。出馬表を読み終える前は何もしない（読み終えたときの計算に含まれる） (v.2026.10.24+26102404)
  Future<void> _refreshEntryMeaningsIfTrainingChanged() async {
    if (widget.raceResult != null) return;
    final data = _predictionRaceData;
    if (data == null) return;
    try {
      final changed = await _entryMeaningService.trainingChanged(
          data, _entryMeaningSnapshot);
      if (changed && mounted) {
        unawaited(_refreshEntryMeanings());
      }
    } catch (e) {
      debugPrint('調教・近況の変化の確認に失敗: $e');
    }
  }

  // [追加] 陣営の本気度指数 実施順6: 出走の意味を出す。レース結果が無いレースは計算して保存し、
  // レース結果があるレースは保存分を読むだけにする。計算中に呼ばれたら、終わった後にもう1回だけ計算する (v.2026.10.3+26100308)
  Future<void> _refreshEntryMeanings() async {
    if (_entryMeaningRunning) {
      _entryMeaningRerun = true;
      return;
    }
    _entryMeaningRunning = true;
    try {
      do {
        _entryMeaningRerun = false;
        final data = _predictionRaceData;
        if (data == null) return;
        EntryMeaningSnapshot? snapshot;
        try {
          // [修正] 基本情報整理と本賞金照合 Step4: 本賞金が無いレースを知らされたら、その出馬表の取得を積む (v.2026.10.15+26101507)
          snapshot = widget.raceResult != null
              ? await _entryMeaningService.loadSaved(widget.raceId)
              : await _entryMeaningService.computeAndSave(data,
                  onMissingBasePrizes: _requestBasePrizes);
        } catch (e) {
          debugPrint('出走の意味の計算に失敗: $e');
          snapshot = _entryMeaningSnapshot;
        }
        if (!mounted) return;
        setState(() {
          _entryMeaningSnapshot = snapshot;
          _entryMeaningLoaded = true;
        });
      } while (_entryMeaningRerun);
    } finally {
      _entryMeaningRunning = false;
    }
  }

  // [追加] 基本情報整理と本賞金照合 Step4: 本賞金が無いレース（レースID → レース名）の出馬表を ScrapingManager に1件ずつ積む。
  // 取得は既存の scrapeAllData（成功すると出馬表キャッシュに本賞金ごと保存される）。取れたら出走の意味を計算し直す。
  // 失敗はログだけで、同じ画面では積み直さない (v.2026.10.15+26101507)
  void _requestBasePrizes(Map<String, String> missingRaceNames) {
    for (final entry in missingRaceNames.entries) {
      final raceId = entry.key;
      if (!_basePrizeRequestedRaceIds.add(raceId)) continue;
      ScrapingManager().addRequest(
        '本賞金取得: ${entry.value}',
        () async {
          try {
            await _scraperService.scrapeAllData(raceId);
          } catch (e) {
            debugPrint('本賞金の取得に失敗: $raceId $e');
            return;
          }
          if (mounted) {
            _refreshEntryMeanings();
          }
        },
        key: 'basePrize:$raceId',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _isLoading
        ? const Center(child: CircularProgressIndicator())
        : _predictionRaceData == null
        ? Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('レース情報の読み込みに失敗しました。'),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: () => _loadShutubaData(),
            child: const Text('再試行'),
          )
        ],
      ),
    )
        : Column(
      children: [
        Expanded(
          child: Column(
            children: [
              Container(
                color: const Color(0xFF303030),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: ThemedTabBar(
                        controller: _tabController,
                        isScrollable: true,
                        // [修正] 馬詳細タブStep3: 「出走馬」→「馬柱」、メモ・調教を「馬詳細」にまとめた (v.2026.9.23+26092308)
                        tabs: const [
                          Tab(text: 'レース情報'),
                          Tab(text: '展開シミュ'),
                          Tab(text: '馬柱'),
                          Tab(text: '成績'),
                          Tab(text: '馬詳細'),
                        ],
                      ),
                    ),
                    if (widget.raceResult == null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: TextButton.icon(
                          onPressed: _updateDynamicData,
                          icon: const Icon(Icons.refresh, size: 16),
                          label: const Text('更新', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Builder(
                    builder: (context) {
                      final sortedHorses = List<PredictionHorseDetail>.from(_predictionRaceData!.horses);
                      sortedHorses.sort((a, b) {
                        int comparison;
                        int compareNullsLast(Comparable? valA, Comparable? valB) {
                          if (valA == null && valB == null) return 0;
                          if (valA == null) return 1;
                          if (valB == null) return -1;
                          return valA.compareTo(valB);
                        }

                        switch (_sortColumn) {
                          case SortableColumn.gateNumber:
                            comparison = a.gateNumber.compareTo(b.gateNumber);
                            break;
                          case SortableColumn.horseNumber:
                            comparison = a.horseNumber.compareTo(b.horseNumber);
                            break;
                          case SortableColumn.horseName:
                            comparison = a.horseName.compareTo(b.horseName);
                            break;
                          case SortableColumn.popularity:
                            comparison = compareNullsLast(a.popularity, b.popularity);
                            break;
                          case SortableColumn.odds:
                            comparison = compareNullsLast(a.odds, b.odds);
                            break;
                          case SortableColumn.carriedWeight:
                            comparison = a.carriedWeight.compareTo(b.carriedWeight);
                            break;
                          case SortableColumn.horseWeight:
                            final aWeight = int.tryParse(a.horseWeight?.split('(').first ?? '');
                            final bWeight = int.tryParse(b.horseWeight?.split('(').first ?? '');
                            comparison = compareNullsLast(aWeight, bWeight);
                            break;
                          case SortableColumn.bestTime:
                            final aStats = _isCourseOnlyMode ? a.bestCourseTimeStats : a.bestTimeStats;
                            final bStats = _isCourseOnlyMode ? b.bestCourseTimeStats : b.bestTimeStats;
                            final aTime = aStats?.timeInSeconds;
                            final bTime = bStats?.timeInSeconds;
                            if (aTime == null && bTime == null) comparison = 0;
                            else if (aTime == null) comparison = 1;
                            else if (bTime == null) comparison = -1;
                            else comparison = aTime.compareTo(bTime);
                            break;
                          case SortableColumn.fastestAgari:
                            final aStats = _isCourseOnlyMode ? a.fastestCourseAgariStats : a.fastestAgariStats;
                            final bStats = _isCourseOnlyMode ? b.fastestCourseAgariStats : b.fastestAgariStats;
                            final aAgari = aStats?.agariInSeconds;
                            final bAgari = bStats?.agariInSeconds;
                            comparison = compareNullsLast(aAgari, bAgari);
                            break;
                          case SortableColumn.trainer:
                            comparison = a.trainerName.compareTo(b.trainerName);
                            break;
                          case SortableColumn.owner:
                            comparison = compareNullsLast(a.ownerName, b.ownerName);
                            break;

                          default:
                            comparison = a.horseNumber.compareTo(b.horseNumber);
                            break;
                        }
                        return _isAscending ? comparison : -comparison;
                      });

                      return TabBarView(
                        controller: _tabController,
                        // [追加] 馬詳細タブStep3: タブの移動はタップのみ（馬詳細の左右スワイプは馬の切り替えに使う） (v.2026.9.23+26092308)
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          RaceInfoTabWidget(
                            predictionRaceData: _predictionRaceData!,
                            horses: sortedHorses,
                            buildMarkDropdown: (horse) => UserMarkDropdown(
                              key: ValueKey('info_${horse.horseId}_${horse.userMark}'),
                              horse: horse,
                              raceId: widget.raceId,
                              textColor: Colors.black87,
                              onMarkChanged: (mark) {
                                setState(() {
                                  horse.userMark = mark;
                                });
                                _handleMarkChanged(horse, mark);
                              },
                            ),
                            buildGateNumber: _buildGateNumber,
                            buildHorseNumber: _buildHorseNumber,
                            // [追加] 0-9b-1 天気/馬場データ取得を引き上げたためprops経由で渡す (v.2026.7.27+26072704)
                            trackConditionFuture: _trackConditionFuture,
                            jmaWeatherFuture: _jmaWeatherFuture,
                            pinpointWeatherFuture: _pinpointWeatherFuture,
                            cachedPrevRecord: _cachedPrevRecord,
                            // [追加] 馬場予測の起点を渡す (v.2026.10.31+26103102)
                            predictionBaseFuture: _predictionBaseFuture,
                            // [追加] 馬場予測の天気材料の見直し Step3 (v.2026.11.18+26111803)
                            trackPredictionFuture: _trackPredictionFuture,
                            // [追加] JRA発表の取り込みと表示 Step4: JRA の馬場情報を渡す (v.2026.12.19+26121904)
                            jraInfoFuture: _jraInfoFuture,
                            isWeatherLocked: _isWeatherLocked(),
                            onRefreshWeather: () => _loadWeatherAndTrackData(forceRefresh: true),
                          ),
                          RaceSimulationTabWidget(
                            predictionRaceData: _predictionRaceData!,
                            horses: sortedHorses,
                            // [追加] 0-9b-1 使用データカードの予測/過去平均ソース用 (v.2026.7.27+26072704)
                            trackConditionFuture: _trackConditionFuture,
                            pinpointWeatherFuture: _pinpointWeatherFuture,
                            cachedPrevRecord: _cachedPrevRecord,
                            // [追加] 馬場予測の起点を渡す (v.2026.10.31+26103102)
                            predictionBaseFuture: _predictionBaseFuture,
                            // [追加] 馬場予測の天気材料の見直し Step3 (v.2026.11.18+26111803)
                            trackPredictionFuture: _trackPredictionFuture,
                          ),
                          StartersTabWidget(
                            horses: sortedHorses,
                            onSort: _onSort,
                            currentSortColumn: _sortColumn,
                            isSortAscending: _isAscending,
                            buildMarkDropdown: (horse) => UserMarkDropdown(
                              horse: horse,
                              raceId: widget.raceId,
                              textColor: horse.gateNumber > 0 ? horse.gateNumber.gateTextColor : Colors.black87,
                              onMarkChanged: (mark) {
                                _handleMarkChanged(horse, mark);
                              },
                            ),
                            buildGateNumber: _buildGateNumber,
                            buildHorseNumber: _buildHorseNumber,
                            getHorseProfile: _horseRepo.getHorseProfile,
                            isCourseOnlyMode: _isCourseOnlyMode,
                            onCourseModeChanged: (value) {
                              setState(() {
                                _isCourseOnlyMode = value;
                              });
                            },
                            buildDataTableForTab: _buildDataTableForTab,
                          ),
                          PerformanceTabWidget(
                            predictionRaceData: _predictionRaceData!,
                            horses: sortedHorses,
                            onSort: _onSort,
                            buildMarkDropdown: (horse) => UserMarkDropdown(
                              horse: horse,
                              raceId: widget.raceId,
                              textColor: horse.gateNumber > 0 ? horse.gateNumber.gateTextColor : Colors.black87,
                              onMarkChanged: (mark) => _handleMarkChanged(horse, mark),
                            ),
                            buildDataTableForTab: _buildDataTableForTab,
                            highlightedRaceId: _highlightedRaceId,
                            onRaceHighlightChanged: (String raceId) {
                              setState(() {
                                if (_highlightedRaceId == raceId) {
                                  _highlightedRaceId = null;
                                } else {
                                  _highlightedRaceId = raceId;
                                }
                              });
                            },
                          ),
                          // [修正] 馬詳細タブStep3: メモタブ・調教タブを馬詳細タブにまとめた。
                          // メモ保存後はメモだけ画面に反映（Step2 のまま）、個別ラップの取得は _loadShutubaData のまま (v.2026.9.23+26092308)
                          HorseDetailTabWidget(
                            raceId: widget.raceId,
                            predictionRaceData: _predictionRaceData!,
                            horses: sortedHorses,
                            buildMarkDropdown: (horse) => UserMarkDropdown(
                              key: ValueKey('detail_${horse.horseId}_${horse.userMark?.mark}'),
                              horse: horse,
                              raceId: widget.raceId,
                              textColor: Colors.black87,
                              onMarkChanged: (mark) => _handleMarkChanged(horse, mark),
                            ),
                            onMemoSaved: _onMemoSaved,
                            reloadMemos: _reloadMemosOnly,
                            // [追加] 陣営の本気度指数 実施順6: 出走の意味の計算結果を渡す (v.2026.10.3+26100308)
                            entryMeaningSnapshot: _entryMeaningSnapshot,
                            entryMeaningLoaded: _entryMeaningLoaded,
                            isResultView: widget.raceResult != null,
                          ),
                        ],
                      );
                    }
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _onSort(SortableColumn column) {
    setState(() {
      if (_sortColumn == column) {
        _isAscending = !_isAscending;
      } else {
        _sortColumn = column;
        _isAscending = true;
      }
      _predictionRaceData?.horses.sort((a, b) {
        int comparison;
        int compareNullsLast(Comparable? valA, Comparable? valB) {
          if (valA == null && valB == null) return 0;
          if (valA == null) return 1;
          if (valB == null) return -1;
          return valA.compareTo(valB);
        }

        switch (_sortColumn) {
          case SortableColumn.gateNumber:
            comparison = a.gateNumber.compareTo(b.gateNumber);
            break;
          case SortableColumn.horseNumber:
            comparison = a.horseNumber.compareTo(b.horseNumber);
            break;
          case SortableColumn.horseName:
            comparison = a.horseName.compareTo(b.horseName);
            break;
          case SortableColumn.legStyle:
            const styleOrder = {'逃げ': 0, '先行': 1, '差し': 2, '追込': 3, '自在': 4, 'マクリ': 5, '不明': 99};
            final aStyle = styleOrder[a.legStyleProfile?.primaryStyle] ?? 99;
            final bStyle = styleOrder[b.legStyleProfile?.primaryStyle] ?? 99;
            comparison = aStyle.compareTo(bStyle);
            break;
          case SortableColumn.popularity:
            comparison = compareNullsLast(a.popularity, b.popularity);
            break;
          case SortableColumn.odds:
            comparison = compareNullsLast(a.odds, b.odds);
            break;
          case SortableColumn.carriedWeight:
            comparison = a.carriedWeight.compareTo(b.carriedWeight);
            break;
          case SortableColumn.horseWeight:
            final aWeight = int.tryParse(a.horseWeight?.split('(').first ?? '');
            final bWeight = int.tryParse(b.horseWeight?.split('(').first ?? '');
            comparison = compareNullsLast(aWeight, bWeight);
            break;
          case SortableColumn.bestTime:
            final aStats = _isCourseOnlyMode ? a.bestCourseTimeStats : a.bestTimeStats;
            final bStats = _isCourseOnlyMode ? b.bestCourseTimeStats : b.bestTimeStats;
            final aTime = aStats?.timeInSeconds;
            final bTime = bStats?.timeInSeconds;
            comparison = compareNullsLast(aTime, bTime);
            break;
          case SortableColumn.fastestAgari:
            final aStats = _isCourseOnlyMode ? a.fastestCourseAgariStats : a.fastestAgariStats;
            final bStats = _isCourseOnlyMode ? b.fastestCourseAgariStats : b.fastestAgariStats;
            final aAgari = aStats?.agariInSeconds;
            final bAgari = bStats?.agariInSeconds;
            comparison = compareNullsLast(aAgari, bAgari);
            break;
          default:
            comparison = a.horseNumber.compareTo(b.horseNumber);
            break;
        }
        return _isAscending ? comparison : -comparison;
      });
    });
  }

  // 印が変更された時の共通処理
  void _handleMarkChanged(PredictionHorseDetail horse, UserMark? newMark) {
    if (newMark == null) {
      if (horse.userMark != null) {
        setState(() => horse.userMark = null);
        _deleteMarkAndSaveInBackground(horse);
      }
    } else {
      setState(() => horse.userMark = newMark);
      _updateMarkAndSaveInBackground(newMark);
    }
  }

  // [追加] 馬詳細タブStep2: 1頭のメモを保存したとき、その馬のメモだけ差し替えて描き直す。
  // 出馬表の取り直し（通信・プロフィール補完・レース準備・個別ラップ取得）は行わない (v.2026.9.23+26092307)
  void _onMemoSaved(PredictionHorseDetail horse, HorseMemo memo) {
    if (!mounted) return;
    setState(() {
      horse.userMemo = memo;
    });
  }

  // [追加] 馬詳細タブStep2: 一括編集・インポートの後、このレースのメモだけDBから読み直して描き直す (v.2026.9.23+26092307)
  Future<void> _reloadMemosOnly() async {
    final userId = UserSession().localUserId;
    final raceData = _predictionRaceData;
    if (userId == null || raceData == null) return;
    final memos = await _horseRepo.getMemosForRace(userId, widget.raceId);
    final memosMap = {for (final memo in memos) memo.horseId: memo};
    if (!mounted) return;
    setState(() {
      for (final horse in raceData.horses) {
        final memo = memosMap[horse.horseId];
        if (memo != null) {
          horse.userMemo = memo;
        }
      }
    });
  }

  /// 各タブのDataTableを生成するための共通ラッパー
  Widget _buildDataTableForTab({
    required List<DataColumn2> columns,
    required List<PredictionHorseDetail> horses,
    required List<DataCell> Function(PredictionHorseDetail horse) cellBuilder,
    // [追加] 左側の固定列数と最小幅の上書き。未指定のタブは従来どおり（固定なし・従来の最小幅） (v.2026.9.22+26092206)
    int fixedLeftColumns = 0,
    double? minWidth,
  }) {
    int? getSortColumnIndex() {
      for (int i = 0; i < columns.length; i++) {
        final col = columns[i];
        if (col.onSort != null) {
          // 列のラベルや、期待されるソート項目から現在のインデックスを特定
          if (_sortColumn == SortableColumn.horseNumber && i == 0) return 0;
          if (_sortColumn == SortableColumn.odds && i == 1) return 1;
          if (_sortColumn == SortableColumn.trainer && i == 3) return 3;
          if (_sortColumn == SortableColumn.horseName && i == 4) return 4;
          if (_sortColumn == SortableColumn.bestTime && i == 5) return 5;
          if (_sortColumn == SortableColumn.fastestAgari && i == 6) return 6;
        }
      }
      return null;
    }

    double determineMinWidth() {
      if (columns.length == 7) {
        // [修正] 馬情報列145→160、騎手列70→60に変更したため、列幅の合計に合わせて535→540 (v.2026.9.22+26092207)
        return 540;
      }
      return 2000;
    }

    return DataTable2(
      key: ValueKey('${_predictionRaceData.hashCode}_$_tableUpdateKey'),
      // [修正] 最小幅の上書きと左固定列に対応 (v.2026.9.22+26092206)
      minWidth: minWidth ?? determineMinWidth(),
      fixedTopRows: 1,
      fixedLeftColumns: fixedLeftColumns,
      sortColumnIndex: getSortColumnIndex(),
      sortAscending: _isAscending,
      columnSpacing: 6.0,
      horizontalMargin: 2,
      headingRowHeight: 50,
      // [修正] 成績タブの過去走カードを7行表示にするため、全タブ共通の行高を100→140に変更 (v.2026.9.22+26092203)
      dataRowHeight: 140,
      headingTextStyle: const TextStyle(
        fontSize: 11.0,
        fontWeight: FontWeight.bold,
        color: Colors.black87,
      ),
      dataTextStyle: const TextStyle(
        fontSize: 12.0,
        color: Colors.black87,
      ),
      columns: columns,
      rows: horses.map((horse) => DataRow(cells: cellBuilder(horse))).toList(),
    );
  }

  /// 枠番表示を作成
  Widget _buildGateNumber(int gateNumber) {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: gateNumber.gateBackgroundColor,
        border: gateNumber == 1 ? Border.all(color: Colors.grey) : null,
      ),
      child: Text(
        gateNumber.toString(),
        style: TextStyle(
          color: gateNumber.gateTextColor,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  /// 馬番表示を作成
  Widget _buildHorseNumber(int horseNumber, int gateNumber) {
    final frameColor = gateNumber.gateBackgroundColor;

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: frameColor,
        border: gateNumber == 1 ? Border.all(color: Colors.grey) : null,
      ),
      alignment: Alignment.center,
      child: Text(
        horseNumber.toString(),
        style: TextStyle(
          color: gateNumber.gateTextColor,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}