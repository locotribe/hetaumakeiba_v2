// lib/logic/ai_export/ai_corner_formation.dart

// [追加] AI集計 段階1 Step1: 着順表の「通過」（各馬の各コーナーの順位）と、レースのコーナー通過順の記号（隊列）を読む。設計書 2-2・2-3 のとおり (v.2026.12.14+26121401)
// 画面・DB・通信に触れない純粋な関数だけを置く。

/// 1頭の「通過」（例「8-7」「2-2-3-3」）から読んだ位置。
class AiPassingPositions {
  /// 最初のコーナーの順位（最初の値）。
  final int? first;

  /// 3角の順位（最後から2番目の値）。値が1つしか無いときは null。
  final int? corner3;

  /// 4角の順位（最後の値）。
  final int? corner4;

  const AiPassingPositions({this.first, this.corner3, this.corner4});
}

/// 「通過」をハイフンで分けて位置を読む。0や空、数字でない値は欠け（null）として扱う。
/// 値が1つだけのときは、最初のコーナー＝4角とし、3角は null にする。
AiPassingPositions aiPassingPositionsOf(String passing) {
  final text = passing.trim();
  if (text.isEmpty) return const AiPassingPositions();
  final values = text.split('-').map((s) {
    final v = int.tryParse(s.trim());
    return (v == null || v <= 0) ? null : v;
  }).toList();
  if (values.length == 1) {
    return AiPassingPositions(first: values[0], corner3: null, corner4: values[0]);
  }
  return AiPassingPositions(
    first: values.first,
    corner3: values[values.length - 2],
    corner4: values.last,
  );
}

/// 馬群と馬群の間の記号ごとの馬身差の目安（`,`＝1.5、`-`＝3.5、`=`＝6.0）。
const Map<String, double> aiGapLengths = {',': 1.5, '-': 3.5, '=': 6.0};

/// 1つのコーナーの隊列（コーナー通過順の記号を読んだもの）。
class AiCornerFormation {
  /// 馬群（前から順）。1頭だけの馬群は要素が1つ。`( )` の中は内側の馬から順。
  final List<List<int>> groups;

  /// 各馬群の前の記号（`,`・`-`・`=`）。先頭の馬群は空文字。
  /// 記号が無く隣り合う馬群（例「16(7,15)」の16と(7,15)）は `,` として持つ。
  final List<String> gapSymbols;

  const AiCornerFormation({required this.groups, required this.gapSymbols});

  /// 馬群の数。
  int get groupCount => groups.length;

  /// 先頭の馬群の頭数。
  int get leaderCount => groups.isEmpty ? 0 : groups.first.length;

  /// 先頭の形（「単騎」または「n頭の併走」）。
  String get leaderShape => leaderCount <= 1 ? '単騎' : '$leaderCount頭の併走';

  /// 先頭と2番手の間の記号（`,`・`-`・`=`）。馬群が1つしか無いときは null。
  String? get leaderGapSymbol => groups.length >= 2 ? gapSymbols[1] : null;

  /// 各馬の先頭からの馬身差の目安（キー: 馬番）。同じ馬群の馬は同じ値。
  Map<int, double> get lengthsBehindLeader {
    final result = <int, double>{};
    var d = 0.0;
    for (var i = 0; i < groups.length; i++) {
      if (i > 0) d += aiGapLengths[gapSymbols[i]] ?? 1.5;
      for (final h in groups[i]) {
        result[h] = d;
      }
    }
    return result;
  }

  /// 先頭から最後方までの馬身差の目安（馬群と馬群の間を足したもの。馬群の中は0）。
  double get totalLengths {
    var d = 0.0;
    for (var i = 1; i < groups.length; i++) {
      d += aiGapLengths[gapSymbols[i]] ?? 1.5;
    }
    return d;
  }
}

/// コーナー通過順の1行（例「3コーナー: (*8,13)16-(7,15)」）を読む。行頭の「○コーナー:」は無くてもよい。
/// `*`（馬群の先頭の印）は無視する。[excludedHorseNumbers]（取消・除外の馬番）は除く。
/// 馬が1頭も読めないときは null。
AiCornerFormation? aiParseCornerFormation(String line, {Set<int> excludedHorseNumbers = const {}}) {
  final colon = line.indexOf(':');
  final body = colon >= 0 ? line.substring(colon + 1) : line;
  final tokens = RegExp(r'\(|\)|\*|\d+|,|-|=').allMatches(body).map((m) => m.group(0)!).toList();
  final groups = <List<int>>[];
  final gaps = <String>[];
  List<int>? current;
  var pending = '';
  for (final t in tokens) {
    if (t == '(') {
      current = <int>[];
    } else if (t == ')') {
      if (current != null && current.isNotEmpty) {
        gaps.add(groups.isEmpty ? '' : (pending.isEmpty ? ',' : pending));
        groups.add(current);
        pending = '';
      }
      current = null;
    } else if (t == ',' || t == '-' || t == '=') {
      if (current == null) pending = t;
    } else if (t == '*') {
      continue;
    } else {
      final n = int.parse(t);
      if (excludedHorseNumbers.contains(n)) continue;
      if (current != null) {
        current.add(n);
      } else {
        gaps.add(groups.isEmpty ? '' : (pending.isEmpty ? ',' : pending));
        groups.add([n]);
        pending = '';
      }
    }
  }
  if (groups.isEmpty) return null;
  return AiCornerFormation(groups: groups, gapSymbols: gaps);
}

/// レースのコーナー通過順（RaceResult.cornerPassages）から、指定のコーナー（3 か 4）の隊列を読む。
/// その行が無いときは null。
AiCornerFormation? aiCornerFormationOf(
  List<String> cornerPassages,
  int cornerNumber, {
  Set<int> excludedHorseNumbers = const {},
}) {
  final head = '$cornerNumberコーナー';
  for (final line in cornerPassages) {
    if (line.trim().startsWith(head)) {
      return aiParseCornerFormation(line, excludedHorseNumbers: excludedHorseNumbers);
    }
  }
  return null;
}
