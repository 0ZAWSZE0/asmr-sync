// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_version.dart';
import 'sha256.dart';

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppUpdateCancelledException implements Exception {
  const AppUpdateCancelledException();

  @override
  String toString() => '更新下载已取消。';
}

class UpdateCancellationToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {
        // Cancellation listeners must not interrupt cancellation propagation.
      }
    }
  }
}

@immutable
class AppUpdateRelease {
  const AppUpdateRelease({
    required this.version,
    required this.tagName,
    required this.name,
    required this.releaseNotes,
    required this.htmlUrl,
    required this.assetName,
    required this.assetDownloadUrl,
    required this.assetApiUrl,
    required this.assetSizeBytes,
    this.publishedAt,
    this.checksumAssetName,
    this.checksumDownloadUrl,
    this.checksumApiUrl,
  });

  final String version;
  final String tagName;
  final String name;
  final String releaseNotes;
  final DateTime? publishedAt;
  final String htmlUrl;
  final String assetName;
  final String assetDownloadUrl;
  final String assetApiUrl;
  final int assetSizeBytes;
  final String? checksumAssetName;
  final String? checksumDownloadUrl;
  final String? checksumApiUrl;
}

@immutable
class StagedUpdatePackage {
  const StagedUpdatePackage({
    required this.release,
    required this.stagedPackageDir,
    required this.stageVersionDir,
  });

  final AppUpdateRelease release;
  final String stagedPackageDir;
  final String stageVersionDir;
}

enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  extracting,
  readyToInstall,
  installing,
  error,
}

@immutable
class AppUpdateState {
  const AppUpdateState({
    this.currentVersion = kAppVersion,
    this.status = AppUpdateStatus.idle,
    this.latestRelease,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.stagedPackageDir,
    this.stageVersionDir,
    this.errorMessage,
    this.lastCheckedAt,
    this.autoCheckOnStartup = true,
    this.repository = kDefaultUpdateRepository,
    this.hasGitHubToken = false,
    this.skippedVersion,
  });

  final String currentVersion;
  final AppUpdateStatus status;
  final AppUpdateRelease? latestRelease;
  final int downloadedBytes;
  final int totalBytes;
  final String? stagedPackageDir;
  final String? stageVersionDir;
  final String? errorMessage;
  final DateTime? lastCheckedAt;
  final bool autoCheckOnStartup;
  final String repository;
  final bool hasGitHubToken;
  final String? skippedVersion;

  bool get isCurrentUpdateSkipped {
    final latest = latestRelease?.version;
    final skipped = skippedVersion;
    if (latest == null || skipped == null) {
      return false;
    }
    final latestParsed = SemanticVersion.tryParse(latest);
    final skippedParsed = SemanticVersion.tryParse(skipped);
    if (latestParsed == null || skippedParsed == null) {
      return false;
    }
    return latestParsed.compareTo(skippedParsed) == 0;
  }

  bool get hasAvailableUpdate {
    final release = latestRelease;
    if (release == null) {
      return false;
    }
    return status == AppUpdateStatus.available ||
        status == AppUpdateStatus.downloading ||
        status == AppUpdateStatus.verifying ||
        status == AppUpdateStatus.extracting ||
        status == AppUpdateStatus.readyToInstall ||
        status == AppUpdateStatus.installing;
  }

  bool get isBusy =>
      status == AppUpdateStatus.checking ||
      status == AppUpdateStatus.downloading ||
      status == AppUpdateStatus.verifying ||
      status == AppUpdateStatus.extracting ||
      status == AppUpdateStatus.installing;

  double? get downloadProgress {
    if (totalBytes <= 0) {
      return null;
    }
    final ratio = downloadedBytes / totalBytes;
    return ratio.clamp(0.0, 1.0);
  }

