// lib/db/db_constants.dart

class DbConstants {
  static const String dbName = 'hetaumakeiba_v2.db';
  // [修正] 各馬ラップ（JRA公式PDF） Step1: v23→v24（JRA の各馬ラップ horse_race_laps と取得の状態 jra_lap_fetch_status を追加） (v.2026.12.2+26120201)
  static const int dbVersion = 24;

  // --- Tables ---
  static const String tableQrData = 'qr_data';
  static const String tableRaceResults = 'race_results';
  static const String tableHorsePerformance = 'horse_performance';
  static const String tableFeaturedRaces = 'featured_races';
  static const String tableUserMarks = 'user_marks';
  static const String tableUserFeeds = 'user_feeds';
  static const String tableHorseMemos = 'horse_memos';
  static const String tableUsers = 'users';
  static const String tableRaceStatistics = 'race_statistics';
  static const String tableHorseStatsCache = 'horse_stats_cache';
  static const String tableRaceSchedules = 'race_schedules';
  static const String tableWeekSchedulesCache = 'week_schedules_cache';
  static const String tableShutubaTableCache = 'shutuba_table_cache';
  static const String tableCoursePresets = 'course_presets';
  static const String tableHorseProfiles = 'horse_profiles';
  static const String tableJyusyoRaces = 'jyusyo_races';
  static const String tableTrackConditions = 'track_conditions';
  static const String tableRaceMemos = 'race_memos';
  static const String tableTrainingTimes = 'training_times';
  // 統合レーステーブル
  static const String tableIntegratedRaces = 'integrated_races';
  static const String tableHorseSimulationParams = 'horse_simulation_params';
  static const String tableHorseSpeedIndex = 'horse_speed_index';
  static const String tableRacePreparationStatus = 'race_preparation_status';
  static const String tableHorsePastRaceExtras = 'horse_past_race_extras';
  static const String tableNetkeibaTrainingReviews = 'netkeiba_training_reviews';
  static const String tableNetkeibaTrainingSessions = 'netkeiba_training_sessions';
  static const String tableEntryMeaningCache = 'entry_meaning_cache';
  // [追加] 出走の意味 調教の行 Step3: netkeiba の近況の投稿 (v.2026.10.24+26102403)
  static const String tableHorseConditionPosts = 'horse_condition_posts';
  // [追加] 各馬ラップ（JRA公式PDF） Step1: JRA 公式の各馬ラップと、レースごとの取得の状態 (v.2026.12.2+26120201)
  static const String tableHorseRaceLaps = 'horse_race_laps';
  static const String tableJraLapFetchStatus = 'jra_lap_fetch_status';

  // --- Common Columns ---
  static const String colId = 'id';
  static const String colUserId = 'userId';
  static const String colRaceId = 'race_id';

  // 統合レーステーブル用カラム
  static const String colTrackType = 'track_type';
  static const String colDistanceValue = 'distance_value';
  static const String colDirection = 'direction';
  static const String colCourseInOut = 'course_in_out';
  static const String colWeather = 'weather';
  static const String colTrackCondition = 'track_condition';
  static const String colHoldingTimes = 'holding_times';
  static const String colHoldingDays = 'holding_days';
  static const String colRaceCategory = 'race_category';
  static const String colHorseCount = 'horse_count';
  static const String colStartTime = 'start_time';
  static const String colBasePrize1st = 'base_prize_1st';
  static const String colBasePrize2nd = 'base_prize_2nd';
  static const String colBasePrize3rd = 'base_prize_3rd';
  static const String colBasePrize4th = 'base_prize_4th';
  static const String colBasePrize5th = 'base_prize_5th';

  static const String colHasShutuba = 'has_shutuba';
  static const String colHasResult = 'has_result';
  static const String colShutubaJson = 'shutuba_json';
  static const String colResultJson = 'result_json';
  static const String colShutubaLastUpdated = 'shutuba_last_updated';
  static const String colResultLastUpdated = 'result_last_updated';

  // --- Training Times Columns ---
  static const String colHorseId = 'horse_id';
  static const String colTrainingDate = 'training_date';
  static const String colTrainingTime = 'training_time';
  static const String colTrackTypeForTraining = 'track_type';
  static const String colLocation = 'location';
  static const String colF6 = 'f6';
  static const String colF5 = 'f5';
  static const String colF4 = 'f4';
  static const String colF3 = 'f3';
  static const String colF2 = 'f2';
  static const String colF1 = 'f1';
  static const String colStableName = 'stable_name';

  // --- Race Preparation Status Columns ---
  static const String colPrepStep = 'step';
  static const String colPrepState = 'state';
  static const String colPrepItemCount = 'item_count';
  static const String colPrepUpdatedAt = 'updated_at';
  static const String colPrepError = 'error';
}