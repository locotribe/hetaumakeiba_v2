// lib/utils/track_constants.dart

class TrackConstants {
  /// クッション値の評価を返すメソッド
  static String getCushionEvaluation(double cushionValue) {
    if (cushionValue >= 12.0) return '硬め';
    if (cushionValue >= 10.0) return 'やや硬め';
    if (cushionValue >= 8.0) return '標準';
    if (cushionValue >= 7.0) return 'やや軟らかめ';
    return '軟らかめ';
  }

  /// 芝コースの含水率閾値 [良の上限, 稍重の上限, 重の上限]
  /// JRAの基準表の重複部分をプログラム判定用に整理した閾値です。
  static const Map<String, List<double>> turfMoistureThresholds = {
    '01': [15.0, 18.0, 21.0], // 札幌
    '02': [15.0, 18.0, 21.0], // 函館
    '03': [15.0, 17.0, 19.0], // 福島
    '04': [15.0, 17.0, 19.0], // 新潟
    '05': [19.0, 21.0, 23.0], // 東京
    '06': [13.0, 15.0, 18.0], // 中山
    '07': [14.0, 16.0, 17.0], // 中京
    '08': [13.0, 14.0, 16.0], // 京都
    '09': [14.0, 16.0, 18.0], // 阪神
    '10': [10.0, 12.0, 14.0], // 小倉
  };

  /// ダートコースの含水率閾値（全場共通） [良の上限, 稍重の上限, 重の上限]
  static const List<double> dirtMoistureThresholds = [9.0, 13.0, 16.0];

  /// 含水率から馬場状態（文字列）を判定するメソッド
  static String evaluateTrackCondition(String venueCode, String trackType, double moisture) {
    List<double>? thresholds;

    if (trackType.contains('ダ') || trackType.contains('ダート')) {
      thresholds = dirtMoistureThresholds;
    } else {
      thresholds = turfMoistureThresholds[venueCode];
    }

    if (thresholds == null) return '不明';

    if (moisture <= thresholds[0]) return '良';
    if (moisture <= thresholds[1]) return '稍重';
    if (moisture <= thresholds[2]) return '重';
    return '不良';
  }

  /// [追加] 色分け案A: 含水率の区分ごとの目安の範囲（JRA「含水率に関する基礎知識」の表。単位%）。馬場状態ページのグラフの背景の帯に使う (v.2026.12.19+26121903)
  /// 各場とも [良, 稍重, 重, 不良] の順に [下限, 上限]。隣の区分と重なる範囲がある。不良の上限は表に無いので 40.0 にしている。
  /// 判定用の turfMoistureThresholds・dirtMoistureThresholds は変えない。
  static const Map<String, List<List<double>>> turfMoistureBands = {
    '01': [[0.0, 15.0], [14.0, 18.0], [17.0, 21.0], [20.0, 40.0]], // 札幌
    '02': [[0.0, 15.0], [14.0, 18.0], [17.0, 21.0], [20.0, 40.0]], // 函館
    '03': [[0.0, 15.0], [13.0, 17.0], [15.0, 19.0], [17.0, 40.0]], // 福島
    '04': [[0.0, 15.0], [13.0, 17.0], [15.0, 19.0], [17.0, 40.0]], // 新潟
    '05': [[0.0, 19.0], [17.0, 21.0], [18.0, 23.0], [20.0, 40.0]], // 東京
    '06': [[0.0, 13.0], [11.0, 15.0], [14.0, 18.0], [17.0, 40.0]], // 中山
    '07': [[0.0, 14.0], [12.0, 16.0], [14.0, 17.0], [16.0, 40.0]], // 中京
    '08': [[0.0, 13.0], [11.0, 14.0], [13.0, 16.0], [14.0, 40.0]], // 京都
    '09': [[0.0, 14.0], [12.0, 16.0], [14.0, 18.0], [16.0, 40.0]], // 阪神
    '10': [[0.0, 10.0], [8.0, 12.0], [10.0, 14.0], [12.0, 40.0]], // 小倉
  };

  /// [追加] 色分け案A: ダートコースの含水率の区分ごとの目安の範囲（全場共通。[良, 稍重, 重, 不良] の順に [下限, 上限]） (v.2026.12.19+26121903)
  static const List<List<double>> dirtMoistureBands = [
    [0.0, 9.0],
    [7.0, 13.0],
    [11.0, 16.0],
    [14.0, 40.0],
  ];

  /// [追加] 色分け案A: 含水率の帯の範囲を返す。芝は場ごと（わからない場は null）、ダートは全場共通 (v.2026.12.19+26121903)
  static List<List<double>>? moistureBands(String venueCode, {required bool isDirt}) {
    return isDirt ? dirtMoistureBands : turfMoistureBands[venueCode];
  }

  /// 対象コースの「良馬場の上限値（%）」を取得するメソッド（水分指数 Moisture Index 計算の分母用）
  static double getGoodMoistureLimit(String venueCode, String trackType) {
    if (trackType.contains('ダ') || trackType.contains('ダート')) {
      return dirtMoistureThresholds[0]; // ダートは9.0
    } else {
      final thresholds = turfMoistureThresholds[venueCode];
      return thresholds != null ? thresholds[0] : 15.0; // データがない場合は標準的な15.0を返す
    }
  }
}