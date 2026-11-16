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
  });

  final String path;
  final String name;
  final int depth;
  final bool isDirectory;
  final int sizeBytes;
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
    this.accountStatus = AccountStatus.loggedOut,
    this.accountUserName,
    this.accountError,
    this.discoveryQuery = '',
    this.discoveryBusy = false,
    this.discoveryError,
    this.discoverySearchPerformed = false,
    this.searchResults = const [],
    this.selectedWork,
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
  final AccountStatus accountStatus;
  final String? accountUserName;
  final String? accountError;
  final String discoveryQuery;
  final bool discoveryBusy;
  final String? discoveryError;
  final bool discoverySearchPerformed;
  final List<WorkSummaryView> searchResults;
  final WorkDetailView? selectedWork;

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
    AccountStatus? accountStatus,
    String? accountUserName,
    String? accountError,
    String? discoveryQuery,
    bool? discoveryBusy,
    String? discoveryError,
    bool? discoverySearchPerformed,
    List<WorkSummaryView>? searchResults,
    WorkDetailView? selectedWork,
    bool clearAccountUserName = false,
    bool clearAccountError = false,
    bool clearMessages = false,
    bool clearDiscoveryError = false,
    bool clearSelectedWork = false,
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
      selectedWork: clearSelectedWork
          ? null
          : selectedWork ?? this.selectedWork,
    );
  }
}

abstract class AppController extends ChangeNotifier {
  AppState get state;

  Future<void> initialize();

  void setLibraryRootDraft(String value);

  void setFinalizeDirectoryDraft(String value);

  Future<void> saveSettings();

  Future<void> login({required String name, required String password});

  Future<void> logout();

  void setDiscoveryQueryDraft(String value);

  Future<void> submitDiscovery();

  Future<void> openWorkResult(String workId);

  void closeWorkDetail();
}
