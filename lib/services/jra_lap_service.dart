// lib/services/jra_lap_service.dart

// [追加] 各馬ラップ（JRA公式PDF） Step2: JRA の各馬ラップの一覧ページから PDF を探し、PDF を取得してページの写真（JPEG）を取り出す (v.2026.12.2+26120202)

import 'dart:convert';
import 'package:charset_converter/charset_converter.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:hetaumakeiba_v2/logic/jra_lap/jra_lap_index_parser.dart';
import 'package:hetaumakeiba_v2/logic/jra_lap/pdf_jpeg_extractor.dart';
import 'package:hetaumakeiba_v2/utils/url_generator.dart';
// [追加] 各馬ラップ（JRA公式PDF） Step3: 読み取り・答え合わせ・保存のため (v.2026.12.2+26120203)
import 'package:hetaumakeiba_v2/db/repositories/horse_past_race_extra_repository.dart';
import 'package:hetaumakeiba_v2/db/repositories/horse_race_lap_repository.dart';
import 'package:hetaumakeiba_v2/logic/jra_lap/jra_lap_result_matcher.dart';
import 'package:hetaumakeiba_v2/models/horse_race_lap_model.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/services/jra_lap_ocr_reader.dart';

/// 一覧ページで PDF を探した結果の種類。
enum JraLapPdfLookupState {
  /// 一覧にこのレースの PDF があった
  found,

  /// 一覧にこのレースの PDF が無かった
  notListed,

  /// 一覧ページを取れなかった（通信の失敗など）
  failed,
}

/// 一覧ページで PDF を探した結果。
class JraLapPdfLookup {
  final JraLapPdfLookupState state;

  /// PDF の URL（found のときだけ）
  final String? pdfUrl;

  const JraLapPdfLookup(this.state, [this.pdfUrl]);
}

// [追加] 各馬ラップ（JRA公式PDF） Step3: 取り込みの結果 (v.2026.12.2+26120203)
/// 取り込み（[JraLapService.fetchAndSave]）の結果の種類。
enum JraLapFetchResult {
  /// 読み取って保存した
  saved,

  /// 前に保存済み（すべて答え合わせに通っている）なので取りに行かなかった
  alreadySaved,

  /// JRA の一覧にこのレースの PDF が無い
  notListed,

  /// 取得・読み取りに失敗した
  failed,

  /// 対象外のレース（障害・地方・結果なし・距離が読めない）
  notTarget,
}

/// 取り込みの結果。
class JraLapFetchOutcome {
  final JraLapFetchResult result;

  /// 保存した頭数（区間がすべて読めた馬）
  final int savedCount;

  /// そのうち答え合わせに通った頭数
  final int okCount;

  /// 完走した頭数
  final int finisherCount;

  const JraLapFetchOutcome(this.result, {this.savedCount = 0, this.okCount = 0, this.finisherCount = 0});
}

