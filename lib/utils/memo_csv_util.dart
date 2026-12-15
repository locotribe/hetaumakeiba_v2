// lib/utils/memo_csv_util.dart

// [追加] CSVメモ入出力改善: 予想メモ/回顧メモCSVのファイル名を組み立てる共通処理 (v.2026.9.24+26092401)

/// ファイル名に使えない文字を取り除く。
/// 禁止文字（\ / : * ? " < > |）と制御文字・改行・タブを削除し、前後空白を除く。
String sanitizeForFileName(String input) {
  final removed = input.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '');
  return removed.trim();
}

/// 予想メモ/回顧メモCSVのファイル名を「レースID_日付_レース名_種別.csv」で作る。
/// [raceDate] は和文（例: 2025年5月24日）をそのまま使う（禁止文字だけ除去）。
/// [raceName] は禁止文字を除いたうえで、長すぎる場合は40文字で切る。
/// 空になった要素は詰めてアンダースコアが連続しないようにする。
String buildMemoCsvFileName({
  required String raceId,
  required String raceDate,
  required String raceName,
  required String suffix,
}) {
  final date = sanitizeForFileName(raceDate);
  var name = sanitizeForFileName(raceName);
  if (name.length > 40) {
    name = name.substring(0, 40);
  }
  final parts = <String>[
    raceId.trim(),
    date,
    name,
    suffix,
  ].where((e) => e.isNotEmpty).toList();
  return '${parts.join('_')}.csv';
}

// [追加] T8: 取り込む予想メモCSVの表記揺れを吸収する純粋関数 (v.2026.9.27+26092713)
//
// Gemini等が出力するCSVは、改行がLFのみ・行末にMarkdown由来の空白・
// 先頭に「# 見出し」やコードフェンス(```)が付く、といったクセがある。
// これらを吸収し、予想メモCSVのヘッダー行以降のみを LF 区切りで返す。
//  - 先頭のUTF-8 BOMを除去
//  - 改行コードを LF(\n) に正規化（CRLF/CR にも対応）
//  - ヘッダー行（各セルを trim して一致判定）より前の行（見出し・フェンス・空行）を捨てる
//  - 以降の行のうち ``` で始まる行（コードフェンス）と末尾の空行を捨てる
// ヘッダー行が見つからない場合は LF 正規化済みの全文をそのまま返し、
// 取り込み側の厳格なヘッダー判定に委ねる（回顧メモCSV・旧形式はそこで弾かれる）。
String normalizeImportedPredictionCsv(String input) {
  const headerLine =
      'raceId,horseId,horseNumber,horseName,predictionMemo';

  var s = input;
  if (s.isNotEmpty && s.codeUnitAt(0) == 0xFEFF) {
    s = s.substring(1); // BOM除去
  }
  s = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n'); // 改行正規化

  final lines = s.split('\n');
  var headerIdx = -1;
  for (var i = 0; i < lines.length; i++) {
    final cells = lines[i].split(',').map((e) => e.trim()).toList();
    if (cells.join(',') == headerLine) {
      headerIdx = i;
      break;
    }
  }
  if (headerIdx < 0) {
    return s;
  }

  final body = <String>[];
  for (var i = headerIdx; i < lines.length; i++) {
    if (lines[i].trim().startsWith('```')) continue; // コードフェンス除去
    body.add(lines[i]);
  }
  while (body.isNotEmpty && body.last.trim().isEmpty) {
    body.removeLast(); // 末尾の空行除去
  }
  return body.join('\n');
}

// [追加] AIファイル名整理: 入出力ファイル名の先頭に置く種別。スマホのドライブ一覧で名前の後ろが切れても見分けられるようにする (v.2026.10.10+26101006)

/// アプリ → AI: AI分析資料（Markdown）
const String kFilePrefixRaceData = 'レースデータ';

/// アプリ → AI: 予想メモのひな形（CSV）
const String kFilePrefixPredictionTemplate = 'テンプレ予想メモ';

