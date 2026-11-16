import 'package:flutter/foundation.dart';

enum AccountStatus { loggedOut, authenticated, loginExpired }

@immutable
class WorkSummaryView {
  const WorkSummaryView({
    required this.workId,
    required this.title,
    required this.circle,
    required this.coverUrl,
    required this.hasSubtitle,
  });

  final String workId;
  final String title;
  final String circle;
  final String coverUrl;
  final bool hasSubtitle;
}

@immutable
class RemoteFileView {
  const RemoteFileView({
    required this.path,
    required this.name,
    required this.depth,
    required this.isDirectory,
    required this.sizeBytes,
    this.downloadUrl,
  });

  final String path;
  final String name;
  final int depth;
  final bool isDirectory;
  final int sizeBytes;
  final String? downloadUrl;
}

@immutable
class WorkDetailView {
  const WorkDetailView({
    required this.workId,
    required this.title,
    required this.circle,
    required this.coverUrl,
    required this.hasSubtitle,
    required this.fileCount,
    required this.totalSizeBytes,
    required this.tree,
  });

  final String workId;
  final String title;
  final String circle;
  final String coverUrl;
  final bool hasSubtitle;
  final int fileCount;
  final int totalSizeBytes;
  final List<RemoteFileView> tree;
}

@immutable
class DownloadSelectionPlanView {
  const DownloadSelectionPlanView({
    required this.selectedPaths,
    required this.selectedCount,
    required this.selectedSizeBytes,
  });

  final List<String> selectedPaths;
  final int selectedCount;
  final int selectedSizeBytes;
}

enum ExclusionRuleKind { fileExtension, folderPrefix }

@immutable
class ExclusionRuleView {
  const ExclusionRuleView({
    required this.id,
    required this.kind,
    required this.value,
  });

  final String id;
  final ExclusionRuleKind kind;
  final String value;
}

@immutable
class ExclusionRuleMatchView {
  const ExclusionRuleMatchView({required this.kind, required this.value});

  final ExclusionRuleKind kind;
  final String value;

  @override
  bool operator ==(Object other) {
    return other is ExclusionRuleMatchView &&
        other.kind == kind &&
        other.value == value;
  }

  @override
  int get hashCode => Object.hash(kind, value);
}

@immutable
class ExcludedFileView {
  const ExcludedFileView({required this.path, required this.matchedRules});

  final String path;
  final List<ExclusionRuleMatchView> matchedRules;
}

@immutable
class ManualSelectionPlanView {
  const ManualSelectionPlanView({
    required this.selectedPaths,
    required this.selectedCount,
    required this.selectedSizeBytes,
    required this.excludedFiles,
  });

  final List<String> selectedPaths;
  final int selectedCount;
  final int selectedSizeBytes;
  final List<ExcludedFileView> excludedFiles;
}

enum DownloadTaskState {
  queued,
  preparing,
  downloading,
  paused,
  finalizing,
  completed,
  failed,
  cancelling,
  cancelled,
}

@immutable
class DownloadTaskView {
  const DownloadTaskView({
    required this.taskId,
    required this.workId,
    this.overlayDownload = false,
    required this.state,
    this.currentFilePath,
    required this.completedFiles,
    required this.totalFiles,
    required this.transferredBytes,
    required this.totalBytes,
    required this.currentFileBytes,
    required this.currentFileSizeBytes,
    required this.activeFiles,
    required this.retryAttempt,
    required this.maxRetries,
    this.stagingPath,
    this.errorCode,
    this.errorMessage,
  });

  final String taskId;
  final String workId;
  final bool overlayDownload;
  final DownloadTaskState state;
  final String? currentFilePath;
  final int completedFiles;
  final int totalFiles;
  final int transferredBytes;
  final int totalBytes;
  final int currentFileBytes;
  final int currentFileSizeBytes;
  final int activeFiles;
  final int retryAttempt;
  final int maxRetries;
  final String? stagingPath;
  final String? errorCode;
  final String? errorMessage;

  bool get isActive => switch (state) {
    DownloadTaskState.queued ||
    DownloadTaskState.preparing ||
    DownloadTaskState.downloading ||
    DownloadTaskState.finalizing ||
    DownloadTaskState.cancelling => true,
    DownloadTaskState.paused ||
    DownloadTaskState.completed ||
    DownloadTaskState.failed ||
    DownloadTaskState.cancelled => false,
  };

  double get overallProgress {
    if (totalBytes <= 0) {
      return state == DownloadTaskState.completed ? 1 : 0;
    }
    return (transferredBytes / totalBytes).clamp(0, 1);
  }

