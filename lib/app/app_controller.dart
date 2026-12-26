import 'package:flutter/foundation.dart';

import '../desktop/desktop_ports.dart';

enum AccountStatus { loggedOut, authenticated, loginExpired }

@immutable
class WorkMetadataBrief {
  const WorkMetadataBrief({
    required this.workId,
    required this.title,
    required this.coverUrl,
    this.circle = '',
  });

  final String workId;
  final String title;
  final String coverUrl;
  final String circle;
}

@immutable
class BatchQuickDownloadResult {
  const BatchQuickDownloadResult({
    required this.started,
    required this.failed,
    this.lastError,
  });

  final int started;
  final int failed;
  final String? lastError;
}

WorkMetadataBrief? resolveTaskWorkMetadata(AppState state, String workId) {
  final normalized = workId.trim().toUpperCase();
  if (normalized.isEmpty) {
    return null;
  }
  final cached = state.workMetadataById[normalized];
  if (cached != null) {
    return cached;
  }
  final selected = state.selectedWork;
  if (selected != null && selected.workId.toUpperCase() == normalized) {
    return WorkMetadataBrief(
      workId: selected.workId,
      title: selected.title,
      coverUrl: selected.coverUrl,
      circle: selected.circle,
    );
  }
  for (final item in state.automaticCandidateQueue) {
    if (item.candidate.workId.toUpperCase() == normalized) {
      return WorkMetadataBrief(
        workId: item.candidate.workId,
        title: item.candidate.title,
        coverUrl: item.candidate.coverUrl,
        circle: item.candidate.circle,
      );
    }
  }
  final preview = state.automaticPreview;
  if (preview != null) {
    for (final candidate in preview.candidates) {
      if (candidate.workId.toUpperCase() == normalized) {
        return WorkMetadataBrief(
          workId: candidate.workId,
          title: candidate.title,
          coverUrl: candidate.coverUrl,
          circle: candidate.circle,
        );
      }
    }
  }
  for (final list in [
    state.popularWorks,
    state.recommendedWorks,
    state.allWorks,
    state.searchResults,
  ]) {
    for (final work in list) {
      if (work.workId.toUpperCase() == normalized) {
        return WorkMetadataBrief(
          workId: work.workId,
          title: work.title,
          coverUrl: work.coverUrl,
          circle: work.circle,
        );
      }
    }
  }
  return null;
}

@immutable
class WorkSummaryView {
  const WorkSummaryView({
    required this.workId,
    required this.title,
    required this.circle,
    required this.coverUrl,
    required this.hasSubtitle,
    this.isDownloaded = false,
  });

  final String workId;
  final String title;
  final String circle;
  final String coverUrl;
  final bool hasSubtitle;
  final bool isDownloaded;

  WorkSummaryView copyWith({bool? isDownloaded}) {
    return WorkSummaryView(
      workId: workId,
      title: title,
      circle: circle,
      coverUrl: coverUrl,
      hasSubtitle: hasSubtitle,
      isDownloaded: isDownloaded ?? this.isDownloaded,
    );
  }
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

enum ExclusionRuleKind { fileExtension, folderPrefix, pathContains }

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
    this.speedBytesPerSecond = 0,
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
  final int speedBytesPerSecond;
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

  bool get isQueued => state == DownloadTaskState.queued;

  bool get isRunning => switch (state) {
    DownloadTaskState.preparing ||
    DownloadTaskState.downloading ||
    DownloadTaskState.finalizing ||
    DownloadTaskState.cancelling => true,
    DownloadTaskState.queued ||
    DownloadTaskState.paused ||
    DownloadTaskState.completed ||
    DownloadTaskState.failed ||
    DownloadTaskState.cancelled => false,
  };

  bool get canPause => switch (state) {
    DownloadTaskState.preparing || DownloadTaskState.downloading => true,
    DownloadTaskState.queued ||
    DownloadTaskState.paused ||
    DownloadTaskState.finalizing ||
    DownloadTaskState.completed ||
    DownloadTaskState.failed ||
    DownloadTaskState.cancelling ||
    DownloadTaskState.cancelled => false,
  };

  bool get canResume => state == DownloadTaskState.paused;

  bool get canRetry =>
      state == DownloadTaskState.failed || state == DownloadTaskState.cancelled;

  bool get canCancel => switch (state) {
    DownloadTaskState.queued ||
    DownloadTaskState.preparing ||
    DownloadTaskState.downloading ||
    DownloadTaskState.finalizing => true,
    DownloadTaskState.paused ||
    DownloadTaskState.completed ||
    DownloadTaskState.failed ||
    DownloadTaskState.cancelling ||
    DownloadTaskState.cancelled => false,
  };

  bool get canCleanupStaging =>
      stagingPath != null &&
      switch (state) {
        DownloadTaskState.paused ||
        DownloadTaskState.failed ||
        DownloadTaskState.cancelled => true,
        DownloadTaskState.queued ||
        DownloadTaskState.preparing ||
        DownloadTaskState.downloading ||
        DownloadTaskState.finalizing ||
        DownloadTaskState.completed ||
        DownloadTaskState.cancelling => false,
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

  DownloadTaskView withSpeedBytesPerSecond(int speed) {
    return DownloadTaskView(
      taskId: taskId,
      workId: workId,
      overlayDownload: overlayDownload,
      state: state,
      currentFilePath: currentFilePath,
      completedFiles: completedFiles,
      totalFiles: totalFiles,
      transferredBytes: transferredBytes,
      totalBytes: totalBytes,
      currentFileBytes: currentFileBytes,
      currentFileSizeBytes: currentFileSizeBytes,
      activeFiles: activeFiles,
      retryAttempt: retryAttempt,
      maxRetries: maxRetries,
      speedBytesPerSecond: speed,
      stagingPath: stagingPath,
      errorCode: errorCode,
      errorMessage: errorMessage,
    );
  }
}

enum AutomaticSourceKind {
  popular,
  recommended,
  allWorks,
  playlist,
  savedSearch,
}

enum AutomaticSourcePreviewState { disabled, ready, loginRequired, unavailable }

enum AutomaticCandidateStatus {
  included,
  filtered,
  excluded,
  evaluationUnavailable,
}

enum CandidateSizeBasis { remoteFileTreeTotal, plannedSelection, unavailable }

enum CandidateFilterKind {
  subtitle,
  age,
  releaseDate,
  circle,
  voiceActor,
  tag,
  rating,
  sales,
  noAudioFormat,
  exclusionEvaluationUnavailable,
}

@immutable
class CandidateFilterReasonView {
  const CandidateFilterReasonView({required this.kind, required this.message});