/// アプリ → AI: 回顧メモのひな形（CSV）
const String kFilePrefixReviewTemplate = 'テンプレ回顧メモ';

/// AI → アプリ: 総評・買い目（テキスト）
const String kFilePrefixImportSummary = 'インポート総評';

/// AI → アプリ: 予想メモ（中身はカンマ区切りのテキスト）
const String kFilePrefixImportPrediction = 'インポート予想メモ';

/// AI → アプリ: 回顧メモ（中身はカンマ区切りのテキスト）
const String kFilePrefixImportReview = 'インポート回顧メモ';

// [追加] AI分析データ 過去データ分離 Step1: アプリから出すファイルの種別と名前。アプリから出すファイルはアプリに取り込まないので、名前にレースIDを付けない (v.2026.10.14+26101401)

/// アプリ → AI: 過去の同じレースの結果（Markdown）
const String kFilePrefixPastData = '過去データ';

/// アプリ → AI: 今回のレースのAI分析資料（Markdown）
const String kFilePrefixAddData = '追加データ';

// [追加] AI分析データ 全データと追加データ Step1: 全部入りの資料の種別「全データ」。「追加データ」は Step2 から、直前に変わる値だけの資料の種別にする (v.2026.12.6+26120601)
/// アプリ → AI: 今回のレースの全部入りのAI分析資料（Markdown）
const String kFilePrefixFullData = '全データ';

// [追加] AI集計 段階1 Step4: 「過去データを共有」で過去データと一緒に出す集計ファイルの種別 (v.2026.12.14+26121404)
/// アプリ → AI: 過去の同じレースの全出走馬を1行ずつにした集計（CSV）
const String kFilePrefixAggregatePastHorses = '集計_過去の全馬';

/// アプリ → AI: 過去の同じレースの集計と、クッション値の物差しのレースの部分（Markdown）
const String kFilePrefixAggregateYardstick = '集計_レースと物差し';

// [追加] AI集計 段階2 Step5: 「全データを共有」「過去データを共有」で一緒に出す集計ファイルの種別 (v.2026.12.15+26121505)
/// アプリ → AI: 今回の出走馬の適性診断の表（CSV）
const String kFilePrefixAggregateAptitude = '集計_適性診断';

/// アプリ → AI: 今回の出走馬の位置の事実（Markdown）
const String kFilePrefixAggregatePosition = '集計_位置取り';

/// アプリ → AI: 今回の出走馬のクッション値（ダートは含水率）の物差し（Markdown）
const String kFilePrefixAggregateCushion = '集計_クッション値の物差し';

/// アプリ → AI: 過去の同じレースの出走馬の血統の集計（Markdown）
const String kFilePrefixAggregatePedigree = '集計_血統';

// [追加] AI集計 段階3 Step4: 「全データを共有」で一緒に出す5つ目の集計ファイルの種別 (v.2026.12.15+26121509)
/// アプリ → AI: 今回の出走馬どうしの横比較と指数の横並び（Markdown）
const String kFilePrefixAggregateCrossComparison = '集計_横比較と指数';

// [追加] AI集計 段階4 Step6: 「追加データを共有」で一緒に出す集計ファイルの種別。もう1つの集計_クッション値の物差し（当日の値で出し直した版）は kFilePrefixAggregateCushion と同じ名前 (v.2026.12.16+26121606)
/// アプリ → AI: 確定後の出走馬の照合・騎手と斤量・枠と並び・調教の集計（Markdown）
const String kFilePrefixAggregateAfterConfirm = '集計_確定後と調教';

/// アプリ → AI: 当日の発表・予報の値と、馬ごとの範囲・馬場状態ごとの成績・馬体重の集計（Markdown）
const String kFilePrefixAggregateToday = '集計_当日';

