// lib/logic/jra_lap/pdf_jpeg_extractor.dart

// [追加] 各馬ラップ（JRA公式PDF） Step2: JRA の各馬ラップの PDF から、ページの写真（JPEG）をそのまま取り出す (v.2026.12.2+26120202)

import 'dart:convert';
import 'dart:typed_data';

/// JRA の各馬ラップの PDF は、各ページが JPEG の写真1枚だけでできている（文字のデータは無い）。
/// PDF を描画せずに、ページごとの JPEG のバイト列をそのまま切り出す。通信はしない。
class PdfJpegExtractor {
  PdfJpegExtractor._();

  static const int _soi1 = 0xFF, _soi2 = 0xD8, _eoi2 = 0xD9;

  /// ページの順に JPEG を返す（1ページ目が先頭）。
  /// ページの並び（/Kids）から読めないときは、ファイルの中の JPEG を出てくる順に返す。見つからなければ空。
  static List<Uint8List> extractPageJpegs(Uint8List pdf) {
    // バイトと文字の位置を1対1にするため latin1 で読む
    final text = latin1.decode(pdf, allowInvalid: true);
    final byPage = _extractByPageTree(pdf, text);
    if (byPage.isNotEmpty) return byPage;
    return _extractAllImages(pdf, text);
  }

  static List<Uint8List> _extractByPageTree(Uint8List pdf, String text) {
    final kids = RegExp(r'/Kids\s*\[([^\]]*)\]').firstMatch(text);
    if (kids == null) return const [];
    final pageNumbers = RegExp(r'(\d+)\s+0\s+R')
        .allMatches(kids.group(1)!)
        .map((m) => int.parse(m.group(1)!))
        .toList();
    final result = <Uint8List>[];
    for (final pageNo in pageNumbers) {
      final pageBody = _objectBody(text, pageNo);
      if (pageBody == null) return const [];
      final xobj = RegExp(r'/XObject\s*<<(.*?)>>', dotAll: true).firstMatch(pageBody);
      if (xobj == null) return const [];
      final ref = RegExp(r'/[A-Za-z0-9_.]+\s+(\d+)\s+0\s+R').firstMatch(xobj.group(1)!);
      if (ref == null) return const [];
      final jpeg = _jpegOfImageObject(pdf, text, int.parse(ref.group(1)!));
      if (jpeg == null) return const [];
      result.add(jpeg);
    }
    return result;
  }

  static List<Uint8List> _extractAllImages(Uint8List pdf, String text) {
    final result = <Uint8List>[];
    for (final m in RegExp(r'(?:^|[\r\n\s])(\d+)\s+0\s+obj').allMatches(text)) {
      final no = int.parse(m.group(1)!);
      final jpeg = _jpegOfImageObject(pdf, text, no);
      if (jpeg != null) result.add(jpeg);
    }
    return result;
  }

  /// 「n 0 obj」から「endobj」までの本文（無ければ null）。
  static String? _objectBody(String text, int no) {
    final m = RegExp('(?:^|[\\r\\n\\s])$no\\s+0\\s+obj').firstMatch(text);
    if (m == null) return null;
    final end = text.indexOf('endobj', m.end);
    if (end < 0) return null;
    return text.substring(m.end, end);
  }

  /// 画像のオブジェクトなら、その JPEG のバイト列（DCTDecode でなければ null）。
  static Uint8List? _jpegOfImageObject(Uint8List pdf, String text, int no) {
    final m = RegExp('(?:^|[\\r\\n\\s])$no\\s+0\\s+obj').firstMatch(text);
    if (m == null) return null;
    final streamPos = text.indexOf('stream', m.end);
    final endObj = text.indexOf('endobj', m.end);
    if (streamPos < 0 || (endObj >= 0 && endObj < streamPos)) return null;
    final dict = text.substring(m.end, streamPos);
    if (!dict.contains('/DCTDecode')) return null;
    if (!dict.contains('/Image')) return null;

    // stream の直後の改行（\r\n か \n）の次からが中身
    var start = streamPos + 'stream'.length;
    if (start < text.length && text.codeUnitAt(start) == 0x0D) start++;
    if (start < text.length && text.codeUnitAt(start) == 0x0A) start++;

    int? length;
    final direct = RegExp(r'/Length\s+(\d+)(?!\s+\d+\s+R)').firstMatch(dict);
    if (direct != null) {
      length = int.parse(direct.group(1)!);
    } else {
      final indirect = RegExp(r'/Length\s+(\d+)\s+0\s+R').firstMatch(dict);
      if (indirect != null) {
        final body = _objectBody(text, int.parse(indirect.group(1)!));
        final v = body == null ? null : RegExp(r'(\d+)').firstMatch(body);
        if (v != null) length = int.parse(v.group(1)!);
      }
    }

    int end;
    if (length != null && start + length <= pdf.length && _isJpegAt(pdf, start, start + length)) {
      end = start + length;
    } else {
      // 長さが読めない・合わないときは endstream の前の最後の FF D9 までを使う
      final endStream = text.indexOf('endstream', start);
      if (endStream < 0) return null;
      end = endStream;
      while (end > start + 1 && !(pdf[end - 2] == 0xFF && pdf[end - 1] == _eoi2)) {
        end--;
      }
      if (!_isJpegAt(pdf, start, end)) return null;
    }
    return Uint8List.fromList(pdf.sublist(start, end));
  }

  /// [start]〜[end] が FF D8 で始まり FF D9 で終わるか。
  static bool _isJpegAt(Uint8List pdf, int start, int end) {
    if (end - start < 4 || end > pdf.length) return false;
    return pdf[start] == _soi1 &&
        pdf[start + 1] == _soi2 &&
        pdf[end - 2] == 0xFF &&
        pdf[end - 1] == _eoi2;
  }
}