  final CandidateFilterKind kind;
  final String message;
}

@immutable
class CandidateExcludedFileView {
  const CandidateExcludedFileView({
    required this.path,
    required this.matchedRules,
  });

  final String path;
  final List<ExclusionRuleMatchView> matchedRules;
}

@immutable
class AutomaticCandidate {
  const AutomaticCandidate({
    required this.source,
    this.sourceKey = '',
    this.sourceLabel = '',
    required this.sourceRank,
    required this.workId,
    required this.title,
    required this.circle,
    required this.coverUrl,
    required this.hasSubtitle,
    this.releaseDate,
    this.createDate,
    this.ageCategory,
    this.durationSeconds,
    this.price,
    this.downloadCount,
    this.rating,
    this.reviewCount,
    required this.tags,
    required this.voiceActors,
    required this.status,
    required this.filterReasons,
    required this.excludedFiles,
    this.estimatedSizeBytes,
    required this.sizeBasis,
  });

  final AutomaticSourceKind source;
  final String sourceKey;
  final String sourceLabel;
  final int sourceRank;
  final String workId;
  final String title;
  final String circle;
  final String coverUrl;
  final bool hasSubtitle;
  final String? releaseDate;
  final String? createDate;
  final String? ageCategory;
  final int? durationSeconds;
  final int? price;
  final int? downloadCount;
  final double? rating;
  final int? reviewCount;
  final List<String> tags;
  final List<String> voiceActors;
  final AutomaticCandidateStatus status;
  final List<CandidateFilterReasonView> filterReasons;
  final List<CandidateExcludedFileView> excludedFiles;
  final int? estimatedSizeBytes;
  final CandidateSizeBasis sizeBasis;
}

@immutable
class AutomaticSourceResult {
  const AutomaticSourceResult({
    required this.kind,
    this.sourceKey = '',
    this.sourceLabel = '',
    required this.state,
    required this.candidateCount,
    this.errorCode,
    this.message,
  });

  final AutomaticSourceKind kind;
  final String sourceKey;
  final String sourceLabel;
  final AutomaticSourcePreviewState state;
  final int candidateCount;
  final String? errorCode;
  final String? message;
}

@immutable
class AutomaticSourcePreview {
  const AutomaticSourcePreview({
    required this.candidates,
    required this.sources,
    required this.accountStatus,
    required this.accountUserName,
    this.skipped = const [],
  });

  final List<AutomaticCandidate> candidates;
  final List<AutomaticSourceResult> sources;
  final List<AutomaticCandidateSkip> skipped;
  final AccountStatus accountStatus;
  final String? accountUserName;
}

enum AutomaticCandidateQueueStatus {
  pending,
  active,
  finalizing,
  completed,
  failed,
  skipped,
}

enum AutomaticCandidateSkipKind {
  filtered,
  excluded,
  noAudioFormat,
  duplicate,
  alreadyDownloaded,
  libraryUnavailable,
  planningUnavailable,
}

@immutable
class AutomaticCandidateQueueItem {
  const AutomaticCandidateQueueItem({
    required this.queueId,
    required this.candidate,
    required this.status,
    required this.plannedPaths,
    required this.plannedCount,
    required this.plannedSizeBytes,
    this.reason,
    this.taskId,
  });

  final int queueId;
  final AutomaticCandidate candidate;
  final AutomaticCandidateQueueStatus status;
  final List<String> plannedPaths;
  final int plannedCount;
  final int plannedSizeBytes;
  final String? reason;
  final String? taskId;

  AutomaticCandidateQueueItem copyWith({
    AutomaticCandidateQueueStatus? status,
    String? reason,
    bool clearReason = false,
    String? taskId,
  }) {
    return AutomaticCandidateQueueItem(
      queueId: queueId,
      candidate: candidate,
      status: status ?? this.status,
      plannedPaths: plannedPaths,
      plannedCount: plannedCount,
      plannedSizeBytes: plannedSizeBytes,
      reason: clearReason ? null : reason ?? this.reason,
      taskId: taskId ?? this.taskId,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AutomaticCandidateQueueItem &&
        other.queueId == queueId &&
        other.candidate == candidate &&
        other.status == status &&
        _sameList(other.plannedPaths, plannedPaths) &&
        other.plannedCount == plannedCount &&
        other.plannedSizeBytes == plannedSizeBytes &&
        other.reason == reason &&
        other.taskId == taskId;
  }

  @override
  int get hashCode => Object.hash(
    queueId,
    candidate,
    status,
    Object.hashAll(plannedPaths),
    plannedCount,
    plannedSizeBytes,
    reason,
    taskId,
  );
}

@immutable
class AutomaticCandidateExecution {
  const AutomaticCandidateExecution({required this.candidate, this.task});

  final AutomaticCandidateQueueItem candidate;
  final DownloadTaskView? task;
}

@immutable
class AutomaticCandidateSkip {
  const AutomaticCandidateSkip({
    required this.candidate,
    required this.kind,
    required this.reason,
  });

  final AutomaticCandidate candidate;
  final AutomaticCandidateSkipKind kind;
  final String reason;

