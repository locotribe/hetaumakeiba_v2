// lib/services/jra_lap_ocr_reader.dart

// [追加] 各馬ラップ（JRA公式PDF） Step3: 端末内の OCR（ML Kit）で、各馬ラップの PDF の写真から表を読む (v.2026.12.2+26120203)

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:hetaumakeiba_v2/logic/jra_lap/jra_lap_table_builder.dart';

/// マスを切り出すときの引数（別の isolate に渡す）。
class _CropRequest {
  final Uint8List jpeg;
  final List<List<int>> rects; // [left, top, width, height]
  const _CropRequest(this.jpeg, this.rects);
}

/// 写真からマスを切り出し、白黒にして2倍に広げた PNG にする（別の isolate で動かす）。
List<Uint8List> _cropCellsToPng(_CropRequest request) {
  final image = img.decodeJpg(request.jpeg);
  if (image == null) return const [];
  final gray = img.grayscale(image);
  final result = <Uint8List>[];
  for (final r in request.rects) {
    final cell = img.copyCrop(gray, x: r[0], y: r[1], width: r[2], height: r[3]);
    final bw = img.luminanceThreshold(cell, threshold: 140 / 255);
    final big = img.copyResize(bw, width: bw.width * 2, height: bw.height * 2);
    result.add(img.encodePng(big));
  }
  return result;
}

/// 各馬ラップの PDF の写真を OCR で読み、表にする。
/// 1. 写真全体を読んで表を組み立てる（[JraLapTableBuilder]）
/// 2. 読めなかったマスを切り出して1つずつ読み直す
/// 3. 区間がそろったのに合計が走破タイムと合わない行は、その行のマスを全部読み直す
class JraLapOcrReader {
  final TextRecognizer _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  /// 使い終わったら必ず呼ぶ。
  Future<void> close() => _recognizer.close();

