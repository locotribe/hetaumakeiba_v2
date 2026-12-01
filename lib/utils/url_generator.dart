// lib/utils/url_generator.dart

import 'package:charset_converter/charset_converter.dart';

String generateNetkeibaUrl({
  required String year,
  required String racecourseCode,
  required String round,
  required String day,
  required String race,
}) {
  final suffix = [year, racecourseCode, round, day, race]
      .map((e) => e.toString().padLeft(2, '0'))
      .join();
  return 'https://db.netkeiba.com/race/20$suffix';
}

/// レース結果詳細ページ（DB）のURLを生成します。
String generateRaceResultUrl(String raceId) {
  return 'https://db.netkeiba.com/race/$raceId';
}

/// 競走馬の戦績ページURLを生成します（レース結果一覧用）。
String generateNetkeibaHorseUrl({
  required String horseId,
}) {
  return 'https://db.netkeiba.com/horse/result/$horseId';
}

/// 競走馬のプロフィール（トップ）ページURLを生成します。
String generateNetkeibaHorseProfileUrl({
  required String horseId,
}) {
  return 'https://db.netkeiba.com/horse/$horseId/';
}

/// 競走馬の血統ページURLを生成します。
String generateNetkeibaHorsePedigreeUrl({
  required String horseId,
}) {
  return 'https://db.netkeiba.com/horse/ped/$horseId/';
}

/// netkeibaのレース名検索ページのURLを生成します。
Future<String> generateNetkeibaRaceSearchUrl({
  required String raceName,
}) async {
  // [修正] netkeibaのUTF-8化に合わせ、検索語のエンコードをEUC-JPからUTF-8へ変更 (v.2026.11.17+26111701)
  final utf8Bytes = await CharsetConverter.encode("UTF-8", raceName);
  final encodedWord = utf8Bytes.map((byte) => '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}').join('');
  return 'https://db.netkeiba.com/race/list.html?word=$encodedWord&match=p';
}

String generateRaceListUrl(DateTime date) {
  final year = date.year.toString();
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  final yyyymmdd = '$year$month$day';
  return 'https://race.netkeiba.com/top/race_list.html?kaisai_date=$yyyymmdd';
}

String generateShutubaUrl({required String raceId, String type = 'shutuba'}) {
  return 'https://race.netkeiba.com/race/$type.html?race_id=$raceId';
}

/// 競馬新聞ページのURLを生成します（ブリンカー/外/地の取得用）。
String generateNewspaperUrl({required String raceId}) {
  return 'https://race.netkeiba.com/race/newspaper.html?race_id=$raceId&rf=shutuba_submenu';
}

const Map<String, String> jraToPakaraPlaceMap = {
  '05': '0', // 東京
  '06': '1', // 中山
  '08': '2', // 京都
  '09': '3', // 阪神
  '04': '4', // 新潟
  '02': '5', // 函館
  '03': '6', // 福島
  '07': '7', // 中京
  '10': '8', // 小倉
  '01': '9', // 札幌
};

Map<String, String> generatePakaraApiParams({
  required String raceId,
  required String raceDate,
  required List<String> horseIds,
}) {
  final jraPlaceCode = raceId.substring(4, 6);
  final round = int.parse(raceId.substring(10, 12)).toString();
  final sitePlaceCode = jraToPakaraPlaceMap[jraPlaceCode] ?? '0';

  final Map<String, String> params = {
    "date": raceDate,
    "place": sitePlaceCode,
    "round": round,
  };

  for (int i = 0; i < horseIds.length; i++) {
    params["name$i"] = horseIds[i];
  }

  return params;
}

String getPakaraHanroApiUrl() {
  return 'https://pakara-keiba.com/ajax/race/get_cyoukyou.php';
}

String getPakaraWoodApiUrl() {
  return 'https://pakara-keiba.com/ajax/race/get_cyoukyou_wc.php';
}

