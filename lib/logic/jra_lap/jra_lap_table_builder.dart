// lib/logic/jra_lap/jra_lap_table_builder.dart

// [追加] 各馬ラップ（JRA公式PDF） Step3: OCR で読んだ文字のかたまりから、各馬ラップの表（行・列・最高速度）を組み立てる (v.2026.12.2+26120203)

import 'dart:math' as math;

/// OCR で読んだ文字のかたまり1つ（位置は写真の画素）。
class OcrToken {
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  const OcrToken(this.text, this.left, this.top, this.right, this.bottom);

  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;
  double get height => bottom - top;
}

/// 表の1マスの位置（写真の画素）。読めなかったマスを切り出して読み直すのに使う。
class OcrCellRect {
  final double left;
  final double top;
  final double width;
  final double height;

  const OcrCellRect(this.left, this.top, this.width, this.height);
}

/// 組み立てた表。laps[行][列] は読めなかったマスが null。行は上から（＝着順の順）。
class JraLapTable {
  final List<double> columnX;
  final List<double> rowY;
  final double columnPitch;
  final double rowPitch;
  final List<List<double?>> laps;
  final List<double?> firstSpeeds;
  final List<double?> lastSpeeds;

  // [追加] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 前半・後半の最高速度の列の横の位置。見つからなければ null (v.2026.12.2+26120205)
  final double? firstSpeedX;
  final double? lastSpeedX;

  const JraLapTable({
    required this.columnX,
    required this.rowY,
    required this.columnPitch,
    required this.rowPitch,
    required this.laps,
    required this.firstSpeeds,
    required this.lastSpeeds,
    this.firstSpeedX,
    this.lastSpeedX,
  });

  int get rowCount => rowY.length;
  int get columnCount => columnX.length;

  /// マスの位置（読み直し用）。罫線が入らないよう、列の間隔の 0.8 倍・行の間隔の 0.7 倍にする。
  OcrCellRect cellRect(int row, int column) {
    final w = columnPitch * 0.8;
    final h = rowPitch * 0.7;
    return OcrCellRect(columnX[column] - w / 2, rowY[row] - h / 2, w, h);
  }

  // [追加] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 最高速度のマスの位置。数字はマスの上半分にあり（下は「km/h」）、
  // 行の中心から 0.45 行上 〜 0.05 行下を切り出す。[last] が true なら後半。列の位置が分からなければ null (v.2026.12.2+26120205)
  OcrCellRect? speedCellRect(int row, {required bool last}) {
    final x = last ? lastSpeedX : firstSpeedX;
    if (x == null) return null;
    final w = columnPitch * 0.8;
    return OcrCellRect(x - w / 2, rowY[row] - rowPitch * 0.45, w, rowPitch * 0.5);
  }
}

/// 各馬ラップの PDF の1ページ目（写真）を OCR した結果から表を組み立てる。通信も OCR もしない。
class JraLapTableBuilder {
  JraLapTableBuilder._();

  /// 区間ラップとして受け付ける値の範囲（秒）。200m で割り切れない距離の最初の区間（100m）も入るように下は 5.0。
  static const double minLap = 5.0;
  static const double maxLap = 16.9;

  /// 最高速度として受け付ける値の範囲（km/h）。
  static const double minSpeed = 50.0;
  static const double maxSpeed = 75.0;

  /// 「12.3」の形の数を読む。[allowBareDigits] が true なら「123」も 12.3 とみなす（マスを1つずつ読み直すとき）。
  /// 「:」を含むもの（走破タイムなど）や読めないものは null。
  static double? parseDecimal(String text, {bool allowBareDigits = false}) {
    final raw = text.trim();
    if (raw.contains(':')) return null;
    final t = raw.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    final m = RegExp(r'^(\d{1,2})\.(\d)$').firstMatch(t);
    if (m != null) return double.parse('${m.group(1)}.${m.group(2)}');
    if (allowBareDigits && RegExp(r'^\d{3}$').hasMatch(t)) return int.parse(t) / 10;
    return null;
  }