  @override
  bool operator ==(Object other) {
    return other is AutomaticCandidateSkip &&
        other.candidate == candidate &&
        other.kind == kind &&
        other.reason == reason;
  }

  @override
  int get hashCode => Object.hash(candidate, kind, reason);
}

@immutable
class AutomaticCandidateRefresh {
  const AutomaticCandidateRefresh({
    required this.pending,
    required this.skipped,
    required this.sources,
    required this.accountStatus,
    required this.accountUserName,
  });

  final List<AutomaticCandidateQueueItem> pending;
  final List<AutomaticCandidateSkip> skipped;
  final List<AutomaticSourceResult> sources;
  final AccountStatus accountStatus;
  final String? accountUserName;
}

@immutable
class AutomaticSourceConfig {
  const AutomaticSourceConfig({
    required this.kind,
    required this.enabled,
    required this.topN,
    required this.pageStart,
    required this.pageEnd,
    this.filters = const AutomaticSourceFilterConfig(),
  });

  final AutomaticSourceKind kind;
  final bool enabled;
  final int topN;
  final int pageStart;
  final int pageEnd;
  final AutomaticSourceFilterConfig filters;

  AutomaticSourceConfig copyWith({
    AutomaticSourceKind? kind,
    bool? enabled,
    int? topN,
    int? pageStart,
    int? pageEnd,
    AutomaticSourceFilterConfig? filters,
  }) {
    return AutomaticSourceConfig(
      kind: kind ?? this.kind,
      enabled: enabled ?? this.enabled,
      topN: topN ?? this.topN,
      pageStart: pageStart ?? this.pageStart,
      pageEnd: pageEnd ?? this.pageEnd,
      filters: filters ?? this.filters,
    );
  }
}

@immutable
class AutomaticSourceFilterConfig {
  const AutomaticSourceFilterConfig({
    this.subtitleOnly = true,
    this.ageCategories = const [],
    this.releaseFrom,
    this.releaseTo,
    this.circles = const [],
    this.voiceActors = const [],
    this.tags = const [],
    this.minRating,
    this.minSales,
    this.exclusionRules = const [],
  });

  final bool subtitleOnly;
  final List<String> ageCategories;
  final String? releaseFrom;
  final String? releaseTo;
  final List<String> circles;
  final List<String> voiceActors;
  final List<String> tags;
  final double? minRating;
  final int? minSales;
  final List<ExclusionRuleInputView> exclusionRules;

  AutomaticSourceFilterConfig copyWith({
    bool? subtitleOnly,
    List<String>? ageCategories,
    String? releaseFrom,
    String? releaseTo,
    List<String>? circles,
    List<String>? voiceActors,
    List<String>? tags,
    double? minRating,
    int? minSales,
    List<ExclusionRuleInputView>? exclusionRules,
    bool clearReleaseFrom = false,
    bool clearReleaseTo = false,
    bool clearMinRating = false,
    bool clearMinSales = false,
  }) {
    return AutomaticSourceFilterConfig(
      subtitleOnly: subtitleOnly ?? this.subtitleOnly,
      ageCategories: ageCategories ?? this.ageCategories,
      releaseFrom: clearReleaseFrom ? null : releaseFrom ?? this.releaseFrom,
      releaseTo: clearReleaseTo ? null : releaseTo ?? this.releaseTo,
      circles: circles ?? this.circles,
      voiceActors: voiceActors ?? this.voiceActors,
      tags: tags ?? this.tags,
      minRating: clearMinRating ? null : minRating ?? this.minRating,
      minSales: clearMinSales ? null : minSales ?? this.minSales,
      exclusionRules: exclusionRules ?? this.exclusionRules,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AutomaticSourceFilterConfig &&
        other.subtitleOnly == subtitleOnly &&
        _sameList(other.ageCategories, ageCategories) &&
        other.releaseFrom == releaseFrom &&
        other.releaseTo == releaseTo &&
        _sameList(other.circles, circles) &&
        _sameList(other.voiceActors, voiceActors) &&
        _sameList(other.tags, tags) &&
        other.minRating == minRating &&
        other.minSales == minSales &&
        _sameList(other.exclusionRules, exclusionRules);
  }

  @override
  int get hashCode => Object.hash(
    subtitleOnly,
    Object.hashAll(ageCategories),
    releaseFrom,
    releaseTo,
    Object.hashAll(circles),
    Object.hashAll(voiceActors),
    Object.hashAll(tags),
    minRating,
    minSales,
    Object.hashAll(exclusionRules),
  );
}

@immutable
class PlaylistOption {
  const PlaylistOption({
    required this.playlistId,
    required this.name,
    required this.isSystem,
  });

  final String playlistId;
  final String name;
  final bool isSystem;

  @override
  bool operator ==(Object other) {
    return other is PlaylistOption &&
        other.playlistId == playlistId &&
        other.name == name &&
        other.isSystem == isSystem;
  }

  @override
  int get hashCode => Object.hash(playlistId, name, isSystem);
}

@immutable
class PlaylistSourceConfig {
  const PlaylistSourceConfig({
    required this.playlistId,
    required this.nameSnapshot,
    required this.maxPages,
    this.filters = const AutomaticSourceFilterConfig(),
  });

  final String playlistId;
  final String nameSnapshot;
  final int maxPages;
  final AutomaticSourceFilterConfig filters;

  PlaylistSourceConfig copyWith({
    String? playlistId,
    String? nameSnapshot,
    int? maxPages,
    AutomaticSourceFilterConfig? filters,
  }) {
    return PlaylistSourceConfig(
      playlistId: playlistId ?? this.playlistId,
      nameSnapshot: nameSnapshot ?? this.nameSnapshot,
      maxPages: maxPages ?? this.maxPages,
      filters: filters ?? this.filters,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PlaylistSourceConfig &&
        other.playlistId == playlistId &&
        other.nameSnapshot == nameSnapshot &&
        other.maxPages == maxPages &&
        other.filters == filters;
  }

  @override
  int get hashCode => Object.hash(playlistId, nameSnapshot, maxPages, filters);
}

@immutable
class SavedSearchRuleInput {
  const SavedSearchRuleInput({
    required this.name,
    required this.enabled,
    required this.keywords,
    required this.topN,
    required this.pageStart,
    required this.pageEnd,
    required this.filters,
  });

