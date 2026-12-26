import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/desktop/desktop_ports.dart';
import 'package:asmr_sync/main.dart';
import 'package:asmr_sync/update/app_update_controller.dart';
import 'package:asmr_sync/update/app_updater.dart';
import 'package:asmr_sync/update/app_version.dart';
import 'package:asmr_sync/update/update_preference_store.dart';

const bool _captureEnabled = bool.fromEnvironment('CAPTURE_SCREENSHOTS');
const Size _viewportSize = Size(1280, 800);

class _PassThroughHttpOverrides extends HttpOverrides {}

class _InMemoryUpdatePreferenceStore implements UpdatePreferenceStore {
  UpdatePreferences _prefs = const UpdatePreferences();

  @override
  Future<UpdatePreferences> load() async => _prefs;

  @override
  Future<void> save(UpdatePreferences preferences) async {
    _prefs = preferences;
  }
}

class _ShowcaseUpdateGateway implements AppUpdateGateway {
  _ShowcaseUpdateGateway(this._release);

  final AppUpdateRelease _release;

  @override
  Future<AppUpdateRelease> fetchLatestRelease({
    required String repository,
    String? githubToken,
  }) async {
    return _release;
  }

  @override
  Future<StagedUpdatePackage> downloadAndStageRelease({
    required AppUpdateRelease release,
    required String tempDirectory,
    String? githubToken,
    UpdateCancellationToken? cancellationToken,
    void Function(int receivedBytes, int totalBytes)? onDownloadProgress,
    void Function(AppUpdateStatus stage)? onStageChanged,
  }) async {
    throw const AppUpdateException('showcase only');
  }

  @override
  Future<void> launchUpdateInstaller({
    required StagedUpdatePackage staged,
    required String targetProgramDir,
    required String executablePath,
    required int currentPid,
  }) async {}

  @override
  Future<void> openReleasePage(String url) async {}
}

class _ShowcaseAppController extends AppController {
  _ShowcaseAppController(this._state);

  AppState _state;

  @override
  AppState get state => _state;

  @override
  Future<void> initialize() async {}

  @override
  void setLibraryRootDraft(String value) {
    _state = _state.copyWith(libraryRoot: value);
    notifyListeners();
  }

  @override
  void setFinalizeDirectoryDraft(String value) {}

  @override
  Future<void> saveSettings() async {}

  @override
  Future<void> login({required String name, required String password}) async {}

  @override
  Future<void> logout() async {}

  @override
  void setDiscoveryQueryDraft(String value) {}

  @override
  Future<void> submitDiscovery() async {}

  @override
  void setDiscoveryFeed(DiscoveryFeedKind feed) {
    _state = _state.copyWith(discoveryFeed: feed);
    notifyListeners();
  }

  @override
  Future<void> openWorkResult(String workId) async {}

  @override
  void closeWorkDetail() {}

  @override
  Future<void> startSelectedWorkDownload() async {}

  @override
  Future<void> cancelActiveDownload() async {}

  @override
  Future<void> pauseDownload(String taskId) async {}

  @override
  Future<void> resumeDownload(String taskId) async {}

  @override
  Future<void> restartDownload(String taskId) async {}

  @override
  Future<void> cancelDownload(String taskId) async {}

  @override
  Future<void> pauseAllDownloads() async {}

  @override
  Future<void> resumeAllDownloads() async {}

  @override
  Future<void> retryAllFailedDownloads() async {}

  @override
  Future<int> clearCompletedDownloads() async => 0;

  @override
  Future<bool> quickDownloadWork(String workId) async => true;

  @override
  Future<void> saveAutomaticSource(AutomaticSourceConfig config) async {}

  @override
  Future<void> previewAutomaticSources() async {}
}