  AppUpdateState copyWith({
    String? currentVersion,
    AppUpdateStatus? status,
    AppUpdateRelease? latestRelease,
    bool clearLatestRelease = false,
    int? downloadedBytes,
    int? totalBytes,
    String? stagedPackageDir,
    bool clearStagedPackage = false,
    String? stageVersionDir,
    String? errorMessage,
    bool clearError = false,
    DateTime? lastCheckedAt,
    bool? autoCheckOnStartup,
    String? repository,
    bool? hasGitHubToken,
    String? skippedVersion,
    bool clearSkippedVersion = false,
  }) {
    return AppUpdateState(
      currentVersion: currentVersion ?? this.currentVersion,
      status: status ?? this.status,
      latestRelease: clearLatestRelease
          ? null
          : (latestRelease ?? this.latestRelease),
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      stagedPackageDir: clearStagedPackage
          ? null
          : (stagedPackageDir ?? this.stagedPackageDir),
      stageVersionDir: clearStagedPackage
          ? null
          : (stageVersionDir ?? this.stageVersionDir),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      autoCheckOnStartup: autoCheckOnStartup ?? this.autoCheckOnStartup,
      repository: repository ?? this.repository,
      hasGitHubToken: hasGitHubToken ?? this.hasGitHubToken,
      skippedVersion: clearSkippedVersion
          ? null
          : (skippedVersion ?? this.skippedVersion),
    );
  }
}

abstract interface class AppUpdateGateway {
  Future<AppUpdateRelease> fetchLatestRelease({
    required String repository,
    String? githubToken,
  });

  Future<StagedUpdatePackage> downloadAndStageRelease({
    required AppUpdateRelease release,
    required String tempDirectory,
    String? githubToken,
    UpdateCancellationToken? cancellationToken,
    void Function(int receivedBytes, int totalBytes)? onDownloadProgress,
    void Function(AppUpdateStatus stage)? onStageChanged,
  });

  Future<void> launchUpdateInstaller({
    required StagedUpdatePackage staged,
    required String targetProgramDir,
    required String executablePath,
    required int currentPid,
  });

  Future<void> openReleasePage(String url);
}

String _escapePsSingleQuoted(String value) => value.replaceAll("'", "''");

