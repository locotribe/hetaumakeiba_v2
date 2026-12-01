// lib/services/jra_record_checker.dart

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:hetaumakeiba_v2/utils/speed_index_date_parser.dart';
import 'package:hetaumakeiba_v2/utils/url_generator.dart';

// [追加] ゴール板の表示の完成 Step1: JRA 公式のレース結果ページの着差の欄を見て、勝ちタイムがレコードかを調べる (v.2026.12.1+26120101)
/// JRA 公式のレース結果ページ（JRADB）を1回開き、着差の欄に「レコード」があるかだけを調べる。
/// レース詳細タブのゴール板の掲示板に「レコード」を出すためだけに使う（DB には保存しない）。
/// 結果ページのURLは url_generator.dart の generateJraRaceResultUrl で作る。
class JraRecordChecker {
  JraRecordChecker._();

  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
  };

  /// このアプリを開いている間だけ、調べた結果を覚えておく（キー: race_id）。
  static final Map<String, bool> _cache = {};

  /// 結果ページの HTML から、レコードかどうかを読む。
  /// 着差の欄（`td class="margin"`）が1つも無い（パラメータエラーのページ・結果がまだ出ていない）ときは null。
  /// 着差の欄のどれかに `class="record"` があれば true、無ければ false。
  static bool? parseRecord(String html) {
    final margins = RegExp(r'<td class="margin">(.*?)</td>', dotAll: true)
        .allMatches(html)
        .map((m) => m.group(1) ?? '')
        .toList();
    if (margins.isEmpty) return null;
    return margins.any((m) => m.contains('class="record"'));
  }

  /// 勝ちタイムがレコードかを調べる。分からないとき（通信できない・まだ結果が出ていない・URLが作れない）は null。
  /// 分かった結果だけを覚えておき、分からなかったときは次に開いたときにもう一度調べる。
  static Future<bool?> isRecord({required String raceId, required String raceDate}) async {
    final cached = _cache[raceId];
    if (cached != null) return cached;
    final date = parseRaceDateForSpeedIndex(raceDate);
    if (date == null) return null;
    final url = generateJraRaceResultUrl(raceId: raceId, date: date);
    if (url == null) return null;
    try {
      final response = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        debugPrint('JraRecordChecker: HTTP ${response.statusCode} ($raceId)');
        return null;
      }
      // ページは Shift_JIS。調べるのは英数字のタグとクラス名だけなので、latin1 で読めば足りる
      final html = latin1.decode(response.bodyBytes, allowInvalid: true);
      final result = parseRecord(html);
      if (result != null) _cache[raceId] = result;
      return result;
    } catch (e) {
      debugPrint('JraRecordChecker: 取得に失敗 ($raceId): $e');
      return null;
    }
  }
}