Future<void> _loadRealFonts() async {
  // 1. Load Material Icons from Flutter SDK cache so all Icon widgets render cleanly.
  final flutterRoot = _resolveFlutterRoot();
  if (flutterRoot != null) {
    final sep = Platform.pathSeparator;
    final materialCandidates = <String>[
      '$flutterRoot${sep}bin${sep}cache${sep}artifacts${sep}material_fonts${sep}materialicons-regular.otf',
      '$flutterRoot${sep}bin${sep}cache${sep}artifacts${sep}material_fonts${sep}MaterialIcons-Regular.otf',
    ];
    for (final path in materialCandidates) {
      final file = File(path);
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        final loader = FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
        await loader.load();
        break;
      }
    }
  }

  // 2. Load real CJK font (Microsoft YaHei UI on Windows, with clean fallbacks).
  final fontFiles = <String>[
    r'C:\Windows\Fonts\NotoSansSC-Regular.ttf',
    r'C:\Windows\Fonts\Noto Sans SC (TrueType).otf',
    r'C:\Windows\Fonts\msyh.ttc',
    r'C:\Windows\Fonts\simhei.ttf',
  ];
  final boldCandidates = <String>[
    r'C:\Windows\Fonts\Noto Sans SC Bold (TrueType).otf',
    r'C:\Windows\Fonts\msyhbd.ttc',
  ];

  Uint8List? regularBytes;
  for (final path in fontFiles) {
    final file = File(path);
    if (file.existsSync()) {
      regularBytes = await file.readAsBytes();
      break;
    }
  }
  Uint8List? boldBytes;
  for (final path in boldCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      boldBytes = await file.readAsBytes();
      break;
    }
  }

  if (regularBytes != null) {
    for (final family in const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'Segoe UI',
      'Noto Sans CJK SC',
      'Roboto',
    ]) {
      final loader = FontLoader(family)
        ..addFont(Future<ByteData>.value(ByteData.sublistView(regularBytes)));
      if (boldBytes != null) {
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(boldBytes)));
      }
      await loader.load();
    }
  }
}

String? _resolveFlutterRoot() {
  final envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.trim().isNotEmpty) {
    return envRoot.trim();
  }
  final pathEnv = Platform.environment['PATH'] ?? '';
  for (final entry in pathEnv.split(';')) {
    final trimmed = entry.trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final dir = Directory(trimmed);
    if (File('${dir.path}${Platform.pathSeparator}flutter.bat').existsSync()) {
      return dir.parent.path;
    }
  }
  return null;
}