// [修正] 取得先のホストを指定できるようにした（通常は api.open-meteo.com、予備は previous-runs-api.open-meteo.com） (v.2026.11.17+26111703)
String generateOpenMeteoUrl({
  required double latitude,
  required double longitude,
  String host = 'api.open-meteo.com',
}) {
  return 'https://$host/v1/forecast?'
      'latitude=$latitude&'
      'longitude=$longitude&'
      'current=temperature_2m,relative_humidity_2m,precipitation,wind_speed_10m,wind_direction_10m,weather_code&'
      'hourly=temperature_2m,relative_humidity_2m,precipitation_probability,precipitation,wind_speed_10m,wind_direction_10m,weather_code,apparent_temperature,shortwave_radiation,et0_fao_evapotranspiration,wind_gusts_10m,visibility,soil_moisture_0_to_1cm&'
      'daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,et0_fao_evapotranspiration&'
      'past_days=7&'
      'timezone=Asia%2FTokyo';
}

/// netkeibaのオッズ一覧ページのURLを生成します。
/// [raceId] 202606030311 などの12桁のレースID
/// [oddsType] 取得したい券種のタイプ。
///   - 'b1': 単勝・複勝
///   - 'b4': 馬連
///   - 'b5': ワイド
///   - 'b6': 馬単
String generateOddsUrl({
  required String raceId,
  required String oddsType,
}) {
  // housiki=c0 と rf=shutuba_submenu は現状の仕様に合わせて固定で付与
  return 'https://race.netkeiba.com/odds/index.html?type=$oddsType&race_id=$raceId&housiki=c0&rf=shutuba_submenu';
}

const Map<String, String> _pastRaceSearchJyoCodeMap = {
  '札幌': '01',
  '函館': '02',
  '福島': '03',
  '新潟': '04',
  '東京': '05',
  '中山': '06',
  '中京': '07',
  '京都': '08',
  '阪神': '09',
  '小倉': '10',
};

const Map<String, String> _pastRaceSearchTrackCodeMap = {
  '芝': '1',
  'ダート': '2',
  '障害': '3',
};

/// [追加] "芝"/"ダ"/"障"などの表記ゆれを検索用の正式表記に正規化します (v.2026.9.9+26090903)
String normalizeTrackTypeLabel(String? raw) {
  switch (raw) {
    case '芝':
      return '芝';
    case 'ダ':
    case 'ダート':
      return 'ダート';
    case '障':
    case '障害':
      return '障害';
    default:
      return '';
  }
}

/// [追加] スペース区切りの検索クエリを解析し、レース名/開催場/馬場/距離の
/// AND詳細検索URLを生成します。既存の [generateNetkeibaRaceSearchUrl] はレース名検索専用として維持し、
/// この関数はそれとは別の新規エンドポイントとして追加しています (v.2026.9.9+26090902)
Future<String> generateNetkeibaRaceSearchUrlFromQuery({
  required String query,
}) async {
  final tokens = query.split(RegExp(r'[\s　]+')).where((t) => t.isNotEmpty);

  final List<String> trackCodes = [];
  final List<String> jyoCodes = [];
  final List<String> kyoriValues = [];
  final List<String> raceNameTokens = [];

  for (final token in tokens) {
    if (RegExp(r'^\d{4}$').hasMatch(token)) {
      kyoriValues.add(token);
      continue;
    }

    final normalizedTrack = normalizeTrackTypeLabel(token);
    if (normalizedTrack.isNotEmpty && _pastRaceSearchTrackCodeMap.containsKey(normalizedTrack)) {
      trackCodes.add(_pastRaceSearchTrackCodeMap[normalizedTrack]!);
      continue;
    }

    final jyoKey = token.endsWith('競馬場')
        ? token.substring(0, token.length - '競馬場'.length)
        : token;
    if (_pastRaceSearchJyoCodeMap.containsKey(jyoKey)) {
      jyoCodes.add(_pastRaceSearchJyoCodeMap[jyoKey]!);
      continue;
    }

    raceNameTokens.add(token);
  }

  final String raceNameQuery = raceNameTokens.join(' ');
  final String encodedWord;
  if (raceNameQuery.isEmpty) {
    encodedWord = '';
  } else {
    // [修正] netkeibaのUTF-8化に合わせ、検索語のエンコードをEUC-JPからUTF-8へ変更 (v.2026.11.17+26111701)
    final utf8Bytes = await CharsetConverter.encode("UTF-8", raceNameQuery);
    encodedWord = utf8Bytes.map((byte) => '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}').join('');
  }

  final buffer = StringBuffer('https://db.netkeiba.com/race/list.html?word=$encodedWord&match=p');

  for (final code in trackCodes) {
    buffer.write('&track%5B%5D=$code');
  }
  for (final code in jyoCodes) {
    buffer.write('&jyo%5B%5D=$code');
  }
  for (final value in kyoriValues) {
    buffer.write('&kyori%5B%5D=$value');
  }

  buffer.write('&sort=date-desc&limit=20');

  return buffer.toString();
}
// [追加] ゴール板の表示の完成 Step1: JRA 公式のレース結果ページ（JRADB）のアドレス (v.2026.12.1+26120101)
/// JRA 公式のレース結果ページの CNAME の最後の2桁（16進）を出すための、文字ごとの重み（`/` の前の29文字）。
/// 2023〜2026年・全10場の JRA のアドレス434個から求めた。
const List<int> _jraRaceResultCnameWeights = [
  0, 0, 0, 0, 0, 0, 0, 0, 0, 41, 74, 0, 0, 0, 7, 0, 49, 16, 115, 82, 181, 0, 0, 0, 0, 24, 123, 90, 189,
];
const int _jraRaceResultCnameBase = 55;

