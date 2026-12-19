// lib/widgets/memo/horse_memo_parts.dart

import 'dart:io';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_repository.dart';
import 'package:hetaumakeiba_v2/models/horse_memo_model.dart';
import 'package:hetaumakeiba_v2/models/horse_performance_model.dart';
import 'package:hetaumakeiba_v2/models/race_data.dart';
import 'package:hetaumakeiba_v2/services/user_session.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hetaumakeiba_v2/utils/memo_csv_util.dart'; // [追加] CSVメモ入出力改善 (v.2026.9.24+26092401)
import 'package:hetaumakeiba_v2/services/ai_export/ai_race_data_collector.dart'; // [追加] AI分析データエクスポート Step4 (v.2026.9.27+26092704)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_full_markdown_builder.dart'; // [追加] AI分析データエクスポート Step4 (v.2026.9.27+26092704)
// [追加] JRA発表の取り込みと表示 Step5: 集計_当日に出す JRA 発表の行 (v.2026.12.19+26121905)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_jra_announcement.dart' show aiJraTodayLines, aiJraGoingForSurface;
import 'package:hetaumakeiba_v2/logic/ai_export/citation_sanitizer.dart'; // [追加] T8: 引用記号除去
import 'package:hetaumakeiba_v2/db/repositories/race_repository.dart'; // [追加] AI分析データ 過去データ分離 Step3 (v.2026.10.14+26101403)
import 'package:hetaumakeiba_v2/db/repositories/race_statistics_repository.dart'; // [追加] AI分析データ 過去データ分離 Step3 (v.2026.10.14+26101403)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_race_markdown_builder.dart'; // [追加] AI分析データ 過去データ分離 Step3 (v.2026.10.14+26101403)
import 'package:hetaumakeiba_v2/db/repositories/track_condition_repository.dart'; // [追加] AI分析データ 過去データ馬場・読み方 (v.2026.10.14+26101406)
import 'package:hetaumakeiba_v2/logic/past_race_horse_data.dart'; // [追加] 過去データに血統と前走 (v.2026.10.18+26101804)
import 'package:hetaumakeiba_v2/models/horse_profile_model.dart'; // [追加] 過去データに血統と前走 (v.2026.10.18+26101804)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_past_horse_rows.dart'; // [追加] AI集計 段階1 Step4 (v.2026.12.14+26121404)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_race_yardstick_builder.dart'; // [追加] AI集計 段階1 Step4 (v.2026.12.14+26121404)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_horse_run_facts.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_aptitude_csv_builder.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_position_markdown_builder.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_cushion_yardstick_builder.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_pedigree_markdown_builder.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/models/ai_export/ai_race_export_bundle.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/utils/speed_index_date_parser.dart'; // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_cross_comparison_markdown_builder.dart'; // [追加] AI集計 段階3 Step4 (v.2026.12.15+26121509)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_after_confirm_markdown_builder.dart' show aiBuildAfterConfirmMarkdown; // [追加] AI集計 段階4 Step6 (v.2026.12.16+26121606)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_training_summary.dart' show AiTrainingRunner; // [追加] AI集計 段階4 Step6 (v.2026.12.16+26121606)
import 'package:hetaumakeiba_v2/logic/ai_export/ai_today_markdown_builder.dart' show aiBuildTodayMarkdown, AiTodayForecast; // [追加] AI集計 段階4 Step6 (v.2026.12.16+26121606)
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart' show TrackConditionRecord; // [追加] AI集計 段階4 Step6 (v.2026.12.16+26121606)

// [追加] 馬詳細タブStep2: メモタブ（memo_tab.dart）のメモ入力ダイアログ・過去メモ・CSV入出力をここへ移した。
// 見た目・文言・処理内容は移す前と同じ。馬詳細タブ（Step3）からも使う (v.2026.9.23+26092307)

/// 過去メモ1走分の表示用データ
class PastMemoDetail {
  final String raceName;
  final String date;
  final String rank; // "1着", "取消" など
  final String predictionMemo;
  final String reviewMemo;

  PastMemoDetail({
    required this.raceName,
    required this.date,
    required this.rank,
    required this.predictionMemo,
    required this.reviewMemo,
  });
}

/// 過去メモの対象の走（今回のレースを除いた直近5走）
List<HorseRaceRecord> selectPastMemoTargetRecords(
    List<HorseRaceRecord> records, String currentRaceId) {
  return records
      .where((r) => r.raceId.isNotEmpty && r.raceId != currentRaceId)
      .take(5)
      .toList();
}

/// 対象の走のうち、予想メモか回顧メモがある走だけを表示用データにする
List<PastMemoDetail> buildPastMemoDetails(
    List<HorseRaceRecord> targetRecords, Map<String, HorseMemo> memosByRaceId) {
  final List<PastMemoDetail> details = [];

  for (final record in targetRecords) {
    final memo = memosByRaceId[record.raceId];

    if (memo != null &&
        ((memo.predictionMemo != null && memo.predictionMemo!.isNotEmpty) ||
            (memo.reviewMemo != null && memo.reviewMemo!.isNotEmpty))) {

      String date = record.date.replaceAll('-', '/').replaceAll('年', '/').replaceAll('月', '/').replaceAll('日', '');
      if (date.startsWith('20')) {
        date = date.substring(2);
      }

      final rankInt = int.tryParse(record.rank);
      String rankText = rankInt != null ? '${rankInt}着' : (record.rank.isNotEmpty ? record.rank : '他');

      details.add(PastMemoDetail(
        raceName: record.raceName,
        date: date,
        rank: rankText,
        predictionMemo: memo.predictionMemo ?? '',
        reviewMemo: memo.reviewMemo ?? '',
      ));
    }
  }

  return details;
}

