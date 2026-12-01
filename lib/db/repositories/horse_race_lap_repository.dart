// lib/db/repositories/horse_race_lap_repository.dart

// [追加] 各馬ラップ（JRA公式PDF） Step1: JRA 公式の各馬ラップ（horse_race_laps）と取得の状態（jra_lap_fetch_status）の保存と読み出し (v.2026.12.2+26120201)

import 'package:sqflite/sqflite.dart';
import 'package:hetaumakeiba_v2/db/db_constants.dart';
import 'package:hetaumakeiba_v2/db/db_provider.dart';
import 'package:hetaumakeiba_v2/models/horse_race_lap_model.dart';

class HorseRaceLapRepository {
  Future<Database> get _db async => await DbProvider().database;

  /// 1レース分の各馬ラップを保存する。そのレースの前の行はすべて消してから入れ直す（取り直しのとき古い行を残さない）。
  Future<void> replaceRaceLaps(String raceId, List<HorseRaceLap> laps) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete(
        DbConstants.tableHorseRaceLaps,
        where: 'race_id = ?',
        whereArgs: [raceId],
      );
      for (final lap in laps) {
        if (lap.raceId != raceId) continue;
        await txn.insert(
          DbConstants.tableHorseRaceLaps,
          lap.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  /// 指定したレースの各馬ラップを、着順の順で返す。無ければ空。
  Future<List<HorseRaceLap>> getForRace(String raceId) async {
    final db = await _db;
    final maps = await db.query(
      DbConstants.tableHorseRaceLaps,
      where: 'race_id = ?',
      whereArgs: [raceId],
      orderBy: 'finish_rank ASC',
    );
    final result = <HorseRaceLap>[];
    for (final map in maps) {
      final lap = HorseRaceLap.fromMap(map);
      if (lap != null) result.add(lap);
    }
    return result;
  }

  /// 指定した馬の各馬ラップを、レースID の新しい順で返す（キー: race_id）。無ければ空。
  Future<Map<String, HorseRaceLap>> getForHorse(String horseId) async {
    final db = await _db;
    final maps = await db.query(
      DbConstants.tableHorseRaceLaps,
      where: 'horse_id = ?',
      whereArgs: [horseId],
      orderBy: 'race_id DESC',
    );
    final result = <String, HorseRaceLap>{};
    for (final map in maps) {
      final lap = HorseRaceLap.fromMap(map);
      if (lap != null) result[lap.raceId] = lap;
    }
    return result;
  }

  /// 取得の状態を保存する（同じレースは上書き）。
  Future<void> saveFetchStatus(JraLapFetchStatus status) async {
    final db = await _db;
    await db.insert(
      DbConstants.tableJraLapFetchStatus,
      status.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 取得の状態を返す。無ければ null。
  Future<JraLapFetchStatus?> getFetchStatus(String raceId) async {
    final db = await _db;
    final maps = await db.query(
      DbConstants.tableJraLapFetchStatus,
      where: 'race_id = ?',
      whereArgs: [raceId],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return JraLapFetchStatus.fromMap(maps.first);
  }
}