  double get currentFileProgress {
    if (currentFileSizeBytes <= 0) {
      return 0;
    }
    return (currentFileBytes / currentFileSizeBytes).clamp(0, 1);
  }
}

@immutable
class AppState {
  const AppState({
    this.initialized = false,
    this.busy = false,
    this.startupError,
    this.settingsError,
    this.notice,
    this.libraryRoot = '',
    this.finalizeDirectory = '',
    this.dataDirectory = '',
    this.tempDirectory = '',
    this.databasePath = '',
    this.maxConcurrentWorks = 1,
    this.filesPerWork = 2,
    this.timeoutSeconds = 300,
    this.speedLimitBytesPerSecond = 0,
    this.maxRetries = 3,
    this.accountStatus = AccountStatus.loggedOut,
    this.accountUserName,
    this.accountError,
    this.discoveryQuery = '',
    this.discoveryBusy = false,
    this.discoveryError,
    this.discoverySearchPerformed = false,
    this.searchResults = const [],
    this.exclusionRules = const <ExclusionRuleView>[],
    this.excludedFileRules = const <String, List<ExclusionRuleMatchView>>{},
    this.rulesBusy = false,
    this.rulesError,
    this.selectedWork,
    this.selectedPaths = const <String>{},
    this.selectionReady = false,
    this.selectionBusy = false,
    this.selectionError,
    this.selectedFileCount = 0,
    this.selectedSizeBytes = 0,
    this.downloadStarting = false,
    this.downloadTask,
    this.downloadError,
  });

  final bool initialized;
  final bool busy;
  final String? startupError;
  final String? settingsError;
  final String? notice;
  final String libraryRoot;
  final String finalizeDirectory;
  final String dataDirectory;
  final String tempDirectory;
  final String databasePath;
  final int maxConcurrentWorks;
  final int filesPerWork;
  final int timeoutSeconds;
  final int speedLimitBytesPerSecond;
  final int maxRetries;
  final AccountStatus accountStatus;
  final String? accountUserName;
  final String? accountError;
  final String discoveryQuery;
  final bool discoveryBusy;
  final String? discoveryError;
  final bool discoverySearchPerformed;
  final List<WorkSummaryView> searchResults;
  final List<ExclusionRuleView> exclusionRules;
  final Map<String, List<ExclusionRuleMatchView>> excludedFileRules;
  final bool rulesBusy;
  final String? rulesError;
  final WorkDetailView? selectedWork;
  final Set<String> selectedPaths;
  final bool selectionReady;
  final bool selectionBusy;
  final String? selectionError;
  final int selectedFileCount;
  final int selectedSizeBytes;
  final bool downloadStarting;
  final DownloadTaskView? downloadTask;
  final String? downloadError;

  List<ExclusionRuleMatchView> excludedRulesFor(String path) {
    return excludedFileRules[path.replaceAll('\\', '/').toLowerCase()] ??
        const <ExclusionRuleMatchView>[];
  }

