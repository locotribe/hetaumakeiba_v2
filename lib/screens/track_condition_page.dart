import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:hetaumakeiba_v2/models/track_conditions_model.dart';
import 'package:hetaumakeiba_v2/db/repositories/track_condition_repository.dart';
import 'package:hetaumakeiba_v2/services/track_conditions_scraper_service.dart';
import 'package:hetaumakeiba_v2/services/cloud_sync_service.dart';
// [追加] サーバー（GitHub Actions）の最後の実行をヘッダーに出すため (v.2026.10.24+26102405)
import 'package:hetaumakeiba_v2/services/server_run_status_service.dart';
import 'package:hetaumakeiba_v2/widgets/custom_background.dart';
import 'package:hetaumakeiba_v2/widgets/track_condition_card.dart';
import 'package:hetaumakeiba_v2/logic/track_condition_active_filter.dart';
// [追加] JRA発表の取り込みと表示 Step2: JRA の開催の情報を読み、各カードの下に折りたたみで出す (v.2026.12.19+26121902)
import 'package:hetaumakeiba_v2/models/jra_baba_info_model.dart';
import 'package:hetaumakeiba_v2/services/jra_baba_info_service.dart';
import 'package:hetaumakeiba_v2/widgets/jra_meeting_info_panel.dart';
// [追加] JRA発表の取り込みと表示 Step7: カード上部の「JRA発表」の行に使う、開催日ごとの JRA 発表の馬場状態 (v.2026.12.19+26121907)
import 'package:hetaumakeiba_v2/logic/track_condition_header.dart';

// [修正] 馬場状態をカードリストで表示する専用ページ。開催ごとのトレンドグラフ対応のため保持データをMapに変更 (v.2026.7.28+26072809)
class TrackConditionPage extends StatefulWidget {
  const TrackConditionPage({super.key});

  @override
  State<TrackConditionPage> createState() => _TrackConditionPageState();
}

class _TrackConditionPageState extends State<TrackConditionPage> {
  final TrackConditionRepository _trackConditionRepo = TrackConditionRepository();
  // [修正] 会場名をキーに、同一開催の全履歴リストを保持するよう変更（トレンドグラフ表示用） (v.2026.7.28+26072809)
  Map<String, List<TrackConditionRecord>> _meetingRecords = {};
  // [追加] 会場名をキーに、JRA のページの開催の回次（第N回）を持つ。公開待ちのカードに出す (v.2026.12.2+26120208)
  Map<String, int> _meetingKai = {};
  // [追加] 会場名をキーに、保存してある JRA の開催の情報（その会場でいちばん新しい開催日のもの） (v.2026.12.19+26121902)
  Map<String, JraBabaMeeting> _jraMeetings = {};
  // [追加] JRA発表の取り込みと表示 Step7: 保存してある JRA の開催の情報すべて（開催日ごとの発表をカード上部に出すため） (v.2026.12.19+26121907)
  List<JraBabaMeeting> _jraAllMeetings = const <JraBabaMeeting>[];
  // [追加] 色分け案A: 保存してある JRA 公式の測定ごとの馬場状態（キーは競馬場コード＋測定日） (v.2026.12.19+26121903)
  Map<String, JraMeasurementState> _jraStates = {};
  bool _isSyncing = false;
  bool _needsCloudSync = false;
  String _lastUpdatedTime = "--:--";
  // [追加] サーバー（GitHub Actions）の最後の実行。取れないときは null (v.2026.10.24+26102405)
  ServerRunStatus? _serverRunStatus;

  @override
  void initState() {
    super.initState();
    _checkAndAutoScrape();
    // [追加] サーバーの最後の実行は、馬場データの読み込みとは別に取得する (v.2026.10.24+26102405)
    _loadServerRunStatus();
    // [追加] JRA の開催の情報を、保存してある分で先に出し、前回の取得から2時間以上たっていれば取り直す (v.2026.12.19+26121902)
    _loadJraInfo();
  }

