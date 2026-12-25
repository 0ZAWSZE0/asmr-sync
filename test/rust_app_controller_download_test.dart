import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/rust_app_controller.dart';
import 'package:asmr_sync/src/rust/api.dart' as bridge;

class FakeDownloadGateway implements DownloadGateway {
  bool clearQueuesCalled = false;
  final StreamController<DownloadTaskView> _events =
      StreamController<DownloadTaskView>.broadcast();

  WorkDetailView? startedWork;
  Set<String>? startedPaths;
  WorkDetailView? audioPriorityWork;
  DownloadSelectionPlanView audioPriorityPlan = const DownloadSelectionPlanView(
    selectedPaths: ['disc/one.mp3'],
    selectedCount: 1,
    selectedSizeBytes: 11,
  );
  String? pausedTaskId;
  String? resumedTaskId;
  String? restartedTaskId;
  String? cancelledTaskId;
  String? cleanedTaskId;
  Object? startError;
  bool startOverlay = false;

  @override
  Future<Stream<DownloadTaskView>> events() async => _events.stream;

  @override
  Future<List<DownloadTaskView>> tasks() async => const [];

  @override
  Future<DownloadSelectionPlanView> planAudioPriority(
    WorkDetailView work,
  ) async {
    audioPriorityWork = work;
    return audioPriorityPlan;
  }

  @override
  Future<DownloadTaskView> start(
    WorkDetailView work,
    Set<String> selectedPaths,
  ) async {
    startedWork = work;
    startedPaths = {...selectedPaths};
    final error = startError;
    if (error != null) {
      throw error;
    }
    return task(
      taskId: 'task-1',
      state: DownloadTaskState.queued,
      completedFiles: 0,
      transferredBytes: 0,
      overlayDownload: startOverlay,
    );
  }

  @override
  Future<DownloadTaskView> pause(String taskId) async {
    pausedTaskId = taskId;
    return task(
      taskId: taskId,
      state: DownloadTaskState.paused,
      completedFiles: 0,
      transferredBytes: 1,
      currentFile: 'disc/one.mp3',
    );
  }

  @override
  Future<DownloadTaskView> resume(String taskId) async {
    resumedTaskId = taskId;
    return task(
      taskId: taskId,
      state: DownloadTaskState.queued,
      completedFiles: 0,
      transferredBytes: 1,
    );
  }

  @override
  Future<DownloadTaskView> restart(String taskId) async {
    restartedTaskId = taskId;
    return task(
      taskId: taskId,
      state: DownloadTaskState.queued,
      completedFiles: 0,
      transferredBytes: 0,
    );
  }

  @override
  Future<DownloadTaskView> cancel(String taskId) async {
    cancelledTaskId = taskId;
    return task(
      taskId: taskId,
      state: DownloadTaskState.cancelling,
      completedFiles: 0,
      transferredBytes: 1,
      currentFile: 'disc/one.mp3',
    );
  }

  @override
  Future<DownloadTaskView> cleanupStaging(String taskId) async {
    cleanedTaskId = taskId;
    return DownloadTaskView(
      taskId: taskId,
      workId: 'RJ01700554',
      state: DownloadTaskState.cancelled,
      completedFiles: 0,
      totalFiles: 2,
      transferredBytes: 1,
      totalBytes: 16,
      currentFileBytes: 0,
      currentFileSizeBytes: 0,
      activeFiles: 0,
      retryAttempt: 0,
      maxRetries: 3,
      errorCode: 'download_cancelled',
      errorMessage: '下载已取消，暂存文件已保留。',
    );
  }

  @override
  Future<void> clearQueues() async {
    clearQueuesCalled = true;
  }

  @override
  Future<int> clearCompleted() async => 0;

  void emit(DownloadTaskView value) {
    _events.add(value);
  }

  Future<void> close() => _events.close();
}

class FakeExclusionGateway implements ExclusionGateway {
  List<ExclusionRuleView> savedRules = const [];
  ExclusionRuleKind? addedKind;
  String? addedValue;
  String? updatedId;
  ExclusionRuleKind? updatedKind;
  String? updatedValue;
  String? deletedId;

  @override
  Future<List<ExclusionRuleView>> rules() async => savedRules;

  @override
  Future<List<ExclusionRuleView>> add(
    ExclusionRuleKind kind,
    String value,
  ) async {
    addedKind = kind;
    addedValue = value;
    savedRules = [
      ...savedRules,
      ExclusionRuleView(
        id: '1',
        kind: kind,
        value: _normalizeRuleValue(kind, value),
      ),
    ];
    return savedRules;
  }

