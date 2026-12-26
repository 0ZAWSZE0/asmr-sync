import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';
import 'package:asmr_sync/update/app_update_controller.dart';
import 'package:asmr_sync/update/app_updater.dart';
import 'package:asmr_sync/update/app_version.dart';
import 'package:asmr_sync/update/sha256.dart';
import 'package:asmr_sync/update/update_preference_store.dart';

class _MinimalAppController extends AppController {
  _MinimalAppController();

  final AppState _state = const AppState(initialized: true);

  @override
  AppState get state => _state;

  @override
  Future<void> initialize() async {}

  @override
  void setLibraryRootDraft(String value) {}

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
  Future<void> openWorkResult(String workId) async {}

  @override
  void closeWorkDetail() {}

  @override
  Future<void> startSelectedWorkDownload() async {}

  @override
  Future<void> cancelActiveDownload() async {}
}

class _FakeUpdateGateway implements AppUpdateGateway {
  AppUpdateRelease? releaseToReturn;
  AppUpdateException? fetchError;
  AppUpdateException? downloadError;
  Completer<void>? downloadGate;
  int fetchCalls = 0;
  int downloadCalls = 0;
  int installCalls = 0;
  String? openedUrl;
  String? lastTokenSeen;
  StagedUpdatePackage? lastInstalledPackage;
  UpdateCancellationToken? lastCancellationToken;

  @override
  Future<AppUpdateRelease> fetchLatestRelease({
    required String repository,
    String? githubToken,
  }) async {
    fetchCalls++;
    lastTokenSeen = githubToken;
    if (fetchError != null) {
      throw fetchError!;
    }
    return releaseToReturn!;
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
    downloadCalls++;
    lastTokenSeen = githubToken;
    lastCancellationToken = cancellationToken;
    if (downloadError != null) {
      throw downloadError!;
    }
    onStageChanged?.call(AppUpdateStatus.downloading);
    onDownloadProgress?.call(512, 1024);
    if (downloadGate != null) {
      cancellationToken?.addListener(() {
        if (!downloadGate!.isCompleted) {
          downloadGate!.completeError(const AppUpdateCancelledException());
        }
      });
      await downloadGate!.future;
    }
    if (cancellationToken?.isCancelled == true) {
      throw const AppUpdateCancelledException();
    }
    onDownloadProgress?.call(1024, 1024);
    onStageChanged?.call(AppUpdateStatus.verifying);
    onStageChanged?.call(AppUpdateStatus.extracting);
    return StagedUpdatePackage(
      release: release,
      stagedPackageDir: '$tempDirectory/_update/${release.version}/extracted/asmr-sync',
      stageVersionDir: '$tempDirectory/_update/${release.version}',
    );
  }

  @override
  Future<void> launchUpdateInstaller({
    required StagedUpdatePackage staged,
    required String targetProgramDir,
    required String executablePath,
    required int currentPid,
  }) async {
    installCalls++;
    lastInstalledPackage = staged;
  }

  @override
  Future<void> openReleasePage(String url) async {
    openedUrl = url;
  }
}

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

Future<void> _createZipFromDirectory(String sourceDir, String zipPath) async {
  String esc(String value) => value.replaceAll("'", "''");
  final command =
      "Add-Type -AssemblyName System.IO.Compression.FileSystem; "
      "[System.IO.Compression.ZipFile]::CreateFromDirectory('${esc(sourceDir)}', '${esc(zipPath)}')";
  final result = await Process.run('powershell.exe', <String>[
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    command,
  ]);
  if (result.exitCode != 0) {
    throw StateError('Failed to create test ZIP: ${result.stderr}');
  }
}

