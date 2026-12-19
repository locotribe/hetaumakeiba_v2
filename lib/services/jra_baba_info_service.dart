// lib/services/jra_baba_info_service.dart

// [追加] JRA発表の取り込みと表示 Step1: JRA 馬場情報ページ（index.html〜index4.html と _data_moist.html）を取り、馬場状態・天候の発表、週間情報、作業メモ、芝丈・使用コース・芝の様子、測定ごとの公式の馬場状態を、端末内（shared_preferences の1キー）に保存・読み出しする。DB・CSV・クラウド同期には触れない。通信や保存に失敗しても例外を出さない (v.2026.12.19+26121901)

import 'dart:convert';

import 'package:charset_converter/charset_converter.dart';
import 'package:flutter/foundation.dart'; // debugPrint用
import 'package:hetaumakeiba_v2/logic/jra_baba_info_parser.dart';
// [追加] JRA発表の取り込みと表示 Step6: 当日の発表（JSON）の読み取りと、開催日の情報への足し込み (v.2026.12.19+26121906)
import 'package:hetaumakeiba_v2/logic/jra_same_day_parser.dart';
import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// 取得したページ1枚分の読み取り結果（開催日の情報と、含水率のデータファイルのブロックID）。
class _ParsedIndexPage {
  final JraBabaMeeting meeting;
  final String? blockId;

  _ParsedIndexPage(this.meeting, this.blockId);
}

class JraBabaInfoService {
  static const String _prefsKey = 'jra_baba_info_v1';
  static const Duration _minInterval = Duration(minutes: 10);
  static const Duration _requestTimeout = Duration(seconds: 10);
  static const String _baseUrl = 'https://www.jra.go.jp/keiba/baba/';
  // [追加] JRA発表の取り込みと表示 Step6: 当日の発表のデータ。ページの文字には前日の発表しか無く、当日の発表はページを開いたあとに JavaScript がここから取って書き込んでいる (v.2026.12.19+26121906)
  static const String _sameDayUrl = 'https://www.jra.go.jp/JRADB/accessJ.html';
  static const String _sameDayCname = 'pw01iwtS3/CD';
  static const List<String> _indexPages = [
    'index.html',
    'index2.html',
    'index3.html',
    'index4.html',
  ];
  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/110.0.0.0 Safari/537.36',
  };

  /// 保存してある中身を全部読む。無い・壊れているときは空の中身。
  static Future<JraBabaStoreData> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const JraBabaStoreData();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const JraBabaStoreData();
      return JraBabaStoreData.fromJson(Map<String, dynamic>.from(decoded));
    } catch (e) {
      debugPrint('JraBabaInfoService.loadAll Error: $e');
      return const JraBabaStoreData();
    }
  }

  static Future<void> _save(JraBabaStoreData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(data.toJson()));
  }

  /// 競馬場コードと開催日（YYYY-MM-DD）の情報。無ければ null。
  static Future<JraBabaMeeting?> loadMeeting(String venueCode, String raceDate) async {
    final data = await loadAll();
    return data.meetings[JraBabaStoreData.meetingKey(venueCode, raceDate)];
  }

  /// その競馬場でいちばん新しい開催日の情報。無ければ null。
  static Future<JraBabaMeeting?> loadLatestMeeting(String venueCode) async {
    final data = await loadAll();
    JraBabaMeeting? latest;
    for (final meeting in data.meetings.values) {
      if (meeting.venueCode != venueCode) continue;
      if (latest == null || meeting.raceDate.compareTo(latest.raceDate) > 0) {
        latest = meeting;
      }
    }
    return latest;
  }

  /// その競馬場の、測定日（YYYY-MM-DD）→ 公式の馬場状態。
  static Future<Map<String, JraMeasurementState>> loadStates(String venueCode) async {
    final data = await loadAll();
    return {
      for (final state in data.states.values)
        if (state.venueCode == venueCode) state.date: state,
    };
  }

  static Future<String?> _fetch(String url) async {
    try {
      final resp = await http.get(Uri.parse(url), headers: _headers).timeout(_requestTimeout);
      if (resp.statusCode != 200) return null;
      return await CharsetConverter.decode('Shift_JIS', resp.bodyBytes);
    } catch (e) {
      debugPrint('JraBabaInfoService._fetch Error ($url): $e');
      return null;
    }
  }

  // [追加] JRA発表の取り込みと表示 Step6: 当日の発表のデータ（JSON の文字）を取る。取れなかったときは null (v.2026.12.19+26121906)
  static Future<String?> _postSameDay() async {
    try {
      final resp = await http
          .post(Uri.parse(_sameDayUrl), headers: _headers, body: {'CNAME': _sameDayCname})
          .timeout(_requestTimeout);
      if (resp.statusCode != 200) return null;
      return await CharsetConverter.decode('Shift_JIS', resp.bodyBytes);
    } catch (e) {
      debugPrint('JraBabaInfoService._postSameDay Error: $e');
      return null;
    }
  }

  /// JRA のページを取り、読めた分を保存する。前回の取得から10分未満なら何もしない（[force] なら取る）。
  /// 1つでも開催日の情報が読めて保存できたら true。取れなかった・失敗したときは false（前回の保存は消さない）。
  static Future<bool> refresh({bool force = false}) async {
    try {
      final now = DateTime.now();
      var data = await loadAll();
      final last = data.lastFetchedAt;
      if (!force && last != null && now.difference(last) < _minInterval) return false;

      final parsedPages = <_ParsedIndexPage>[];
      for (final page in _indexPages) {
        final body = await _fetch('$_baseUrl$page');
        if (body == null) continue;
        final meeting = parseJraBabaIndex(body, fetchedAt: now);
        if (meeting == null) continue;
        parsedPages.add(_ParsedIndexPage(meeting, parseJraBabaBlockId(body)));
      }
      if (parsedPages.isEmpty) return false;
      // [追加] JRA発表の取り込みと表示 Step6: 当日の発表を取り、各ページの開催日の発表に足す（前日の発表も残す。足す発表の取得時刻は1ミリ秒あとにして、発表の並びで必ず最後になるようにする） (v.2026.12.19+26121906)
      final sameDayJson = await _postSameDay();
      final sameDayAt = now.add(const Duration(milliseconds: 1));
      for (final page in parsedPages) {
        data = data.withMeeting(addJraSameDaySnapshot(
          page.meeting,
          sameDayJson,
          blockId: page.blockId,
          fetchedAt: sameDayAt,
        ));
      }

      final moistBody = await _fetch('$_baseUrl' '_data_moist.html?_=${now.millisecondsSinceEpoch}');
      if (moistBody != null) {
        for (final page in parsedPages) {
          final blockId = page.blockId;
          final meetingDate = DateTime.tryParse(page.meeting.raceDate);
          if (blockId == null || meetingDate == null) continue;
          data = data.withStates(parseJraMoistStates(
            moistBody,
            blockId: blockId,
            venueCode: page.meeting.venueCode,
            meetingDate: meetingDate,
          ));
        }
      }

      data = data.withLastFetchedAt(now).pruned(now);
      await _save(data);
      return true;
    } catch (e) {
      debugPrint('JraBabaInfoService.refresh Error: $e');
      return false;
    }
  }
}