  AppState copyWith({
    bool? initialized,
    bool? busy,
    String? startupError,
    String? settingsError,
    String? notice,
    String? libraryRoot,
    String? finalizeDirectory,
    String? dataDirectory,
    String? tempDirectory,
    String? databasePath,
    int? maxConcurrentWorks,
    int? filesPerWork,
    int? timeoutSeconds,
    int? speedLimitBytesPerSecond,
    int? maxRetries,
    AccountStatus? accountStatus,
    String? accountUserName,
    String? accountError,
    String? discoveryQuery,
    bool? discoveryBusy,
    String? discoveryError,
    bool? discoverySearchPerformed,
    List<WorkSummaryView>? searchResults,
    List<ExclusionRuleView>? exclusionRules,
    Map<String, List<ExclusionRuleMatchView>>? excludedFileRules,
    bool? rulesBusy,
    String? rulesError,
    WorkDetailView? selectedWork,
    Set<String>? selectedPaths,
    bool? selectionReady,
    bool? selectionBusy,
    String? selectionError,
    int? selectedFileCount,
    int? selectedSizeBytes,
    bool? downloadStarting,
    DownloadTaskView? downloadTask,
    String? downloadError,
    bool clearAccountUserName = false,
    bool clearAccountError = false,
    bool clearMessages = false,
    bool clearDiscoveryError = false,
    bool clearRulesError = false,
    bool clearSelectedWork = false,
    bool clearSelection = false,
    bool clearSelectionError = false,
    bool clearDownloadTask = false,
    bool clearDownloadError = false,
  }) {
    return AppState(
      initialized: initialized ?? this.initialized,
      busy: busy ?? this.busy,
      startupError: clearMessages ? null : startupError ?? this.startupError,
      settingsError: clearMessages ? null : settingsError ?? this.settingsError,
      notice: clearMessages ? null : notice ?? this.notice,
      libraryRoot: libraryRoot ?? this.libraryRoot,
      finalizeDirectory: finalizeDirectory ?? this.finalizeDirectory,
      dataDirectory: dataDirectory ?? this.dataDirectory,
      tempDirectory: tempDirectory ?? this.tempDirectory,
      databasePath: databasePath ?? this.databasePath,
      maxConcurrentWorks: maxConcurrentWorks ?? this.maxConcurrentWorks,
      filesPerWork: filesPerWork ?? this.filesPerWork,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
      speedLimitBytesPerSecond:
          speedLimitBytesPerSecond ?? this.speedLimitBytesPerSecond,
      maxRetries: maxRetries ?? this.maxRetries,
      accountStatus: accountStatus ?? this.accountStatus,
      accountUserName: clearAccountUserName
          ? null
          : accountUserName ?? this.accountUserName,
      accountError: clearAccountError || clearMessages
          ? null
          : accountError ?? this.accountError,
      discoveryQuery: discoveryQuery ?? this.discoveryQuery,
      discoveryBusy: discoveryBusy ?? this.discoveryBusy,
      discoveryError: clearDiscoveryError
          ? null
          : discoveryError ?? this.discoveryError,
      discoverySearchPerformed:
          discoverySearchPerformed ?? this.discoverySearchPerformed,
      searchResults: searchResults ?? this.searchResults,
      exclusionRules: exclusionRules ?? this.exclusionRules,
      excludedFileRules: clearSelectedWork
          ? const <String, List<ExclusionRuleMatchView>>{}
          : excludedFileRules ?? this.excludedFileRules,
      rulesBusy: rulesBusy ?? this.rulesBusy,
      rulesError: clearRulesError ? null : rulesError ?? this.rulesError,
      selectedWork: clearSelectedWork
          ? null
          : selectedWork ?? this.selectedWork,
      selectedPaths: clearSelection || clearSelectedWork
          ? const <String>{}
          : selectedPaths ?? this.selectedPaths,
      selectionReady: clearSelection || clearSelectedWork
          ? false
          : selectionReady ?? this.selectionReady,
      selectionBusy: clearSelectedWork
          ? false
          : selectionBusy ?? this.selectionBusy,
      selectionError: clearSelectionError || clearSelectedWork
          ? null
          : selectionError ?? this.selectionError,
      selectedFileCount: clearSelection || clearSelectedWork
          ? 0
          : selectedFileCount ?? this.selectedFileCount,
      selectedSizeBytes: clearSelection || clearSelectedWork
          ? 0
          : selectedSizeBytes ?? this.selectedSizeBytes,
      downloadStarting: downloadStarting ?? this.downloadStarting,
      downloadTask: clearDownloadTask
          ? null
          : downloadTask ?? this.downloadTask,
      downloadError: clearDownloadError
          ? null
          : downloadError ?? this.downloadError,
    );
  }
}

abstract class AppController extends ChangeNotifier {
  AppState get state;

  Future<void> initialize();

  void setLibraryRootDraft(String value);

  void setFinalizeDirectoryDraft(String value);

  Future<void> saveSettings();

  void setMaxConcurrentWorksDraft(String value) {}

  void setFilesPerWorkDraft(String value) {}

  void setTimeoutSecondsDraft(String value) {}

  void setSpeedLimitBytesPerSecondDraft(String value) {}

  void setMaxRetriesDraft(String value) {}

  Future<void> login({required String name, required String password});

  Future<void> logout();

  void setDiscoveryQueryDraft(String value);

  Future<void> submitDiscovery();

  Future<void> openWorkResult(String workId);

  void closeWorkDetail();

  void setFileSelected(String path, {required bool selected}) {}

  void setDirectorySelected(String path, {required bool selected}) {}

  void setExtensionSelected(String extension, {required bool selected}) {}

  Future<void> useAudioPrioritySelection() async {}

  Future<void> startSelectedWorkDownload();

  Future<void> pauseActiveDownload() async {}

  Future<void> resumeActiveDownload() async {}

  Future<void> restartActiveDownload() async {}

  Future<void> cancelActiveDownload();

  Future<void> cleanupActiveDownloadStaging() async {}

  Future<void> addExclusionRule({
    required ExclusionRuleKind kind,
    required String value,
  }) async {}

  Future<void> updateExclusionRule({
    required String id,
    required ExclusionRuleKind kind,
    required String value,
  }) async {}

  Future<void> deleteExclusionRule(String id) async {}
}