  final String name;
  final bool enabled;
  final List<String> keywords;
  final int topN;
  final int pageStart;
  final int pageEnd;
  final AutomaticSourceFilterConfig filters;

  @override
  bool operator ==(Object other) {
    return other is SavedSearchRuleInput &&
        other.name == name &&
        other.enabled == enabled &&
        _sameList(other.keywords, keywords) &&
        other.topN == topN &&
        other.pageStart == pageStart &&
        other.pageEnd == pageEnd &&
        other.filters == filters;
  }

  @override
  int get hashCode => Object.hash(
    name,
    enabled,
    Object.hashAll(keywords),
    topN,
    pageStart,
    pageEnd,
    filters,
  );
}

@immutable
class SavedSearchRule {
  const SavedSearchRule({
    required this.id,
    required this.name,
    required this.enabled,
    required this.keywords,
    required this.topN,
    required this.pageStart,
    required this.pageEnd,
    required this.filters,
  });

  final String id;
  final String name;
  final bool enabled;
  final List<String> keywords;
  final int topN;
  final int pageStart;
  final int pageEnd;
  final AutomaticSourceFilterConfig filters;

  SavedSearchRuleInput toInput({bool? enabled}) {
    return SavedSearchRuleInput(
      name: name,
      enabled: enabled ?? this.enabled,
      keywords: keywords,
      topN: topN,
      pageStart: pageStart,
      pageEnd: pageEnd,
      filters: filters,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SavedSearchRule &&
        other.id == id &&
        other.name == name &&
        other.enabled == enabled &&
        _sameList(other.keywords, keywords) &&
        other.topN == topN &&
        other.pageStart == pageStart &&
        other.pageEnd == pageEnd &&
        other.filters == filters;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    enabled,
    Object.hashAll(keywords),
    topN,
    pageStart,
    pageEnd,
    filters,
  );
}

@immutable
class ExclusionRuleInputView {
  const ExclusionRuleInputView({required this.kind, required this.value});

  final ExclusionRuleKind kind;
  final String value;
}

@immutable
class AutomaticScheduleConfig {
  const AutomaticScheduleConfig({
    this.enabled = true,
    this.timeOfDay = '03:00',
    this.timezone = 'Asia/Shanghai',
    this.maxNewWorksPerDay = 5,
    this.maxDownloadBytesPerDay = 20 * 1024 * 1024 * 1024,
  });

  final bool enabled;
  final String timeOfDay;
  final String timezone;
  final int maxNewWorksPerDay;
  final int maxDownloadBytesPerDay;

  AutomaticScheduleConfig copyWith({
    bool? enabled,
    String? timeOfDay,
    String? timezone,
    int? maxNewWorksPerDay,
    int? maxDownloadBytesPerDay,
  }) {
    return AutomaticScheduleConfig(
      enabled: enabled ?? this.enabled,
      timeOfDay: timeOfDay ?? this.timeOfDay,
      timezone: timezone ?? this.timezone,
      maxNewWorksPerDay: maxNewWorksPerDay ?? this.maxNewWorksPerDay,
      maxDownloadBytesPerDay:
          maxDownloadBytesPerDay ?? this.maxDownloadBytesPerDay,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AutomaticScheduleConfig &&
        other.enabled == enabled &&
        other.timeOfDay == timeOfDay &&
        other.timezone == timezone &&
        other.maxNewWorksPerDay == maxNewWorksPerDay &&
        other.maxDownloadBytesPerDay == maxDownloadBytesPerDay;
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    timeOfDay,
    timezone,
    maxNewWorksPerDay,
    maxDownloadBytesPerDay,
  );
}

enum AutomaticSyncTrigger { scheduled, syncNow }

enum AutomaticSyncRunStatus { completed, budgetExhausted, paused, failed }

@immutable
class AutomaticSyncRunSummary {
  const AutomaticSyncRunSummary({
    required this.trigger,
    required this.status,
    required this.startedAtEpochSeconds,
    required this.finishedAtEpochSeconds,
    required this.resumedTasks,
    required this.startedNewWorks,
    required this.skippedCandidates,
    required this.message,
  });

  final AutomaticSyncTrigger trigger;
  final AutomaticSyncRunStatus status;
  final int startedAtEpochSeconds;
  final int finishedAtEpochSeconds;
  final int resumedTasks;
  final int startedNewWorks;
  final int skippedCandidates;
  final String message;

  @override
  bool operator ==(Object other) {
    return other is AutomaticSyncRunSummary &&
        other.trigger == trigger &&
        other.status == status &&
        other.startedAtEpochSeconds == startedAtEpochSeconds &&
        other.finishedAtEpochSeconds == finishedAtEpochSeconds &&
        other.resumedTasks == resumedTasks &&
        other.startedNewWorks == startedNewWorks &&
        other.skippedCandidates == skippedCandidates &&
        other.message == message;
  }

  @override
  int get hashCode => Object.hash(
    trigger,
    status,
    startedAtEpochSeconds,
    finishedAtEpochSeconds,
    resumedTasks,
    startedNewWorks,
    skippedCandidates,
    message,
  );
}

@immutable
class AutomaticBudgetUsage {
  const AutomaticBudgetUsage({
    required this.day,
    required this.newWorksStarted,
    required this.downloadedBytes,
  });

  final String day;
  final int newWorksStarted;
  final int downloadedBytes;

  @override
  bool operator ==(Object other) {
    return other is AutomaticBudgetUsage &&
        other.day == day &&
        other.newWorksStarted == newWorksStarted &&
        other.downloadedBytes == downloadedBytes;
  }

