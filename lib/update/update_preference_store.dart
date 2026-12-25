import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_version.dart';

@immutable
class UpdatePreferences {
  const UpdatePreferences({
    this.autoCheckOnStartup = true,
    this.githubToken,
    this.repository = kDefaultUpdateRepository,
  });

  final bool autoCheckOnStartup;
  final String? githubToken;
  final String repository;

  bool get hasGitHubToken =>
      githubToken != null && githubToken!.trim().isNotEmpty;

  UpdatePreferences copyWith({
    bool? autoCheckOnStartup,
    String? githubToken,
    bool clearGitHubToken = false,
    String? repository,
  }) {
    return UpdatePreferences(
      autoCheckOnStartup: autoCheckOnStartup ?? this.autoCheckOnStartup,
      githubToken: clearGitHubToken ? null : (githubToken ?? this.githubToken),
      repository: repository ?? this.repository,
    );
  }
}

class UpdatePreferenceStore {
  UpdatePreferenceStore({required String dataDirectory})
    : _file = File(
        '$dataDirectory${Platform.pathSeparator}update_preferences.json',
      );

  final File _file;

  Future<UpdatePreferences> load() async {
    try {
      if (!await _file.exists()) {
        return const UpdatePreferences();
      }
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const UpdatePreferences();
      }
      final autoCheck = decoded['auto_check_on_startup'];
      final token = decoded['github_token'];
      final repository = decoded['repository'];
      final trimmedToken = token is String && token.trim().isNotEmpty
          ? token.trim()
          : null;
      final trimmedRepo = repository is String && repository.trim().isNotEmpty
          ? repository.trim()
          : kDefaultUpdateRepository;
      return UpdatePreferences(
        autoCheckOnStartup: autoCheck is bool ? autoCheck : true,
        githubToken: trimmedToken,
        repository: trimmedRepo,
      );
    } on FileSystemException {
      return const UpdatePreferences();
    } on FormatException {
      return const UpdatePreferences();
    }
  }

  Future<void> save(UpdatePreferences preferences) async {
    await _file.parent.create(recursive: true);
    final payload = <String, dynamic>{
      'auto_check_on_startup': preferences.autoCheckOnStartup,
      'repository': preferences.repository.trim().isEmpty
          ? kDefaultUpdateRepository
          : preferences.repository.trim(),
      if (preferences.hasGitHubToken)
        'github_token': preferences.githubToken!.trim(),
    };
    await _file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      flush: true,
    );
  }
}