  /// 写真全体を OCR して、文字のかたまり（単語）を返す。
  Future<List<OcrToken>> readTokens(String imagePath) async {
    final recognized = await _recognizer.processImage(InputImage.fromFilePath(imagePath));
    final tokens = <OcrToken>[];
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        for (final element in line.elements) {
          final b = element.boundingBox;
          tokens.add(OcrToken(element.text, b.left, b.top, b.right, b.bottom));
        }
      }
    }
    return tokens;
  }

  /// マス1つの写真（PNG のファイル）を読み、区間ラップとして読めればその値。
  Future<double?> readCell(String pngPath) async {
    final recognized = await _recognizer.processImage(InputImage.fromFilePath(pngPath));
    final v = JraLapTableBuilder.parseDecimal(recognized.text.replaceAll(RegExp(r'\s'), ''),
        allowBareDigits: true);
    if (v == null || !JraLapTableBuilder.isLap(v)) return null;
    return v;
  }

  // [追加] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: マス1つの写真を読み、最高速度（50〜75）として読めればその値 (v.2026.12.2+26120205)
  Future<double?> readSpeedCell(String pngPath) async {
    final recognized = await _recognizer.processImage(InputImage.fromFilePath(pngPath));
    final v = JraLapTableBuilder.parseDecimal(recognized.text.replaceAll(RegExp(r'\s'), ''),
        allowBareDigits: true);
    if (v == null || !JraLapTableBuilder.isSpeed(v)) return null;
    return v;
  }

  /// 写真（JPEG）から表を読む。[expectedTotals] は行ごと（着順の順）の走破タイム（秒）。
  /// 表が組み立てられなければ null。
  Future<JraLapTable?> readTable(
    Uint8List jpeg, {
    required String workName,
    required int lapCount,
    required int rowCount,
    required List<double?> expectedTotals,
  }) async {
    final dir = await getTemporaryDirectory();
    final pagePath = '${dir.path}/jra_lap_${workName}_page.jpg';
    final created = <File>[];
    try {
      final pageFile = File(pagePath);
      await pageFile.writeAsBytes(jpeg, flush: true);
      created.add(pageFile);

      final tokens = await readTokens(pagePath);
      final table = JraLapTableBuilder.build(tokens, lapCount: lapCount, rowCount: rowCount);
      if (table == null) {
        debugPrint('JraLapOcrReader: 表を組み立てられなかった（かたまり ${tokens.length} 個）');
        return null;
      }
      final missing = <List<int>>[];
      for (int r = 0; r < table.rowCount; r++) {
        for (int c = 0; c < table.columnCount; c++) {
          if (table.laps[r][c] == null) missing.add([r, c]);
        }
      }
      debugPrint('JraLapOcrReader: 全体の読み取りで ${table.rowCount * table.columnCount - missing.length}'
          '/${table.rowCount * table.columnCount} マス。読み直し ${missing.length} マス');
      await _rereadCells(jpeg, table, missing, dir.path, workName, created);

      // 合計が合わない行は、その行を全部読み直す
      final recheck = <List<int>>[];
      for (int r = 0; r < table.rowCount; r++) {
        final row = table.laps[r];
        if (row.any((v) => v == null)) continue;
        final expected = r < expectedTotals.length ? expectedTotals[r] : null;
        if (expected == null) continue;
        final total = row.fold<double>(0, (a, b) => a + b!);
        if ((total - expected).abs() > 0.05 + 1e-9) {
          for (int c = 0; c < table.columnCount; c++) {
            recheck.add([r, c]);
          }
        }
      }
      if (recheck.isNotEmpty) {
        debugPrint('JraLapOcrReader: 合計が合わない行を読み直し ${recheck.length ~/ table.columnCount} 行');
        await _rereadCells(jpeg, table, recheck, dir.path, workName, created, keepOld: true);
      }
      // [追加] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 読めなかった最高速度のマスを切り出して読み直す (v.2026.12.2+26120205)
      await _rereadSpeeds(jpeg, table, dir.path, workName, created);
      return table;
    } finally {
      for (final f in created) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
  }

  // [追加] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 前半・後半の最高速度が空のマスを切り出して読み直す（区間ラップと同じ白黒・2倍） (v.2026.12.2+26120205)
  Future<void> _rereadSpeeds(Uint8List jpeg, JraLapTable table, String dirPath, String workName,
      List<File> created) async {
    final targets = <List<int>>[]; // [行, 0=前半 / 1=後半]
    final rects = <List<int>>[];
    for (int r = 0; r < table.rowCount; r++) {
      for (final last in [false, true]) {
        final value = last ? table.lastSpeeds[r] : table.firstSpeeds[r];
        if (value != null) continue;
        final rect = table.speedCellRect(r, last: last);
        if (rect == null) continue;
        targets.add([r, last ? 1 : 0]);
        rects.add([rect.left.round(), rect.top.round(), rect.width.round(), rect.height.round()]);
      }
    }
    if (targets.isEmpty) return;
    debugPrint('JraLapOcrReader: 最高速度の読み直し ${targets.length} マス');
    final pngs = await compute(_cropCellsToPng, _CropRequest(jpeg, rects));
    for (int i = 0; i < targets.length && i < pngs.length; i++) {
      final file = File('$dirPath/jra_lap_${workName}_speed_$i.png');
      await file.writeAsBytes(pngs[i], flush: true);
      created.add(file);
      final v = await readSpeedCell(file.path);
      if (v == null) continue;
      if (targets[i][1] == 1) {
        table.lastSpeeds[targets[i][0]] = v;
      } else {
        table.firstSpeeds[targets[i][0]] = v;
      }
    }
  }

  /// [cells]（[行, 列]）を切り出して読み直し、表に入れる。[keepOld] が true なら読めなかったマスは元の値のまま。
  Future<void> _rereadCells(Uint8List jpeg, JraLapTable table, List<List<int>> cells,
      String dirPath, String workName, List<File> created,
      {bool keepOld = false}) async {
    if (cells.isEmpty) return;
    final rects = cells.map((rc) {
      final r = table.cellRect(rc[0], rc[1]);
      return [r.left.round(), r.top.round(), r.width.round(), r.height.round()];
    }).toList();
    final pngs = await compute(_cropCellsToPng, _CropRequest(jpeg, rects));
    for (int i = 0; i < cells.length && i < pngs.length; i++) {
      final file = File('$dirPath/jra_lap_${workName}_cell_$i.png');
      await file.writeAsBytes(pngs[i], flush: true);
      created.add(file);
      final v = await readCell(file.path);
      final r = cells[i][0], c = cells[i][1];
      if (v != null) {
        table.laps[r][c] = v;
      } else if (!keepOld) {
        table.laps[r][c] = null;
      }
    }
  }
}
