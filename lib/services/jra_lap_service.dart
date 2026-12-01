// lib/services/jra_lap_service.dart

// [追加] 各馬ラップ（JRA公式PDF） Step2: JRA の各馬ラップの一覧ページから PDF を探し、PDF を取得してページの写真（JPEG）を取り出す (v.2026.12.2+26120202)

import 'dart:convert';
import 'package:charset_converter/charset_converter.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:hetaumakeiba_v2/logic/jra_lap/jra_lap_index_parser.dart';
import 'package:hetaumakeiba_v2/logic/jra_lap/pdf_jpeg_extractor.dart';
import 'package:hetaumakeiba_v2/utils/url_generator.dart';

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

/// JRA 公式の各馬ラップ（PDF）の取得。
/// Step2 では「PDF を探す」「PDF を取る」「ページの写真を取り出す」まで。読み取り（OCR）と保存は Step3 で足す。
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