  @override
  int get hashCode => Object.hash(day, newWorksStarted, downloadedBytes);
}

@immutable
class AutomaticScheduleStatus {
  const AutomaticScheduleStatus({
    this.config = const AutomaticScheduleConfig(),
    this.nextRunAtEpochSeconds,
    this.lastRun,
    this.usage = const AutomaticBudgetUsage(
      day: '',
      newWorksStarted: 0,
      downloadedBytes: 0,
    ),
  });

  final AutomaticScheduleConfig config;
  final int? nextRunAtEpochSeconds;
  final AutomaticSyncRunSummary? lastRun;
  final AutomaticBudgetUsage usage;

  @override
  bool operator ==(Object other) {
    return other is AutomaticScheduleStatus &&
        other.config == config &&
        other.nextRunAtEpochSeconds == nextRunAtEpochSeconds &&
        other.lastRun == lastRun &&
        other.usage == usage;
  }

  @override
  int get hashCode =>
      Object.hash(config, nextRunAtEpochSeconds, lastRun, usage);
}

@immutable
class LibraryStorageInfo {
  const LibraryStorageInfo({
    required this.exists,
    this.availableBytes,
    required this.downloadedWorkCount,
  });

  final bool exists;
  final int? availableBytes;
  final int downloadedWorkCount;
}

enum DiscoveryFeedKind { popular, recommended, allWorks }

@immutable
class AppState {
  const AppState({
    this.initialized = false,
    this.busy = false,
    this.startupError,
    this.settingsError,
    this.notice,
    this.libraryRoot = '',
    this.libraryStorageInfo,
    this.finalizeDirectory = '',
    this.dataDirectory = '',
    this.tempDirectory = '',
    this.databasePath = '',
    this.logsDirectory = '',
    this.autoStartEnabled = true,
    this.autoStartEffectiveState = AutoStartEffectiveState.unknown,
    this.autoStartStatusMessage = '尚未检查 Windows 登录启动状态。',
    this.notificationsEnabled = true,
    this.logRetentionDays = 30,
    this.logs = const <LogEntry>[],
    this.logsNextCursor,
    this.logsBusy = false,
    this.logsError,
    this.logLevelFilter,
    this.logKeyword = '',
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
    this.searchPage = 0,
    this.searchHasMore = false,
    this.searchLoadingMore = false,
    this.discoveryFeed = DiscoveryFeedKind.popular,
    this.discoverySubtitleOnly = false,
    this.popularWorks = const [],
    this.popularPage = 0,
    this.popularHasMore = true,
    this.popularBusy = false,
    this.popularError,
    this.recommendedWorks = const [],
    this.recommendedPage = 0,
    this.recommendedHasMore = true,
    this.recommendedBusy = false,
    this.recommendedLoginRequired = false,
    this.recommendedError,
    this.allWorks = const [],
    this.allPage = 0,
    this.allHasMore = true,
    this.allBusy = false,
    this.allError,
    this.exclusionRules = const <ExclusionRuleView>[],
    this.excludedFileRules = const <String, List<ExclusionRuleMatchView>>{},
    this.rulesBusy = false,
    this.rulesError,
    this.automaticSources = const <AutomaticSourceConfig>[],
    this.automaticSourcesBusy = false,
    this.automaticSourcesError,
    this.automaticPreviewBusy = false,
    this.automaticPreviewError,
    this.automaticPreview,
    this.automaticCandidateQueue = const <AutomaticCandidateQueueItem>[],
    this.automaticCandidateSkipped = const <AutomaticCandidateSkip>[],
    this.automaticCandidateSources = const <AutomaticSourceResult>[],
    this.automaticCandidateBusy = false,
    this.automaticCandidateError,
    this.queuesClearing = false,
    this.automaticScheduleStatus = const AutomaticScheduleStatus(),
    this.automaticScheduleBusy = false,
    this.automaticSyncRunning = false,
    this.automaticScheduleError,
    this.playlistOptions = const <PlaylistOption>[],
    this.playlistOptionsBusy = false,
    this.playlistOptionsError,
    this.playlistSources = const <PlaylistSourceConfig>[],
    this.playlistSourcesBusy = false,
    this.playlistSourcesError,
    this.savedSearchRules = const <SavedSearchRule>[],
    this.savedSearchRulesBusy = false,
    this.savedSearchRulesError,
    this.selectedWork,
    this.selectedPaths = const <String>{},
    this.selectionReady = false,
    this.selectionBusy = false,
    this.selectionError,
    this.selectedFileCount = 0,
    this.selectedSizeBytes = 0,
    this.downloadStarting = false,
    this.downloadTasks = const <DownloadTaskView>[],
    this.downloadTask,
    this.downloadError,
    this.workMetadataById = const <String, WorkMetadataBrief>{},
    this.quickDownloadingWorkIds = const <String>{},
  });