void main() {
  test('kAppVersion matches pubspec.yaml and rust/Cargo.toml versions', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final pubspecMatch = RegExp(
      r'^version:\s*([^\s+]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(pubspecMatch, isNotNull);
    expect(kAppVersion, pubspecMatch!.group(1));

    final cargoToml = File('rust/Cargo.toml').readAsStringSync();
    final cargoMatch = RegExp(
      r'^\[package\][\s\S]*?^version\s*=\s*"([^"]+)"',
      multiLine: true,
    ).firstMatch(cargoToml);
    expect(cargoMatch, isNotNull);
    expect(cargoMatch!.group(1), pubspecMatch.group(1));
  });

  group('SemanticVersion comparison', () {
    test('compares standard, prefixed, build metadata, and prerelease', () {
      expect(compareSemanticVersions('1.0.0', 'v1.0.0+1'), 0);
      expect(compareSemanticVersions('v1.0.1', '1.0.0'), greaterThan(0));
      expect(compareSemanticVersions('1.2.0', '1.1.9'), greaterThan(0));
      expect(compareSemanticVersions('2.0.0', '1.99.99'), greaterThan(0));
      expect(compareSemanticVersions('1.0.1-beta.1', '1.0.1'), lessThan(0));
      expect(
        compareSemanticVersions('1.0.1-beta.2', '1.0.1-beta.10'),
        lessThan(0),
      );
      expect(
        compareSemanticVersions('1.0.1-alpha', '1.0.1-beta'),
        lessThan(0),
      );
      expect(
        compareSemanticVersions('1.0.1-1', '1.0.1-alpha'),
        lessThan(0),
      );

      expect(isVersionNewer(current: '1.0.0', candidate: 'v1.0.1'), isTrue);
      expect(isVersionNewer(current: '1.0.0', candidate: '1.0.0+5'), isFalse);
      expect(isVersionNewer(current: '1.1.0', candidate: '1.0.9'), isFalse);
      expect(
        isVersionNewer(current: '1.0.0', candidate: 'invalid-tag'),
        isFalse,
      );
    });
  });

  group('SHA-256 helper', () {
    test('matches standard NIST test vectors', () {
      expect(
        computeBytesSha256Hex(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        computeBytesSha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        computeBytesSha256Hex(
          utf8.encode(
            'abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu',
          ),
        ),
        'cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1',
      );
    });

    test('streams file hash and parses sha256 file format', () async {
      final dir = await Directory.systemTemp.createTemp('asmr-sync-sha-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}payload.bin');
      await file.writeAsBytes(List<int>.generate(2048, (i) => i % 251));
      final bytesHash = computeBytesSha256Hex(await file.readAsBytes());
      final fileHash = await computeFileSha256Hex(file);
      expect(fileHash, bytesHash);

      final parsed = parseSha256FileContent(
        '${fileHash.toUpperCase()}  asmr-sync-1.0.1-windows-x64.zip\r\n',
      );
      expect(parsed, fileHash);
      expect(parseSha256FileContent('no hash here'), isNull);
    });
  });

  group('UpdatePreferenceStore', () {
    test('returns defaults when missing or corrupt and round-trips values',
        () async {
      final dir = await Directory.systemTemp.createTemp('asmr-sync-upd-pref-');
      addTearDown(() => dir.delete(recursive: true));
      final store = UpdatePreferenceStore(dataDirectory: dir.path);

      final missing = await store.load();
      expect(missing.autoCheckOnStartup, isTrue);
      expect(missing.hasGitHubToken, isFalse);
      expect(missing.repository, kDefaultUpdateRepository);

      await store.save(
        const UpdatePreferences(
          autoCheckOnStartup: false,
          githubToken: 'ghp_secret123',
          repository: 'owner/repo',
          skippedVersion: '1.2.3',
        ),
      );
      final loaded = await store.load();
      expect(loaded.autoCheckOnStartup, isFalse);
      expect(loaded.githubToken, 'ghp_secret123');
      expect(loaded.hasGitHubToken, isTrue);
      expect(loaded.repository, 'owner/repo');
      expect(loaded.skippedVersion, '1.2.3');

      final rawFile = File(
        '${dir.path}${Platform.pathSeparator}update_preferences.json',
      );
      await rawFile.writeAsString('{broken json');
      final fallback = await store.load();
      expect(fallback.autoCheckOnStartup, isTrue);
      expect(fallback.hasGitHubToken, isFalse);
    });
  });

  group('GitHubReleaseUpdateGateway', () {
    test('fetches release, maps errors, strips Auth on cross-host redirect, verifies SHA-256, and stages',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('asmr-sync-gw-');
      addTearDown(() => tempDir.delete(recursive: true));
      final sep = Platform.pathSeparator;

      // Build a real portable zip fixture.
      final pkgSrcRoot = Directory('${tempDir.path}${sep}pkg-src');
      final pkgDir = Directory('${pkgSrcRoot.path}${sep}asmr-sync');
      await Directory('${pkgDir.path}${sep}data${sep}flutter_assets')
          .create(recursive: true);
      await File('${pkgDir.path}${sep}asmr_sync.exe').writeAsString('exe-v1.1.0');
      await File('${pkgDir.path}${sep}asmr_sync_core.dll')
          .writeAsString('dll-v1.1.0');
      await File('${pkgDir.path}${sep}data${sep}app.so')
          .writeAsString('app-so-v1.1.0');
      await File('${pkgDir.path}${sep}data${sep}icudtl.dat')
          .writeAsString('icu-v1.1.0');
      await File(
        '${pkgDir.path}${sep}data${sep}flutter_assets${sep}AssetManifest.bin',
      ).writeAsString('assets-v1.1.0');

      final zipPath = '${tempDir.path}${sep}asmr-sync-1.1.0-windows-x64.zip';
      await _createZipFromDirectory(pkgSrcRoot.path, zipPath);
      final zipBytes = await File(zipPath).readAsBytes();
      final validSha = computeBytesSha256Hex(zipBytes);

      String? authHeaderOnCdn;
      final cdnServer = await HttpServer.bind('localhost', 0);
      addTearDown(cdnServer.close);
      cdnServer.listen((request) async {
        authHeaderOnCdn = request.headers.value(HttpHeaders.authorizationHeader);
        if (request.uri.path == '/asset.zip') {
          request.response.headers.contentType =
              ContentType('application', 'zip');
          request.response.contentLength = zipBytes.length;
          request.response.add(zipBytes);
          await request.response.close();
        } else {
          request.response.statusCode = 404;
          await request.response.close();
        }
      });

      var apiMode = 'ok';
      var checksumText = '$validSha  asmr-sync-1.1.0-windows-x64.zip\n';
      final apiServer = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(apiServer.close);
      apiServer.listen((request) async {
        if (request.uri.path == '/repos/0ZAWSZE0/asmr-sync/releases/latest') {
          if (apiMode == '404') {
            request.response.statusCode = 404;
            request.response.write('{"message":"Not Found"}');
          } else if (apiMode == '403') {
            request.response.statusCode = 403;
            request.response.write('{"message":"Forbidden"}');
          } else if (apiMode == 'no-asset') {
            request.response.write(
              jsonEncode({
                'tag_name': 'v1.1.0',
                'name': 'ASMR Sync v1.1.0',
                'body': 'No asset',
                'html_url': 'https://github.com/0ZAWSZE0/asmr-sync/releases/tag/v1.1.0',
                'assets': [],
              }),
            );
          } else {
            request.response.write(
              jsonEncode({
                'tag_name': 'v1.1.0',
                'name': 'ASMR Sync v1.1.0',
                'body': 'Bug fixes and improvements',
                'published_at': '2026-12-26T00:00:00Z',
                'html_url':
                    'https://github.com/0ZAWSZE0/asmr-sync/releases/tag/v1.1.0',
                'assets': [
                  {
                    'name': 'asmr-sync-1.1.0-windows-x64.zip',
                    'size': zipBytes.length,
                    'browser_download_url':
                        'http://127.0.0.1:${apiServer.port}/dl/asset.zip',
                    'url': 'http://127.0.0.1:${apiServer.port}/api/asset.zip',
                  },
                  {
                    'name': 'asmr-sync-1.1.0-windows-x64.zip.sha256',
                    'size': checksumText.length,
                    'browser_download_url':
                        'http://127.0.0.1:${apiServer.port}/dl/asset.sha256',
                    'url': 'http://127.0.0.1:${apiServer.port}/api/asset.sha256',
                  },
                ],
              }),
            );
          }
          await request.response.close();
          return;
        }
        if (request.uri.path == '/api/asset.zip') {
          expect(
            request.headers.value(HttpHeaders.authorizationHeader),
            'Bearer test-token',
          );
          expect(
            request.headers.value(HttpHeaders.acceptHeader),
            'application/octet-stream',
          );
          request.response.statusCode = 302;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://localhost:${cdnServer.port}/asset.zip',
          );
          await request.response.close();
          return;
        }
        if (request.uri.path == '/api/asset.sha256') {
          request.response.write(checksumText);
          await request.response.close();
          return;
        }
        request.response.statusCode = 404;
        await request.response.close();
      });

      final gateway = GitHubReleaseUpdateGateway(
        apiBaseUri: Uri.parse('http://127.0.0.1:${apiServer.port}'),
      );

      await HttpOverrides.runWithHttpOverrides(() async {
        apiMode = '404';
        await expectLater(
          () => gateway.fetchLatestRelease(repository: '0ZAWSZE0/asmr-sync'),
          throwsA(
            isA<AppUpdateException>().having(
              (e) => e.message,
              'message',
              contains('私有仓库'),
            ),
          ),
        );
        await expectLater(
          () => gateway.fetchLatestRelease(
            repository: '0ZAWSZE0/asmr-sync',
            githubToken: 'test-token',
          ),
          throwsA(
            isA<AppUpdateException>().having(
              (e) => e.message,
              'message',
              contains('无权访问'),
            ),
          ),
        );

        apiMode = '403';
        await expectLater(
          () => gateway.fetchLatestRelease(repository: '0ZAWSZE0/asmr-sync'),
          throwsA(
            isA<AppUpdateException>().having(
              (e) => e.message,
              'message',
              contains('速率限制'),
            ),
          ),
        );

        apiMode = 'no-asset';
        await expectLater(
          () => gateway.fetchLatestRelease(repository: '0ZAWSZE0/asmr-sync'),
          throwsA(
            isA<AppUpdateException>().having(
              (e) => e.message,
              'message',
              contains('Windows x64'),
            ),
          ),
        );

        apiMode = 'ok';
        final release = await gateway.fetchLatestRelease(
          repository: '0ZAWSZE0/asmr-sync',
          githubToken: 'test-token',
        );
        expect(release.version, '1.1.0');
        expect(release.assetName, 'asmr-sync-1.1.0-windows-x64.zip');
        expect(
          release.checksumAssetName,
          'asmr-sync-1.1.0-windows-x64.zip.sha256',
        );

        final stages = <AppUpdateStatus>[];
        var lastReceived = 0;
        final staged = await gateway.downloadAndStageRelease(
          release: release,
          tempDirectory: '${tempDir.path}${sep}temp',
          githubToken: 'test-token',
          onDownloadProgress: (received, total) => lastReceived = received,
          onStageChanged: stages.add,
        );
        expect(authHeaderOnCdn, isNull);
        expect(lastReceived, zipBytes.length);
        expect(
          stages,
          containsAllInOrder([
            AppUpdateStatus.downloading,
            AppUpdateStatus.verifying,
            AppUpdateStatus.extracting,
          ]),
        );
        expect(
          await File('${staged.stagedPackageDir}${sep}asmr_sync.exe').exists(),
          isTrue,
        );

        // Verify SHA-256 mismatch aborts and deletes corrupt zip.
        checksumText =
            '0000000000000000000000000000000000000000000000000000000000000000  asmr-sync-1.1.0-windows-x64.zip\n';
        await expectLater(
          () => gateway.downloadAndStageRelease(
            release: release,
            tempDirectory: '${tempDir.path}${sep}temp-bad',
            githubToken: 'test-token',
          ),
          throwsA(
            isA<AppUpdateException>().having(
              (e) => e.message,
              'message',
              contains('SHA-256 校验失败'),
            ),
          ),
        );
        final badZip = File(
          '${tempDir.path}${sep}temp-bad${sep}_update${sep}1.1.0$sep${release.assetName}',
        );
        expect(await badZip.exists(), isFalse);
      }, _PassThroughHttpOverrides());
    });
  });

  group('Windows apply-update.ps1 script', () {
    test('replaces runtime files while preserving user data and temp staging',
        () async {
      final root = await Directory.systemTemp.createTemp('asmr-sync-apply-');
      addTearDown(() => root.delete(recursive: true));
      final sep = Platform.pathSeparator;

      final targetDir = Directory('${root.path}${sep}target');
      final sourceDir = Directory('${root.path}${sep}stage${sep}1.1.0${sep}asmr-sync');
      final stageVersionDir = Directory('${root.path}${sep}stage${sep}1.1.0');
      await Directory('${targetDir.path}${sep}data${sep}flutter_assets')
          .create(recursive: true);
      await Directory('${targetDir.path}${sep}data${sep}logs')
          .create(recursive: true);
      await Directory('${targetDir.path}${sep}temp${sep}RJ01700554')
          .create(recursive: true);

      // Existing v1.0.0 runtime files.
      await File('${targetDir.path}${sep}asmr_sync.exe').writeAsString('old-exe');
      await File('${targetDir.path}${sep}asmr_sync_core.dll')
          .writeAsString('old-dll');
      await File('${targetDir.path}${sep}data${sep}app.so')
          .writeAsString('old-app-so');
      await File('${targetDir.path}${sep}data${sep}icudtl.dat')
          .writeAsString('old-icu');
      await File('${targetDir.path}${sep}data${sep}flutter_assets${sep}old.txt')
          .writeAsString('old-asset');

      // Existing user data that MUST be preserved.
      await File('${targetDir.path}${sep}data${sep}asmr_sync.sqlite3')
          .writeAsString('user-db');
      await File('${targetDir.path}${sep}data${sep}logs${sep}app_logs.sqlite3')
          .writeAsString('user-logs');
      await File('${targetDir.path}${sep}data${sep}ui_preferences.json')
          .writeAsString('{"theme_mode":"dark"}');
      await File('${targetDir.path}${sep}data${sep}update_preferences.json')
          .writeAsString('{"auto_check_on_startup":false}');
      await File('${targetDir.path}${sep}temp${sep}RJ01700554${sep}file.part')
          .writeAsString('partial-audio');

      // New v1.1.0 staged runtime files.
      await Directory('${sourceDir.path}${sep}data${sep}flutter_assets')
          .create(recursive: true);
      await File('${sourceDir.path}${sep}asmr_sync.exe').writeAsString('new-exe');
      await File('${sourceDir.path}${sep}asmr_sync_core.dll')
          .writeAsString('new-dll');
      await File('${sourceDir.path}${sep}data${sep}app.so')
          .writeAsString('new-app-so');
      await File('${sourceDir.path}${sep}data${sep}icudtl.dat')
          .writeAsString('new-icu');
      await File('${sourceDir.path}${sep}data${sep}flutter_assets${sep}new.txt')
          .writeAsString('new-asset');

      final scriptFile = File('${root.path}${sep}apply-update.ps1');
      final logFile = File('${root.path}${sep}last-update.log');
      await scriptFile.writeAsString(buildWindowsUpdateScript(), flush: true);

      // Start and await a short-lived dummy process so PidToWait exits immediately.
      final dummy = await Process.start('cmd.exe', <String>['/c', 'exit 0']);
      await dummy.exitCode;

      final result = await Process.run('powershell.exe', <String>[
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptFile.path,
        '-PidToWait',
        '${dummy.pid}',
        '-SourceDir',
        sourceDir.path,
        '-TargetDir',
        targetDir.path,
        '-StageVersionDir',
        stageVersionDir.path,
        '-ExePath',
        '${targetDir.path}${sep}asmr_sync.exe',
        '-LogPath',
        logFile.path,
        '-SkipRelaunch',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');

      // Runtime files updated.
      expect(
        await File('${targetDir.path}${sep}asmr_sync.exe').readAsString(),
        'new-exe',
      );
      expect(
        await File('${targetDir.path}${sep}asmr_sync_core.dll').readAsString(),
        'new-dll',
      );
      expect(
        await File('${targetDir.path}${sep}data${sep}app.so').readAsString(),
        'new-app-so',
      );
      expect(
        await File('${targetDir.path}${sep}data${sep}icudtl.dat').readAsString(),
        'new-icu',
      );
      expect(
        await File(
          '${targetDir.path}${sep}data${sep}flutter_assets${sep}old.txt',
        ).exists(),
        isFalse,
      );
      expect(
        await File(
          '${targetDir.path}${sep}data${sep}flutter_assets${sep}new.txt',
        ).readAsString(),
        'new-asset',
      );

      // User data and temp staging preserved intact.
      expect(
        await File('${targetDir.path}${sep}data${sep}asmr_sync.sqlite3')
            .readAsString(),
        'user-db',
      );
      expect(
        await File(
          '${targetDir.path}${sep}data${sep}logs${sep}app_logs.sqlite3',
        ).readAsString(),
        'user-logs',
      );
      expect(
        await File('${targetDir.path}${sep}data${sep}ui_preferences.json')
            .readAsString(),
        '{"theme_mode":"dark"}',
      );
      expect(
        await File('${targetDir.path}${sep}data${sep}update_preferences.json')
            .readAsString(),
        '{"auto_check_on_startup":false}',
      );
      expect(
        await File('${targetDir.path}${sep}temp${sep}RJ01700554${sep}file.part')
            .readAsString(),
        'partial-audio',
      );
      expect(await stageVersionDir.exists(), isFalse);
      expect(await logFile.exists(), isTrue);
    });
  });

  group('Update UI integration', () {
    testWidgets(
        'banner navigates to update tab and runs check, download, install, and prefs flow',
        (tester) async {
      final gateway = _FakeUpdateGateway()
        ..releaseToReturn = AppUpdateRelease(
          version: '1.2.0',
          tagName: 'v1.2.0',
          name: 'ASMR Sync v1.2.0',
          releaseNotes: '新增应用内自动更新功能',
          publishedAt: DateTime.utc(2026, 12, 26, 1, 0),
          htmlUrl: 'https://github.com/0ZAWSZE0/asmr-sync/releases/tag/v1.2.0',
          assetName: 'asmr-sync-1.2.0-windows-x64.zip',
          assetDownloadUrl:
              'https://github.com/0ZAWSZE0/asmr-sync/releases/download/v1.2.0/asmr-sync-1.2.0-windows-x64.zip',
          assetApiUrl:
              'https://api.github.com/repos/0ZAWSZE0/asmr-sync/releases/assets/1',
          assetSizeBytes: 1024,
        );
      var exitCallbackCalled = false;
      final updateController = AppUpdateController(
        gateway: gateway,
        preferenceStore: _InMemoryUpdatePreferenceStore(),
        programDirectory: r'C:\asmr-sync-test',
        executablePath: r'C:\asmr-sync-test\asmr_sync.exe',
        currentVersion: '1.0.0',
        enableAutoCheckOnStartup: true,
        onBeforeExitForUpdate: () async {
          exitCallbackCalled = true;
        },
      );
      final appController = _MinimalAppController();
      addTearDown(updateController.dispose);
      addTearDown(appController.dispose);

      await tester.pumpWidget(
        AsmrSyncApp(
          controller: appController,
          updateController: updateController,
        ),
      );
      await tester.pumpAndSettle();

      // Startup auto-check discovered v1.2.0 and showed top banner.
      expect(find.byKey(const Key('updateAvailableBanner')), findsOneWidget);
      expect(find.textContaining('发现新版本 v1.2.0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('goToUpdateButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('currentAppVersionText')), findsOneWidget);
      expect(find.textContaining('当前版本：v1.0.0'), findsOneWidget);
      expect(find.byKey(const Key('updateReleaseNotesText')), findsOneWidget);
      expect(find.text('新增应用内自动更新功能'), findsOneWidget);

      // Toggle auto-check switch and manage GitHub Token before installing.
      final autoCheckSwitch = find.byKey(const Key('autoCheckUpdatesSwitch'));
      await tester.ensureVisible(autoCheckSwitch);
      await tester.tap(autoCheckSwitch);
      await tester.pumpAndSettle();
      expect(updateController.state.autoCheckOnStartup, isFalse);

      // Expand the optional private-repo token section.
      final tokenExpansion = find.byKey(
        const Key('advancedUpdateTokenExpansion'),
      );
      await tester.ensureVisible(tokenExpansion);
      await tester.tap(tokenExpansion);
      await tester.pumpAndSettle();

      final tokenField = find.byKey(const Key('updateGithubTokenField'));
      await tester.ensureVisible(tokenField);
      await tester.enterText(tokenField, 'ghp_ui_token');
      await tester.tap(find.byKey(const Key('saveUpdateTokenButton')));
      await tester.pumpAndSettle();
      expect(updateController.state.hasGitHubToken, isTrue);

      await tester.tap(find.byKey(const Key('clearUpdateTokenButton')));
      await tester.pumpAndSettle();
      expect(updateController.state.hasGitHubToken, isFalse);

      // Download and stage.
      final downloadButton = find.byKey(const Key('downloadUpdateButton'));
      await tester.ensureVisible(downloadButton);
      await tester.tap(downloadButton);
      await tester.pumpAndSettle();
      expect(gateway.downloadCalls, 1);
      expect(find.byKey(const Key('installUpdateButton')), findsOneWidget);

      // Install staged update.
      final installButton = find.byKey(const Key('installUpdateButton'));
      await tester.ensureVisible(installButton);
      await tester.tap(installButton);
      await tester.pumpAndSettle();
      expect(gateway.installCalls, 1);
      expect(exitCallbackCalled, isTrue);
    });

    testWidgets(
      'supports skipping a version, unskipping, cancelling download, and background update toast callback',
      (tester) async {
        final release = AppUpdateRelease(
          version: '1.3.0',
          tagName: 'v1.3.0',
          name: 'ASMR Sync v1.3.0',
          releaseNotes: '性能优化',
          publishedAt: DateTime.utc(2026, 12, 26, 2, 0),
          htmlUrl: 'https://github.com/0ZAWSZE0/asmr-sync/releases/tag/v1.3.0',
          assetName: 'asmr-sync-1.3.0-windows-x64.zip',
          assetDownloadUrl:
              'https://github.com/0ZAWSZE0/asmr-sync/releases/download/v1.3.0/asmr-sync-1.3.0-windows-x64.zip',
          assetApiUrl:
              'https://api.github.com/repos/0ZAWSZE0/asmr-sync/releases/assets/2',
          assetSizeBytes: 1024,
        );
        final gateway = _FakeUpdateGateway()..releaseToReturn = release;
        final notifiedVersions = <String>[];
        final store = _InMemoryUpdatePreferenceStore();
        final updateController = AppUpdateController(
          gateway: gateway,
          preferenceStore: store,
          programDirectory: r'C:\asmr-sync-test',
          executablePath: r'C:\asmr-sync-test\asmr_sync.exe',
          currentVersion: '1.0.0',
          enableAutoCheckOnStartup: true,
          onBackgroundUpdateAvailable: (r) async {
            notifiedVersions.add(r.version);
          },
        );
        final appController = _MinimalAppController();
        addTearDown(updateController.dispose);
        addTearDown(appController.dispose);

        await tester.pumpWidget(
          AsmrSyncApp(
            controller: appController,
            updateController: updateController,
          ),
        );
        await tester.pumpAndSettle();

        expect(notifiedVersions, ['1.3.0']);
        expect(find.byKey(const Key('updateAvailableBanner')), findsOneWidget);

        // Skip from top banner.
        await tester.tap(find.byKey(const Key('skipUpdateVersionButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('updateAvailableBanner')), findsNothing);
        expect(updateController.state.isCurrentUpdateSkipped, isTrue);

        // Silent re-check does not re-notify or restore banner for skipped version.
        await updateController.checkForUpdates(silent: true);
        await tester.pumpAndSettle();
        expect(notifiedVersions, ['1.3.0']);
        expect(find.byKey(const Key('updateAvailableBanner')), findsNothing);

        // Navigate to Settings -> Updates and unskip.
        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('版本更新'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('updateSkippedChip')), findsOneWidget);

        final unskipButton = find.byKey(const Key('unskipUpdateButton'));
        await tester.ensureVisible(unskipButton);
        await tester.tap(unskipButton);
        await tester.pumpAndSettle();
        expect(updateController.state.isCurrentUpdateSkipped, isFalse);
        expect(find.byKey(const Key('updateAvailableBanner')), findsOneWidget);

        // Start a download and cancel it mid-flight.
        gateway.downloadGate = Completer<void>();
        final downloadButton = find.byKey(const Key('downloadUpdateButton'));
        await tester.ensureVisible(downloadButton);
        await tester.tap(downloadButton);
        await tester.pump();
        expect(
          find.byKey(const Key('cancelUpdateDownloadButton')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('cancelUpdateDownloadButton')));
        await tester.pumpAndSettle();
        expect(updateController.state.status, AppUpdateStatus.available);
        expect(gateway.lastCancellationToken?.isCancelled, isTrue);
      },
    );

    test(
      'GitHubReleaseUpdateGateway cancels streaming download and cleans staging directory',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'asmr-sync-cancel-',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        final server = await HttpServer.bind('127.0.0.1', 0);
        addTearDown(server.close);
        final token = UpdateCancellationToken();
        server.listen((request) async {
          request.response.contentLength = 1024 * 1024;
          request.response.add(List<int>.filled(4096, 1));
          await request.response.flush();
          // Trigger cancellation after first chunk is written.
          token.cancel();
          await Future<void>.delayed(const Duration(milliseconds: 50));
          try {
            request.response.add(List<int>.filled(4096, 2));
            await request.response.close();
          } catch (_) {}
        });

        final gateway = GitHubReleaseUpdateGateway(
          apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        );
        final release = AppUpdateRelease(
          version: '1.9.9',
          tagName: 'v1.9.9',
          name: 'ASMR Sync v1.9.9',
          releaseNotes: 'cancel test',
          htmlUrl: 'https://github.com/0ZAWSZE0/asmr-sync/releases/tag/v1.9.9',
          assetName: 'asmr-sync-1.9.9-windows-x64.zip',
          assetDownloadUrl: 'http://127.0.0.1:${server.port}/asset.zip',
          assetApiUrl: '',
          assetSizeBytes: 1024 * 1024,
        );

        await HttpOverrides.runWithHttpOverrides(() async {
          await expectLater(
            () => gateway.downloadAndStageRelease(
              release: release,
              tempDirectory: tempDir.path,
              cancellationToken: token,
            ),
            throwsA(isA<AppUpdateCancelledException>()),
          );
        }, _PassThroughHttpOverrides());

        final stageDir = Directory(
          '${tempDir.path}${Platform.pathSeparator}_update${Platform.pathSeparator}1.9.9',
        );
        expect(await stageDir.exists(), isFalse);
      },
    );
  });
}
