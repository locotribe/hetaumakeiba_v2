// lib/services/race_result_first_scraper_service.dart

import 'dart:async';
import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:hetaumakeiba_v2/models/race_result_model.dart';
import 'package:hetaumakeiba_v2/logic/combination_calculator.dart';
import 'package:hetaumakeiba_v2/db/repositories/race_repository.dart';

/// netkeiba.comの当日のレース結果ページ（JavaScript動的生成）を
/// InAppWebViewを使用してスクレイピングすることに特化したサービスクラスです。
class RaceResultFirstScraperService {
  final RaceRepository _raceRepository = RaceRepository();

  static const String _scrapeJs = r'''
(function(){
  function textOrEmpty(el){ return el ? el.innerText.trim() : ''; }
  var res = {};
  res.raceName = textOrEmpty(document.querySelector('.RaceName'));
  res.raceData01 = textOrEmpty(document.querySelector('.RaceData01'));
  res.raceData02 = textOrEmpty(document.querySelector('.RaceData02'));

  res.horses = [];
  var rows = document.querySelectorAll('#All_Result_Table tbody tr');
  rows.forEach(function(tr){
    if(!tr) return;
    var tds = tr.querySelectorAll('td');
    if(tds.length < 15) return;
    var horse = {};
    horse.rank = textOrEmpty(tds[0]);
    horse.waku = textOrEmpty(tds[1]);
    horse.number = textOrEmpty(tds[2]);
    horse.name = textOrEmpty(tds[3]?.querySelector('.Horse_Name a')) || textOrEmpty(tds[3]);
    horse.horse_id = tds[3]?.querySelector('.Horse_Name a')?.href.split('/horse/')[1] || '';
    horse.sex_age = textOrEmpty(tds[4]);
    horse.kilo = textOrEmpty(tds[5]);
    
    const jockeyAnchor = tds[6]?.querySelector('a');
    horse.jockey = textOrEmpty(jockeyAnchor);
    const jockeyHref = jockeyAnchor ? jockeyAnchor.href : '';
    const jockeyMatch = jockeyHref.match(/\/jockey\/result\/recent\/(\d{5})\//);
    horse.jockey_id = jockeyMatch ? jockeyMatch[1] : '';

    horse.time = textOrEmpty(tds[7]);
    horse.margin = textOrEmpty(tds[8]);
    horse.popularity = textOrEmpty(tds[9]);
    horse.odds = textOrEmpty(tds[10]);
    horse.last3f = textOrEmpty(tds[11]);
    horse.corner = textOrEmpty(tds[12]);
    horse.trainer = textOrEmpty(tds[13]);
    horse.weight = textOrEmpty(tds[14]);
    res.horses.push(horse);
  });

  res.payouts = [];
  var payoutTables = document.querySelectorAll('.Payout_Detail_Table');
  payoutTables.forEach(function(tbl){
    var tb = {};
    tb.rows = [];
    var trs = tbl.querySelectorAll('tbody tr');
    trs.forEach(function(r){
      var row = {};
      var th = r.querySelector('th');
      var kind = th ? th.innerText.trim() : '';
      row.kind = kind;

      var resultTd = r.querySelector('td.Result');
      var resultItems = [];
      if(resultTd) {
          var divs = resultTd.querySelectorAll('div');
          if (divs.length > 0 && divs[0].innerText.trim()) {
              divs.forEach(function(d) { var v = d.innerText.trim(); if(v) resultItems.push(v); });
          } else {
              var uls = resultTd.querySelectorAll('ul');
              if (uls.length > 0) {
                  uls.forEach(function(ul) {
                      var combo = [];
                      ul.querySelectorAll('li span').forEach(function(span) {
                          var v = span.innerText.trim(); if(v) combo.push(v);
                      });
                      if (combo.length > 0) {
                          var separator = (kind === '馬単' || kind === '3連単') ? '→' : ' - ';
                          resultItems.push(combo.join(separator));
                      }
                  });
              } else {
                  var simpleText = resultTd.innerText.trim();
                  if(simpleText) resultItems.push(simpleText.replace(/\s*→\s*/g, '→'));
              }
          }
      }
      row.result = resultItems;

      var payoutTd = r.querySelector('td.Payout');
      row.payout = payoutTd ? payoutTd.innerHTML.split('<br>').map(s => s.replace(/<[^>]*>/g, '').trim()) : [];

      var ninkiTd = r.querySelector('td.Ninki');
      row.popularities = ninkiTd ? Array.from(ninkiTd.querySelectorAll('span')).map(function(s){ return s.innerText.trim(); }) : [];
      tb.rows.push(row);
    });
    res.payouts.push(tb);
  });
  res.corners = [];
  var cornerRows = document.querySelectorAll('.Corner_Num tbody tr');
  cornerRows.forEach(function(r){
    var th = r.querySelector('th');
    var td = r.querySelector('td');
    if(th && td){
      res.corners.push({corner: th.innerText.trim(), order: td.innerText.trim()});
    }
  });
  // [追加] ゴール板の表示の完成 Step1: ラップの表（累計の行と区間の行）の文字を集める (v.2026.12.1+26120101)
  res.haron = [];
  var haronRows = document.querySelectorAll('.Race_HaronTime tr.HaronTime');
  haronRows.forEach(function(r){
    var cells = [];
    r.querySelectorAll('td').forEach(function(td){ cells.push(td.innerText.trim()); });
    res.haron.push(cells);
  });
  return JSON.stringify(res);
})();
''';