/// JRA 公式のレース結果ページの CNAME（例: pw01sde1008202604010820261003/AF）を生成します。
/// [raceId] netkeiba の12桁のレースID（年4・場2・回2・日2・R2）、[date] 開催日。
/// 形は `pw01sde10{場2}{年4}{回2}{日2}{R2}{開催年月日8}/{チェック2桁}`。
/// 中央の race_id（場 01〜10）でないときは null を返します。
String? generateJraRaceResultCname({
  required String raceId,
  required DateTime date,
}) {
  if (!RegExp(r'^\d{12}$').hasMatch(raceId)) return null;
  final year = raceId.substring(0, 4);
  final venue = raceId.substring(4, 6);
  final kai = raceId.substring(6, 8);
  final day = raceId.substring(8, 10);
  final race = raceId.substring(10, 12);
  final venueNo = int.parse(venue);
  if (venueNo < 1 || venueNo > 10) return null;
  final ymd = '${date.year.toString().padLeft(4, '0')}'
      '${date.month.toString().padLeft(2, '0')}'
      '${date.day.toString().padLeft(2, '0')}';
  final body = 'pw01sde10$venue$year$kai$day$race$ymd';
  if (body.length != _jraRaceResultCnameWeights.length) return null;
  var sum = _jraRaceResultCnameBase;
  for (int i = 0; i < body.length; i++) {
    sum += _jraRaceResultCnameWeights[i] * body.codeUnitAt(i);
  }
  final check = (sum % 256).toRadixString(16).toUpperCase().padLeft(2, '0');
  return '$body/$check';
}

/// JRA 公式のレース結果ページのURLを生成します。作れないときは null を返します。
String? generateJraRaceResultUrl({
  required String raceId,
  required DateTime date,
}) {
  final cname = generateJraRaceResultCname(raceId: raceId, date: date);
  if (cname == null) return null;
  return 'https://www.jra.go.jp/JRADB/accessS.html?CNAME=$cname';
}

// [追加] 各馬ラップ（JRA公式PDF） Step2: JRA の各馬ラップ（PDF）の一覧ページ（年ごと） (v.2026.12.2+26120202)
/// JRA の各馬ラップ（PDF）の一覧ページのURLを生成します。[year] は4桁の年（例: '2026'）。
/// ページは Shift_JIS。PDF へのリンクは相対（例: `2026/lap_2026-05tokyo08_12.pdf`）。
String generateJraLapTimeIndexUrl(String year) {
  return 'https://www.jra.go.jp/datafile/seiseki/laptime/$year.html';
}