String buildWindowsUpdateScript() {
  return r'''param(
    [Parameter(Mandatory = $true)][int]$PidToWait,
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [Parameter(Mandatory = $true)][string]$TargetDir,
    [Parameter(Mandatory = $true)][string]$StageVersionDir,
    [Parameter(Mandatory = $true)][string]$ExePath,
    [Parameter(Mandatory = $true)][string]$LogPath,
    [switch]$SkipRelaunch
)

$ErrorActionPreference = 'Stop'

function Write-UpdateLog {
    param([string]$Message)
    try {
        $logParent = Split-Path -Parent $LogPath
        if (-not [string]::IsNullOrWhiteSpace($logParent) -and -not (Test-Path -LiteralPath $logParent)) {
            New-Item -ItemType Directory -Path $logParent -Force | Out-Null
        }
        $timestamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        Add-Content -LiteralPath $LogPath -Value "[$timestamp] $Message" -Encoding UTF8
    }
    catch {
        # Best effort logging only.
    }
}

function Copy-FileWithRetry {
    param(
        [string]$From,
        [string]$To,
        [int]$MaxAttempts = 10,
        [int]$DelayMs = 500
    )
    $parent = Split-Path -Parent $To
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            Copy-Item -LiteralPath $From -Destination $To -Force
            return
        }
        catch {
            if ($attempt -eq $MaxAttempts) {
                throw "Failed to copy '$From' to '$To' after $MaxAttempts attempts: $($_.Exception.Message)"
            }
            Start-Sleep -Milliseconds $DelayMs
        }
    }
}

function Replace-DirectoryWithRetry {
    param(
        [string]$From,
        [string]$To,
        [int]$MaxAttempts = 10,
        [int]$DelayMs = 500
    )
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            if (Test-Path -LiteralPath $To) {
                Remove-Item -LiteralPath $To -Recurse -Force
            }
            $parent = Split-Path -Parent $To
            if (-not (Test-Path -LiteralPath $parent)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }
            Copy-Item -LiteralPath $From -Destination $To -Recurse -Force
            return
        }
        catch {
            if ($attempt -eq $MaxAttempts) {
                throw "Failed to replace directory '$To' from '$From' after $MaxAttempts attempts: $($_.Exception.Message)"
            }
            Start-Sleep -Milliseconds $DelayMs
        }
    }
}

try {
    Write-UpdateLog "Starting update install. PidToWait=$PidToWait SourceDir=$SourceDir TargetDir=$TargetDir"
    $deadline = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $deadline) {
        $proc = Get-Process -Id $PidToWait -ErrorAction SilentlyContinue
        if ($null -eq $proc) {
            break
        }
        Start-Sleep -Milliseconds 250
    }
    Start-Sleep -Milliseconds 500

    $topFiles = Get-ChildItem -LiteralPath $SourceDir -File -Force
    foreach ($file in $topFiles) {
        $dest = Join-Path $TargetDir $file.Name
        Write-UpdateLog "Copying top-level file: $($file.Name)"
        Copy-FileWithRetry -From $file.FullName -To $dest
    }

    $sourceData = Join-Path $SourceDir 'data'
    $targetData = Join-Path $TargetDir 'data'
    if (-not (Test-Path -LiteralPath $targetData)) {
        New-Item -ItemType Directory -Path $targetData -Force | Out-Null
    }

    foreach ($runtimeFile in @('app.so', 'icudtl.dat')) {
        $fromFile = Join-Path $sourceData $runtimeFile
        if (Test-Path -LiteralPath $fromFile -PathType Leaf) {
            Write-UpdateLog "Updating runtime file: data/$runtimeFile"
            Copy-FileWithRetry -From $fromFile -To (Join-Path $targetData $runtimeFile)
        }
    }

    $sourceAssets = Join-Path $sourceData 'flutter_assets'
    $targetAssets = Join-Path $targetData 'flutter_assets'
    if (Test-Path -LiteralPath $sourceAssets -PathType Container) {
        Write-UpdateLog "Replacing runtime directory: data/flutter_assets"
        Replace-DirectoryWithRetry -From $sourceAssets -To $targetAssets
    }

    if (-not [string]::IsNullOrWhiteSpace($StageVersionDir) -and (Test-Path -LiteralPath $StageVersionDir)) {
        Write-UpdateLog "Cleaning staged directory: $StageVersionDir"
        try {
            Remove-Item -LiteralPath $StageVersionDir -Recurse -Force
        }
        catch {
            Write-UpdateLog "Warning: could not remove stage dir: $($_.Exception.Message)"
        }
    }

    Write-UpdateLog "Update files applied successfully."
    if (-not $SkipRelaunch) {
        Write-UpdateLog "Relaunching $ExePath"
        Start-Process -FilePath $ExePath -WorkingDirectory $TargetDir
    }
    exit 0
}
catch {
    Write-UpdateLog "ERROR: $($_.Exception.Message)"
    exit 1
}
''';
}

final RegExp _preferredAssetPattern = RegExp(
  r'^asmr-sync-.*-windows-x64\.zip$',
  caseSensitive: false,
);

class GitHubReleaseUpdateGateway implements AppUpdateGateway {
  GitHubReleaseUpdateGateway({
    Uri? apiBaseUri,
    Duration requestTimeout = const Duration(seconds: 20),
    Duration downloadTimeout = const Duration(minutes: 10),
  }) : _apiBaseUri = apiBaseUri ?? Uri.https('api.github.com'),
       _requestTimeout = requestTimeout,
       _downloadTimeout = downloadTimeout;

  static const int _maxRedirects = 5;
  static final RegExp _unsafeStageNameChars = RegExp(r'[^0-9A-Za-z._-]');