Future<Uint8List> _renderCoverPng({
  required Color topColor,
  required Color bottomColor,
  required String label,
  required String subtitle,
}) async {
  const width = 240.0;
  const height = 240.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

  final bgPaint = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, 0),
      const Offset(width, height),
      <Color>[topColor, bottomColor],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), bgPaint);

  // Subtle geometric rings for visual depth.
  final ringPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..color = Colors.white.withValues(alpha: 0.22);
  canvas.drawCircle(const Offset(192, 52), 54, ringPaint);
  canvas.drawCircle(const Offset(192, 52), 34, ringPaint);
  canvas.drawCircle(
    const Offset(42, 200),
    68,
    Paint()..color = Colors.white.withValues(alpha: 0.1),
  );

  // Label badge.
  final badgeRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(18, 18, 124, 30),
    const Radius.circular(8),
  );
  canvas.drawRRect(
    badgeRect,
    Paint()..color = Colors.black.withValues(alpha: 0.26),
  );
  final labelPainter = TextPainter(
    text: TextSpan(
      text: label,
      style: const TextStyle(
        fontFamily: 'Microsoft YaHei UI',
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 112);
  labelPainter.paint(canvas, const Offset(28, 22));

  // Decorative waveform bars.
  final barPaint = Paint()..color = Colors.white.withValues(alpha: 0.72);
  const heights = <double>[22, 42, 66, 36, 78, 52, 28, 60, 38, 20];
  for (var i = 0; i < heights.length; i++) {
    final h = heights[i];
    final x = 22.0 + i * 20.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 140 - h / 2, 10, h),
        const Radius.circular(5),
      ),
      barPaint,
    );
  }

  final subPainter = TextPainter(
    text: TextSpan(
      text: subtitle,
      style: TextStyle(
        fontFamily: 'Microsoft YaHei UI',
        color: Colors.white.withValues(alpha: 0.92),
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: 204);
  subPainter.paint(canvas, const Offset(20, 198));

  final picture = recorder.endRecording();
  final image = await picture.toImage(width.toInt(), height.toInt());
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return byteData!.buffer.asUint8List();
}

Future<void> _captureBoundary(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outputPath,
) async {
  // Give loopback HTTP cover images time to fetch, decode, and paint.
  for (var attempt = 0; attempt < 5; attempt++) {
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  }
  await tester.pumpAndSettle();

  final renderObject = boundaryKey.currentContext?.findRenderObject();
  if (renderObject is! RenderRepaintBoundary) {
    throw StateError('RepaintBoundary not found for $outputPath');
  }

  await tester.runAsync(() async {
    final image = await renderObject.toImage(pixelRatio: 1.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw StateError('Failed to encode PNG bytes for $outputPath');
    }
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
  });
}

void main() {
  testWidgets(
    'capture real AsmrSyncApp UI screenshots for README',
    (tester) async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final covers = <String, Uint8List>{};
        HttpServer? server;
        await tester.runAsync(() async {
          await _loadRealFonts();
          covers['RJ01700554'] = await _renderCoverPng(
            topColor: const Color(0xFF2D6A5B),
            bottomColor: const Color(0xFF52947E),
            label: 'RJ01700554',
            subtitle: '雨夜白噪音与助眠',
          );
          covers['RJ01712088'] = await _renderCoverPng(
            topColor: const Color(0xFF3E5678),
            bottomColor: const Color(0xFF6B89B0),
            label: 'RJ01712088',
            subtitle: '海风咖啡馆 · 双声道',
          );
          covers['RJ01724501'] = await _renderCoverPng(
            topColor: const Color(0xFF7B5742),
            bottomColor: const Color(0xFFB38564),
            label: 'RJ01724501',
            subtitle: '林间木屋雨声集',
          );
          covers['RJ01738910'] = await _renderCoverPng(
            topColor: const Color(0xFF5B4D74),
            bottomColor: const Color(0xFF8B78AC),
            label: 'RJ01738910',
            subtitle: '深夜书房陪伴电台',
          );
          server = await HttpServer.bind('127.0.0.1', 0);
          server!.listen((request) async {
            final name = request.uri.pathSegments.isEmpty
                ? ''
                : request.uri.pathSegments.last.replaceAll('.png', '');
            final bytes = covers[name];
            if (bytes == null) {
              request.response.statusCode = 404;
              await request.response.close();
              return;
            }
            request.response.persistentConnection = false;
            request.response.headers.contentType = ContentType('image', 'png');
            request.response.contentLength = bytes.length;
            request.response.add(bytes);
            await request.response.close();
          });
        });
        addTearDown(() async {
          await server?.close(force: true);
        });

        String coverUrl(String workId) =>
            'http://127.0.0.1:${server!.port}/covers/$workId.png';

        tester.view.physicalSize = _viewportSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final nextRunUtc =
            DateTime.utc(2026, 12, 26, 19, 0).millisecondsSinceEpoch ~/ 1000;

        final showcaseState = AppState(
          initialized: true,
          libraryRoot: r'D:\Media\Kikoeru\ASMR',
          dataDirectory: r'D:\Apps\asmr-sync\data',
          tempDirectory: r'D:\Apps\asmr-sync\temp',
          databasePath: r'D:\Apps\asmr-sync\data\asmr_sync.sqlite3',
          logsDirectory: r'D:\Apps\asmr-sync\data\logs',
          libraryStorageInfo: const LibraryStorageInfo(
            exists: true,
            availableBytes: 428 * 1024 * 1024 * 1024,
            downloadedWorkCount: 186,
          ),
          accountStatus: AccountStatus.authenticated,
          accountUserName: 'demo_user',
          autoStartEnabled: true,
          autoStartEffectiveState: AutoStartEffectiveState.enabled,
          autoStartStatusMessage: '登录 Windows 后自动启动已开启',
          notificationsEnabled: true,
          logRetentionDays: 30,
          maxConcurrentWorks: 2,
          filesPerWork: 4,
          timeoutSeconds: 180,
          speedLimitBytesPerSecond: 12 * 1024 * 1024,
          maxRetries: 3,
          automaticScheduleStatus: AutomaticScheduleStatus(
            config: const AutomaticScheduleConfig(
              enabled: true,
              timeOfDay: '03:00',
              timezone: 'Asia/Shanghai',
              maxNewWorksPerDay: 5,
              maxDownloadBytesPerDay: 20 * 1024 * 1024 * 1024,
            ),
            nextRunAtEpochSeconds: nextRunUtc,
            usage: const AutomaticBudgetUsage(
              day: '2026-12-26',
              newWorksStarted: 2,
              downloadedBytes: 6 * 1024 * 1024 * 1024,
            ),
          ),
          popularPage: 1,
          popularHasMore: true,
          popularWorks: [
            WorkSummaryView(
              workId: 'RJ01700554',
              title: '雨夜白噪音与温柔助眠耳语（带双语字幕）',
              circle: '静谧声坊',
              coverUrl: coverUrl('RJ01700554'),
              hasSubtitle: true,
              isDownloaded: false,
            ),
            WorkSummaryView(
              workId: 'RJ01712088',
              title: '海风咖啡馆：午后窗边雨声与咖啡研磨声',
              circle: '潮汐工作室',
              coverUrl: coverUrl('RJ01712088'),
              hasSubtitle: true,
              isDownloaded: true,
            ),
            WorkSummaryView(
              workId: 'RJ01724501',
              title: '林间木屋壁炉劈啪声与轻柔翻书声',
              circle: '山谷声景',
              coverUrl: coverUrl('RJ01724501'),
              hasSubtitle: true,
              isDownloaded: false,
            ),
            WorkSummaryView(
              workId: 'RJ01738910',
              title: '深夜书房陪伴电台：钢笔书写与轻音乐',
              circle: '夜灯社团',
              coverUrl: coverUrl('RJ01738910'),
              hasSubtitle: false,
              isDownloaded: false,
            ),
          ],
          automaticSources: const [
            AutomaticSourceConfig(
              kind: AutomaticSourceKind.popular,
              enabled: true,
              topN: 100,
              pageStart: 1,
              pageEnd: 3,
              filters: AutomaticSourceFilterConfig(
                subtitleOnly: true,
                ageCategories: ['general', 'r15'],
                releaseFrom: '2026-01-01',
                minRating: 4.5,
                minSales: 500,
              ),
            ),
            AutomaticSourceConfig(
              kind: AutomaticSourceKind.recommended,
              enabled: true,
              topN: 50,
              pageStart: 1,
              pageEnd: 2,
            ),
          ],
          automaticPreview: AutomaticSourcePreview(
            candidates: [
              AutomaticCandidate(
                source: AutomaticSourceKind.popular,
                sourceKey: 'popular-RJ01700554',
                sourceLabel: '热门来源',
                sourceRank: 1,
                workId: 'RJ01700554',
                title: '雨夜白噪音与温柔助眠耳语（带双语字幕）',
                circle: '静谧声坊',
                coverUrl: coverUrl('RJ01700554'),
                hasSubtitle: true,
                tags: const ['助眠', '雨声'],
                voiceActors: const ['示例声优'],
                status: AutomaticCandidateStatus.included,
                filterReasons: const [],
                excludedFiles: const [],
                estimatedSizeBytes: 684 * 1024 * 1024,
                sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
              ),
              AutomaticCandidate(
                source: AutomaticSourceKind.popular,
                sourceKey: 'popular-RJ01724501',
                sourceLabel: '热门来源',
                sourceRank: 2,
                workId: 'RJ01724501',
                title: '林间木屋壁炉劈啪声与轻柔翻书声',
                circle: '山谷声景',
                coverUrl: coverUrl('RJ01724501'),
                hasSubtitle: true,
                tags: const ['壁炉', '自然音'],
                voiceActors: const [],
                status: AutomaticCandidateStatus.included,
                filterReasons: const [],
                excludedFiles: const [],
                estimatedSizeBytes: 412 * 1024 * 1024,
                sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
              ),
            ],
            sources: const [
              AutomaticSourceResult(
                kind: AutomaticSourceKind.popular,
                sourceKey: 'popular',
                sourceLabel: '热门来源',
                state: AutomaticSourcePreviewState.ready,
                candidateCount: 2,
              ),
            ],
            accountStatus: AccountStatus.authenticated,
            accountUserName: 'demo_user',
          ),
          workMetadataById: {
            'RJ01700554': WorkMetadataBrief(
              workId: 'RJ01700554',
              title: '雨夜白噪音与温柔助眠耳语（带双语字幕）',
              coverUrl: coverUrl('RJ01700554'),
              circle: '静谧声坊',
            ),
            'RJ01712088': WorkMetadataBrief(
              workId: 'RJ01712088',
              title: '海风咖啡馆：午后窗边雨声与咖啡研磨声',
              coverUrl: coverUrl('RJ01712088'),
              circle: '潮汐工作室',
            ),
            'RJ01724501': WorkMetadataBrief(
              workId: 'RJ01724501',
              title: '林间木屋壁炉劈啪声与轻柔翻书声',
              coverUrl: coverUrl('RJ01724501'),
              circle: '山谷声景',
            ),
            'RJ01738910': WorkMetadataBrief(
              workId: 'RJ01738910',
              title: '深夜书房陪伴电台：钢笔书写与轻音乐',
              coverUrl: coverUrl('RJ01738910'),
              circle: '夜灯社团',
            ),
          },
          downloadTasks: const [
            DownloadTaskView(
              taskId: 'task-1',
              workId: 'RJ01700554',
              state: DownloadTaskState.downloading,
              currentFilePath: '01_本篇/02_雨夜低语.mp3',
              completedFiles: 4,
              totalFiles: 8,
              transferredBytes: 420 * 1024 * 1024,
              totalBytes: 684 * 1024 * 1024,
              currentFileBytes: 64 * 1024 * 1024,
              currentFileSizeBytes: 112 * 1024 * 1024,
              activeFiles: 2,
              retryAttempt: 0,
              maxRetries: 3,
              speedBytesPerSecond: 6 * 1024 * 1024,
            ),
            DownloadTaskView(
              taskId: 'task-2',
              workId: 'RJ01724501',
              state: DownloadTaskState.queued,
              completedFiles: 0,
              totalFiles: 6,
              transferredBytes: 0,
              totalBytes: 412 * 1024 * 1024,
              currentFileBytes: 0,
              currentFileSizeBytes: 0,
              activeFiles: 0,
              retryAttempt: 0,
              maxRetries: 3,
            ),
            DownloadTaskView(
              taskId: 'task-3',
              workId: 'RJ01712088',
              state: DownloadTaskState.completed,
              completedFiles: 5,
              totalFiles: 5,
              transferredBytes: 356 * 1024 * 1024,
              totalBytes: 356 * 1024 * 1024,
              currentFileBytes: 0,
              currentFileSizeBytes: 0,
              activeFiles: 0,
              retryAttempt: 0,
              maxRetries: 3,
            ),
            DownloadTaskView(
              taskId: 'task-4',
              workId: 'RJ01738910',
              state: DownloadTaskState.failed,
              completedFiles: 1,
              totalFiles: 4,
              transferredBytes: 98 * 1024 * 1024,
              totalBytes: 280 * 1024 * 1024,
              currentFileBytes: 0,
              currentFileSizeBytes: 0,
              activeFiles: 0,
              retryAttempt: 3,
              maxRetries: 3,
              errorCode: 'download_network_error',
              errorMessage: 'network error',
            ),
          ],
        );

        final fakeRelease = AppUpdateRelease(
          version: '1.2.0',
          tagName: 'v1.2.0',
          name: 'ASMR Sync v1.2.0',
          releaseNotes:
              '### 更新亮点\n'
              '- 新增 Windows 单实例保护与托盘快速唤起\n'
              '- 首页与搜索结果对齐 P1 卡片与批量操作体验\n'
              '- 应用内更新支持下载取消、跳过此版本与后台提醒\n'
              '- 自动捕获真实 UI 截图并同步至 README',
          publishedAt: DateTime.utc(2026, 12, 26, 4, 30),
          htmlUrl: 'https://github.com/0ZAWSZE0/asmr-sync/releases/tag/v1.1.0',
          assetName: 'asmr-sync-1.2.0-windows-x64.zip',
          assetDownloadUrl:
              'https://github.com/0ZAWSZE0/asmr-sync/releases/download/v1.2.0/asmr-sync-1.2.0-windows-x64.zip',
          assetApiUrl:
              'https://api.github.com/repos/0ZAWSZE0/asmr-sync/releases/assets/1',
          assetSizeBytes: 18 * 1024 * 1024,
        );

        final appController = _ShowcaseAppController(showcaseState);
        final updateController = AppUpdateController(
          gateway: _ShowcaseUpdateGateway(fakeRelease),
          preferenceStore: _InMemoryUpdatePreferenceStore(),
          programDirectory: r'D:\Apps\asmr-sync',
          executablePath: r'D:\Apps\asmr-sync\asmr_sync.exe',
          currentVersion: kAppVersion,
          enableAutoCheckOnStartup: true,
        );
        addTearDown(appController.dispose);
        addTearDown(updateController.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: AsmrSyncApp(
              controller: appController,
              updateController: updateController,
              initialThemeMode: ThemeMode.light,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Home page (light mode, banner visible).
        await _captureBoundary(
          tester,
          boundaryKey,
          'docs/screenshots/01-home.png',
        );

        // 2. Discovery page.
        await tester.tap(find.text('发现'));
        await tester.pumpAndSettle();
        await _captureBoundary(
          tester,
          boundaryKey,
          'docs/screenshots/02-discovery.png',
        );

        // 3. Downloads page.
        await tester.tap(find.text('下载'));
        await tester.pumpAndSettle();
        await _captureBoundary(
          tester,
          boundaryKey,
          'docs/screenshots/03-downloads.png',
        );

        // 4. Rules page (popular & recommended tab).
        await tester.tap(find.text('规则'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('热门与推荐'));
        await tester.pumpAndSettle();
        await _captureBoundary(
          tester,
          boundaryKey,
          'docs/screenshots/04-rules.png',
        );

        // 5. Settings -> Storage & Account (light mode).
        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();
        await _captureBoundary(
          tester,
          boundaryKey,
          'docs/screenshots/05-settings-storage.png',
        );

        // 6. Switch to dark mode and capture Settings -> Updates.
        await tester.tap(find.text('外观与系统'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('深色'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('版本更新'));
        await tester.pumpAndSettle();
        await _captureBoundary(
          tester,
          boundaryKey,
          'docs/screenshots/06-settings-update-dark.png',
        );
        // Drain any idle HTTP keep-alive timers from image loading.
        await tester.pump(const Duration(seconds: 20));
      }, _PassThroughHttpOverrides());
    },
    skip: !_captureEnabled,
  );
}