  /// URLからレースIDを抽出するヘルパー関数
  static String? getRaceIdFromUrl(String url) {
    return Uri.parse(url).queryParameters['race_id'];
  }

  /// netkeiba.comの当日のレース結果ページをスクレイピングし、RaceResultオブジェクトを返す
  static Future<RaceResult> scrapeRaceDetails(String url) async {
    final completer = Completer<RaceResult>();
    final raceId = getRaceIdFromUrl(url);
    if (raceId == null) {
      throw Exception('無効なURLです: レースIDが取得できませんでした。');
    }

    HeadlessInAppWebView? headlessWebView;

    final timer = Timer(const Duration(seconds: 30), () {
      if (!completer.isCompleted) {
        completer.completeError(Exception("Scraping timed out for $raceId"));
        headlessWebView?.dispose();
      }
    });

    final service = RaceResultFirstScraperService(); // インスタンス作成

    headlessWebView = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: InAppWebViewSettings(
        userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/5.37.36 (KHTML, like Gecko) Chrome/116.0.0.0 Safari/5.37.36",
        javaScriptEnabled: true,
      ),
      onLoadStop: (controller, uri) async {
        if (completer.isCompleted) return;
        try {
          final result = await controller.evaluateJavascript(source: _scrapeJs);
          if (result != null) {
            final data = _parseScrapedData(result, raceId);

            // インスタンス変数の _raceRepository を使用して保存
            await service._raceRepository.insertOrUpdateRaceResult(data);

            completer.complete(data);
          } else {
            completer.completeError(Exception("Failed to get data from JavaScript for $raceId"));
          }
        } catch (e) {
          if (!completer.isCompleted) {
            completer.completeError(e);
          }
        }
      },
      onReceivedError: (controller, request, error) {
        // メインフレーム（ページ本体）のエラーのみを致命的エラーとして扱う
        if (request.isForMainFrame ?? true) {
          if (!completer.isCompleted) {
            completer.completeError(
                Exception("Failed to load page: ${error.description}"));
          }
        }
      },
    );