/// 過去メモ（直近5走のうちメモがある走）を読み込む
Future<List<PastMemoDetail>> fetchPastMemoDetails({
  required String horseId,
  required String currentRaceId,
}) async {
  final userId = UserSession().localUserId;
  if (userId == null) return [];

  final horseRepo = HorseRepository();
  final records = await horseRepo.getHorsePerformanceRecords(horseId);

  final targetRecords = selectPastMemoTargetRecords(records, currentRaceId);

  if (targetRecords.isEmpty) return [];

  final raceIds = targetRecords.map((r) => r.raceId).toList();

  final memos = await horseRepo.getMemosForHorseByRaceIds(userId, horseId, raceIds);

  final memosMap = {for (var m in memos) m.raceId: m};

  return buildPastMemoDetails(targetRecords, memosMap);
}

/// 予想メモの入力ダイアログ。保存したときは保存したメモを返す（キャンセル・未ログインは null）
Future<HorseMemo?> showPredictionMemoDialog(
  BuildContext context, {
  required PredictionHorseDetail horse,
  required String raceId,
}) async {
  final userId = UserSession().localUserId;
  if (userId == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('ログインが必要です。')),
    );
    return null;
  }

  final memoController = TextEditingController(text: horse.userMemo?.predictionMemo);
  final formKey = GlobalKey<FormState>();
  final horseRepo = HorseRepository();

  return showDialog<HorseMemo>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text('${horse.horseName} - 予想メモ'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: memoController,
            autofocus: true,
            maxLines: null,
            decoration: const InputDecoration(
              hintText: 'ここにメモを入力...',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                final newMemo = HorseMemo(
                  id: horse.userMemo?.id,
                  userId: userId,
                  raceId: raceId,
                  horseId: horse.horseId,
                  predictionMemo: memoController.text,
                  reviewMemo: horse.userMemo?.reviewMemo,
                  odds: horse.userMemo?.odds,
                  popularity: horse.userMemo?.popularity,
                  timestamp: DateTime.now(),
                );
                await horseRepo.insertOrUpdateHorseMemo(newMemo);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(newMemo);
                }
              }
            },
            child: const Text('保存'),
          ),
        ],
      );
    },
  );
}

/// このレースの「予想メモ」を CSV にして共有する
Future<void> exportMemosAsCsv({
  required String raceId,
  required PredictionRaceData raceData,
}) async {
  final List<List<dynamic>> rows = [];
  // [修正] CSVメモ入出力改善: 予想メモCSVは予想メモのみ。回顧メモ列は出力しない (v.2026.9.24+26092401)
  rows.add(['raceId', 'horseId', 'horseNumber', 'horseName', 'predictionMemo']);

  for (final horse in raceData.horses) {
    rows.add([
      raceId,
      horse.horseId,
      horse.horseNumber,
      horse.horseName,
      horse.userMemo?.predictionMemo ?? '',
    ]);
  }

  final String csv = const ListToCsvConverter().convert(rows);

  // [修正] AIファイル名整理: ファイル名を「テンプレ予想メモ_レース名_日付_レースID.csv」にする (v.2026.10.10+26101006)
  // [修正] AI分析データ 過去データ分離 Step1: ファイル名を「テンプレ予想メモ_日付_レース名.csv」にする（レースIDは付けない） (v.2026.10.14+26101401)
  final fileName = buildExportFileName(
    prefix: kFilePrefixPredictionTemplate,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'csv',
  );

  final directory = await getTemporaryDirectory();
  final path = '${directory.path}/$fileName';
  final file = File(path);
  await file.writeAsString(csv);

  await Share.shareXFiles([XFile(path, name: fileName)], text: '${raceData.raceName} の予想メモ');
}

