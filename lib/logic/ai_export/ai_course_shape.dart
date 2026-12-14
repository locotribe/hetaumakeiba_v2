// lib/logic/ai_export/ai_course_shape.dart

import 'package:hetaumakeiba_v2/db/course_elevations.dart';
import 'package:hetaumakeiba_v2/logic/ai_export/ai_course_profile.dart';

// [追加] AI集計 段階2 Step1: コースの形（小回り/大回り・直線の長さ・坂）を、アプリのコースのデータ（TrackBaseData）から毎回計算する。設計書 2-6 のとおり。区分の表はコードに固定しない (v.2026.12.15+26121501)
// 画面・DB・通信に触れない純粋な関数だけを置く。

/// 小回り/大回りの区分。
const List<String> aiTurnSizeLabels = ['小回り', '中間', '大回り', '直線コース'];

/// 直線の長さの区分。
const List<String> aiStraightLengthLabels = ['短い', '中', '長い', '直線コース'];

/// 坂の区分（ゴール前の直線の中の高低差）。
const List<String> aiSlopeLabels = ['なし', '小さい起伏', 'あり'];

/// 直線コースの区分の名前（小回り/大回りと直線の長さに使う）。
const String aiStraightCourseLabel = '直線コース';

/// 1つのコース（競馬場・芝ダ・内外ごとの1周のデータ）の形。
class AiCourseShape {
  /// 競馬場コード（'09' など）。
  final String venueCode;

  /// コースデータの種別（'shiba' / 'shiba_inner' / 'shiba_outer' / 'shiba_straight' / 'dirt'）。
  final String trackType;

  /// 1周の長さ（m）。
  final double lapDistance;

  /// ゴール前の直線の長さ（m。sections の最初の区間の長さ）。
  final double straightLength;

  /// ゴール前の直線の中の高低差（m。その区間に入る points の標高の最大−最小）。
  final double straightElevationRange;

  /// 左回りか（コースデータの判定。新潟の直線も true）。
  final bool isLeftHanded;

  const AiCourseShape({
    required this.venueCode,
    required this.trackType,
    required this.lapDistance,
    required this.straightLength,
    required this.straightElevationRange,
    required this.isLeftHanded,
  });

  /// 直線コース（新潟芝1000m）か。
  bool get isStraightCourse => trackType.contains('straight');

  /// ダートか。
  bool get isDirt => trackType == 'dirt';

  /// 小回り/大回り（芝 1700m以下＝小回り／1950m以下＝中間／それより長い＝大回り。
  /// ダート 1500m以下＝小回り／1650m以下＝中間／それより長い＝大回り。直線コースは「直線コース」）。
  String get turnSize {
    if (isStraightCourse) return aiStraightCourseLabel;
    final tenths = (lapDistance * 10).round();
    if (isDirt) {
      if (tenths <= 15000) return aiTurnSizeLabels[0];
      if (tenths <= 16500) return aiTurnSizeLabels[1];
      return aiTurnSizeLabels[2];
    }
    if (tenths <= 17000) return aiTurnSizeLabels[0];
    if (tenths <= 19500) return aiTurnSizeLabels[1];
    return aiTurnSizeLabels[2];
  }

  /// 直線の長さ（320m以下＝短い／420m以下＝中／それより長い＝長い。直線コースは「直線コース」）。
  String get straightLengthLabel {
    if (isStraightCourse) return aiStraightCourseLabel;
    final tenths = (straightLength * 10).round();
    if (tenths <= 3200) return aiStraightLengthLabels[0];
    if (tenths <= 4200) return aiStraightLengthLabels[1];
    return aiStraightLengthLabels[2];
  }

  /// 坂（0.5m未満＝なし／1.5m未満＝小さい起伏／1.5m以上＝あり）。
  String get slopeLabel {
    final hundredths = (straightElevationRange * 100).round();
    if (hundredths < 50) return aiSlopeLabels[0];
    if (hundredths < 150) return aiSlopeLabels[1];
    return aiSlopeLabels[2];
  }

  /// 内外の表記（内回り＝「内」、外回り＝「外」、直線＝「直線」、内外の区別の無いコース＝空文字）。
  String get inOutLabel {
    switch (trackType) {
      case 'shiba_inner':
        return '内';
      case 'shiba_outer':
        return '外';
      case 'shiba_straight':
        return '直線';
      default:
        return '';
    }
  }

  /// 回りの表記（右／左／直線）。
  String get directionLabel {
    if (isStraightCourse) return '直線';
    return isLeftHanded ? '左' : '右';
  }
}

/// [TrackBaseData] からコースの形を計算する。
/// 直線は sections の最初の区間（ゴールが 0m で、そこから始まる区間）。sections が空なら直線の長さ・高低差は0。
AiCourseShape aiCourseShapeOf(TrackBaseData base) {
  double straightLength = 0;
  double range = 0;
  if (base.sections.isNotEmpty) {
    final straight = base.sections.first;
    straightLength = straight.endDistance - straight.startDistance;
    double? maxE;
    double? minE;
    for (final p in base.points) {
      if (p.distance < straight.startDistance || p.distance > straight.endDistance) continue;
      if (maxE == null || p.elevation > maxE) maxE = p.elevation;
      if (minE == null || p.elevation < minE) minE = p.elevation;
    }
    if (maxE != null && minE != null) range = maxE - minE;
  }
  return AiCourseShape(
    venueCode: base.venueCode,
    trackType: base.trackType,
    lapDistance: base.lapDistance,
    straightLength: straightLength,
    straightElevationRange: range,
    isLeftHanded: base.isLeftHanded,
  );
}

/// アプリのコースのデータにある全部のコース（競馬場・種別ごとに1つ。CourseElevations.allRaceCourses に出てくる順）。
List<AiCourseShape> aiAllCourseShapes() {
  final seen = <String>{};
  final shapes = <AiCourseShape>[];
  for (final course in CourseElevations.allRaceCourses) {
    final key = '${course.baseData.venueCode}/${course.baseData.trackType}';
    if (!seen.add(key)) continue;
    shapes.add(aiCourseShapeOf(course.baseData));
  }
  return shapes;
}

/// 1走（またはこのレース）のコースの形。
/// 競馬場（raceId の5〜6桁目）・芝ダ・距離・回り・内外から、findAiRaceCourse と同じ探し方（内外の無い芝は内回り→外回りの順に探し直す）でコースを探す。
/// 見つからない走（地方・外国・障害・データの無い距離）は null。
/// - [surface] は「芝」「ダ」「障」。
/// - [direction] は「右」「左」「直線」（分からなければ null）。
/// - [inOut] は「内」「外」（書かれていなければ null）。
AiCourseShape? aiCourseShapeOfRun({
  required String raceId,
  required String? surface,
  required int? distance,
  String? direction,
  String? inOut,
}) {
  if (surface == null || surface == '障') return null;
  final course = findAiRaceCourse(
    raceId: raceId,
    distance: distance,
    trackType: surface,
    direction: direction,
    courseInOut: inOut,
  );
  if (course == null) return null;
  return aiCourseShapeOf(course.baseData);
}