    try {
      await headlessWebView.run();
      return await completer.future;
    } finally {
      timer.cancel();
      await headlessWebView.dispose();
    }
  }

  /// スクレイピングで取得したJSONデータをRaceResultモデルに変換する
  static RaceResult _parseScrapedData(dynamic result, String raceId) {
    final Map<String, dynamic> data = jsonDecode(result);

    final raceData01 = data['raceData01'] as String? ?? '';
    final raceData02 = data['raceData02'] as String? ?? '';
    final dateMatch = RegExp(r'(\d{4}年\d{1,2}月\d{1,2}日)').firstMatch(raceData01);

    return RaceResult(
      raceId: raceId,
      raceTitle: data['raceName'] ?? '',
      raceInfo: raceData01.replaceAll(RegExp(r'\s+'), ' '),
      raceDate: dateMatch?.group(1) ?? '',
      raceGrade: raceData02.replaceAll(RegExp(r'\s+'), ' '),
      horseResults: _parseHorseResults(data['horses'] as List<dynamic>? ?? []),
      refunds: _parseRefunds(data['payouts'] as List<dynamic>? ?? []),
      cornerPassages: _parseCornerPassages(data['corners'] as List<dynamic>? ?? []),
      // [修正] ゴール板の表示の完成 Step1: 当日ページのラップの表からも取る（以前は「当日ページからはラップタイムは取得しない」で空にしていた） (v.2026.12.1+26120101)
      lapTimes: _parseHaronTimes(data['haron'] as List<dynamic>? ?? []),
    );
  }

  /// 競走馬の結果リストを解析する
  static List<HorseResult> _parseHorseResults(List<dynamic> horsesData) {
    return horsesData.map((horse) {
      final trainerText = horse['trainer'] ?? '';
      String trainerAffiliation = '';
      String trainerName = trainerText;

      if (trainerText.startsWith('美浦')) {
        trainerAffiliation = '美浦';
        trainerName = trainerText.substring(2);
      } else if (trainerText.startsWith('栗東')) {
        trainerAffiliation = '栗東';
        trainerName = trainerText.substring(2);
      }

      return HorseResult(
        rank: horse['rank'] ?? '',
        frameNumber: horse['waku'] ?? '',
        horseNumber: horse['number'] ?? '',
        horseName: horse['name'] ?? '',
        horseId: horse['horse_id'] ?? '',
        sexAndAge: horse['sex_age'] ?? '',
        weightCarried: horse['kilo'] ?? '',
        jockeyName: horse['jockey'] ?? '',
        jockeyId: horse['jockey_id'] ?? '',
        time: horse['time'] ?? '',
        margin: horse['margin'] ?? '',
        cornerRanking: horse['corner'] ?? '',
        agari: horse['last3f'] ?? '',
        odds: horse['odds'] ?? '',
        popularity: horse['popularity'] ?? '',
        horseWeight: horse['weight'] ?? '',
        trainerName: trainerName,
        trainerAffiliation: trainerAffiliation,
        ownerName: '', // 当日ページからは取得不可
        prizeMoney: '', // 当日ページからは取得不可
      );
    }).toList();
  }

  /// 払戻金情報を解析する
  static List<Refund> _parseRefunds(List<dynamic> payoutsData) {
    final List<Refund> refundList = [];
    for (final table in payoutsData) {
      final rows = table['rows'] as List<dynamic>? ?? [];
      for (final rowData in rows) {
        final row = rowData as Map<String, dynamic>;
        String ticketTypeName = row['kind'] ?? '';
        if (ticketTypeName == '三連複') ticketTypeName = '3連複';
        if (ticketTypeName == '三連単') ticketTypeName = '3連単';

        final ticketTypeId = bettingDict.entries
            .firstWhere((e) => e.value == ticketTypeName, orElse: () => const MapEntry('', ''))
            .key;

        if (ticketTypeId.isEmpty) continue;

        final combinations = row['result'] as List<dynamic>? ?? [];

        final amounts = (row['payout'] as List<dynamic>? ?? [])
            .map((s) => s.toString().replaceAll(RegExp(r'[円,]'), '').trim())
            .toList();

        final popularities = (row['popularities'] as List<dynamic>? ?? [])
            .map((p) => p.toString().replaceAll('人気', '').trim())
            .toList();

        final payouts = <Payout>[];

        for (int i = 0; i < combinations.length; i++) {
          final combinationStr = combinations[i] as String;
          final combinationNumbers = RegExp(r'\d+')
              .allMatches(combinationStr)
              .map((m) => int.parse(m.group(0)!))
              .toList();

          if (['馬連', 'ワイド', '3連複', '枠連'].contains(ticketTypeName)) {
            combinationNumbers.sort();
          }

          payouts.add(Payout(
            combination: combinationStr,
            amount: i < amounts.length ? amounts[i] : '',
            popularity: i < popularities.length ? popularities[i] : '',
            combinationNumbers: combinationNumbers,
          ));
        }
        refundList.add(Refund(ticketTypeId: ticketTypeId, payouts: payouts));
      }
    }
    return refundList;
  }

  // [追加] ゴール板の表示の完成 Step1: 当日ページのラップの表を、db.netkeiba と同じ書式（「ラップ: 12.5 - 11.1 - …」「ペース: 12.5 - 23.6 - … (35.2-35.9)」）にする (v.2026.12.1+26120101)
  /// 当日ページのラップの表（行ごとのセルの文字）から、区間ラップの行を見つけて
  /// db.netkeiba と同じ書式の「ラップ:」「ペース:」の2行にする。
  /// 区間ラップの行が見つからなければ空のリストを返す。
  static List<String> _parseHaronTimes(List<dynamic> rowsData) {
    for (final rowData in rowsData.reversed) {
      final cells = (rowData as List<dynamic>? ?? const [])
          .map((c) => c.toString().trim())
          .where((c) => c.isNotEmpty)
          .toList();
      if (cells.length < 2) continue;
      final tenths = <int>[];
      for (final c in cells) {
        final v = double.tryParse(c);
        if (v == null || v <= 0 || v >= 20) {
          tenths.clear();
          break;
        }
        tenths.add((v * 10).round());
      }
      if (tenths.length != cells.length) continue;

      String fmt(int t) => (t / 10).toStringAsFixed(1);
      final lapText = tenths.map(fmt).join(' - ');
      var sum = 0;
      final cumulative = <String>[];
      for (final t in tenths) {
        sum += t;
        cumulative.add(fmt(sum));
      }
      var paceText = 'ペース: ${cumulative.join(' - ')}';
      if (tenths.length >= 3) {
        final first3 = tenths[0] + tenths[1] + tenths[2];
        final n = tenths.length;
        final last3 = tenths[n - 3] + tenths[n - 2] + tenths[n - 1];
        paceText += ' (${fmt(first3)}-${fmt(last3)})';
      }
      return ['ラップ: $lapText', paceText];
    }
    return [];
  }

  /// コーナー通過順位を解析する
  static List<String> _parseCornerPassages(List<dynamic> cornersData) {
    return cornersData.map((corner) {
      return '${corner['corner']}: ${corner['order']}';
    }).toList();
  }
}