/// [追加] AI分析データエクスポート Step4: AI分析用データ(Markdown)を予想メモCSVと一緒に共有する (v.2026.9.27+26092704)
/// Markdown は buildRaceFullAiMarkdown（既定=標準粒度）、CSV は現行の予想メモCSVと同一フォーマット。
// [修正] AI分析データ 過去データ分離 Step2: 「追加データを共有」。追加データ(Markdown)だけを共有し、予想メモのひな形(CSV)は付けない（「メモをエクスポート」で出す） (v.2026.10.14+26101402)
Future<void> exportAiRaceDataAsMarkdown(
  BuildContext context, {
  required String raceId,
  required PredictionRaceData raceData,
}) async {
  // [削除] AI分析データ 全データと追加データ Step1: 粒度(要約/標準/全部)のダイアログをやめ、いつも全部で出す（「全データを共有」） (v.2026.12.6+26120601)

  final userId = UserSession().localUserId;
  if (userId == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('ログインが必要です。')),
    );
    return;
  }

  // AI分析用データを収集して Markdown を生成
  final bundle = await AiRaceDataCollector().collect(
    raceId: raceId,
    raceName: raceData.raceName,
    raceDate: raceData.raceDate,
    userId: userId,
    horseIds: raceData.horses.map((h) => h.horseId).toList(),
    // [追加] AI分析データ 天気・コース追加 Step3: コース・天気の収集に使う出馬表の値 (v.2026.10.11+26101103)
    venue: raceData.venue,
    startTime: raceData.startTime,
    trackType: raceData.trackType,
    distanceValue: raceData.distanceValue,
    direction: raceData.direction,
    courseInOut: raceData.courseInOut,
  );
  // [修正] AI分析データ 過去データ分離 Step2: 先頭に出力日時を書く (v.2026.10.14+26101402)
  final markdown = buildRaceFullAiMarkdown(
    raceData: raceData,
    bundle: bundle,
    // [修正] AI分析データ 全データと追加データ Step1: いつも全部 (v.2026.12.6+26120601)
    grain: AiExportGrain.full,
    exportedAt: DateTime.now(),
  );

  // [修正] AI分析データ 過去データ分離 Step2: 「追加データ_日付_レース名.md」だけを共有する（予想メモのひな形は付けない） (v.2026.10.14+26101402)
  // [修正] AI分析データ 全データと追加データ Step1: 「全データ_日付_レース名.md」にする (v.2026.12.6+26120601)
  final mdName = buildExportFileName(
    prefix: kFilePrefixFullData,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'md',
  );

  final directory = await getTemporaryDirectory();
  final mdFile = File('${directory.path}/$mdName');
  await mdFile.writeAsString(markdown);

  // [追加] AI集計 段階2 Step5: 集計ファイル3つ（集計_適性診断・集計_位置取り・集計_クッション値の物差し）も作って一緒に共有する (v.2026.12.15+26121505)
  final aggregateFiles = await _writeAiRaceAggregateFiles(
    raceId: raceId,
    raceData: raceData,
    bundle: bundle,
    directory: directory,
  );

  await Share.shareXFiles(
    [
      XFile(mdFile.path, name: mdName),
      // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
      ...aggregateFiles,
    ],
    // [修正] AI集計 段階2 Step5: 集計ファイルがあるときは共有の文言を「全データと集計」にする (v.2026.12.15+26121505)
    text: aggregateFiles.isEmpty
        ? '${raceData.raceName} の全データ（AI分析用データ）'
        : '${raceData.raceName} の全データと集計（AI分析用データ）',
  );
}

// [追加] AI集計 段階2 Step5: 「全データを共有」で全データの md と一緒に出す集計ファイル3つ。今回の出走馬の材料は全データの収集と出馬表から、過去の結果は「過去データを共有」と同じ読み方でDBから読む。参考値は今回の競馬場の、レースの日より前の一番新しい発表値。新しい取得はしない (v.2026.12.15+26121505)
/// 集計_適性診断（CSV）・集計_位置取り（md）・集計_クッション値の物差し（md）を [directory] に書いて、この順で返す。
/// 出馬表の開催日か距離が読めないとき、芝でもダートでもないとき（障害）は、何も作らず空のリストを返す。
/// 過去のデータが1件も無いレースでも3つとも作る（過去の結果を使う部分は「過去のデータなし」などになる）。
Future<List<XFile>> _writeAiRaceAggregateFiles({
  required String raceId,
  required PredictionRaceData raceData,
  required AiRaceExportBundle bundle,
  required Directory directory,
}) async {
  final raceDay = parseRaceDateForSpeedIndex(raceData.raceDate);
  final distance = raceData.distanceValue;
  final trackType = raceData.trackType ?? '';
  if (raceDay == null || distance == null || trackType.contains('障')) return [];
  final String surface;
  if (trackType.contains('ダ')) {
    surface = 'ダ';
  } else if (trackType.contains('芝')) {
    surface = '芝';
  } else {
    return [];
  }
  // 出馬表の回りは「右」「左」「直」、内外は「外 C」のような表記。集計の部品の「直線」「内」「外」にそろえる。
  final direction = raceData.direction == '直' ? '直線' : raceData.direction;
  final courseInOut = raceData.courseInOut ?? '';
  final inOut = courseInOut.contains('外') ? '外' : (courseInOut.contains('内') ? '内' : null);
  AiCurrentRace currentOf(int? age) => AiCurrentRace(
        raceId: raceId,
        raceDate: raceDay,
        surface: surface,
        distance: distance,
        direction: direction,
        inOut: inOut,
        age: age,
      );

  // 過去の結果・過去の出走馬の戦績・その日の馬場（「過去データを共有」と同じ読み方。無ければ空のまま）
  final stats = await RaceStatisticsRepository().getRaceStatistics(raceId);
  final pastIds = <String>[];
  if (stats != null) {
    for (final e in stats.analyzedRacesList) {
      final id = e['raceId'];
      if (id is String && id.trim().isNotEmpty && id.trim() != raceId) {
        pastIds.add(id.trim());
      }
    }
  }
  final resultsById = await RaceRepository().getMultipleRaceResults(pastIds);
  final pastResults =
      resultsById.values.where((r) => r.horseResults.isNotEmpty).toList();
  final trackRepository = TrackConditionRepository();
  final trackByRaceId = {
    for (final r in pastResults)
      r.raceId: await trackRepository.getTrackConditionForRace(
          raceId: r.raceId, raceDate: r.raceDate),
  };
  final horseRepository = HorseRepository();
  final recordsByHorseId = <String, List<HorseRaceRecord>>{};
  for (final horseId in pastRaceHorseIds(pastResults)) {
    recordsByHorseId[horseId] =
        await horseRepository.getHorsePerformanceRecords(horseId);
  }
  final pastRows = aiBuildPastHorseRows(
    currentRaceId: raceId,
    pastResults: pastResults,
    recordsByHorseId: recordsByHorseId,
  );
  final referenceTrack = await trackRepository.getLatestTrackConditionBeforeRaceDay(
    raceId: raceId,
    raceDate: raceData.raceDate,
  );

  // 今回の出走馬の材料（出馬表と、全データの収集の戦績・付帯情報・指数）
  final horseDataById = {for (final h in bundle.horses) h.horseId: h};
  final aptitudeRunners = <AiAptitudeRunner>[];
  final positionRunners = <AiPositionRunner>[];
  final cushionRunners = <AiCushionRunner>[];
  for (final h in raceData.horses) {
    final data = horseDataById[h.horseId];
    final age = int.tryParse(RegExp(r'\d+').firstMatch(h.sexAndAge)?.group(0) ?? '');
    final runner = AiAptitudeRunner(
      horseNumber: h.horseNumber > 0 ? h.horseNumber : null,
      horseName: h.horseName,
      sexAge: h.sexAndAge,
      carriedWeight: h.carriedWeight > 0 ? h.carriedWeight : null,
      jockey: h.jockey,
      jockeyId: h.jockeyId,
      isScratched: h.isScratched,
      facts: aiBuildHorseRunFacts(
        current: currentOf(age),
        records: data?.performance ?? const [],
        extrasByRaceId: data?.extrasByRaceId ?? const {},
        trackByRaceId: data?.pastTrackByRaceId ?? const {},
        raceInfoByRaceId: data?.pastRaceInfoByRaceId ?? const {},
      ),
      speedIndex: data?.speedIndex,
      simulationParams: data?.simulationParams,
    );
    aptitudeRunners.add(runner);
    positionRunners.add(AiPositionRunner(
      base: runner,
      frameNumber: h.gateNumber > 0 ? h.gateNumber : null,
      legStyleProfile: h.legStyleProfile,
    ));
    cushionRunners.add(AiCushionRunner(
      base: runner,
      currentHorseWeight: h.horseWeight,
    ));
  }

  final current = currentOf(null);
  final exportedAt = DateTime.now();
  final contents = [
    (
      kFilePrefixAggregateAptitude,
      'csv',
      aiBuildAptitudeCsv(
        current: current,
        runners: aptitudeRunners,
        pastResults: pastResults,
        referenceTrack: referenceTrack,
      ),
    ),
    (
      kFilePrefixAggregatePosition,
      'md',
      aiBuildPositionMarkdown(
        current: current,
        raceName: raceData.raceName,
        runners: positionRunners,
        exportedAt: exportedAt,
        pastRows: pastRows,
      ),
    ),
    (
      kFilePrefixAggregateCushion,
      'md',
      aiBuildCushionYardstickMarkdown(
        current: current,
        raceName: raceData.raceName,
        runners: cushionRunners,
        exportedAt: exportedAt,
        pastResults: pastResults,
        pastRows: pastRows,
        trackByRaceId: trackByRaceId,
        referenceTrack: referenceTrack,
      ),
    ),
    // [追加] AI集計 段階3 Step4: 5つ目（共有の順で最後）として集計_横比較と指数（md）も書いて返す。材料は集計_適性診断と同じ runner (v.2026.12.15+26121509)
    (
      kFilePrefixAggregateCrossComparison,
      'md',
      aiBuildCrossComparisonMarkdown(
        current: current,
        raceName: raceData.raceName,
        runners: aptitudeRunners,
        exportedAt: exportedAt,
      ),
    ),
  ];
  final files = <XFile>[];
  for (final (prefix, extension, content) in contents) {
    final name = buildExportFileName(
      prefix: prefix,
      raceDate: raceData.raceDate,
      raceName: raceData.raceName,
      extension: extension,
    );
    final file = File('${directory.path}/$name');
    await file.writeAsString(content);
    files.add(XFile(file.path, name: name));
  }
  return files;
}

