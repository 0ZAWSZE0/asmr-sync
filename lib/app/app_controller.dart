import 'package:flutter/foundation.dart';

enum AccountStatus { loggedOut, authenticated, loginExpired }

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
    bool clearAccountUserName = false,
    bool clearMessages = false,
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
      accountError: clearMessages ? null : accountError ?? this.accountError,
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
}