  final bool initialized;
  final bool busy;
  final String? startupError;
  final String? settingsError;
  final String? notice;
  final String libraryRoot;
  final LibraryStorageInfo? libraryStorageInfo;
  final String finalizeDirectory;
  final String dataDirectory;
  final String tempDirectory;
  final String databasePath;
  final String logsDirectory;
  final bool autoStartEnabled;
  final AutoStartEffectiveState autoStartEffectiveState;
  final String autoStartStatusMessage;
  final bool notificationsEnabled;
  final int logRetentionDays;
  final List<LogEntry> logs;
  final int? logsNextCursor;
  final bool logsBusy;
  final String? logsError;
  final LogLevel? logLevelFilter;
  final String logKeyword;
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
  final int searchPage;
  final bool searchHasMore;
  final bool searchLoadingMore;
  final DiscoveryFeedKind discoveryFeed;
  final bool discoverySubtitleOnly;
  final List<WorkSummaryView> popularWorks;
  final int popularPage;
  final bool popularHasMore;
  final bool popularBusy;
  final String? popularError;
  final List<WorkSummaryView> recommendedWorks;
  final int recommendedPage;
  final bool recommendedHasMore;
  final bool recommendedBusy;
  final bool recommendedLoginRequired;
  final String? recommendedError;
  final List<WorkSummaryView> allWorks;
  final int allPage;
  final bool allHasMore;
  final bool allBusy;
  final String? allError;
  final List<ExclusionRuleView> exclusionRules;
  final Map<String, List<ExclusionRuleMatchView>> excludedFileRules;
  final bool rulesBusy;
  final String? rulesError;
  final List<AutomaticSourceConfig> automaticSources;
  final bool automaticSourcesBusy;
  final String? automaticSourcesError;
  final bool automaticPreviewBusy;
  final String? automaticPreviewError;
  final AutomaticSourcePreview? automaticPreview;
  final List<AutomaticCandidateQueueItem> automaticCandidateQueue;
  final List<AutomaticCandidateSkip> automaticCandidateSkipped;
  final List<AutomaticSourceResult> automaticCandidateSources;
  final bool automaticCandidateBusy;
  final String? automaticCandidateError;
  final bool queuesClearing;
  final AutomaticScheduleStatus automaticScheduleStatus;
  final bool automaticScheduleBusy;
  final bool automaticSyncRunning;
  final String? automaticScheduleError;
  final List<PlaylistOption> playlistOptions;
  final bool playlistOptionsBusy;
  final String? playlistOptionsError;
  final List<PlaylistSourceConfig> playlistSources;
  final bool playlistSourcesBusy;
  final String? playlistSourcesError;
  final List<SavedSearchRule> savedSearchRules;
  final bool savedSearchRulesBusy;
  final String? savedSearchRulesError;
  final WorkDetailView? selectedWork;
  final Set<String> selectedPaths;
  final bool selectionReady;
  final bool selectionBusy;
  final String? selectionError;
  final int selectedFileCount;
  final int selectedSizeBytes;
  final bool downloadStarting;
  final List<DownloadTaskView> downloadTasks;
  final DownloadTaskView? downloadTask;
  final String? downloadError;
  final Map<String, WorkMetadataBrief> workMetadataById;
  final Set<String> quickDownloadingWorkIds;

