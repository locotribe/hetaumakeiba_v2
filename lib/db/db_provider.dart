// lib/db/db_provider.dart

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:hetaumakeiba_v2/db/db_constants.dart';
import 'package:hetaumakeiba_v2/db/course_presets.dart';
import 'package:hetaumakeiba_v2/db/track_condition_id_fix.dart';
import 'package:hetaumakeiba_v2/logic/parse.dart';

/// アプリケーションのSQLiteデータベース接続と初期化・マイグレーションを管理するクラス。
class DbProvider {
  static final DbProvider _instance = DbProvider._internal();
  static Database? _database;

  factory DbProvider() => _instance;

  DbProvider._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final databasePath = await getDatabasesPath();
    final path = join(databasePath, DbConstants.dbName);

    return await openDatabase(
      path,
      version: DbConstants.dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE ${DbConstants.tableQrData}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        userId TEXT NOT NULL,
        qr_code TEXT UNIQUE,
        timestamp TEXT,
        parsed_data_json TEXT,
        race_id TEXT 
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableRaceResults}(
        race_id TEXT PRIMARY KEY,
        race_result_json TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorsePerformance}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        horse_id TEXT NOT NULL,
        race_id TEXT NOT NULL,
        date TEXT NOT NULL,
        venue TEXT,
        weather TEXT,
        race_number TEXT,
        race_name TEXT,
        number_of_horses TEXT,
        frame_number TEXT,
        horse_number TEXT,
        odds TEXT,
        popularity TEXT,
        rank TEXT,
        jockey TEXT,
        jockey_id TEXT,
        carried_weight TEXT,
        distance TEXT,
        track_condition TEXT,
        time TEXT,
        margin TEXT,
        corner_passage TEXT,
        pace TEXT,
        agari TEXT,
        horse_weight TEXT,
        winner_or_second_horse TEXT,
        prize_money TEXT,
        UNIQUE(horse_id, date) ON CONFLICT REPLACE
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableFeaturedRaces}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        race_id TEXT UNIQUE,
        race_name TEXT,
        race_grade TEXT,
        race_date TEXT,
        venue TEXT,
        race_number TEXT,
        shutuba_table_url TEXT,
        last_scraped TEXT,
        distance TEXT,
        conditions TEXT,
        weight TEXT,
        race_details_1 TEXT,
        race_details_2 TEXT,
        shutubaHorsesJson TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableUserMarks}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        userId TEXT NOT NULL,
        raceId TEXT NOT NULL,
        horseId TEXT NOT NULL,
        mark TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        UNIQUE(userId, raceId, horseId) ON CONFLICT REPLACE
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableUserFeeds}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        userId TEXT NOT NULL,
        title TEXT NOT NULL,
        url TEXT NOT NULL,
        type TEXT NOT NULL,
        display_order INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorseMemos}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        userId TEXT NOT NULL,
        raceId TEXT NOT NULL,
        horseId TEXT NOT NULL,
        predictionMemo TEXT,
        reviewMemo TEXT,
        odds REAL,
        popularity INTEGER,
        timestamp TEXT NOT NULL,
        UNIQUE(userId, raceId, horseId) ON CONFLICT REPLACE
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableUsers}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE,
        username TEXT NOT NULL UNIQUE,
        hashedPassword TEXT NOT NULL,
        createdAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableRaceStatistics}(
        raceId TEXT PRIMARY KEY,
        raceName TEXT NOT NULL,
        statisticsJson TEXT NOT NULL,
        analyzedRacesJson TEXT,
        lastUpdatedAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorseStatsCache}(
        raceId TEXT PRIMARY KEY,
        statsJson TEXT NOT NULL,
        lastUpdatedAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableRaceSchedules}(
        date TEXT PRIMARY KEY,
        dayOfWeek TEXT NOT NULL,
        scheduleJson TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableWeekSchedulesCache}(
        week_key TEXT PRIMARY KEY,
        available_dates_json TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableShutubaTableCache}(
        race_id TEXT PRIMARY KEY,
        shutuba_data_json TEXT,
        last_updated TEXT
      )
    ''');

    await _createCoursePresetsTable(db);
    await _initCoursePresets(db);

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorseProfiles}(
        horseId TEXT PRIMARY KEY,
        horseName TEXT,
        gender TEXT, -- [追加] 性別カラム (v.13)
        birthday TEXT,
        ownerId TEXT,
        ownerName TEXT,
        ownerImageLocalPath TEXT,
        trainerId TEXT,
        trainerName TEXT,
        breederName TEXT,
        fatherId TEXT,
        fatherName TEXT,
        motherId TEXT,
        motherName TEXT,
        ffName TEXT,
        fmName TEXT,
        mfName TEXT,
        mmName TEXT,
        lastUpdated TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableJyusyoRaces}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        race_id TEXT,
        year INTEGER NOT NULL,
        date TEXT NOT NULL,
        race_name TEXT NOT NULL,
        grade TEXT,
        venue TEXT,
        distance TEXT,
        conditions TEXT,
        weight TEXT,
        source_url TEXT,
        UNIQUE(year, date, race_name)
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableTrackConditions}(
        track_condition_id INTEGER PRIMARY KEY,
        date TEXT NOT NULL,
        week_day TEXT NOT NULL,
        cushion_value REAL,
        moisture_turf_goal REAL,
        moisture_turf_4c REAL,
        moisture_dirt_goal REAL,
        moisture_dirt_4c REAL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableRaceMemos}(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        userId TEXT NOT NULL,
        raceId TEXT NOT NULL,
        memo TEXT,
        aiPredictionMemo TEXT,
        timestamp TEXT NOT NULL,
        UNIQUE(userId, raceId) ON CONFLICT REPLACE
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableTrainingTimes}(
        ${DbConstants.colHorseId} TEXT NOT NULL,
        ${DbConstants.colTrainingDate} TEXT NOT NULL,
        ${DbConstants.colTrainingTime} TEXT NOT NULL,
        ${DbConstants.colTrackType} TEXT NOT NULL,
        ${DbConstants.colLocation} TEXT NOT NULL,
        ${DbConstants.colF6} REAL,
        ${DbConstants.colF5} REAL,
        ${DbConstants.colF4} REAL,
        ${DbConstants.colF3} REAL,
        ${DbConstants.colF2} REAL,
        ${DbConstants.colF1} REAL,
        ${DbConstants.colStableName} TEXT,
        PRIMARY KEY (${DbConstants.colHorseId}, ${DbConstants.colTrainingDate}, ${DbConstants.colTrainingTime}, ${DbConstants.colTrackType}, ${DbConstants.colLocation})
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableIntegratedRaces}(
        ${DbConstants.colRaceId} TEXT PRIMARY KEY,
        ${DbConstants.colTrackType} TEXT,
        ${DbConstants.colDistanceValue} INTEGER,
        ${DbConstants.colDirection} TEXT,
        ${DbConstants.colCourseInOut} TEXT,
        ${DbConstants.colWeather} TEXT,
        ${DbConstants.colTrackCondition} TEXT,
        ${DbConstants.colHoldingTimes} INTEGER,
        ${DbConstants.colHoldingDays} INTEGER,
        ${DbConstants.colRaceCategory} TEXT,
        ${DbConstants.colHorseCount} INTEGER,
        ${DbConstants.colStartTime} TEXT,
        ${DbConstants.colBasePrize1st} INTEGER,
        ${DbConstants.colBasePrize2nd} INTEGER,
        ${DbConstants.colBasePrize3rd} INTEGER,
        ${DbConstants.colBasePrize4th} INTEGER,
        ${DbConstants.colBasePrize5th} INTEGER,
        ${DbConstants.colHasShutuba} INTEGER DEFAULT 0,
        ${DbConstants.colHasResult} INTEGER DEFAULT 0,
        ${DbConstants.colShutubaJson} TEXT,
        ${DbConstants.colResultJson} TEXT,
        ${DbConstants.colShutubaLastUpdated} TEXT,
        ${DbConstants.colResultLastUpdated} TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorseSimulationParams}(
        horse_id        TEXT PRIMARY KEY,
        ten_accel_index REAL NOT NULL,
        finishing_power REAL NOT NULL,
        stamina_index   REAL NOT NULL,
        leg_style       TEXT NOT NULL,
        calculated_at   TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorseSpeedIndex}(
        horse_id         TEXT PRIMARY KEY,
        best_index       REAL NOT NULL,
        recent_avg_index REAL NOT NULL,
        trend            REAL NOT NULL,
        confidence       REAL NOT NULL,
        sample_count     INTEGER NOT NULL,
        calculated_at    TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableRacePreparationStatus}(
        race_id    TEXT NOT NULL,
        step       TEXT NOT NULL,
        state      TEXT NOT NULL,
        item_count INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        error      TEXT,
        PRIMARY KEY (race_id, step)
      )
    ''');

    await db.execute('''
      CREATE TABLE ${DbConstants.tableHorsePastRaceExtras}(
        horse_id              TEXT NOT NULL,
        race_id               TEXT NOT NULL,
        race_condition        TEXT,
        course_section        TEXT,
        pace_mark             TEXT,
        corners_json          TEXT,
        agari_rank            INTEGER,
        is_record             INTEGER,
        is_blinker            INTEGER,
        winner_horse_id       TEXT,
        individual_first_3f   REAL,
        short_comment         TEXT,
        time_index            INTEGER,
        track_index           INTEGER,
        remark                TEXT,
        newspaper_fetched_at  TEXT,
        horse_page_fetched_at TEXT,
        horse_page_premium    INTEGER,
        individual_last_3f    REAL,
        individual_first_5f   REAL,
        individual_last_5f    REAL,
        individual_laps       TEXT,
        race_laps             TEXT,
        lap_race_type         TEXT,
        lap_page_fetched_at   TEXT,
        PRIMARY KEY (horse_id, race_id)
      )
    ''');

    await _createNetkeibaTrainingTables(db);

    await _createEntryMeaningCacheTable(db);

    // [追加] 出走の意味 調教の行 Step3: 近況の表 (v.2026.10.24+26102403)
    await _createHorseConditionPostsTable(db);

    // [追加] 各馬ラップ（JRA公式PDF） Step1: JRA の各馬ラップと取得の状態の表 (v.2026.12.2+26120201)
    await _createJraLapTables(db);
  }

  // [修正] マイグレーション失敗時にエラーを握りつぶさず、rethrowで上位へ伝播させるよう全catchブロックを修正 (v.13.40.3)
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      try {
        await db.execute('ALTER TABLE ${DbConstants.tableRaceStatistics} ADD COLUMN analyzedRacesJson TEXT');
      } catch (e) {
        debugPrint('Migration error (v1->v2): $e');
        rethrow;
      }
    }
    if (oldVersion < 3) {
      try {
        await db.execute('ALTER TABLE ${DbConstants.tableFeaturedRaces} ADD COLUMN shutubaHorsesJson TEXT');
      } catch (e) {
        debugPrint('Migration error (v2->v3): $e');
        rethrow;
      }
    }
    if (oldVersion < 4) {
      // [追加] v3->v4はスキーマ変更なし。バージョン番号のステップ抜けを解消するための空ブロック (v.13.40.3)
    }
    if (oldVersion < 5) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableHorseProfiles}(
            horseId TEXT PRIMARY KEY, horseName TEXT, birthday TEXT, ownerId TEXT, ownerName TEXT,
            ownerImageLocalPath TEXT, trainerId TEXT, trainerName TEXT, breederName TEXT,
            fatherId TEXT, fatherName TEXT, motherId TEXT, motherName TEXT,
            ffName TEXT, fmName TEXT, mfName TEXT, mmName TEXT, lastUpdated TEXT
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v4->v5): $e');
        rethrow;
      }
    }
    if (oldVersion < 6) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableJyusyoRaces}(
            id INTEGER PRIMARY KEY AUTOINCREMENT, race_id TEXT, date TEXT NOT NULL,
            race_name TEXT NOT NULL, grade TEXT, venue TEXT, distance TEXT,
            conditions TEXT, weight TEXT, source_url TEXT, UNIQUE(date, race_name)
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v5->v6): $e');
        rethrow;
      }
    }
    if (oldVersion < 7) {
      try {
        await db.execute('DROP TABLE IF EXISTS ${DbConstants.tableJyusyoRaces}');
        await db.execute('''
          CREATE TABLE ${DbConstants.tableJyusyoRaces}(
            id INTEGER PRIMARY KEY AUTOINCREMENT, race_id TEXT, year INTEGER NOT NULL,
            date TEXT NOT NULL, race_name TEXT NOT NULL, grade TEXT, venue TEXT,
            distance TEXT, conditions TEXT, weight TEXT, source_url TEXT,
            UNIQUE(year, date, race_name)
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v6->v7): $e');
        rethrow;
      }
    }
    if (oldVersion < 8) {
      try {
        await db.execute('ALTER TABLE ${DbConstants.tableQrData} ADD COLUMN race_id TEXT');
        final List<Map<String, dynamic>> allQrData = await db.query(DbConstants.tableQrData);
        final batch = db.batch();
        for (final row in allQrData) {
          final id = row['id'] as int;
          final qrCode = row['qr_code'] as String;
          final generatedId = generateRaceIdFromQr(qrCode);
          if (generatedId != null) {
            batch.update(DbConstants.tableQrData, {'race_id': generatedId}, where: 'id = ?', whereArgs: [id]);
          }
        }
        await batch.commit(noResult: true);
      } catch (e) {
        debugPrint('DEBUG: Migration error (v7->v8): $e');
        rethrow;
      }
    }
    if (oldVersion < 9) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableTrackConditions}(
            track_condition_id INTEGER PRIMARY KEY, date TEXT NOT NULL, week_day TEXT NOT NULL,
            cushion_value REAL, moisture_turf_goal REAL, moisture_turf_4c REAL,
            moisture_dirt_goal REAL, moisture_dirt_4c REAL
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v8->v9): $e');
        rethrow;
      }
    }
    if (oldVersion < 10) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableRaceMemos}(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            userId TEXT NOT NULL,
            raceId TEXT NOT NULL,
            memo TEXT,
            timestamp TEXT NOT NULL,
            UNIQUE(userId, raceId) ON CONFLICT REPLACE
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v9->v10): $e');
        rethrow;
      }
    }

    if (oldVersion < 11) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableTrainingTimes}(
            ${DbConstants.colHorseId} TEXT NOT NULL,
            ${DbConstants.colTrainingDate} TEXT NOT NULL,
            ${DbConstants.colTrainingTime} TEXT NOT NULL,
            ${DbConstants.colTrackType} TEXT NOT NULL,
            ${DbConstants.colLocation} TEXT NOT NULL,
            ${DbConstants.colF6} REAL,
            ${DbConstants.colF5} REAL,
            ${DbConstants.colF4} REAL,
            ${DbConstants.colF3} REAL,
            ${DbConstants.colF2} REAL,
            ${DbConstants.colF1} REAL,
            ${DbConstants.colStableName} TEXT,
            PRIMARY KEY (${DbConstants.colHorseId}, ${DbConstants.colTrainingDate}, ${DbConstants.colTrainingTime}, ${DbConstants.colTrackType}, ${DbConstants.colLocation})
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v10->v11): $e');
        rethrow;
      }
    }

    if (oldVersion < 12) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableIntegratedRaces}(
            ${DbConstants.colRaceId} TEXT PRIMARY KEY,
            ${DbConstants.colTrackType} TEXT,
            ${DbConstants.colDistanceValue} INTEGER,
            ${DbConstants.colDirection} TEXT,
            ${DbConstants.colCourseInOut} TEXT,
            ${DbConstants.colWeather} TEXT,
            ${DbConstants.colTrackCondition} TEXT,
            ${DbConstants.colHoldingTimes} INTEGER,
            ${DbConstants.colHoldingDays} INTEGER,
            ${DbConstants.colRaceCategory} TEXT,
            ${DbConstants.colHorseCount} INTEGER,
            ${DbConstants.colStartTime} TEXT,
            ${DbConstants.colBasePrize1st} INTEGER,
            ${DbConstants.colBasePrize2nd} INTEGER,
            ${DbConstants.colBasePrize3rd} INTEGER,
            ${DbConstants.colBasePrize4th} INTEGER,
            ${DbConstants.colBasePrize5th} INTEGER,
            ${DbConstants.colHasShutuba} INTEGER DEFAULT 0,
            ${DbConstants.colHasResult} INTEGER DEFAULT 0,
            ${DbConstants.colShutubaJson} TEXT,
            ${DbConstants.colResultJson} TEXT,
            ${DbConstants.colShutubaLastUpdated} TEXT,
            ${DbConstants.colResultLastUpdated} TEXT
          )
        ''');
      } catch (e) {
        debugPrint('DEBUG: Migration error (v11->v12): $e');
        rethrow;
      }
    }
    if (oldVersion < 13) {
      try {
        await db.execute('DROP TABLE IF EXISTS analytics_aggregates');
        await db.execute('ALTER TABLE ${DbConstants.tableHorseProfiles} ADD COLUMN gender TEXT');
      } catch (e) {
        debugPrint('Migration error (v12->v13): $e');
        rethrow;
      }
    }
    if (oldVersion < 14) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableHorseSimulationParams}(
            horse_id        TEXT PRIMARY KEY,
            ten_accel_index REAL NOT NULL,
            finishing_power REAL NOT NULL,
            stamina_index   REAL NOT NULL,
            leg_style       TEXT NOT NULL,
            calculated_at   TEXT NOT NULL
          )
        ''');
      } catch (e) {
        debugPrint('Migration error (v13->v14): $e');
        rethrow;
      }
    }
    if (oldVersion < 15) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableHorseSpeedIndex}(
            horse_id         TEXT PRIMARY KEY,
            best_index       REAL NOT NULL,
            recent_avg_index REAL NOT NULL,
            trend            REAL NOT NULL,
            confidence       REAL NOT NULL,
            sample_count     INTEGER NOT NULL,
            calculated_at    TEXT NOT NULL
          )
        ''');
      } catch (e) {
        debugPrint('Migration error (v14->v15): $e');
        rethrow;
      }
    }
    if (oldVersion < 16) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableRacePreparationStatus}(
            race_id    TEXT NOT NULL,
            step       TEXT NOT NULL,
            state      TEXT NOT NULL,
            item_count INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL,
            error      TEXT,
            PRIMARY KEY (race_id, step)
          )
        ''');
      } catch (e) {
        debugPrint('Migration error (v15->v16): $e');
        rethrow;
      }
    }
    if (oldVersion < 17) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableHorsePastRaceExtras}(
            horse_id              TEXT NOT NULL,
            race_id               TEXT NOT NULL,
            race_condition        TEXT,
            course_section        TEXT,
            pace_mark             TEXT,
            corners_json          TEXT,
            agari_rank            INTEGER,
            is_record             INTEGER,
            is_blinker            INTEGER,
            winner_horse_id       TEXT,
            individual_first_3f   REAL,
            short_comment         TEXT,
            time_index            INTEGER,
            track_index           INTEGER,
            remark                TEXT,
            newspaper_fetched_at  TEXT,
            horse_page_fetched_at TEXT,
            horse_page_premium    INTEGER,
            PRIMARY KEY (horse_id, race_id)
          )
        ''');
      } catch (e) {
        debugPrint('Migration error (v16->v17): $e');
        rethrow;
      }
    }
    if (oldVersion < 18) {
      try {
        await _createNetkeibaTrainingTables(db);
      } catch (e) {
        debugPrint('Migration error (v17->v18): $e');
        rethrow;
      }
    }
    if (oldVersion < 19) {
      try {
        const columns = [
          'individual_last_3f REAL',
          'individual_first_5f REAL',
          'individual_last_5f REAL',
          'individual_laps TEXT',
          'race_laps TEXT',
          'lap_race_type TEXT',
          'lap_page_fetched_at TEXT',
        ];
        for (final column in columns) {
          await db.execute(
              'ALTER TABLE ${DbConstants.tableHorsePastRaceExtras} ADD COLUMN $column');
        }
      } catch (e) {
        debugPrint('Migration error (v18->v19): $e');
        rethrow;
      }
    }
    if (oldVersion < 20) {
      try {
        // v10未満を経由していないDBでは race_memos が未作成のことがあるため、
        // 先に存在を保証してから列を追加する（既存DB・テストの合成DBの両方に対応）。
        await db.execute('''
          CREATE TABLE IF NOT EXISTS ${DbConstants.tableRaceMemos}(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            userId TEXT NOT NULL,
            raceId TEXT NOT NULL,
            memo TEXT,
            timestamp TEXT NOT NULL,
            UNIQUE(userId, raceId) ON CONFLICT REPLACE
          )
        ''');
        await db.execute(
            'ALTER TABLE ${DbConstants.tableRaceMemos} ADD COLUMN aiPredictionMemo TEXT');
      } catch (e) {
        debugPrint('Migration error (v19->v20): $e');
        rethrow;
      }
    }
    if (oldVersion < 21) {
      try {
        await _createEntryMeaningCacheTable(db);
      } catch (e) {
        debugPrint('Migration error (v20->v21): $e');
        rethrow;
      }
    }
    // [追加] 馬場状態IDの日次(DD)のずれを、確認済みの表で一回だけ直す（新規作成の端末は表が空でサーバーの修正済みデータを取り込むため _onCreate では行わない） (v.2026.10.6+26100605)
    if (oldVersion < 22) {
      try {
        await applyTrackConditionIdFixes(db, kTrackConditionDdFixes);
      } catch (e) {
        debugPrint('Migration error (v21->v22): $e');
        rethrow;
      }
    }
    // [追加] 出走の意味 調教の行 Step3: 近況の表を足す (v.2026.10.24+26102403)
    if (oldVersion < 23) {
      try {
        await _createHorseConditionPostsTable(db);
      } catch (e) {
        debugPrint('Migration error (v22->v23): $e');
        rethrow;
      }
    }
    // [追加] 各馬ラップ（JRA公式PDF） Step1: JRA の各馬ラップと取得の状態の表を足す (v.2026.12.2+26120201)
    if (oldVersion < 24) {
      try {
        await _createJraLapTables(db);
      } catch (e) {
        debugPrint('Migration error (v23->v24): $e');
        rethrow;
      }
    }
  }

  Future<void> _createNetkeibaTrainingTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbConstants.tableNetkeibaTrainingReviews}(
        race_id            TEXT NOT NULL,
        horse_id           TEXT NOT NULL,
        short_review       TEXT,
        critic             TEXT,
        rank               TEXT,
        stable_comment     TEXT,
        stable_speaker     TEXT,
        stable_mark        TEXT,
        oikiri_fetched_at  TEXT,
        comment_fetched_at TEXT,
        PRIMARY KEY (race_id, horse_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbConstants.tableNetkeibaTrainingSessions}(
        horse_id        TEXT NOT NULL,
        training_date   TEXT NOT NULL,
        course_raw      TEXT NOT NULL,
        seq             INTEGER NOT NULL,
        training_time   TEXT,
        track_condition TEXT,
        rider           TEXT,
        is_best_time    INTEGER,
        slot1 REAL, slot2 REAL, slot3 REAL, slot4 REAL, slot5 REAL,
        lap1 REAL, lap2 REAL, lap3 REAL, lap4 REAL, lap5 REAL,
        color1 INTEGER, color2 INTEGER, color3 INTEGER, color4 INTEGER, color5 INTEGER,
        position        INTEGER,
        training_load   TEXT,
        critic          TEXT,
        rank            TEXT,
        partner_text    TEXT,
        partner_json    TEXT,
        race_id         TEXT,
        source          TEXT,
        fetched_at      TEXT,
        PRIMARY KEY (horse_id, training_date, course_raw, seq)
      )
    ''');
  }

  Future<void> _createEntryMeaningCacheTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbConstants.tableEntryMeaningCache}(
        race_id           TEXT PRIMARY KEY,
        meanings_json     TEXT NOT NULL,
        preparation_state TEXT NOT NULL,
        computed_at       TEXT NOT NULL
      )
    ''');
  }

  // [追加] 出走の意味 調教の行 Step3: netkeiba の近況の投稿。投稿の日時（YYYYMMDDHHmmss）と同じ日時の順で1行 (v.2026.10.24+26102403)
  Future<void> _createHorseConditionPostsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbConstants.tableHorseConditionPosts}(
        horse_id   TEXT NOT NULL,
        posted_at  TEXT NOT NULL,
        seq        INTEGER NOT NULL,
        title      TEXT NOT NULL,
        body       TEXT NOT NULL,
        fetched_at TEXT NOT NULL,
        PRIMARY KEY (horse_id, posted_at, seq)
      )
    ''');
  }

  // [追加] 各馬ラップ（JRA公式PDF） Step1: JRA 公式の各馬ラップ（1レース×1頭）と、レースごとの取得の状態 (v.2026.12.2+26120201)
  Future<void> _createJraLapTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbConstants.tableHorseRaceLaps}(
        race_id         TEXT NOT NULL,
        horse_number    TEXT NOT NULL,
        horse_id        TEXT NOT NULL,
        finish_rank     INTEGER NOT NULL,
        distances       TEXT NOT NULL,
        laps            TEXT NOT NULL,
        first_max_speed REAL,
        last_max_speed  REAL,
        check_ok        INTEGER NOT NULL,
        source          TEXT NOT NULL,
        pdf_url         TEXT NOT NULL,
        fetched_at      TEXT NOT NULL,
        PRIMARY KEY (race_id, horse_number)
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_horse_race_laps_horse_id ON ${DbConstants.tableHorseRaceLaps}(horse_id)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbConstants.tableJraLapFetchStatus}(
        race_id    TEXT PRIMARY KEY,
        state      TEXT NOT NULL,
        tries      INTEGER NOT NULL,
        checked_at TEXT NOT NULL,
        note       TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createCoursePresetsTable(Database db) async {
    await db.execute('''
      CREATE TABLE ${DbConstants.tableCoursePresets}(
        id TEXT PRIMARY KEY,
        venueCode TEXT NOT NULL,
        venueName TEXT NOT NULL,
        distance TEXT NOT NULL,
        direction TEXT NOT NULL,
        straightLength INTEGER NOT NULL,
        courseLayout TEXT NOT NULL,
        keyPoints TEXT NOT NULL
      )
    ''');
  }

  Future<void> _initCoursePresets(Database db) async {
    final batch = db.batch();
    for (final preset in coursePresets) {
      batch.insert(
        DbConstants.tableCoursePresets,
        preset.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> closeDb() async {
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }
}