// [追加] AI分析データ 全データと追加データ Step2: 「追加データを共有」。直前に変わる値だけを「追加データ_日付_レース名.md」で共有する。収集は全データと同じ (v.2026.12.6+26120602)
/// 直前に変わる値だけの追加データ（Markdown）を共有する。共有の前に、出馬表の「更新」・馬場状態・天気・調教データを手動で更新しておく。
Future<void> exportAiRaceUpdateAsMarkdown(
  BuildContext context, {
  required String raceId,
  required PredictionRaceData raceData,
}) async {
  final userId = UserSession().localUserId;
  if (userId == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('ログインが必要です。')),
    );
    return;
  }

  final bundle = await AiRaceDataCollector().collect(
    raceId: raceId,
    raceName: raceData.raceName,
    raceDate: raceData.raceDate,
    userId: userId,
    horseIds: raceData.horses.map((h) => h.horseId).toList(),
    venue: raceData.venue,
    startTime: raceData.startTime,
    trackType: raceData.trackType,
    distanceValue: raceData.distanceValue,
    direction: raceData.direction,
    courseInOut: raceData.courseInOut,
  );
  final markdown = buildRaceUpdateAiMarkdown(
    raceData: raceData,
    bundle: bundle,
    exportedAt: DateTime.now(),
  );

  final mdName = buildExportFileName(
    prefix: kFilePrefixAddData,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'md',
  );

  final directory = await getTemporaryDirectory();
  final mdFile = File('${directory.path}/$mdName');
  await mdFile.writeAsString(markdown);

  // [追加] AI集計 段階4 Step6: 集計ファイル3つ（集計_確定後と調教・集計_クッション値の物差し〈当日の値で出し直した版〉・集計_当日）も作って一緒に共有する (v.2026.12.16+26121606)
  final aggregateFiles = await _writeAiRaceUpdateAggregateFiles(
    raceId: raceId,
    raceData: raceData,
    bundle: bundle,
    directory: directory,
  );

  await Share.shareXFiles(
    [
      XFile(mdFile.path, name: mdName),
      // [追加] AI集計 段階4 Step6 (v.2026.12.16+26121606)
      ...aggregateFiles,
    ],
    // [修正] AI集計 段階4 Step6: 集計ファイルがあるときは共有の文言を「追加データと集計」にする (v.2026.12.16+26121606)
    text: aggregateFiles.isEmpty
        ? '${raceData.raceName} の追加データ（直前の値）'
        : '${raceData.raceName} の追加データと集計（直前の値）',
  );
}