  final Uri _apiBaseUri;
  final Duration _requestTimeout;
  final Duration _downloadTimeout;

  @override
  Future<AppUpdateRelease> fetchLatestRelease({
    required String repository,
    String? githubToken,
  }) async {
    final trimmedRepo = repository.trim();
    if (!_isValidRepositorySlug(trimmedRepo)) {
      throw const AppUpdateException('更新仓库格式无效，应为 owner/repo。');
    }
    final segments = trimmedRepo.split('/');
    final basePathSegments = _apiBaseUri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    final uri = _apiBaseUri.replace(
      pathSegments: [
        ...basePathSegments,
        'repos',
        segments[0],
        segments[1],
        'releases',
        'latest',
      ],
    );
    final token = _normalizeToken(githubToken);
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final response = await _getWithManualRedirects(
        client,
        uri: uri,
        accept: 'application/vnd.github+json',
        githubToken: token,
        timeout: _requestTimeout,
      );
      final body = await utf8.decoder.bind(response).join();
      final statusCode = response.statusCode;
      if (statusCode == 404) {
        throw AppUpdateException(
          token == null
              ? '未找到已发布版本；如果仓库为私有仓库，请在下方填写 GitHub Token 后重试。'
              : '仓库尚未发布 Release，或当前 GitHub Token 无权访问该仓库。',
        );
      }
      if (statusCode == 401 || statusCode == 403) {
        throw const AppUpdateException(
          'GitHub 访问被拒绝或触发速率限制，请检查 Token 权限或稍后重试。',
        );
      }
      if (statusCode < 200 || statusCode >= 300) {
        throw AppUpdateException('检查更新失败，GitHub 返回状态码 $statusCode。');
      }
      return _parseReleaseJson(body);
    } on AppUpdateException {
      rethrow;
    } on TimeoutException {
      throw const AppUpdateException('无法连接到 GitHub，请检查网络连接或代理设置后重试。');
    } on SocketException {
      throw const AppUpdateException('无法连接到 GitHub，请检查网络连接或代理设置后重试。');
    } on HttpException {
      throw const AppUpdateException('无法连接到 GitHub，请检查网络连接或代理设置后重试。');
    } on FormatException {
      throw const AppUpdateException('解析 GitHub 发布信息失败，请稍后重试。');
    } finally {
      client.close(force: true);
    }
  }

  AppUpdateRelease _parseReleaseJson(String rawBody) {
    final decoded = jsonDecode(rawBody);
    if (decoded is! Map<String, dynamic>) {
      throw const AppUpdateException('GitHub 返回的发布信息格式无效。');
    }
    final tagName = (decoded['tag_name'] as String? ?? '').trim();
    if (tagName.isEmpty) {
      throw const AppUpdateException('最新 Release 缺少版本号标签。');
    }
    final version = stripLeadingVersionPrefix(tagName);
    if (SemanticVersion.tryParse(version) == null) {
      throw AppUpdateException('最新 Release 版本号无效：$tagName');
    }
    final assetsRaw = decoded['assets'];
    if (assetsRaw is! List) {
      throw const AppUpdateException('最新 Release 中未找到 Windows x64 便携版压缩包。');
    }
    final assets = assetsRaw.whereType<Map<String, dynamic>>().toList();
    Map<String, dynamic>? zipAsset;
    for (final asset in assets) {
      final name = (asset['name'] as String? ?? '').trim();
      if (_preferredAssetPattern.hasMatch(name)) {
        zipAsset = asset;
        break;
      }
    }
    if (zipAsset == null) {
      for (final asset in assets) {
        final name = (asset['name'] as String? ?? '').trim().toLowerCase();
        if (name.endsWith('.zip') && name.contains('windows')) {
          zipAsset = asset;
          break;
        }
      }
    }
    if (zipAsset == null) {
      throw const AppUpdateException('最新 Release 中未找到 Windows x64 便携版压缩包。');
    }

    final assetName = (zipAsset['name'] as String? ?? '').trim();
    final assetDownloadUrl = (zipAsset['browser_download_url'] as String? ?? '')
        .trim();
    final assetApiUrl = (zipAsset['url'] as String? ?? '').trim();
    final assetSizeBytes = (zipAsset['size'] as num?)?.toInt() ?? 0;

    Map<String, dynamic>? checksumAsset;
    final expectedChecksumName = '$assetName.sha256'.toLowerCase();
    for (final asset in assets) {
      final name = (asset['name'] as String? ?? '').trim().toLowerCase();
      if (name == expectedChecksumName) {
        checksumAsset = asset;
        break;
      }
    }

    final publishedRaw = decoded['published_at'] as String?;
    return AppUpdateRelease(
      version: version,
      tagName: tagName,
      name: (decoded['name'] as String? ?? tagName).trim(),
      releaseNotes: (decoded['body'] as String? ?? '').trim(),
      publishedAt: publishedRaw == null
          ? null
          : DateTime.tryParse(publishedRaw)?.toUtc(),
      htmlUrl: (decoded['html_url'] as String? ?? '').trim(),
      assetName: assetName,
      assetDownloadUrl: assetDownloadUrl,
      assetApiUrl: assetApiUrl,
      assetSizeBytes: assetSizeBytes,
      checksumAssetName: (checksumAsset?['name'] as String?)?.trim(),
      checksumDownloadUrl: (checksumAsset?['browser_download_url'] as String?)
          ?.trim(),
      checksumApiUrl: (checksumAsset?['url'] as String?)?.trim(),
    );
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
    if (cancellationToken?.isCancelled == true) {
      throw const AppUpdateCancelledException();
    }
    final token = _normalizeToken(githubToken);
    final sanitizedVersion = release.version.replaceAll(
      _unsafeStageNameChars,
      '_',
    );
    final updateRootDir = Directory(
      '$tempDirectory${Platform.pathSeparator}_update',
    );
    final stageVersionDir = Directory(
      '${updateRootDir.path}${Platform.pathSeparator}$sanitizedVersion',
    );
    if (await stageVersionDir.exists()) {
      await stageVersionDir.delete(recursive: true);
    }
    await stageVersionDir.create(recursive: true);

    final zipFile = File(
      '${stageVersionDir.path}${Platform.pathSeparator}${release.assetName}',
    );
    final extractDir = Directory(
      '${stageVersionDir.path}${Platform.pathSeparator}extracted',
    );

    final client = HttpClient()..connectionTimeout = _requestTimeout;
    cancellationToken?.addListener(() => client.close(force: true));
    Future<void> cleanupStageDir() async {
      try {
        if (await stageVersionDir.exists()) {
          await stageVersionDir.delete(recursive: true);
        }
      } catch (_) {
        // Best-effort cleanup after cancellation.
      }
    }

    try {
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      onStageChanged?.call(AppUpdateStatus.downloading);
      final assetUseApi = token != null && release.assetApiUrl.isNotEmpty;
      final assetUri = Uri.parse(
        assetUseApi ? release.assetApiUrl : release.assetDownloadUrl,
      );
      final response = await _getWithManualRedirects(
        client,
        uri: assetUri,
        accept: assetUseApi ? 'application/octet-stream' : '*/*',
        githubToken: token,
        timeout: _downloadTimeout,
      );
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw AppUpdateException('下载更新包失败，HTTP 状态码 ${response.statusCode}。');
      }

      final totalBytes = response.contentLength > 0
          ? response.contentLength
          : release.assetSizeBytes;
      var receivedBytes = 0;
      final sink = zipFile.openWrite();
      try {
        await for (final chunk in response.timeout(_downloadTimeout)) {
          if (cancellationToken?.isCancelled == true) {
            throw const AppUpdateCancelledException();
          }
          sink.add(chunk);
          receivedBytes += chunk.length;
          onDownloadProgress?.call(receivedBytes, totalBytes);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }

      final hasChecksum =
          (release.checksumApiUrl != null &&
              release.checksumApiUrl!.isNotEmpty) ||
          (release.checksumDownloadUrl != null &&
              release.checksumDownloadUrl!.isNotEmpty);
      if (hasChecksum) {
        onStageChanged?.call(AppUpdateStatus.verifying);
        final checksumUseApi =
            token != null &&
            release.checksumApiUrl != null &&
            release.checksumApiUrl!.isNotEmpty;
        final checksumUri = Uri.parse(
          checksumUseApi
              ? release.checksumApiUrl!
              : release.checksumDownloadUrl!,
        );
        final checksumResponse = await _getWithManualRedirects(
          client,
          uri: checksumUri,
          accept: checksumUseApi ? 'application/octet-stream' : '*/*',
          githubToken: token,
          timeout: _requestTimeout,
        );
        if (checksumResponse.statusCode < 200 ||
            checksumResponse.statusCode >= 300) {
          await checksumResponse.drain<void>();
          throw AppUpdateException(
            '下载 SHA-256 校验文件失败，HTTP 状态码 ${checksumResponse.statusCode}。',
          );
        }
        final checksumText = await utf8.decoder.bind(checksumResponse).join();
        final expectedHash = parseSha256FileContent(checksumText);
        if (expectedHash == null) {
          throw const AppUpdateException('SHA-256 校验文件格式无效，已取消更新。');
        }
        final actualHash = await computeFileSha256Hex(zipFile);
        if (actualHash != expectedHash) {
          if (await zipFile.exists()) {
            await zipFile.delete();
          }
          throw const AppUpdateException('安装包 SHA-256 校验失败，已取消更新。');
        }
      }

      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }

      onStageChanged?.call(AppUpdateStatus.extracting);
      await extractDir.create(recursive: true);
      await _extractZip(zipFile.path, extractDir.path);
      final packageRoot = await _resolveAndValidatePackageRoot(extractDir);
      return StagedUpdatePackage(
        release: release,
        stagedPackageDir: packageRoot.path,
        stageVersionDir: stageVersionDir.path,
      );
    } on AppUpdateCancelledException {
      await cleanupStageDir();
      rethrow;
    } on AppUpdateException {
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      rethrow;
    } on TimeoutException {
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      throw const AppUpdateException('下载更新包超时，请检查网络后重试。');
    } on SocketException {
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      throw const AppUpdateException('无法连接到 GitHub，请检查网络连接或代理设置后重试。');
    } on HttpException {
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      throw const AppUpdateException('无法连接到 GitHub，请检查网络连接或代理设置后重试。');
    } catch (_) {
      if (cancellationToken?.isCancelled == true) {
        await cleanupStageDir();
        throw const AppUpdateCancelledException();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _getWithManualRedirects(
    HttpClient client, {
    required Uri uri,
    required String accept,
    required String? githubToken,
    required Duration timeout,
  }) async {
    var currentUri = uri;
    final initialHost = uri.host.toLowerCase();
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final request = await client.getUrl(currentUri).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'asmr-sync/$kAppVersion');
      final sameHost = currentUri.host.toLowerCase() == initialHost;
      if (sameHost) {
        request.headers.set(HttpHeaders.acceptHeader, accept);
        if (accept == 'application/vnd.github+json') {
          request.headers.set('X-GitHub-Api-Version', '2022-11-28');
        }
        if (githubToken != null) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $githubToken',
          );
        }
      } else {
        request.headers.set(HttpHeaders.acceptHeader, '*/*');
      }
      final response = await request.close().timeout(timeout);
      final code = response.statusCode;
      final isRedirect =
          code == 301 || code == 302 || code == 303 || code == 307 || code == 308;
      if (!isRedirect) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.drain<void>();
      if (location == null || location.trim().isEmpty) {
        throw const AppUpdateException('下载重定向地址无效，请稍后重试。');
      }
      currentUri = currentUri.resolve(location.trim());
    }
    throw const AppUpdateException('下载重定向次数过多，请稍后重试。');
  }

  Future<void> _extractZip(String zipPath, String destinationDir) async {
    final escapedZip = _escapePsSingleQuoted(zipPath);
    final escapedDest = _escapePsSingleQuoted(destinationDir);
    final command =
        "Add-Type -AssemblyName System.IO.Compression.FileSystem; "
        "[System.IO.Compression.ZipFile]::ExtractToDirectory('$escapedZip', '$escapedDest')";
    final result = await Process.run(
      'powershell.exe',
      <String>['-NoProfile', '-NonInteractive', '-Command', command],
    );
    if (result.exitCode != 0) {
      throw const AppUpdateException('解压更新包失败，请确认磁盘空间充足后重试。');
    }
  }

  Future<Directory> _resolveAndValidatePackageRoot(Directory extractDir) async {
    final sep = Platform.pathSeparator;
    final nestedCandidate = Directory('${extractDir.path}${sep}asmr-sync');
    final Directory packageRoot;
    if (await File('${nestedCandidate.path}${sep}asmr_sync.exe').exists()) {
      packageRoot = nestedCandidate;
    } else if (await File('${extractDir.path}${sep}asmr_sync.exe').exists()) {
      packageRoot = extractDir;
    } else {
      throw const AppUpdateException('更新包内容不完整，缺少 asmr_sync.exe。');
    }

    final requiredFiles = <String>[
      'asmr_sync.exe',
      'asmr_sync_core.dll',
      'data${sep}app.so',
    ];
    for (final relative in requiredFiles) {
      if (!await File('${packageRoot.path}$sep$relative').exists()) {
        throw AppUpdateException('更新包内容不完整，缺少 $relative。');
      }
    }
    if (!await Directory('${packageRoot.path}${sep}data${sep}flutter_assets')
        .exists()) {
      throw const AppUpdateException('更新包内容不完整，缺少 data/flutter_assets。');
    }
    return packageRoot;
  }

  @override
  Future<void> launchUpdateInstaller({
    required StagedUpdatePackage staged,
    required String targetProgramDir,
    required String executablePath,
    required int currentPid,
  }) async {
    final sep = Platform.pathSeparator;
    final updateRootDir = Directory(
      '$targetProgramDir${sep}temp${sep}_update',
    );
    await updateRootDir.create(recursive: true);
    final scriptFile = File('${updateRootDir.path}${sep}apply-update.ps1');
    final logFile = File('${updateRootDir.path}${sep}last-update.log');
    await scriptFile.writeAsString(buildWindowsUpdateScript(), flush: true);
    await Process.start(
      'powershell.exe',
      <String>[
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        scriptFile.path,
        '-PidToWait',
        '$currentPid',
        '-SourceDir',
        staged.stagedPackageDir,
        '-TargetDir',
        targetProgramDir,
        '-StageVersionDir',
        staged.stageVersionDir,
        '-ExePath',
        executablePath,
        '-LogPath',
        logFile.path,
      ],
      mode: ProcessStartMode.detached,
    );
  }

  @override
  Future<void> openReleasePage(String url) async {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      throw const AppUpdateException('发布页链接无效，仅支持 HTTPS 链接。');
    }
    await Process.start(
      'cmd.exe',
      <String>['/c', 'start', '', parsed.toString()],
      mode: ProcessStartMode.detached,
    );
  }

  static String? _normalizeToken(String? raw) {
    if (raw == null) {
      return null;
    }
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static bool _isValidRepositorySlug(String slug) {
    final parts = slug.split('/');
    return parts.length == 2 &&
        parts[0].trim().isNotEmpty &&
        parts[1].trim().isNotEmpty;
  }
}
