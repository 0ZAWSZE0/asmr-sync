import 'dart:io';

typedef DirectoryExists = Future<bool> Function(String path);

class DownloadedWorkLookup {
  const DownloadedWorkLookup({this.directoryExists = _directoryExists});

  final DirectoryExists directoryExists;

  Future<Set<String>> findDownloaded({
    required String libraryRoot,
    required Iterable<String> workIds,
  }) async {
    final root = libraryRoot.trim();
    final uniqueWorkIds = workIds.toSet();
    if (root.isEmpty || uniqueWorkIds.isEmpty) {
      return const <String>{};
    }

    final separator = _hasTrailingSeparator(root) ? '' : Platform.pathSeparator;
    final results = await Future.wait(
      uniqueWorkIds.map((workId) async {
        if (!_safeWorkId.hasMatch(workId)) {
          return MapEntry(workId, false);
        }
        var exists = false;
        try {
          exists = await directoryExists('$root$separator$workId');
        } catch (_) {
          exists = false;
        }
        return MapEntry(workId, exists);
      }),
    );
    return <String>{
      for (final result in results)
        if (result.value) result.key,
    };
  }
}

bool _hasTrailingSeparator(String path) {
  return path.endsWith('/') || path.endsWith('\\');
}

Future<bool> _directoryExists(String path) => Directory(path).exists();

final RegExp _safeWorkId = RegExp(r'^(RJ|VJ|BJ)\d+$', caseSensitive: false);