  AutomaticSourceConfig? automaticSource(AutomaticSourceKind kind) {
    for (final source in automaticSources) {
      if (source.kind == kind) {
        return source;
      }
    }
    return null;
  }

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
    LibraryStorageInfo? libraryStorageInfo,
    String? finalizeDirectory,
    String? dataDirectory,
    String? tempDirectory,
    String? databasePath,
    String? logsDirectory,
    bool? autoStartEnabled,
    AutoStartEffectiveState? autoStartEffectiveState,
    String? autoStartStatusMessage,
    bool? notificationsEnabled,
    int? logRetentionDays,
    List<LogEntry>? logs,
    int? logsNextCursor,
    bool? logsBusy,
    String? logsError,
    LogLevel? logLevelFilter,
    String? logKeyword,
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
    int? searchPage,
    bool? searchHasMore,
    bool? searchLoadingMore,
    DiscoveryFeedKind? discoveryFeed,
    bool? discoverySubtitleOnly,
    List<WorkSummaryView>? popularWorks,
    int? popularPage,
    bool? popularHasMore,
    bool? popularBusy,
    String? popularError,
    List<WorkSummaryView>? recommendedWorks,
    int? recommendedPage,
    bool? recommendedHasMore,
    bool? recommendedBusy,
    bool? recommendedLoginRequired,
    String? recommendedError,
    List<WorkSummaryView>? allWorks,
    int? allPage,
    bool? allHasMore,
    bool? allBusy,
    String? allError,
    List<ExclusionRuleView>? exclusionRules,
    Map<String, List<ExclusionRuleMatchView>>? excludedFileRules,
    bool? rulesBusy,
    String? rulesError,
    List<AutomaticSourceConfig>? automaticSources,
    bool? automaticSourcesBusy,
    String? automaticSourcesError,
    bool? automaticPreviewBusy,
    String? automaticPreviewError,
    AutomaticSourcePreview? automaticPreview,
    List<AutomaticCandidateQueueItem>? automaticCandidateQueue,
    List<AutomaticCandidateSkip>? automaticCandidateSkipped,
    List<AutomaticSourceResult>? automaticCandidateSources,
    bool? automaticCandidateBusy,
    String? automaticCandidateError,
    bool? queuesClearing,
    AutomaticScheduleStatus? automaticScheduleStatus,
    bool? automaticScheduleBusy,
    bool? automaticSyncRunning,
    String? automaticScheduleError,
    List<PlaylistOption>? playlistOptions,
    bool? playlistOptionsBusy,
    String? playlistOptionsError,
    List<PlaylistSourceConfig>? playlistSources,
    bool? playlistSourcesBusy,
    String? playlistSourcesError,
    List<SavedSearchRule>? savedSearchRules,
    bool? savedSearchRulesBusy,
    String? savedSearchRulesError,
    WorkDetailView? selectedWork,
    Set<String>? selectedPaths,
    bool? selectionReady,
    bool? selectionBusy,
    String? selectionError,
    int? selectedFileCount,
    int? selectedSizeBytes,
    bool? downloadStarting,
    List<DownloadTaskView>? downloadTasks,
    DownloadTaskView? downloadTask,
    String? downloadError,
    Map<String, WorkMetadataBrief>? workMetadataById,
    Set<String>? quickDownloadingWorkIds,
    bool clearAccountUserName = false,
    bool clearLibraryStorageInfo = false,
    bool clearAccountError = false,
    bool clearMessages = false,
    bool clearDiscoveryError = false,
    bool clearPopularError = false,
    bool clearRecommendedError = false,
    bool clearAllError = false,
    bool clearRulesError = false,
    bool clearAutomaticSourcesError = false,
    bool clearAutomaticPreviewError = false,
    bool clearAutomaticPreview = false,
    bool clearAutomaticCandidateError = false,
    bool clearAutomaticScheduleError = false,
    bool clearPlaylistOptionsError = false,
    bool clearPlaylistSourcesError = false,
    bool clearSavedSearchRulesError = false,
    bool clearSelectedWork = false,
    bool clearSelection = false,
    bool clearSelectionError = false,
    bool clearDownloadTask = false,
    bool clearDownloadError = false,
    bool clearLogs = false,
    bool clearLogsError = false,
    bool clearLogsNextCursor = false,
    bool clearLogLevelFilter = false,
  }) {
    return AppState(
      initialized: initialized ?? this.initialized,
      busy: busy ?? this.busy,
      startupError: clearMessages ? null : startupError ?? this.startupError,
      settingsError: clearMessages ? null : settingsError ?? this.settingsError,
      notice: clearMessages ? null : notice ?? this.notice,
      libraryRoot: libraryRoot ?? this.libraryRoot,
      libraryStorageInfo: clearLibraryStorageInfo
          ? null
          : (libraryStorageInfo ?? this.libraryStorageInfo),
      finalizeDirectory: finalizeDirectory ?? this.finalizeDirectory,
      dataDirectory: dataDirectory ?? this.dataDirectory,
      tempDirectory: tempDirectory ?? this.tempDirectory,
      databasePath: databasePath ?? this.databasePath,
      logsDirectory: logsDirectory ?? this.logsDirectory,
      autoStartEnabled: autoStartEnabled ?? this.autoStartEnabled,
      autoStartEffectiveState:
          autoStartEffectiveState ?? this.autoStartEffectiveState,
      autoStartStatusMessage:
          autoStartStatusMessage ?? this.autoStartStatusMessage,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      logRetentionDays: logRetentionDays ?? this.logRetentionDays,
      logs: clearLogs ? const <LogEntry>[] : logs ?? this.logs,
      logsNextCursor: clearLogsNextCursor
          ? null
          : logsNextCursor ?? this.logsNextCursor,
      logsBusy: logsBusy ?? this.logsBusy,
      logsError: clearLogsError ? null : logsError ?? this.logsError,
      logLevelFilter: clearLogLevelFilter
          ? null
          : logLevelFilter ?? this.logLevelFilter,
      logKeyword: logKeyword ?? this.logKeyword,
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
      searchPage: searchPage ?? this.searchPage,
      searchHasMore: searchHasMore ?? this.searchHasMore,
      searchLoadingMore: searchLoadingMore ?? this.searchLoadingMore,
      discoveryFeed: discoveryFeed ?? this.discoveryFeed,
      discoverySubtitleOnly:
          discoverySubtitleOnly ?? this.discoverySubtitleOnly,
      popularWorks: popularWorks ?? this.popularWorks,
      popularPage: popularPage ?? this.popularPage,
      popularHasMore: popularHasMore ?? this.popularHasMore,
      popularBusy: popularBusy ?? this.popularBusy,
      popularError: clearPopularError
          ? null
          : popularError ?? this.popularError,
      recommendedWorks: recommendedWorks ?? this.recommendedWorks,
      recommendedPage: recommendedPage ?? this.recommendedPage,
      recommendedHasMore: recommendedHasMore ?? this.recommendedHasMore,
      recommendedBusy: recommendedBusy ?? this.recommendedBusy,
      recommendedLoginRequired:
          recommendedLoginRequired ?? this.recommendedLoginRequired,
      recommendedError: clearRecommendedError
          ? null
          : recommendedError ?? this.recommendedError,
      allWorks: allWorks ?? this.allWorks,
      allPage: allPage ?? this.allPage,
      allHasMore: allHasMore ?? this.allHasMore,
      allBusy: allBusy ?? this.allBusy,
      allError: clearAllError ? null : allError ?? this.allError,
      exclusionRules: exclusionRules ?? this.exclusionRules,
      excludedFileRules: clearSelectedWork
          ? const <String, List<ExclusionRuleMatchView>>{}
          : excludedFileRules ?? this.excludedFileRules,
      rulesBusy: rulesBusy ?? this.rulesBusy,
      rulesError: clearRulesError ? null : rulesError ?? this.rulesError,
      automaticSources: automaticSources ?? this.automaticSources,
      automaticSourcesBusy: automaticSourcesBusy ?? this.automaticSourcesBusy,
      automaticSourcesError: clearAutomaticSourcesError
          ? null
          : automaticSourcesError ?? this.automaticSourcesError,
      automaticPreviewBusy: automaticPreviewBusy ?? this.automaticPreviewBusy,
      automaticPreviewError: clearAutomaticPreviewError
          ? null
          : automaticPreviewError ?? this.automaticPreviewError,
      automaticPreview: clearAutomaticPreview
          ? null
          : automaticPreview ?? this.automaticPreview,
      automaticCandidateQueue:
          automaticCandidateQueue ?? this.automaticCandidateQueue,
      automaticCandidateSkipped:
          automaticCandidateSkipped ?? this.automaticCandidateSkipped,
      automaticCandidateSources:
          automaticCandidateSources ?? this.automaticCandidateSources,
      automaticCandidateBusy:
          automaticCandidateBusy ?? this.automaticCandidateBusy,
      automaticCandidateError: clearAutomaticCandidateError
          ? null
          : automaticCandidateError ?? this.automaticCandidateError,
      queuesClearing: queuesClearing ?? this.queuesClearing,
      automaticScheduleStatus:
          automaticScheduleStatus ?? this.automaticScheduleStatus,
      automaticScheduleBusy:
          automaticScheduleBusy ?? this.automaticScheduleBusy,
      automaticSyncRunning: automaticSyncRunning ?? this.automaticSyncRunning,
      automaticScheduleError: clearAutomaticScheduleError
          ? null
          : automaticScheduleError ?? this.automaticScheduleError,
      playlistOptions: playlistOptions ?? this.playlistOptions,
      playlistOptionsBusy: playlistOptionsBusy ?? this.playlistOptionsBusy,
      playlistOptionsError: clearPlaylistOptionsError
          ? null
          : playlistOptionsError ?? this.playlistOptionsError,
      playlistSources: playlistSources ?? this.playlistSources,
      playlistSourcesBusy: playlistSourcesBusy ?? this.playlistSourcesBusy,
      playlistSourcesError: clearPlaylistSourcesError
          ? null
          : playlistSourcesError ?? this.playlistSourcesError,
      savedSearchRules: savedSearchRules ?? this.savedSearchRules,
      savedSearchRulesBusy: savedSearchRulesBusy ?? this.savedSearchRulesBusy,
      savedSearchRulesError: clearSavedSearchRulesError
          ? null
          : savedSearchRulesError ?? this.savedSearchRulesError,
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
      downloadTasks: downloadTasks ?? this.downloadTasks,
      downloadTask: clearDownloadTask
          ? null
          : downloadTask ?? this.downloadTask,
      downloadError: clearDownloadError
          ? null
          : downloadError ?? this.downloadError,
      workMetadataById: workMetadataById ?? this.workMetadataById,
      quickDownloadingWorkIds:
          quickDownloadingWorkIds ?? this.quickDownloadingWorkIds,
    );
  }
}

abstract class AppController extends ChangeNotifier {
  AppState get state;