  static bool isLap(double v) => v >= minLap && v <= maxLap;
  static bool isSpeed(double v) => v >= minSpeed && v <= maxSpeed;

  static double _median(List<double> xs) {
    final s = [...xs]..sort();
    if (s.isEmpty) return 0;
    final mid = s.length ~/ 2;
    return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) / 2;
  }

  /// 表を組み立てる。[lapCount] は区間の数（距離から）、[rowCount] は完走した頭数。
  /// 区間の数ちょうどのラップが並んだ行が1つも見つからないときは null。
  static JraLapTable? build(List<OcrToken> tokens,
      {required int lapCount, required int rowCount}) {
    if (lapCount <= 0 || rowCount <= 0) return null;

    final lapTokens = <OcrToken>[];
    final lapValues = <OcrToken, double>{};
    final speedTokens = <OcrToken>[];
    final speedValues = <OcrToken, double>{};
    for (final t in tokens) {
      final v = parseDecimal(t.text);
      if (v == null) continue;
      if (isLap(v)) {
        lapTokens.add(t);
        lapValues[t] = v;
      } else if (isSpeed(v)) {
        speedTokens.add(t);
        speedValues[t] = v;
      }
    }
    if (lapTokens.isEmpty) return null;

    // 1. 縦の位置で行にまとめる
    final tokenHeight = _median(lapTokens.map((t) => t.height).toList());
    final sorted = [...lapTokens]..sort((a, b) => a.cy.compareTo(b.cy));
    final lines = <List<OcrToken>>[];
    for (final t in sorted) {
      if (lines.isNotEmpty) {
        final last = lines.last;
        final meanY = last.map((e) => e.cy).reduce((a, b) => a + b) / last.length;
        if ((t.cy - meanY).abs() < tokenHeight * 0.6) {
          last.add(t);
          continue;
        }
      }
      lines.add([t]);
    }

    // 2. 区間の数ちょうど並んだ行から、列の位置を決める
    final fullLines = lines.where((l) => l.length == lapCount).toList();
    if (fullLines.isEmpty) return null;
    final columnX = List<double>.generate(lapCount, (c) {
      return _median(fullLines.map((l) {
        final xs = l.map((t) => t.cx).toList()..sort();
        return xs[c];
      }).toList());
    });
    final columnPitch = lapCount >= 2
        ? _median(List.generate(lapCount - 1, (i) => columnX[i + 1] - columnX[i]))
        : tokenHeight * 3;

    // 3. 表の行の位置: 列の範囲に区間の半分以上が並んだ行
    final xMin = columnX.first - columnPitch * 0.6;
    final xMax = columnX.last + columnPitch * 0.6;
    final candidates = <double>[];
    for (final l in lines) {
      final inBand = l.where((t) => t.cx >= xMin && t.cx <= xMax).toList();
      if (inBand.length * 2 >= lapCount) {
        candidates.add(inBand.map((t) => t.cy).reduce((a, b) => a + b) / inBand.length);
      }
    }
    if (candidates.isEmpty) return null;
    candidates.sort();
    final diffs = <double>[
      for (int i = 0; i + 1 < candidates.length; i++) candidates[i + 1] - candidates[i]
    ];
    double rowPitch;
    if (diffs.isEmpty) {
      rowPitch = tokenHeight * 2.2;
    } else {
      final smallest = diffs.reduce(math.min);
      rowPitch = _median(diffs.where((d) => d < smallest * 1.5).toList());
    }
    // 一番上の候補を1行目とし、行の間隔で何行目かを決める。表の外（下のハロンタイムなど）は外す
    final y0 = candidates.first;
    final indexed = <int, double>{};
    for (final y in candidates) {
      final i = ((y - y0) / rowPitch).round();
      if (i < 0 || i >= rowCount) continue;
      if ((y - (y0 + i * rowPitch)).abs() > rowPitch * 0.35) continue;
      indexed[i] = y;
    }
    // 見つかった行で直線を引き直し、見つからなかった行の位置も決める
    double a = y0, b = rowPitch;
    if (indexed.length >= 2) {
      final n = indexed.length.toDouble();
      final sx = indexed.keys.fold<double>(0, (s, i) => s + i);
      final sy = indexed.values.fold<double>(0, (s, y) => s + y);
      final sxx = indexed.keys.fold<double>(0, (s, i) => s + i * i);
      final sxy = indexed.entries.fold<double>(0, (s, e) => s + e.key * e.value);
      final den = n * sxx - sx * sx;
      if (den != 0) {
        b = (n * sxy - sx * sy) / den;
        a = (sy - b * sx) / n;
      }
    }
    final rowY = List<double>.generate(rowCount, (i) => a + b * i);

    // 4. 区間ラップをマスに入れる（同じマスに2つ入ったら読めなかったことにする）
    final laps = List.generate(rowCount, (_) => List<double?>.filled(lapCount, null));
    final conflict = List.generate(rowCount, (_) => List<bool>.filled(lapCount, false));
    int? rowOf(double cy) {
      final i = ((cy - a) / b).round();
      if (i < 0 || i >= rowCount) return null;
      if ((cy - rowY[i]).abs() > b * 0.45) return null;
      return i;
    }

    for (final t in lapTokens) {
      final r = rowOf(t.cy);
      if (r == null) continue;
      int? best;
      double bestDist = double.infinity;
      for (int c = 0; c < lapCount; c++) {
        final d = (t.cx - columnX[c]).abs();
        if (d < bestDist) {
          bestDist = d;
          best = c;
        }
      }
      if (best == null || bestDist > columnPitch * 0.45) continue;
      if (laps[r][best] != null) conflict[r][best] = true;
      laps[r][best] = lapValues[t];
    }
    for (int r = 0; r < rowCount; r++) {
      for (int c = 0; c < lapCount; c++) {
        if (conflict[r][c]) laps[r][c] = null;
      }
    }

    // [修正] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 最高速度は表の右端の2列。上がり4F（50.0 秒以上の馬）も 50〜75 に入るので、
    // 「行の右側の 50〜75 の数が2つ」では決めず、右端の2列の位置を先に決めて、その位置の数だけを使う (v.2026.12.2+26120205)
    final speedRows = List.generate(rowCount, (_) => <OcrToken>[]);
    for (final t in speedTokens) {
      if (t.cx <= columnX.last) continue;
      final r = rowOf(t.cy);
      if (r != null) speedRows[r].add(t);
    }
    // 2つ以上ある行の、右から2番目を前半・一番右を後半の列とする（位置は中央値）
    final pairs = speedRows.where((l) => l.length >= 2).map((l) => [...l]..sort((p, q) => p.cx.compareTo(q.cx))).toList();
    double? leftX, rightX;
    if (pairs.isNotEmpty) {
      leftX = _median(pairs.map((l) => l[l.length - 2].cx).toList());
      rightX = _median(pairs.map((l) => l.last.cx).toList());
    }
    final firstSpeeds = List<double?>.filled(rowCount, null);
    final lastSpeeds = List<double?>.filled(rowCount, null);
    if (leftX != null && rightX != null) {
      final tolerance = columnPitch * 0.45;
      for (int r = 0; r < rowCount; r++) {
        final firsts = speedRows[r].where((t) => (t.cx - leftX!).abs() <= tolerance).toList();
        final lasts = speedRows[r].where((t) => (t.cx - rightX!).abs() <= tolerance).toList();
        if (firsts.length == 1) firstSpeeds[r] = speedValues[firsts.single];
        if (lasts.length == 1) lastSpeeds[r] = speedValues[lasts.single];
      }
    }

    return JraLapTable(
      columnX: columnX,
      rowY: rowY,
      columnPitch: columnPitch,
      rowPitch: b,
      laps: laps,
      firstSpeeds: firstSpeeds,
      lastSpeeds: lastSpeeds,
      // [追加] 各馬ラップ（JRA公式PDF） 最高速度の読み直し: 最高速度の列の位置 (v.2026.12.2+26120205)
      firstSpeedX: leftX,
      lastSpeedX: rightX,
    );
  }
}