  @override
  Future<List<ExclusionRuleView>> update(
    String id,
    ExclusionRuleKind kind,
    String value,
  ) async {
    updatedId = id;
    updatedKind = kind;
    updatedValue = value;
    savedRules = [
      for (final rule in savedRules)
        if (rule.id == id)
          ExclusionRuleView(
            id: id,
            kind: kind,
            value: _normalizeRuleValue(kind, value),
          )
        else
          rule,
    ];
    return savedRules;
  }

  @override
  Future<List<ExclusionRuleView>> delete(String id) async {
    deletedId = id;
    savedRules = savedRules.where((rule) => rule.id != id).toList();
    return savedRules;
  }

  @override
  Future<ManualSelectionPlanView> planManualDefaults(
    WorkDetailView work,
  ) async {
    final excluded = <ExcludedFileView>[];
    final selected = <String>[];
    var selectedSize = 0;
    for (final entry in work.tree.where((entry) => !entry.isDirectory)) {
      final matches = [
        for (final rule in savedRules)
          if (rule.kind == ExclusionRuleKind.fileExtension &&
              entry.name.toLowerCase().endsWith('.${rule.value}'))
            ExclusionRuleMatchView(kind: rule.kind, value: rule.value),
      ];
      if (matches.isEmpty) {
        selected.add(entry.path);
        selectedSize += entry.sizeBytes;
      } else {
        excluded.add(ExcludedFileView(path: entry.path, matchedRules: matches));
      }
    }
    return ManualSelectionPlanView(
      selectedPaths: selected,
      selectedCount: selected.length,
      selectedSizeBytes: selectedSize,
      excludedFiles: excluded,
    );
  }
}

String _normalizeRuleValue(ExclusionRuleKind kind, String value) {
  final normalized = value.trim().toLowerCase();
  return kind == ExclusionRuleKind.fileExtension
      ? normalized.replaceFirst(RegExp(r'^\.+'), '')
      : normalized.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
}

const selectedWork = WorkDetailView(
  workId: 'RJ01700554',
  title: 'Download fixture',
  circle: 'Fixture circle',
  coverUrl: '',
  hasSubtitle: true,
  fileCount: 2,
  totalSizeBytes: 16,
  tree: [
    RemoteFileView(
      path: 'disc',
      name: 'disc',
      depth: 0,
      isDirectory: true,
      sizeBytes: 0,
    ),
    RemoteFileView(
      path: 'disc/one.mp3',
      name: 'one.mp3',
      depth: 1,
      isDirectory: false,
      sizeBytes: 11,
      downloadUrl: 'https://fixture.invalid/disc/one.mp3',
    ),
    RemoteFileView(
      path: 'notes.txt',
      name: 'notes.txt',
      depth: 0,
      isDirectory: false,
      sizeBytes: 5,
      downloadUrl: 'https://fixture.invalid/notes.txt',
    ),
  ],
);

DownloadTaskView task({
  required String taskId,
  required DownloadTaskState state,
  required int completedFiles,
  required int transferredBytes,
  String? currentFile,
  bool overlayDownload = false,
}) {
  return DownloadTaskView(
    taskId: taskId,
    workId: 'RJ01700554',
    overlayDownload: overlayDownload,
    state: state,
    currentFilePath: currentFile,
    completedFiles: completedFiles,
    totalFiles: 2,
    transferredBytes: transferredBytes,
    totalBytes: 16,
    currentFileBytes: transferredBytes,
    currentFileSizeBytes: currentFile == null ? 0 : 5,
    activeFiles: state == DownloadTaskState.downloading ? 1 : 0,
    retryAttempt: 0,
    maxRetries: 3,
    stagingPath: '/tmp/staging/RJ01700554',
    errorCode: state == DownloadTaskState.failed ? 'download_http_error' : null,
    errorMessage: state == DownloadTaskState.failed
        ? '下载失败：ASMR.one 返回 HTTP 500。'
        : null,
  );
}