  Future<void> initialize();

  void setLibraryRootDraft(String value);

  Future<void> refreshLibraryStorageInfo() async {}

  void setFinalizeDirectoryDraft(String value);

  Future<void> saveSettings();

  void setAutoStartEnabledDraft(bool value) {}

  void setNotificationsEnabledDraft(bool value) {}

  void setLogRetentionDaysDraft(int value) {}

  void setLogLevelFilterDraft(LogLevel? value) {}

  void setLogKeywordDraft(String value) {}

  Future<void> refreshLogs({bool reset = true}) async {}

  Future<void> loadMoreLogs() async {}

  void setAutomaticScheduleEnabledDraft(bool value) {}

  void setAutomaticScheduleTimeDraft(String value) {}

  void setAutomaticScheduleTimezoneDraft(String value) {}

  void setAutomaticScheduleMaxWorksDraft(String value) {}

  void setAutomaticScheduleMaxGigabytesDraft(String value) {}

  Future<void> saveAutomaticSchedule() async {}

  Future<void> syncNow() async {}

  void setMaxConcurrentWorksDraft(String value) {}

  void setFilesPerWorkDraft(String value) {}

  void setTimeoutSecondsDraft(String value) {}

  void setSpeedLimitBytesPerSecondDraft(String value) {}

  void setMaxRetriesDraft(String value) {}

  Future<void> login({required String name, required String password});

  Future<void> logout();

  void setDiscoveryQueryDraft(String value);

  Future<void> submitDiscovery();

  void clearDiscoverySearch() {}

  Future<void> loadMoreSearchResults() async {}

  void setDiscoveryFeed(DiscoveryFeedKind feed) {}

  Future<void> setDiscoverySubtitleOnly(bool value) async {}

  Future<void> loadPopularWorks({bool refresh = false}) async {}

  Future<void> loadRecommendedWorks({bool refresh = false}) async {}

  Future<void> loadAllWorks({bool refresh = false}) async {}

  Future<void> openWorkResult(String workId);

  void closeWorkDetail();

  void setFileSelected(String path, {required bool selected}) {}

  void setDirectorySelected(String path, {required bool selected}) {}

  void setExtensionSelected(String extension, {required bool selected}) {}

  Future<void> useAudioPrioritySelection() async {}

  void resetSelectionToGlobalRules() {}

  void selectAllFiles() {}

  void clearSelectedFiles() {}

  Future<void> startSelectedWorkDownload();

  Future<void> pauseActiveDownload() async {}

  Future<void> resumeActiveDownload() async {}

  Future<void> pauseDownload(String taskId) async {}

  Future<void> resumeDownload(String taskId) async {}

  Future<void> restartDownload(String taskId) async {}

  Future<void> cancelDownload(String taskId) async {}

  Future<void> cleanupDownloadStaging(String taskId) async {}

  Future<void> clearQueues() async {}

  Future<void> pauseAllDownloads() async {}

  Future<void> resumeAllDownloads() async {}

  Future<void> retryAllFailedDownloads() async {}

  Future<int> clearCompletedDownloads() async => 0;

  Future<bool> quickDownloadWork(String workId) async => false;

  Future<BatchQuickDownloadResult> quickDownloadWorks(
    List<String> workIds,
  ) async => const BatchQuickDownloadResult(started: 0, failed: 0);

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

  Future<void> saveAutomaticSource(AutomaticSourceConfig config) async {}

  Future<void> previewAutomaticSources() async {}

  Future<void> loadAutomaticCandidateQueue() async {}

  Future<void> refreshAutomaticCandidates() async {}

  Future<void> deletePendingCandidate(String queueId) async {}

  Future<void> downloadAutomaticCandidate(String queueId) async {}

  Future<void> loadPlaylists() async {}

  Future<void> savePlaylistSources(List<PlaylistSourceConfig> sources) async {}

  Future<void> createSavedSearchRule(SavedSearchRuleInput input) async {}

  Future<void> updateSavedSearchRule(
    String id,
    SavedSearchRuleInput input,
  ) async {}

  Future<void> setSavedSearchRuleEnabled(String id, bool enabled) async {}

  Future<void> deleteSavedSearchRule(String id) async {}
}

bool _sameList<T>(List<T> left, List<T> right) {
  if (identical(left, right)) {
    return true;
  }
  if (left.length != right.length) {
    return false;
  }
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) {
      return false;
    }
  }
  return true;
}
