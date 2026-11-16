import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/rust_app_controller.dart';
import 'package:asmr_sync/src/rust/api.dart' as bridge;

class FakeDownloadGateway implements DownloadGateway {
  final StreamController<DownloadTaskView> _events =
      StreamController<DownloadTaskView>.broadcast();

  WorkDetailView? startedWork;
  String? cancelledTaskId;
  Object? startError;

  @override
  Future<Stream<DownloadTaskView>> events() async => _events.stream;

  @override
  Future<DownloadTaskView> start(WorkDetailView work) async {
    startedWork = work;
    final error = startError;
    if (error != null) {
      throw error;
    }
    return task(
      taskId: 'task-1',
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

  void emit(DownloadTaskView value) {
    _events.add(value);
  }

  Future<void> close() => _events.close();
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
}) {
  return DownloadTaskView(
    taskId: taskId,
    workId: 'RJ01700554',
    state: state,
    currentFilePath: currentFile,
    completedFiles: completedFiles,
    totalFiles: 2,
    transferredBytes: transferredBytes,
    totalBytes: 16,
    currentFileBytes: transferredBytes,
    currentFileSizeBytes: currentFile == null ? 0 : 5,
    stagingPath: '/tmp/staging/RJ01700554',
    errorCode: state == DownloadTaskState.failed ? 'download_http_error' : null,
    errorMessage: state == DownloadTaskState.failed
        ? '下载失败：ASMR.one 返回 HTTP 500。'
        : null,
  );
}

void main() {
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
          code: 'work_root_exists',
          message: 'The exact Work Root already exists.',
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
        '目标 Work Root 已存在。首次下载不会覆盖现有目录，请检查媒体库。',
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
}