/// アプリから出すファイルの名前を「種別_日付_レース名.拡張子」で作る（レースIDは付けない）。
/// [raceDate] は和文（例: 2026年10月12日）をそのまま使う（禁止文字だけ除去）。
/// [raceName] は禁止文字を除いたうえで、長すぎる場合は40文字で切る。
/// 空になった要素は詰めてアンダースコアが連続しないようにする。
String buildExportFileName({
  required String prefix,
  required String raceDate,
  required String raceName,
  required String extension,
}) {
  var name = sanitizeForFileName(raceName);
  if (name.length > 40) {
    name = name.substring(0, 40);
  }
  final date = sanitizeForFileName(raceDate);
  final parts = <String>[
    prefix,
    date,
    name,
  ].where((e) => e.isNotEmpty).toList();
  return '${parts.join('_')}.$extension';
}

/// 入出力ファイル名を「種別_レース名_日付_レースID.拡張子」で作る。
/// [raceName] は禁止文字を除いたうえで、長すぎる場合は40文字で切る。
/// [raceDate] は和文（例: 2026年10月10日）をそのまま使う（禁止文字だけ除去）。
/// 空になった要素は詰めてアンダースコアが連続しないようにする。
String buildPrefixedFileName({
  required String prefix,
  required String raceName,
  required String raceDate,
  required String raceId,
  required String extension,
}) {
  var name = sanitizeForFileName(raceName);
  if (name.length > 40) {
    name = name.substring(0, 40);
  }
  final date = sanitizeForFileName(raceDate);
  final parts = <String>[
    prefix,
    name,
    date,
    raceId.trim(),
  ].where((e) => e.isNotEmpty).toList();
  return '${parts.join('_')}.$extension';
}

/// ファイル名（またはパス）の拡張子が .txt か（大文字小文字は区別しない）。
bool isTxtFileName(String fileName) {
  return fileName.trim().toLowerCase().endsWith('.txt');
}

/// 総評の取り込みファイルか。先頭が「インポート総評_」で、末尾が「_レースID.txt」のときだけ true。
/// 別のレースや別の種別のファイルを取り込まないための確認。
bool isImportSummaryFileNameFor(String fileName, String raceId) {
  final name = fileName.trim();
  final id = raceId.trim();
  if (id.isEmpty) return false;
  return name.startsWith('${kFilePrefixImportSummary}_') &&
      name.toLowerCase().endsWith('_$id.txt');
}

// [追加] AIファイル名整理: 取り込む回顧メモの表記揺れを吸収する純粋関数。処理は normalizeImportedPredictionCsv と同じで、ヘッダーだけが違う (v.2026.10.10+26101006)
//  - 先頭のUTF-8 BOMを除去
//  - 改行コードを LF(\n) に正規化（CRLF/CR にも対応）
//  - ヘッダー行（各セルを trim して一致判定）より前の行（見出し・フェンス・空行）を捨てる
//  - 以降の行のうち ``` で始まる行（コードフェンス）と末尾の空行を捨てる
// ヘッダー行が見つからない場合は LF 正規化済みの全文をそのまま返し、
// 取り込み側の厳格なヘッダー判定に委ねる（予想メモ・旧形式はそこで弾かれる）。
String normalizeImportedReviewCsv(String input) {
  const headerLine =
      'raceId,horseId,horseNumber,horseName,reviewMemo,raceMemo';

  var s = input;
  if (s.isNotEmpty && s.codeUnitAt(0) == 0xFEFF) {
    s = s.substring(1); // BOM除去
  }
  s = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n'); // 改行正規化

  final lines = s.split('\n');
  var headerIdx = -1;
  for (var i = 0; i < lines.length; i++) {
    final cells = lines[i].split(',').map((e) => e.trim()).toList();
    if (cells.join(',') == headerLine) {
      headerIdx = i;
      break;
    }
  }
  if (headerIdx < 0) {
    return s;
  }

  final body = <String>[];
  for (var i = headerIdx; i < lines.length; i++) {
    if (lines[i].trim().startsWith('```')) continue; // コードフェンス除去
    body.add(lines[i]);
  }
  while (body.isNotEmpty && body.last.trim().isEmpty) {
    body.removeLast(); // 末尾の空行除去
  }
  return body.join('\n');
}