void main() {
  test('bridge excluded files keep typed matched-rule lists', () {
    final rules = excludedFileRulesByPath([
      const ExcludedFileView(
        path: 'Notes.TXT',
        matchedRules: [
          ExclusionRuleMatchView(
            kind: ExclusionRuleKind.fileExtension,
            value: 'txt',
          ),
        ],
      ),
    ]);

    expect(rules['notes.txt'], [
      const ExclusionRuleMatchView(
        kind: ExclusionRuleKind.fileExtension,
        value: 'txt',
      ),
    ]);
    expect(
      () => rules['notes.txt']!.add(
        const ExclusionRuleMatchView(
          kind: ExclusionRuleKind.folderPrefix,
          value: 'disc',
        ),
      ),
      throwsUnsupportedError,
    );
  });

  test('controller applies global exclusions to default manual selection and marks matched files', () {
    final controller = RustAppController(
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
        exclusionRules: [
          ExclusionRuleView(
            id: '1',
            kind: ExclusionRuleKind.folderPrefix,
            value: 'disc',
          ),
          ExclusionRuleView(
            id: '2',
            kind: ExclusionRuleKind.fileExtension,
            value: 'txt',
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    expect(controller.state.selectedPaths, isEmpty);
    expect(controller.state.selectedFileCount, 0);
    expect(controller.state.selectedSizeBytes, 0);
    expect(controller.state.excludedFileRules['disc/one.mp3'], [
      const ExclusionRuleMatchView(
        kind: ExclusionRuleKind.folderPrefix,
        value: 'disc',
      ),
    ]);
    expect(controller.state.excludedFileRules['notes.txt'], [
      const ExclusionRuleMatchView(
        kind: ExclusionRuleKind.fileExtension,
        value: 'txt',
      ),
    ]);
  });

  test('controller saves an exclusion rule and refreshes the temporary picker defaults', () async {
    final gateway = FakeExclusionGateway();
    final controller = RustAppController(
      exclusionGateway: gateway,
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(controller.dispose);

    await controller.addExclusionRule(
      kind: ExclusionRuleKind.fileExtension,
      value: '.TXT',
    );

    expect(gateway.addedKind, ExclusionRuleKind.fileExtension);
    expect(gateway.addedValue, '.TXT');
    expect(controller.state.exclusionRules.single.value, 'txt');
    expect(controller.state.selectedPaths, {'disc/one.mp3'});
    expect(controller.state.excludedFileRules['notes.txt'], [
      const ExclusionRuleMatchView(
        kind: ExclusionRuleKind.fileExtension,
        value: 'txt',
      ),
    ]);
    expect(controller.state.rulesBusy, isFalse);
  });

  test('controller keeps an excluded file override temporary for the current manual task', () async {
    final gateway = FakeDownloadGateway();
    const rules = [
      ExclusionRuleView(
        id: '1',
        kind: ExclusionRuleKind.fileExtension,
        value: 'txt',
      ),
    ];
    final controller = RustAppController(
      downloadGateway: gateway,
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
        exclusionRules: rules,
      ),
    );
    addTearDown(() async {
      controller.dispose();
      await gateway.close();
    });

    expect(controller.state.selectedPaths, {'disc/one.mp3'});
    controller.setFileSelected('notes.txt', selected: true);

    expect(controller.state.selectedPaths, {'disc/one.mp3', 'notes.txt'});
    expect(controller.state.selectedFileCount, 2);
    expect(controller.state.selectedSizeBytes, 16);
    expect(controller.state.excludedFileRules, contains('notes.txt'));
    expect(controller.state.exclusionRules, rules);

    await controller.startSelectedWorkDownload();
    expect(gateway.startedPaths, {'disc/one.mp3', 'notes.txt'});
    expect(controller.state.exclusionRules, rules);
    expect(controller.state.excludedFileRules, contains('notes.txt'));

    controller.closeWorkDetail();
    expect(controller.state.selectedWork, isNull);
    expect(controller.state.selectedPaths, isEmpty);
    expect(controller.state.exclusionRules, rules);
  });

  test(
    'controller expires a manual exclusion override when the task ends',
    () async {
      final gateway = FakeDownloadGateway();
      const rules = [
        ExclusionRuleView(
          id: '1',
          kind: ExclusionRuleKind.fileExtension,
          value: 'txt',
        ),
      ];
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
          exclusionRules: rules,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      controller.setFileSelected('notes.txt', selected: true);
      expect(controller.state.selectedPaths, {'disc/one.mp3', 'notes.txt'});
      await controller.startSelectedWorkDownload();
      gateway.emit(
        task(
          taskId: 'task-1',
          state: DownloadTaskState.completed,
          completedFiles: 2,
          transferredBytes: 16,
        ),
      );
      await pumpEventQueue();

      expect(controller.state.selectedPaths, {'disc/one.mp3'});
      expect(controller.state.excludedRulesFor('notes.txt'), isNotEmpty);
      expect(controller.state.exclusionRules, rules);
    },
  );

  test(
    'controller edits and deletes saved exclusion rules through the gateway',
    () async {
      final gateway = FakeExclusionGateway()
        ..savedRules = const [
          ExclusionRuleView(
            id: '7',
            kind: ExclusionRuleKind.fileExtension,
            value: 'txt',
          ),
        ];
      final controller = RustAppController(
        exclusionGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
          exclusionRules: [
            ExclusionRuleView(
              id: '7',
              kind: ExclusionRuleKind.fileExtension,
              value: 'txt',
            ),
          ],
        ),
      );
      addTearDown(controller.dispose);

      await controller.updateExclusionRule(
        id: '7',
        kind: ExclusionRuleKind.folderPrefix,
        value: r'DISC\',
      );
      expect(gateway.updatedId, '7');
      expect(gateway.updatedKind, ExclusionRuleKind.folderPrefix);
      expect(gateway.updatedValue, r'DISC\');
      expect(controller.state.exclusionRules.single.value, 'disc');
      expect(controller.state.selectedPaths, {'notes.txt'});

      await controller.deleteExclusionRule('7');
      expect(gateway.deletedId, '7');
      expect(controller.state.exclusionRules, isEmpty);
      expect(controller.state.excludedFileRules, isEmpty);
      expect(controller.state.selectedPaths, {'disc/one.mp3', 'notes.txt'});
    },
  );

  test('controller defaults manual selection to all files and updates size immediately', () {
    final controller = RustAppController(
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(controller.dispose);

    expect(controller.state.selectionReady, isTrue);
    expect(
      controller.state.selectedPaths,
      containsAll(<String>{'disc/one.mp3', 'notes.txt'}),
    );
    expect(controller.state.selectedFileCount, 2);
    expect(controller.state.selectedSizeBytes, 16);

    controller.setFileSelected('disc/one.mp3', selected: false);

    expect(controller.state.selectedPaths, {'notes.txt'});
    expect(controller.state.selectedFileCount, 1);
    expect(controller.state.selectedSizeBytes, 5);
  });

  test(
    'controller starts a download with only the current selection',
    () async {
      final gateway = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      controller.setFileSelected('disc/one.mp3', selected: false);
      await controller.startSelectedWorkDownload();

      expect(gateway.startedWork?.workId, 'RJ01700554');
      expect(gateway.startedPaths, {'notes.txt'});
      expect(controller.state.downloadTask?.state, DownloadTaskState.queued);
    },
  );

  test('controller observes overlay mode returned by Rust', () async {
    final gateway = FakeDownloadGateway()..startOverlay = true;
    final controller = RustAppController(
      downloadGateway: gateway,
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(() async {
      controller.dispose();
      await gateway.close();
    });

    await controller.startSelectedWorkDownload();

    expect(controller.state.downloadTask?.overlayDownload, isTrue);
  });

  test(
    'controller rejects an empty manual selection before calling Rust',
    () async {
      final gateway = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      controller.setFileSelected('disc/one.mp3', selected: false);
      controller.setFileSelected('notes.txt', selected: false);
      await controller.startSelectedWorkDownload();

      expect(gateway.startedWork, isNull);
      expect(controller.state.downloadError, '请至少选择一个文件后再下载。');
    },
  );

  test(
    'controller applies audio priority through the planning gateway',
    () async {
      final gateway = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      await controller.useAudioPrioritySelection();

      expect(gateway.audioPriorityWork?.workId, 'RJ01700554');
      expect(controller.state.selectedPaths, {'disc/one.mp3'});
      expect(controller.state.selectedFileCount, 1);
      expect(controller.state.selectedSizeBytes, 11);
      expect(controller.state.selectionBusy, isFalse);
    },
  );

  test('controller batches selection by extension across folders', () {
    final controller = RustAppController(
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(controller.dispose);

    controller.setExtensionSelected('.MP3', selected: false);

    expect(controller.state.selectedPaths, {'notes.txt'});
    expect(controller.state.selectedFileCount, 1);
    expect(controller.state.selectedSizeBytes, 5);

    controller.setExtensionSelected('mp3', selected: true);

    expect(
      controller.state.selectedPaths,
      containsAll(<String>{'disc/one.mp3', 'notes.txt'}),
    );
    expect(controller.state.selectedFileCount, 2);
  });

  test('controller folder selection cascades to every descendant file', () {
    final controller = RustAppController(
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(controller.dispose);

    controller.setDirectorySelected('disc', selected: false);

    expect(controller.state.selectedPaths, {'notes.txt'});
    expect(controller.state.selectedFileCount, 1);
    expect(controller.state.selectedSizeBytes, 5);

    controller.setDirectorySelected('disc', selected: true);

    expect(
      controller.state.selectedPaths,
      containsAll(<String>{'disc/one.mp3', 'notes.txt'}),
    );
    expect(controller.state.selectedFileCount, 2);
    expect(controller.state.selectedSizeBytes, 16);
  });

  test(
    'controller starts the selected Work and follows download progress',
    () async {
      final gateway = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      await controller.startSelectedWorkDownload();

      expect(gateway.startedWork?.workId, 'RJ01700554');
      expect(controller.state.downloadTask?.state, DownloadTaskState.queued);
      expect(controller.state.downloadStarting, isFalse);

      gateway.emit(
        task(
          taskId: 'task-1',
          state: DownloadTaskState.downloading,
          completedFiles: 1,
          transferredBytes: 12,
          currentFile: 'notes.txt',
        ),
      );
      await pumpEventQueue();

      expect(
        controller.state.downloadTask?.state,
        DownloadTaskState.downloading,
      );
      expect(controller.state.downloadTask?.currentFilePath, 'notes.txt');
      expect(controller.state.downloadTask?.completedFiles, 1);
      expect(controller.state.downloadTask?.transferredBytes, 12);
      expect(controller.state.downloadTask?.totalBytes, 16);

      gateway.emit(
        task(
          taskId: 'task-1',
          state: DownloadTaskState.completed,
          completedFiles: 2,
          transferredBytes: 16,
        ),
      );
      await pumpEventQueue();

      expect(controller.state.downloadTask?.state, DownloadTaskState.completed);
      expect(controller.state.downloadTask?.completedFiles, 2);
    },
  );

  test(
    'controller turns a start failure into an actionable download error',
    () async {
      final gateway = FakeDownloadGateway()
        ..startError = const bridge.AppError(
          code: 'work_root_not_directory',
          message: 'The exact Work Root path exists but is not a directory.',
        );
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      await controller.startSelectedWorkDownload();

      expect(controller.state.downloadStarting, isFalse);
      expect(controller.state.downloadTask, isNull);
      expect(
        controller.state.downloadError,
        '目标 Work Root 同名位置是文件或其他非目录，无法覆盖下载。请移走后重试。',
      );
    },
  );

  test('controller surfaces a failed task with its actionable error', () async {
    final gateway = FakeDownloadGateway();
    final controller = RustAppController(
      downloadGateway: gateway,
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(() async {
      controller.dispose();
      await gateway.close();
    });

    await controller.startSelectedWorkDownload();
    gateway.emit(
      task(
        taskId: 'task-1',
        state: DownloadTaskState.failed,
        completedFiles: 1,
        transferredBytes: 11,
        currentFile: 'notes.txt',
      ),
    );
    await pumpEventQueue();

    expect(controller.state.downloadTask?.state, DownloadTaskState.failed);
    expect(controller.state.downloadStarting, isFalse);
    expect(controller.state.downloadError, 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。');
  });

  test('bridge error fallback never exposes English Rust messages', () async {
    final gateway = FakeDownloadGateway()
      ..startError = bridge.AppError(
        code: 'download_task_not_found',
        message: 'The download task no longer exists.',
      );
    final controller = RustAppController(
      downloadGateway: gateway,
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(() async {
      controller.dispose();
      await gateway.close();
    });

    await controller.startSelectedWorkDownload();

    expect(controller.state.downloadError, isNotNull);
    expect(
      controller.state.downloadError,
      isNot(contains('The download task')),
    );
    expect(controller.state.downloadError, contains('下载任务'));
  });

  test(
    'unknown bridge errors use a Chinese fallback without exposing codes',
    () async {
      final gateway = FakeDownloadGateway()
        ..startError = bridge.AppError(
          code: 'future_unmapped_error',
          message: 'Unexpected English bridge failure.',
        );
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      await controller.startSelectedWorkDownload();

      expect(
        controller.state.downloadError,
        isNot(contains('Unexpected English bridge failure')),
      );
      expect(controller.state.downloadError, '操作失败，请稍后重试。');
      expect(
        controller.state.downloadError,
        isNot(contains('future_unmapped_error')),
      );
    },
  );

  test('controller acknowledges cancellation through the gateway', () async {
    final gateway = FakeDownloadGateway();
    final controller = RustAppController(
      downloadGateway: gateway,
      initialState: const AppState(
        initialized: true,
        selectedWork: selectedWork,
      ),
    );
    addTearDown(() async {
      controller.dispose();
      await gateway.close();
    });

    await controller.startSelectedWorkDownload();
    gateway.emit(
      task(
        taskId: 'task-1',
        state: DownloadTaskState.downloading,
        completedFiles: 0,
        transferredBytes: 1,
        currentFile: 'disc/one.mp3',
      ),
    );
    await pumpEventQueue();

    await controller.cancelActiveDownload();

    expect(gateway.cancelledTaskId, 'task-1');
  });

  test(
    'controller drives pause, resume, restart, and staging cleanup controls',
    () async {
      final gateway = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: const AppState(
          initialized: true,
          selectedWork: selectedWork,
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      await controller.startSelectedWorkDownload();
      gateway.emit(
        task(
          taskId: 'task-1',
          state: DownloadTaskState.downloading,
          completedFiles: 0,
          transferredBytes: 1,
          currentFile: 'disc/one.mp3',
        ),
      );
      await pumpEventQueue();

      await controller.pauseActiveDownload();
      expect(gateway.pausedTaskId, 'task-1');
      expect(controller.state.downloadTask?.state, DownloadTaskState.paused);

      await controller.resumeActiveDownload();
      expect(gateway.resumedTaskId, 'task-1');
      expect(controller.state.downloadTask?.state, DownloadTaskState.queued);

      gateway.emit(
        task(
          taskId: 'task-1',
          state: DownloadTaskState.failed,
          completedFiles: 0,
          transferredBytes: 1,
          currentFile: 'disc/one.mp3',
        ),
      );
      await pumpEventQueue();
      await controller.restartActiveDownload();
      expect(gateway.restartedTaskId, 'task-1');
      expect(controller.state.downloadTask?.state, DownloadTaskState.queued);

      gateway.emit(
        task(
          taskId: 'task-1',
          state: DownloadTaskState.cancelled,
          completedFiles: 0,
          transferredBytes: 1,
          currentFile: 'disc/one.mp3',
        ),
      );
      await pumpEventQueue();
      await controller.cleanupActiveDownloadStaging();

      expect(gateway.cleanedTaskId, 'task-1');
      expect(controller.state.downloadTask?.stagingPath, isNull);
      expect(controller.state.notice, '下载暂存文件已清理。');
    },
  );

  test(
    'controller mutates a selected non-current task in the download queue',
    () async {
      final gateway = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: gateway,
        initialState: AppState(
          initialized: true,
          downloadTasks: [
            task(
              taskId: 'queued-other',
              state: DownloadTaskState.queued,
              completedFiles: 0,
              transferredBytes: 0,
            ),
            task(
              taskId: 'active-current',
              state: DownloadTaskState.downloading,
              completedFiles: 0,
              transferredBytes: 1,
            ),
          ],
          downloadTask: task(
            taskId: 'active-current',
            state: DownloadTaskState.downloading,
            completedFiles: 0,
            transferredBytes: 1,
          ),
        ),
      );
      addTearDown(() async {
        controller.dispose();
        await gateway.close();
      });

      await controller.pauseDownload('queued-other');

      expect(gateway.pausedTaskId, 'queued-other');
      final queued = controller.state.downloadTasks.firstWhere(
        (task) => task.taskId == 'queued-other',
      );
      expect(queued.state, DownloadTaskState.paused);
      expect(controller.state.downloadTask?.taskId, 'active-current');
    },
  );

  test('controller exposes persisted download resource drafts', () {
    final controller = RustAppController(
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    controller.setMaxConcurrentWorksDraft('2');
    controller.setFilesPerWorkDraft('3');
    controller.setTimeoutSecondsDraft('45');
    controller.setSpeedLimitBytesPerSecondDraft('1500000');
    controller.setMaxRetriesDraft('4');

    expect(controller.state.maxConcurrentWorks, 2);
    expect(controller.state.filesPerWork, 3);
    expect(controller.state.timeoutSeconds, 45);
    expect(controller.state.speedLimitBytesPerSecond, 1500000);
    expect(controller.state.maxRetries, 4);
  });
}
