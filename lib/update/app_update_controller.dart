// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_updater.dart';
import 'app_version.dart';
import 'update_preference_store.dart';

class AppUpdateController extends ChangeNotifier {
  AppUpdateController({
    required AppUpdateGateway gateway,
    required UpdatePreferenceStore preferenceStore,
    required String programDirectory,
    required String executablePath,
    String currentVersion = kAppVersion,
    Future<void> Function()? onBeforeExitForUpdate,
    Future<void> Function(AppUpdateRelease release)? onBackgroundUpdateAvailable,
    this.enableAutoCheckOnStartup = false,
  }) : _gateway = gateway,
       _preferenceStore = preferenceStore,
       _programDirectory = programDirectory,
       _executablePath = executablePath,
       _onBeforeExitForUpdate = onBeforeExitForUpdate,
       _onBackgroundUpdateAvailable = onBackgroundUpdateAvailable,
       _state = AppUpdateState(currentVersion: currentVersion);

  final AppUpdateGateway _gateway;
  final UpdatePreferenceStore _preferenceStore;
  final String _programDirectory;
  final String _executablePath;
  final Future<void> Function()? _onBeforeExitForUpdate;
  final Future<void> Function(AppUpdateRelease release)?
  _onBackgroundUpdateAvailable;
  final bool enableAutoCheckOnStartup;

  UpdatePreferences _preferences = const UpdatePreferences();
  AppUpdateState _state;
  UpdateCancellationToken? _activeDownloadCancellation;
  bool _bannerDismissed = false;
  bool _initialized = false;
  bool _disposed = false;

  AppUpdateState get state => _state;
  bool get bannerDismissed => _bannerDismissed;
  bool get initialized => _initialized;

