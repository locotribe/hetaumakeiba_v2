// lib/logic/jra_lap/jra_lap_index_parser.dart

// [追加] 各馬ラップ（JRA公式PDF） Step2: JRA の各馬ラップの一覧ページ（年ごと）から、レースID と PDF の URL の対応を読む (v.2026.12.2+26120202)

/// JRA の各馬ラップの一覧ページ（`/datafile/seiseki/laptime/{年}.html`）を読む。
/// 通信はしない（Shift_JIS から変換したあとの HTML の文字列を受け取るだけ）。
class JraLapIndexParser {
  JraLapIndexParser._();

  /// 競馬場の漢字 → 場コード（netkeiba の race_id の 5〜6桁目と同じ）。
  static const Map<String, String> venueCodeByName = {
    '札幌': '01', '函館': '02', '福島': '03', '新潟': '04', '東京': '05',
    '中山': '06', '中京': '07', '京都': '08', '阪神': '09', '小倉': '10',
  };

  /// ファイル名のローマ字 → 場コード。リンクの文字から場が読めないときだけ使う予備。
  /// 2026-12 時点で実物を確かめたのは tokyo だけ。
  static const Map<String, String> venueCodeByRomaji = {
    'sapporo': '01', 'hakodate': '02', 'fukushima': '03', 'niigata': '04', 'tokyo': '05',
    'nakayama': '06', 'chukyo': '07', 'kyoto': '08', 'hanshin': '09', 'kokura': '10',
  };

  static final RegExp _link = RegExp(
      r'''<a\s[^>]*href\s*=\s*["']([^"']*lap_(\d{4})-(\d{2})([a-z]+)(\d{2})_(\d{2})\.pdf)["'][^>]*>(.*?)</a>''',
      caseSensitive: false,
      dotAll: true);

  /// 一覧ページの HTML から、レースID（12桁）→ PDF の URL（絶対）の対応を作る。
  /// [pageUrl] は一覧ページの URL（相対リンクを絶対にするのに使う）。
  /// 場が読めないリンクは入れない。
  static Map<String, String> parse(String html, {required String pageUrl}) {
    final result = <String, String>{};
    final base = Uri.parse(pageUrl);
    for (final m in _link.allMatches(html)) {
      final href = m.group(1)!;
      final year = m.group(2)!;
      final kai = m.group(3)!;
      final romaji = m.group(4)!.toLowerCase();
      final day = m.group(5)!;
      final race = m.group(6)!;
      final linkText = m.group(7)!.replaceAll(RegExp(r'<[^>]*>'), ' ');
      final venue = venueCodeFromText(linkText) ?? venueCodeByRomaji[romaji];
      if (venue == null) continue;
      final raceId = '$year$venue$kai$day$race';
      result[raceId] = base.resolve(href).toString();
    }
    return result;
  }

  /// リンクの文字（例: 「5回 東京8日」）から場コードを読む。読めなければ null。
  static String? venueCodeFromText(String text) {
    for (final entry in venueCodeByName.entries) {
      if (text.contains(entry.key)) return entry.value;
    }
    return null;
  }
}