// [追加] AI集計 段階4 Step6: 「追加データを共有」で追加データの md と一緒に出す集計ファイル3つ。今回の出走馬の材料は追加データの収集（戦績・付帯情報・調教・当日の馬場・開催中の馬場推移・天気と馬場予測）と出馬表から、過去の結果は「全データを共有」（_writeAiRaceAggregateFiles）と同じ読み方でDBから読む。新しい取得はしない。_writeAiRaceAggregateFiles は変えない (v.2026.12.16+26121606)
/// 集計_確定後と調教（md）・集計_クッション値の物差し（md。当日の発表・予報の値で出し直した版）・集計_当日（md）を [directory] に書いて、この順で返す。
/// 出馬表の開催日か距離が読めないとき、芝でもダートでもないとき（障害）は、何も作らず空のリストを返す。
/// 過去のデータが1件も無いレースでも3つとも作る（過去の結果を使う部分は「なし」などになる）。
/// 集計_クッション値の物差しの「前日までの最新の発表値（参考）」は、同じ開催の馬場の測定のうち、レースの日より前の一番新しい測定。
Future<List<XFile>> _writeAiRaceUpdateAggregateFiles({
  required String raceId,
  required PredictionRaceData raceData,
  required AiRaceExportBundle bundle,
  required Directory directory,
}) async {
  final raceDay = parseRaceDateForSpeedIndex(raceData.raceDate);
  final distance = raceData.distanceValue;
  final trackType = raceData.trackType ?? '';
  if (raceDay == null || distance == null || trackType.contains('障')) return [];
  final String surface;
  if (trackType.contains('ダ')) {
    surface = 'ダ';
  } else if (trackType.contains('芝')) {
    surface = '芝';
  } else {
    return [];
  }
  // 出馬表の回りは「右」「左」「直」、内外は「外 C」のような表記。集計の部品の「直線」「内」「外」にそろえる。
  final direction = raceData.direction == '直' ? '直線' : raceData.direction;
  final courseInOut = raceData.courseInOut ?? '';
  final inOut = courseInOut.contains('外') ? '外' : (courseInOut.contains('内') ? '内' : null);
  AiCurrentRace currentOf(int? age) => AiCurrentRace(
        raceId: raceId,
        raceDate: raceDay,
        surface: surface,
        distance: distance,
        direction: direction,
        inOut: inOut,
        age: age,
      );

  // 過去の結果・過去の出走馬の戦績・その日の馬場（_writeAiRaceAggregateFiles と同じ読み方。無ければ空のまま）
  final stats = await RaceStatisticsRepository().getRaceStatistics(raceId);
  final pastIds = <String>[];
  if (stats != null) {
    for (final e in stats.analyzedRacesList) {
      final id = e['raceId'];
      if (id is String && id.trim().isNotEmpty && id.trim() != raceId) {
        pastIds.add(id.trim());
      }
    }
  }
  final resultsById = await RaceRepository().getMultipleRaceResults(pastIds);
  final pastResults =
      resultsById.values.where((r) => r.horseResults.isNotEmpty).toList();
  final trackRepository = TrackConditionRepository();
  final trackByRaceId = {
    for (final r in pastResults)
      r.raceId: await trackRepository.getTrackConditionForRace(
          raceId: r.raceId, raceDate: r.raceDate),
  };
  final horseRepository = HorseRepository();
  final recordsByHorseId = <String, List<HorseRaceRecord>>{};
  for (final horseId in pastRaceHorseIds(pastResults)) {
    recordsByHorseId[horseId] =
        await horseRepository.getHorsePerformanceRecords(horseId);
  }
  final pastRows = aiBuildPastHorseRows(
    currentRaceId: raceId,
    pastResults: pastResults,
    recordsByHorseId: recordsByHorseId,
  );

  // 前日までの最新の発表値（参考）：同じ開催の馬場の測定のうち、レースの日より前の一番新しい測定（同じ日なら管理番号の大きい方）。
  // 当日の朝は最新の測定がその日の発表になり、「今回の値（発表）」と同じ値が2回出るため、レースの日の測定は除く。
  final raceDayText = '${raceDay.year.toString().padLeft(4, '0')}-'
      '${raceDay.month.toString().padLeft(2, '0')}-'
      '${raceDay.day.toString().padLeft(2, '0')}';
  TrackConditionRecord? referenceTrack;
  for (final r in bundle.meetingTrackHistory) {
    final d = r.date.trim();
    if (d.isEmpty || d.compareTo(raceDayText) >= 0) continue;
    final best = referenceTrack;
    if (best == null) {
      referenceTrack = r;
      continue;
    }
    final c = d.compareTo(best.date.trim());
    if (c > 0 || (c == 0 && r.trackConditionId > best.trackConditionId)) {
      referenceTrack = r;
    }
  }

  // 今回の出走馬の材料（出馬表と、追加データの収集の戦績・付帯情報・指数・調教）。取消の馬も入れる（各集計が自分で分ける）。
  final horseDataById = {for (final h in bundle.horses) h.horseId: h};
  final positionRunners = <AiPositionRunner>[];
  final cushionRunners = <AiCushionRunner>[];
  final trainingRunners = <AiTrainingRunner>[];
  for (final h in raceData.horses) {
    final data = horseDataById[h.horseId];
    final age = int.tryParse(RegExp(r'\d+').firstMatch(h.sexAndAge)?.group(0) ?? '');
    final runner = AiAptitudeRunner(
      horseNumber: h.horseNumber > 0 ? h.horseNumber : null,
      horseName: h.horseName,
      sexAge: h.sexAndAge,
      carriedWeight: h.carriedWeight > 0 ? h.carriedWeight : null,
      jockey: h.jockey,
      jockeyId: h.jockeyId,
      isScratched: h.isScratched,
      facts: aiBuildHorseRunFacts(
        current: currentOf(age),
        records: data?.performance ?? const [],
        extrasByRaceId: data?.extrasByRaceId ?? const {},
        trackByRaceId: data?.pastTrackByRaceId ?? const {},
        raceInfoByRaceId: data?.pastRaceInfoByRaceId ?? const {},
      ),
      speedIndex: data?.speedIndex,
      simulationParams: data?.simulationParams,
    );
    positionRunners.add(AiPositionRunner(
      base: runner,
      frameNumber: h.gateNumber > 0 ? h.gateNumber : null,
      legStyleProfile: h.legStyleProfile,
    ));
    cushionRunners.add(AiCushionRunner(
      base: runner,
      currentHorseWeight: h.horseWeight,
    ));
    trainingRunners.add(AiTrainingRunner(
      base: runner,
      records: data?.performance ?? const [],
      sessions: data?.trainingSessions ?? const [],
      times: data?.trainingTimes ?? const [],
    ));
  }

  final current = currentOf(null);
  final exportedAt = DateTime.now();
  final snapshot = bundle.weatherSnapshot;
  final contents = [
    (
      kFilePrefixAggregateAfterConfirm,
      aiBuildAfterConfirmMarkdown(
        current: current,
        raceName: raceData.raceName,
        runners: positionRunners,
        pastRows: pastRows,
        trainingRunners: trainingRunners,
        exportedAt: exportedAt,
      ),
    ),
    (
      kFilePrefixAggregateCushion,
      aiBuildCushionYardstickMarkdown(
        current: current,
        raceName: raceData.raceName,
        runners: cushionRunners,
        exportedAt: exportedAt,
        pastResults: pastResults,
        pastRows: pastRows,
        trackByRaceId: trackByRaceId,
        referenceTrack: referenceTrack,
        todayValues: aiCushionTodayValuesOf(
          current: current,
          announced: bundle.trackCondition,
          predictedCushion: snapshot?.predictedCushion,
          predictedMoisture: snapshot?.predictedMoisture,
          forecastFetchedAt: snapshot?.fetchedAt,
          forecastBaselineDate: snapshot?.baseline?.date,
        ),
      ),
    ),
    (
      kFilePrefixAggregateToday,
      aiBuildTodayMarkdown(
        current: current,
        raceName: raceData.raceName,
        runners: cushionRunners,
        exportedAt: exportedAt,
        announced: bundle.trackCondition,
        meetingTrackHistory: bundle.meetingTrackHistory,
        latestTrack: bundle.latestVenueTrackCondition,
        going: raceData.trackCondition,
        weather: raceData.weather,
        startTime: raceData.startTime,
        forecast: snapshot == null ? null : AiTodayForecast.fromSnapshot(snapshot),
        forecastUnavailableReason: bundle.weatherUnavailableReason,
        // [追加] JRA発表の取り込みと表示 Step5: JRA 発表の行（2章）と、4章・6章の今回の馬場状態に使う JRA 発表 (v.2026.12.19+26121905)
        jraLines: [
          ...aiJraTodayLines(bundle.jraMeeting, current.surface),
          ...aiAppCalcLines(raceData, bundle),
        ],
        jraGoing: aiJraGoingForSurface(bundle.jraMeeting, current.surface),
      ),
    ),
  ];
  final files = <XFile>[];
  for (final (prefix, content) in contents) {
    final name = buildExportFileName(
      prefix: prefix,
      raceDate: raceData.raceDate,
      raceName: raceData.raceName,
      extension: 'md',
    );
    final file = File('${directory.path}/$name');
    await file.writeAsString(content);
    files.add(XFile(file.path, name: name));
  }
  return files;
}