/// JRA 公式の各馬ラップ（PDF）の取得。
/// 「PDF を探す」「PDF を取る」「ページの写真を取り出す」（Step2）と、読み取り・答え合わせ・保存（Step3 の [fetchAndSave]）。
class JraLapService {
  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
  };

  /// 一覧ページ（race_id の年）から、このレースの PDF の URL を探す。
  Future<JraLapPdfLookup> findPdfUrl(String raceId) async {
    if (!RegExp(r'^\d{12}$').hasMatch(raceId)) {
      return const JraLapPdfLookup(JraLapPdfLookupState.notListed);
    }
    final pageUrl = generateJraLapTimeIndexUrl(raceId.substring(0, 4));
    try {
      final response = await http
          .get(Uri.parse(pageUrl), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 404 || response.statusCode == 403) {
        // その年のページがまだ無い（JRA は無いページに 403 を返すことがある。2027.html で確認）
        debugPrint('JraLapService: 一覧ページ HTTP ${response.statusCode}。その年のページが無いとみなす ($raceId)');
        return const JraLapPdfLookup(JraLapPdfLookupState.notListed);
      }
      if (response.statusCode != 200) {
        debugPrint('JraLapService: 一覧ページ HTTP ${response.statusCode} ($raceId)');
        return const JraLapPdfLookup(JraLapPdfLookupState.failed);
      }
      final html = await _decodeShiftJis(response.bodyBytes);
      final urls = JraLapIndexParser.parse(html, pageUrl: pageUrl);
      final url = urls[raceId];
      if (url == null) return const JraLapPdfLookup(JraLapPdfLookupState.notListed);
      return JraLapPdfLookup(JraLapPdfLookupState.found, url);
    } catch (e) {
      debugPrint('JraLapService: 一覧ページの取得に失敗 ($raceId): $e');
      return const JraLapPdfLookup(JraLapPdfLookupState.failed);
    }
  }

  /// PDF を取得する。取れなければ null。
  Future<Uint8List?> downloadPdf(String pdfUrl) async {
    try {
      final response = await http
          .get(Uri.parse(pdfUrl), headers: _headers)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        debugPrint('JraLapService: PDF HTTP ${response.statusCode} ($pdfUrl)');
        return null;
      }
      return response.bodyBytes;
    } catch (e) {
      debugPrint('JraLapService: PDF の取得に失敗 ($pdfUrl): $e');
      return null;
    }
  }

  /// PDF を取得して、ページの順に写真（JPEG）を返す。取れなければ空。
  Future<List<Uint8List>> fetchPageJpegs(String pdfUrl) async {
    final pdf = await downloadPdf(pdfUrl);
    if (pdf == null) return const [];
    final jpegs = PdfJpegExtractor.extractPageJpegs(pdf);
    if (jpegs.isEmpty) debugPrint('JraLapService: PDF から写真を取り出せなかった ($pdfUrl)');
    return jpegs;
  }

  // [追加] 各馬ラップ（JRA公式PDF） Step3: PDF を探して取り、写真を OCR で読み、答え合わせをして保存する (v.2026.12.2+26120203)
  /// レース結果 [result] の各馬ラップを JRA の PDF から取り込む。
  /// 前に保存して全頭が答え合わせに通っているときは、[force] が false なら取りに行かない。
  Future<JraLapFetchOutcome> fetchAndSave(RaceResult result, {bool force = false}) async {
    final raceId = result.raceId;
    final repo = HorseRaceLapRepository();
    final finishers = JraLapResultMatcher.finishersOf(result);
    final distance = JraLapResultMatcher.distanceOf(result.raceInfo);
    final venueNo = RegExp(r'^\d{12}$').hasMatch(raceId) ? int.parse(raceId.substring(4, 6)) : 0;
    if (venueNo < 1 || venueNo > 10 || result.raceInfo.trim().startsWith('障') ||
        finishers.isEmpty || distance == null) {
      return const JraLapFetchOutcome(JraLapFetchResult.notTarget);
    }

    final status = await repo.getFetchStatus(raceId);
    if (!force && status?.state == JraLapFetchState.done) {
      final saved = await repo.getForRace(raceId);
      // [修正] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 最高速度が空の馬がいるときも取り直す（前の版で上がり4F が 50 秒以上の馬の速度が空になっていたため） (v.2026.12.2+26120205)
      if (saved.isNotEmpty &&
          saved.every((l) => l.checkOk && l.firstMaxSpeed != null && l.lastMaxSpeed != null)) {
        return JraLapFetchOutcome(JraLapFetchResult.alreadySaved,
            savedCount: saved.length, okCount: saved.length, finisherCount: finishers.length);
      }
    }
    final now = DateTime.now().toIso8601String();
    final tries = status?.state == JraLapFetchState.failed ? status!.tries : 0;
    Future<JraLapFetchOutcome> fail(String note) async {
      await repo.saveFetchStatus(JraLapFetchStatus(
          raceId: raceId, state: JraLapFetchState.failed, tries: tries + 1, checkedAt: now, note: note));
      debugPrint('JraLapService: 取り込みに失敗 ($raceId): $note');
      return JraLapFetchOutcome(JraLapFetchResult.failed, finisherCount: finishers.length);
    }

    final lookup = await findPdfUrl(raceId);
    if (lookup.state == JraLapPdfLookupState.notListed) {
      await repo.saveFetchStatus(
          JraLapFetchStatus(raceId: raceId, state: JraLapFetchState.noPdf, checkedAt: now));
      return JraLapFetchOutcome(JraLapFetchResult.notListed, finisherCount: finishers.length);
    }
    if (lookup.state == JraLapPdfLookupState.failed || lookup.pdfUrl == null) {
      return fail('一覧ページを取れなかった');
    }
    final pdfUrl = lookup.pdfUrl!;
    final jpegs = await fetchPageJpegs(pdfUrl);
    if (jpegs.isEmpty) return fail('PDF の写真を取れなかった');

    final distances = HorseRaceLap.distancesFor(distance);
    final expected = finishers.map((f) => f.time).toList();
    final reader = JraLapOcrReader();
    try {
      for (int page = 0; page < jpegs.length; page++) {
        final table = await reader.readTable(jpegs[page],
            workName: '${raceId}_$page',
            lapCount: distances.length,
            rowCount: finishers.length,
            expectedTotals: expected);
        if (table == null) continue;
        final laps = JraLapResultMatcher.buildLaps(
          raceId: raceId,
          tableLaps: table.laps,
          firstSpeeds: table.firstSpeeds,
          lastSpeeds: table.lastSpeeds,
          finishers: finishers,
          distances: distances,
          pdfUrl: pdfUrl,
          fetchedAt: now,
        );
        if (laps.isEmpty) continue;
        await repo.replaceRaceLaps(raceId, laps);
        await HorsePastRaceExtraRepository()
            .upsertMerge(JraLapResultMatcher.pastRaceExtrasOf(laps, result));
        final ok = laps.where((l) => l.checkOk).length;
        debugPrint('JraLapService: 取り込み ($raceId) ${page + 1}ページ目 保存 ${laps.length} 頭・'
            '答え合わせ合格 $ok 頭 / 完走 ${finishers.length} 頭');
        if (ok * 2 >= finishers.length) {
          await repo.saveFetchStatus(JraLapFetchStatus(
              raceId: raceId, state: JraLapFetchState.done, checkedAt: now, note: '合格 $ok/${finishers.length}'));
        } else {
          await repo.saveFetchStatus(JraLapFetchStatus(
              raceId: raceId,
              state: JraLapFetchState.failed,
              tries: tries + 1,
              checkedAt: now,
              note: '合格 $ok/${finishers.length}'));
        }
        return JraLapFetchOutcome(JraLapFetchResult.saved,
            savedCount: laps.length, okCount: ok, finisherCount: finishers.length);
      }
      return await fail('表を読み取れなかった');
    } catch (e) {
      return await fail('読み取りでエラー: $e');
    } finally {
      await reader.close();
    }
  }

  /// 一覧ページ（Shift_JIS）を文字にする。変換できないときは latin1 で読む
  /// （そのときはリンクの文字の競馬場が読めないので、ファイル名のローマ字で場を決める）。
  static Future<String> _decodeShiftJis(Uint8List bytes) async {
    try {
      return await CharsetConverter.decode('Shift_JIS', bytes);
    } catch (e) {
      debugPrint('JraLapService: Shift_JIS の変換に失敗: $e');
      return latin1.decode(bytes, allowInvalid: true);
    }
  }
}
