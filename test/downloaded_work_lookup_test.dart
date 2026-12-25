import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/discovery/downloaded_work_lookup.dart';

void main() {
  test(
    'finds only safe work ids whose exact direct child directory exists',
    () async {
      final checkedPaths = <String>[];
      final root = r'D:\Media';
      final lookup = DownloadedWorkLookup(
        directoryExists: (path) async {
          checkedPaths.add(path);
          return path.endsWith('${Platform.pathSeparator}RJ01700554');
        },
      );

      final downloaded = await lookup.findDownloaded(
        libraryRoot: root,
        workIds: const ['RJ01700554', 'VJ01700555', '../RJ01700556', 'RJ12abc'],
      );

      expect(downloaded, {'RJ01700554'});
      expect(checkedPaths, [
        '$root${Platform.pathSeparator}RJ01700554',
        '$root${Platform.pathSeparator}VJ01700555',
      ]);
    },
  );

  test('does not duplicate separators for a path ending in a slash', () async {
    final checkedPaths = <String>[];
    final lookup = DownloadedWorkLookup(
      directoryExists: (path) async {
        checkedPaths.add(path);
        return true;
      },
    );

    await lookup.findDownloaded(
      libraryRoot: 'D:/Media/',
      workIds: const ['RJ01700554'],
    );

    expect(checkedPaths, ['D:/Media/RJ01700554']);
  });

  test('returns no matches for an empty library root', () async {
    var checked = false;
    final lookup = DownloadedWorkLookup(
      directoryExists: (_) async {
        checked = true;
        return true;
      },
    );

    final downloaded = await lookup.findDownloaded(
      libraryRoot: '   ',
      workIds: const ['RJ01700554'],
    );

    expect(downloaded, isEmpty);
    expect(checked, isFalse);
  });
}