// [追加] AI分析データ 過去データ分離 Step3: 「過去データを共有」。「過去分析」タブで取り込んだ過去の同じレースの結果をDBから読み、「過去データ_日付_レース名.md」で共有する。1件も無いときは知らせて出さない (v.2026.10.14+26101403)
/// 過去の同じレースの結果（過去データ）を Markdown にして共有する。
/// 対象は、このレースの過去10年統計に登録された過去レースのうち、結果がアプリに保存されているもの。
Future<void> exportPastRaceDataAsMarkdown(
  BuildContext context, {
  required String raceId,
  required PredictionRaceData raceData,
}) async {
  final stats = await RaceStatisticsRepository().getRaceStatistics(raceId);
  final pastIds = <String>[];
  if (stats != null) {
    for (final e in stats.analyzedRacesList) {
      final id = e['raceId'];
      if (id is String && id.trim().isNotEmpty && id.trim() != raceId) {
        pastIds.add(id.trim());
      }
    }
  }
  final resultsById = await RaceRepository().getMultipleRaceResults(pastIds);
  final pastResults =
      resultsById.values.where((r) => r.horseResults.isNotEmpty).toList();

  if (!context.mounted) return;
  if (pastResults.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('過去データ'),
        content: const Text('過去のデータがありません。\n「過去分析」タブで過去のレースを取得してから共有してください。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  // [追加] AI分析データ 過去データ馬場・読み方: 各年のレース当日のJRA発表の馬場（競馬場コード＋開催日で照合）。無い年は null (v.2026.10.14+26101406)
  final trackRepository = TrackConditionRepository();
  final trackByRaceId = {
    for (final r in pastResults)
      r.raceId: await trackRepository.getTrackConditionForRace(
          raceId: r.raceId, raceDate: r.raceDate),
  };

  // [追加] 過去データに血統と前走: 過去の出走馬（取消・除外を除く）の血統と戦績をDBから読む。取得は過去分析「ローテ・血統」タブの取得カードで行う（ここでは取らない） (v.2026.10.18+26101804)
  final horseRepository = HorseRepository();
  final profileByHorseId = <String, HorseProfile>{};
  final recordsByHorseId = <String, List<HorseRaceRecord>>{};
  for (final horseId in pastRaceHorseIds(pastResults)) {
    final profile = await horseRepository.getHorseProfile(horseId);
    if (profile != null) profileByHorseId[horseId] = profile;
    recordsByHorseId[horseId] =
        await horseRepository.getHorsePerformanceRecords(horseId);
  }
  // [追加] 過去データに父・母父別の成績: 今回の出走馬（取消を除く）の「馬番 馬名」と血統。表の「今回の該当馬」に使う。取得はしない（DBにある分だけ） (v.2026.10.25+26102502)
  final currentHorseLabelById = <String, String>{};
  for (final h in raceData.horses) {
    if (h.isScratched || h.horseId.trim().isEmpty) continue;
    currentHorseLabelById[h.horseId] = '${h.horseNumber} ${h.horseName}';
    if (profileByHorseId.containsKey(h.horseId)) continue;
    final profile = await horseRepository.getHorseProfile(h.horseId);
    if (profile != null) profileByHorseId[h.horseId] = profile;
  }

  final markdown = buildPastRaceMarkdown(
    raceId: raceId,
    raceName: raceData.raceName,
    raceDate: raceData.raceDate,
    pastResults: pastResults,
    exportedAt: DateTime.now(),
    // [追加] AI分析データ 過去データ馬場・読み方 (v.2026.10.14+26101406)
    trackByRaceId: trackByRaceId,
    // [追加] 過去データに血統と前走 (v.2026.10.18+26101804)
    profileByHorseId: profileByHorseId,
    recordsByHorseId: recordsByHorseId,
    // [追加] 過去データに父・母父別の成績 (v.2026.10.25+26102502)
    currentHorseLabelById: currentHorseLabelById,
  );

  final mdName = buildExportFileName(
    prefix: kFilePrefixPastData,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'md',
  );

  // [追加] AI集計 段階1 Step4: 過去データと同じ材料（過去の結果・その日の馬場・戦績）から、集計ファイル2つ（集計_過去の全馬.csv・集計_レースと物差し.md）を作る。参考値は今回の競馬場の最新の発表値（レースの日より前の一番新しい値）。新しい取得はしない (v.2026.12.14+26121404)
  final aggregateRows = aiBuildPastHorseRows(
    currentRaceId: raceId,
    pastResults: pastResults,
    recordsByHorseId: recordsByHorseId,
  );
  final aggregateCsv = aiBuildPastHorseCsv(aggregateRows);
  final referenceTrack = await trackRepository.getLatestTrackConditionBeforeRaceDay(
    raceId: raceId,
    raceDate: raceData.raceDate,
  );
  final yardstickMarkdown = aiBuildRaceYardstickMarkdown(
    raceId: raceId,
    raceName: raceData.raceName,
    raceDate: raceData.raceDate,
    pastResults: pastResults,
    rows: aggregateRows,
    exportedAt: DateTime.now(),
    trackByRaceId: trackByRaceId,
    referenceTrack: referenceTrack,
  );
  final csvName = buildExportFileName(
    prefix: kFilePrefixAggregatePastHorses,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'csv',
  );
  final yardstickName = buildExportFileName(
    prefix: kFilePrefixAggregateYardstick,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'md',
  );

  // [追加] AI集計 段階2 Step5: 過去データと同じ材料（集計の行・血統・今回の出走馬の「馬番 馬名」）から、集計_血統.md を作る (v.2026.12.15+26121505)
  final pedigreeMarkdown = aiBuildPedigreeMarkdown(
    raceId: raceId,
    raceName: raceData.raceName,
    raceDate: raceData.raceDate,
    rows: aggregateRows,
    profileByHorseId: profileByHorseId,
    currentHorseLabelById: currentHorseLabelById,
    exportedAt: DateTime.now(),
  );
  final pedigreeName = buildExportFileName(
    prefix: kFilePrefixAggregatePedigree,
    raceDate: raceData.raceDate,
    raceName: raceData.raceName,
    extension: 'md',
  );

  final directory = await getTemporaryDirectory();
  final mdFile = File('${directory.path}/$mdName');
  await mdFile.writeAsString(markdown);
  // [追加] AI集計 段階1 Step4: 集計ファイル2つも同じ場所に書く（CSV は先頭のBOMごと UTF-8 で書く） (v.2026.12.14+26121404)
  final csvFile = File('${directory.path}/$csvName');
  await csvFile.writeAsString(aggregateCsv);
  final yardstickFile = File('${directory.path}/$yardstickName');
  await yardstickFile.writeAsString(yardstickMarkdown);
  // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
  final pedigreeFile = File('${directory.path}/$pedigreeName');
  await pedigreeFile.writeAsString(pedigreeMarkdown);

  await Share.shareXFiles(
    [
      XFile(mdFile.path, name: mdName),
      // [追加] AI集計 段階1 Step4 (v.2026.12.14+26121404)
      XFile(csvFile.path, name: csvName),
      XFile(yardstickFile.path, name: yardstickName),
      // [追加] AI集計 段階2 Step5 (v.2026.12.15+26121505)
      XFile(pedigreeFile.path, name: pedigreeName),
    ],
    // [修正] AI集計 段階1 Step4: 共有の文言を「過去データと集計」にする (v.2026.12.14+26121404)
    text: '${raceData.raceName} の過去データと集計（過去のレース結果と集計）',
  );
}

/// CSV からこのレースの「予想メモ」を取り込む。取り込んだ件数を返す（取り消し・未ログイン・エラーは null）
Future<int?> importMemosFromCsv(
  BuildContext context, {
  required String raceId,
}) async {
  final userId = UserSession().localUserId;
  if (userId == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('ログインが必要です。')),
    );
    return null;
  }

  try {
    // [修正] CSVメモ入出力改善: Googleドライブ等のCSVも選べるよう FileType.any にし、選択後に拡張子を確認 (v.2026.9.24+26092401)
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
    );

    if (result == null || result.files.single.path == null) {
      return null;
    }

    final picked = result.files.single;
    final ext = (picked.extension ?? '').toLowerCase();
    final filePath = picked.path!;
    // [修正] AIファイル名整理: 取り込みはテキストファイル(.txt)だけにする。CSVの取り込みは廃止 (v.2026.10.10+26101007)
    if (ext != 'txt' && !isTxtFileName(filePath)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('テキストファイル（.txt）を選択してください。')),
      );
      return null;
    }

    final file = File(filePath);
    // [追加] T8: Gemini等が出力するCSVの表記揺れ(改行LF/BOM/Markdownフェンス)を吸収 (v.2026.9.27+26092713)
    final csvString =
        normalizeImportedPredictionCsv(await file.readAsString());

    final List<List<dynamic>> rows =
        const CsvToListConverter(eol: '\n').convert(csvString);

    // [修正] AIファイル名整理: エラーの案内からCSVを外し、取り込むファイル名を示す (v.2026.10.10+26101007)
    if (rows.length < 2) {
      throw Exception('ファイルにデータがありません。');
    }
    // [修正] CSVメモ入出力改善: 予想メモCSV専用のヘッダー。回顧メモCSVや旧形式は弾く (v.2026.9.24+26092401)
    final header = rows.first.map((e) => e.toString().trim()).toList();
    if (header.join(',') != 'raceId,horseId,horseNumber,horseName,predictionMemo') {
      throw Exception('予想メモ用のファイル（インポート予想メモ_….txt）を選択してください。（回顧メモや総評のファイルは取り込めません）');
    }

    // [修正] CSVメモ入出力改善: 既存メモを取得し、回顧メモ・odds・人気・idを保持したまま予想メモだけ更新する (v.2026.9.24+26092401)
    final existingMemos = await HorseRepository().getMemosForRace(userId, raceId);
    final existingMap = {for (var m in existingMemos) m.horseId: m};

    final List<HorseMemo> memosToUpdate = [];
    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty) continue;
      final csvRaceId = row[0].toString();

      if (csvRaceId != raceId) {
        throw Exception('ファイルのレースIDが、現在表示しているレースと一致しません。');
      }

      final horseId = row[1].toString();
      // [追加] T8: AI出力の引用記号([cite: n]等)を除去し前後空白を整える (v.2026.9.27+26092713)
      final csvPrediction =
          stripCitations(row.length > 4 ? row[4].toString() : '').trim();
      final existing = existingMap[horseId];

      memosToUpdate.add(HorseMemo(
        id: existing?.id,
        userId: userId,
        raceId: csvRaceId,
        horseId: horseId,
        predictionMemo: csvPrediction,
        reviewMemo: existing?.reviewMemo,
        odds: existing?.odds,
        popularity: existing?.popularity,
        timestamp: DateTime.now(),
      ));
    }

    await HorseRepository().insertOrUpdateMultipleMemos(memosToUpdate);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${memosToUpdate.length}件の予想メモをインポートしました。')),
      );
    }
    return memosToUpdate.length;

  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('インポートエラー: ${e.toString()}')),
      );
    }
    return null;
  }
}

/// 過去メモの一覧（日付・レース名・着順、[予]・[顧]）
class PastMemoList extends StatelessWidget {
  final List<PastMemoDetail> details;

  const PastMemoList({Key? key, required this.details}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: details.map((detail) {
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${detail.date} ${detail.raceName} (${detail.rank})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
              ),
              const SizedBox(height: 2),
              if (detail.predictionMemo.isNotEmpty)
                RichText(
                  text: TextSpan(
                    style: DefaultTextStyle.of(context).style.copyWith(fontSize: 11),
                    children: [
                      const TextSpan(text: '[予] ', style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold)),
                      TextSpan(text: detail.predictionMemo),
                    ],
                  ),
                ),
              if (detail.reviewMemo.isNotEmpty)
                RichText(
                  text: TextSpan(
                    style: DefaultTextStyle.of(context).style.copyWith(fontSize: 11),
                    children: [
                      const TextSpan(text: '[顧] ', style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold)),
                      TextSpan(text: detail.reviewMemo),
                    ],
                  ),
                ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