  void _emit(AppUpdateState next) {
    _state = next;
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() async {
    final loaded = await _preferenceStore.load();
    _preferences = loaded;
    _initialized = true;
    _emit(
      _state.copyWith(
        autoCheckOnStartup: loaded.autoCheckOnStartup,
        repository: loaded.repository,
        hasGitHubToken: loaded.hasGitHubToken,
        skippedVersion: loaded.skippedVersion,
        clearSkippedVersion: loaded.skippedVersion == null,
      ),
    );
    if (enableAutoCheckOnStartup && loaded.autoCheckOnStartup) {
      await checkForUpdates(silent: true);
    }
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    if (_state.isBusy) {
      return;
    }
    final previousState = _state;
    if (!silent) {
      _emit(_state.copyWith(status: AppUpdateStatus.checking, clearError: true));
    }
    try {
      final release = await _gateway.fetchLatestRelease(
        repository: _preferences.repository,
        githubToken: _preferences.githubToken,
      );
      final now = DateTime.now().toUtc();
      if (isVersionNewer(
        current: _state.currentVersion,
        candidate: release.version,
      )) {
        final nextState = _state.copyWith(
          status: AppUpdateStatus.available,
          latestRelease: release,
          downloadedBytes: 0,
          totalBytes: release.assetSizeBytes,
          clearStagedPackage: true,
          clearError: true,
          lastCheckedAt: now,
        );
        _bannerDismissed = nextState.isCurrentUpdateSkipped;
        _emit(nextState);
        if (silent &&
            !nextState.isCurrentUpdateSkipped &&
            _onBackgroundUpdateAvailable != null) {
          unawaited(_onBackgroundUpdateAvailable(release));
        }
      } else {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.upToDate,
            latestRelease: release,
            clearStagedPackage: true,
            clearError: true,
            lastCheckedAt: now,
          ),
        );
      }
    } on AppUpdateException catch (error) {
      if (silent) {
        _emit(previousState);
      } else {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.error,
            errorMessage: error.message,
            lastCheckedAt: DateTime.now().toUtc(),
          ),
        );
      }
    } catch (_) {
      if (silent) {
        _emit(previousState);
      } else {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.error,
            errorMessage: '检查更新失败，请稍后重试。',
            lastCheckedAt: DateTime.now().toUtc(),
          ),
        );
      }
    }
  }

  Future<void> downloadAndStageUpdate() async {
    final release = _state.latestRelease;
    if (release == null || _state.isBusy) {
      return;
    }
    final cancellationToken = UpdateCancellationToken();
    _activeDownloadCancellation = cancellationToken;
    _emit(
      _state.copyWith(
        status: AppUpdateStatus.downloading,
        downloadedBytes: 0,
        totalBytes: release.assetSizeBytes,
        clearStagedPackage: true,
        clearError: true,
      ),
    );
    try {
      final staged = await _gateway.downloadAndStageRelease(
        release: release,
        tempDirectory: '$_programDirectory${Platform.pathSeparator}temp',
        githubToken: _preferences.githubToken,
        cancellationToken: cancellationToken,
        onDownloadProgress: (received, total) {
          if (cancellationToken.isCancelled) {
            return;
          }
          _emit(
            _state.copyWith(
              status: AppUpdateStatus.downloading,
              downloadedBytes: received,
              totalBytes: total > 0 ? total : release.assetSizeBytes,
            ),
          );
        },
        onStageChanged: (stage) {
          if (cancellationToken.isCancelled) {
            return;
          }
          _emit(_state.copyWith(status: stage, clearError: true));
        },
      );
      _emit(
        _state.copyWith(
          status: AppUpdateStatus.readyToInstall,
          stagedPackageDir: staged.stagedPackageDir,
          stageVersionDir: staged.stageVersionDir,
          clearError: true,
        ),
      );
    } on AppUpdateCancelledException {
      _emit(
        _state.copyWith(
          status: AppUpdateStatus.available,
          downloadedBytes: 0,
          totalBytes: release.assetSizeBytes,
          clearStagedPackage: true,
          clearError: true,
        ),
      );
    } on AppUpdateException catch (error) {
      if (cancellationToken.isCancelled) {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.available,
            downloadedBytes: 0,
            totalBytes: release.assetSizeBytes,
            clearStagedPackage: true,
            clearError: true,
          ),
        );
      } else {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.error,
            errorMessage: error.message,
          ),
        );
      }
    } catch (_) {
      if (cancellationToken.isCancelled) {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.available,
            downloadedBytes: 0,
            totalBytes: release.assetSizeBytes,
            clearStagedPackage: true,
            clearError: true,
          ),
        );
      } else {
        _emit(
          _state.copyWith(
            status: AppUpdateStatus.error,
            errorMessage: '下载或准备更新包失败，请稍后重试。',
          ),
        );
      }
    } finally {
      if (identical(_activeDownloadCancellation, cancellationToken)) {
        _activeDownloadCancellation = null;
      }
    }
  }

  void cancelUpdateDownload() {
    _activeDownloadCancellation?.cancel();
  }

  Future<void> installStagedUpdate() async {
    final release = _state.latestRelease;
    final stagedDir = _state.stagedPackageDir;
    final stageVersionDir = _state.stageVersionDir;
    if (release == null ||
        stagedDir == null ||
        stageVersionDir == null ||
        _state.isBusy) {
      return;
    }
    _emit(_state.copyWith(status: AppUpdateStatus.installing, clearError: true));
    try {
      await _gateway.launchUpdateInstaller(
        staged: StagedUpdatePackage(
          release: release,
          stagedPackageDir: stagedDir,
          stageVersionDir: stageVersionDir,
        ),
        targetProgramDir: _programDirectory,
        executablePath: _executablePath,
        currentPid: pid,
      );
      final onBeforeExit = _onBeforeExitForUpdate;
      if (onBeforeExit != null) {
        await onBeforeExit();
      }
    } on AppUpdateException catch (error) {
      _emit(
        _state.copyWith(
          status: AppUpdateStatus.error,
          errorMessage: error.message,
        ),
      );
    } catch (_) {
      _emit(
        _state.copyWith(
          status: AppUpdateStatus.error,
          errorMessage: '启动更新安装程序失败，请手动解压新版本覆盖程序文件。',
        ),
      );
    }
  }

  Future<void> openReleasePage() async {
    final url = _state.latestRelease?.htmlUrl;
    if (url == null || url.trim().isEmpty) {
      return;
    }
    try {
      await _gateway.openReleasePage(url);
    } on AppUpdateException catch (error) {
      _emit(
        _state.copyWith(
          status: AppUpdateStatus.error,
          errorMessage: error.message,
        ),
      );
    } catch (_) {
      _emit(
        _state.copyWith(
          status: AppUpdateStatus.error,
          errorMessage: '无法打开浏览器，请手动访问 GitHub Release 页面。',
        ),
      );
    }
  }

  Future<void> setAutoCheckOnStartup(bool enabled) async {
    _preferences = _preferences.copyWith(autoCheckOnStartup: enabled);
    await _preferenceStore.save(_preferences);
    _emit(_state.copyWith(autoCheckOnStartup: enabled));
  }

  Future<void> saveGitHubToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await clearGitHubToken();
      return;
    }
    _preferences = _preferences.copyWith(githubToken: trimmed);
    await _preferenceStore.save(_preferences);
    _emit(_state.copyWith(hasGitHubToken: true, clearError: true));
  }

  Future<void> clearGitHubToken() async {
    _preferences = _preferences.copyWith(clearGitHubToken: true);
    await _preferenceStore.save(_preferences);
    _emit(_state.copyWith(hasGitHubToken: false));
  }

  Future<void> skipAvailableVersion() async {
    final version = _state.latestRelease?.version.trim();
    if (version == null || version.isEmpty) {
      return;
    }
    _preferences = _preferences.copyWith(skippedVersion: version);
    _bannerDismissed = true;
    await _preferenceStore.save(_preferences);
    _emit(_state.copyWith(skippedVersion: version));
  }

  Future<void> clearSkippedVersion() async {
    _preferences = _preferences.copyWith(clearSkippedVersion: true);
    _bannerDismissed = false;
    await _preferenceStore.save(_preferences);
    _emit(_state.copyWith(clearSkippedVersion: true));
  }

  void dismissBanner() {
    if (_bannerDismissed) {
      return;
    }
    _bannerDismissed = true;
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _activeDownloadCancellation?.cancel();
    _disposed = true;
    super.dispose();
  }
}