  Future<void> _checkAndAutoScrape() async {
    if (!mounted) return;
    setState(() => _isSyncing = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final lastScraped = prefs.getString('last_track_condition_scrape_time');
      final localVersion = prefs.getInt('track_condition_csv_version') ?? 0;
      final now = DateTime.now();

      if (localVersion == 0 && lastScraped == null) {
        final cloudSyncService = CloudSyncService();
        await cloudSyncService.importFromCloud();
        await prefs.setString('last_track_condition_scrape_time', now.toIso8601String());
      } else {
        bool shouldScrape = false;
        if (lastScraped == null) {
          shouldScrape = true;
        } else {
          final lastDate = DateTime.parse(lastScraped);
          if (now.difference(lastDate).inHours >= 2) {
            shouldScrape = true;
          }
        }
        if (shouldScrape) {
          await TrackConditionsScraperService.scrapeAndSave();
          await prefs.setString('last_track_condition_scrape_time', now.toIso8601String());
        }
      }
    } finally {
      await loadData();
    }
  }

  Future<void> loadData() async {
    if (!mounted) return;
    setState(() => _isSyncing = true);

    try {
      final cloudSyncService = CloudSyncService();
      final needsSync = await cloudSyncService.checkSyncRequired();

      final prefs = await SharedPreferences.getInstance();
      final lastScrapedStr = prefs.getString('last_track_condition_scrape_time');
      if (lastScrapedStr != null) {
        final lastDate = DateTime.parse(lastScrapedStr);
        _lastUpdatedTime = DateFormat('HH:mm').format(lastDate);
      }

      // [修正] JRA のページの会場と回次（第N回）から開催prefix8(YYYYCCKK)を作り、その開催の値だけを取る。DB の最新の記録から回次を決めない（新しい開催の値がまだ無いとき、前の開催が出ていたため） (v.2026.12.2+26120208)
      final activeMeetings = await TrackConditionsScraperService.getActiveMeetings();
      final DateTime today = DateTime.now();
      final Map<String, List<TrackConditionRecord>> historyByName = {};
      final Map<String, int> kaiByName = {};
      final Map<String, String> latestDateByName = {};
      for (final meeting in activeMeetings) {
        final String? courseCode = _getCourseCode(meeting.courseName);
        if (courseCode == null) continue;
        try {
          final prefix8 = meetingPrefix8(courseCode, meeting.kai, today);
          final history = await _trackConditionRepo.getTrackConditionsByMeeting(prefix8);
          historyByName[meeting.courseName] = history;
          kaiByName[meeting.courseName] = meeting.kai;
          if (history.isNotEmpty) {
            latestDateByName[meeting.courseName] = history.last.date;
          }
        } catch (_) {}
      }

      // [修正] JRAのページに残った非開催会場を除くため、値がある会場同士で比べ、最新測定日が最も新しい会場から4日以内の会場だけを残す。値がまだ無い会場は公開待ちとして残す (v.2026.12.2+26120208)
      final List<String> namesWithData =
          historyByName.keys.where((name) => latestDateByName.containsKey(name)).toList();
      final Set<String> activeNamesWithData =
          selectActiveCourseNames(namesWithData, latestDateByName).toSet();
      final Map<String, List<TrackConditionRecord>> meetingRecords = {};
      for (final entry in historyByName.entries) {
        if (entry.value.isEmpty || activeNamesWithData.contains(entry.key)) {
          meetingRecords[entry.key] = entry.value;
        }
      }

      if (mounted) {
        setState(() {
          _needsCloudSync = needsSync;
          _meetingRecords = meetingRecords;
          // [追加] 公開待ちのカードに出す回次 (v.2026.12.2+26120208)
          _meetingKai = kaiByName;
          _isSyncing = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _handleRefresh() async {
    if (!mounted) return;
    setState(() => _isSyncing = true);

    try {
      if (_needsCloudSync) {
        final cloudSyncService = CloudSyncService();
        final success = await cloudSyncService.importFromCloud();
        if (success && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('クラウドから過去データを補完しました'), backgroundColor: Colors.green),
          );
        }
      } else {
        await TrackConditionsScraperService.scrapeAndSave();
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_track_condition_scrape_time', DateTime.now().toIso8601String());

      // [追加] 更新のたびにサーバーの最後の実行も取り直す (v.2026.10.24+26102405)
      _loadServerRunStatus();
      // [追加] 更新のたびに JRA の開催の情報も取り直す（待たずに、取れたら差し替える） (v.2026.12.19+26121902)
      _loadJraInfo(force: true);
      await loadData();
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _needsCloudSync = false;
        });
      }
    }
  }

  // [追加] 保存してある JRA の開催の情報を読み、会場名ごとに、いちばん新しい開催日のものを _jraMeetings に入れる。読んだ保存データの中身を返す (v.2026.12.19+26121902)
  Future<JraBabaStoreData> _applyJraMeetings() async {
    final JraBabaStoreData data = await JraBabaInfoService.loadAll();
    final Map<String, JraBabaMeeting> latestByName = {};
    for (final meeting in data.meetings.values) {
      final JraBabaMeeting? current = latestByName[meeting.venueName];
      if (current == null || meeting.raceDate.compareTo(current.raceDate) > 0) {
        latestByName[meeting.venueName] = meeting;
      }
    }
    // [修正] 公式の測定ごとの馬場状態も一緒に入れる (v.2026.12.19+26121903)
    if (mounted) {
      setState(() {
        _jraMeetings = latestByName;
        _jraStates = data.states;
        // [追加] JRA発表の取り込みと表示 Step7 (v.2026.12.19+26121907)
        _jraAllMeetings = data.meetings.values.toList();
      });
    }
    return data;
  }

  // [追加] JRA の開催の情報を表示する。保存してある分で先に出し、[force] のとき、または前回の取得から2時間以上たっているときは JRA から取り直して差し替える。失敗しても何も出さない（今までの表示のまま） (v.2026.12.19+26121902)
  Future<void> _loadJraInfo({bool force = false}) async {
    try {
      final JraBabaStoreData data = await _applyJraMeetings();
      final DateTime? last = data.lastFetchedAt;
      final bool due = force || last == null || DateTime.now().difference(last).inHours >= 2;
      if (!due) return;
      final bool fetched = await JraBabaInfoService.refresh(force: force);
      if (fetched) await _applyJraMeetings();
    } catch (_) {}
  }

  // [追加] サーバー（GitHub Actions）の最後の実行を取得してヘッダーに出す (v.2026.10.24+26102405)
  Future<void> _loadServerRunStatus() async {
    final status = await ServerRunStatusService().fetchLatest();
    if (!mounted) return;
    setState(() => _serverRunStatus = status);
  }

  // [追加] ヘッダーのサーバー表示（2行: 「サーバー」＋失敗・実行中と、実行を始めた日時）。失敗は赤、最後の実行から48時間を超えたら橙 (v.2026.10.24+26102405)
  Widget _buildServerRunLabel() {
    final status = _serverRunStatus;
    final Color color = switch (ServerRunStatusService.levelOf(status, DateTime.now())) {
      ServerRunLevel.failed => Colors.redAccent,
      ServerRunLevel.stale => Colors.orangeAccent,
      ServerRunLevel.normal => Colors.white70,
      ServerRunLevel.unknown => Colors.white70,
    };
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ServerRunStatusService.headLabelOf(status),
            style: TextStyle(fontSize: 10, color: color),
          ),
          Text(
            ServerRunStatusService.timeLabelOf(status),
            style: TextStyle(fontSize: 12, color: color),
          ),
        ],
      ),
    );
  }

  // [修正] 馬場IDから会場名を出す処理は使わなくなったので、会場名から会場コード（馬場IDの5〜6桁目）を返す処理に替える。わからない会場は null (v.2026.12.2+26120208)
  String? _getCourseCode(String courseName) {
    const Map<String, String> codes = {
      '札幌': '01', '函館': '02', '福島': '03', '新潟': '04', '東京': '05',
      '中山': '06', '中京': '07', '京都': '08', '阪神': '09', '小倉': '10',
    };
    return codes[courseName];
  }

  // [追加] その開催の測定値がまだ無い会場のカード。会場名と「まだ公開されていません」だけを出す (v.2026.12.2+26120208)
  Widget _buildPendingCard(String courseName, int kai) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      elevation: 4,
      color: const Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$courseName競馬場', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(
              kai > 0 ? '第$kai回$courseName競馬の測定値はまだ公開されていません' : 'この開催の測定値はまだ公開されていません',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // [追加] 色分け案A: その会場の、測定日（YYYY-MM-DD）→ JRA 公式の馬場状態 (v.2026.12.19+26121903)
  Map<String, JraMeasurementState> _jraStatesFor(String courseName) {
    final String? code = _getCourseCode(courseName);
    if (code == null) return const <String, JraMeasurementState>{};
    return {
      for (final state in _jraStates.values)
        if (state.venueCode == code) state.date: state,
    };
  }

  // [追加] JRA発表の取り込みと表示 Step7: その会場の、開催日（YYYY-MM-DD）→ JRA 発表の芝・ダートの馬場状態 (v.2026.12.19+26121907)
  Map<String, JraDayGoing> _jraDayGoingsFor(String courseName) {
    final String? code = _getCourseCode(courseName);
    if (code == null) return const <String, JraDayGoing>{};
    return latestJraGoingByDate(_jraAllMeetings, code);
  }

  // [追加] カードの下に出す「開催の情報」。保存してある開催が、カードの開催（回次）と同じときだけ出す。無ければ null (v.2026.12.19+26121902)
  Widget? _buildJraPanel(String courseName) {
    final JraBabaMeeting? meeting = _jraMeetings[courseName];
    if (meeting == null) return null;
    final int kai = _meetingKai[courseName] ?? 0;
    if (kai > 0 && meeting.kai != kai) return null;
    return JraMeetingInfoPanel(
      key: ValueKey('jra_$courseName'),
      meeting: meeting,
      today: DateTime.now(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // [修正] タイトルの右（赤枠の位置）にサーバー（GitHub Actions）の最後の実行日時を出す (v.2026.10.24+26102405)
        title: Row(
          children: [
            const Text('馬場状態'),
            const SizedBox(width: 12),
            Flexible(child: _buildServerRunLabel()),
          ],
        ),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Center(
              child: Text(
                '最終更新: $_lastUpdatedTime',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ),
          if (_isSyncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.0),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                ),
              ),
            )
          else
            Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  icon: Icon(
                    _needsCloudSync ? Icons.cloud_download : Icons.refresh,
                    color: _needsCloudSync ? Colors.redAccent : Colors.white,
                  ),
                  onPressed: _handleRefresh,
                ),
                if (_needsCloudSync)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                      ),
                      constraints: const BoxConstraints(minWidth: 8, minHeight: 8),
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: Stack(
        children: [
          const Positioned.fill(
            child: CustomBackground(
              overallBackgroundColor: Color.fromRGBO(231, 234, 234, 1.0),
              stripeColor: Color.fromRGBO(219, 234, 234, 0.6),
              fillColor: Color.fromRGBO(172, 234, 231, 1.0),
            ),
          ),
          if (_meetingRecords.isEmpty && !_isSyncing)
            const Center(
              child: Text(
                '現在開催中の馬場状態データがありません',
                style: TextStyle(color: Colors.black54),
              ),
            )
          else
            RefreshIndicator(
              onRefresh: _handleRefresh,
              child: Builder(
                builder: (context) {
                  // [修正] JRA のページの会場の順のまま、値がある開催はカード、まだ無い開催は公開待ちのカードを出す。カードは会場名をキーにする (v.2026.12.2+26120208)
                  final courseNames = _meetingRecords.keys.toList();
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    itemCount: courseNames.length,
                    itemBuilder: (context, index) {
                      final courseName = courseNames[index];
                      final history = _meetingRecords[courseName]!;
                      // [修正] カードの下に JRA の開催の情報（折りたたみ）を足す。公開待ちのカードにも出す (v.2026.12.19+26121902)
                      final Widget card = history.isEmpty
                          ? _buildPendingCard(courseName, _meetingKai[courseName] ?? 0)
                          : TrackConditionCard(
                              key: ValueKey(courseName),
                              meetingHistory: history,
                              lastUpdatedTime: _lastUpdatedTime,
                              // [追加] 色分け案A: JRA 公式の測定ごとの馬場状態 (v.2026.12.19+26121903)
                              officialStates: _jraStatesFor(courseName),
                              // [追加] JRA発表の取り込みと表示 Step7: カード上部の「JRA発表」の行 (v.2026.12.19+26121907)
                              jraDayGoings: _jraDayGoingsFor(courseName),
                            );
                      final Widget? jraPanel = _buildJraPanel(courseName);
                      if (jraPanel == null) return card;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [card, jraPanel],
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
