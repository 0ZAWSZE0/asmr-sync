use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};

use httpmock::prelude::*;
use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, DownloadTaskState, DownloadTaskView, RemoteFileEntry, WorkDetail,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::credential_vault::CredentialVault;

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("download API tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("download API tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("download API tests do not write credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("download API tests do not delete credentials")
    }
}

struct DownloadFixture {
    _program_dir: TempDir,
    library_root: PathBuf,
    finalize_directory: PathBuf,
    api: ApplicationApi,
}

impl DownloadFixture {
    fn new() -> Self {
        let program_dir = TempDir::new().expect("program directory");
        let library_root = program_dir.path().join("library");
        let finalize_directory = program_dir.path().join("finalize");
        let api = ApplicationApi::initialize_with_dependencies(
            program_dir.path().to_string_lossy().into_owned(),
            Arc::new(PlatformVolumeResolver),
            Arc::new(OfflineAsmrOneApi),
            Arc::new(EmptyCredentialVault),
        )
        .expect("application should initialize");
        api.save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect("same-volume settings should be accepted");
        Self {
            _program_dir: program_dir,
            library_root,
            finalize_directory,
            api,
        }
    }

    fn work_root(&self, work_id: &str) -> PathBuf {
        self.library_root.join(work_id)
    }
}

fn entry(
    path: &str,
    name: &str,
    depth: i32,
    is_directory: bool,
    size_bytes: i64,
    download_url: Option<String>,
) -> RemoteFileEntry {
    RemoteFileEntry {
        path: path.to_owned(),
        name: name.to_owned(),
        depth,
        is_directory,
        size_bytes,
        download_url,
    }
}

fn work(entries: Vec<RemoteFileEntry>) -> WorkDetail {
    let file_count = entries.iter().filter(|entry| !entry.is_directory).count();
    let total_size_bytes = entries
        .iter()
        .filter(|entry| !entry.is_directory)
        .map(|entry| entry.size_bytes)
        .sum();
    WorkDetail {
        work_id: "RJ01700554".to_owned(),
        title: "Download fixture".to_owned(),
        circle: "Fixture circle".to_owned(),
        cover_url: String::new(),
        has_subtitle: true,
        file_count: i32::try_from(file_count).expect("fixture file count"),
        total_size_bytes,
        tree: entries,
    }
}

fn wait_for_task(
    api: &ApplicationApi,
    task_id: &str,
    mut predicate: impl FnMut(&DownloadTaskView) -> bool,
) -> DownloadTaskView {
    let deadline = Instant::now() + Duration::from_secs(15);
    loop {
        let task = api
            .download_task(task_id.to_owned())
            .expect("task lookup should succeed")
            .expect("task should exist");
        if predicate(&task) {
            return task;
        }
        assert!(
            Instant::now() < deadline,
            "timed out waiting for task; last state: {task:?}"
        );
        std::thread::sleep(Duration::from_millis(10));
    }
}

fn wait_for_terminal(api: &ApplicationApi, task_id: &str) -> DownloadTaskView {
    wait_for_task(api, task_id, |task| {
        matches!(
            task.state,
            DownloadTaskState::Completed | DownloadTaskState::Failed | DownloadTaskState::Cancelled
        )
    })
}

fn relative_files(root: &Path) -> Vec<PathBuf> {
    fn visit(root: &Path, current: &Path, output: &mut Vec<PathBuf>) {
        for entry in std::fs::read_dir(current).expect("directory entries") {
            let path = entry.expect("directory entry").path();
            if path.is_dir() {
                visit(root, &path, output);
            } else {
                output.push(path.strip_prefix(root).expect("relative file").to_owned());
            }
        }
    }

    let mut output = Vec::new();
    if root.exists() {
        visit(root, root, &mut output);
    }
    output.sort();
    output
}

#[test]
fn first_download_exposes_the_complete_work_root_only_after_all_files_succeed() {
    let server = MockServer::start();
    let first = server.mock(|when, then| {
        when.method(GET).path("/disc/one.mp3");
        then.status(200).body("audio-bytes");
    });
    let second = server.mock(|when, then| {
        when.method(GET).path("/notes.txt");
        then.status(200)
            .delay(Duration::from_millis(250))
            .body("notes");
    });
    let fixture = DownloadFixture::new();
    std::fs::write(fixture.finalize_directory.join("unrelated.txt"), b"keep")
        .expect("unrelated finalize file");
    let work = work(vec![
        entry("disc", "disc", 0, true, 0, None),
        entry(
            "disc/one.mp3",
            "one.mp3",
            1,
            false,
            11,
            Some(format!("{}/disc/one.mp3", server.base_url())),
        ),
        entry(
            "notes.txt",
            "notes.txt",
            0,
            false,
            5,
            Some(format!("{}/notes.txt", server.base_url())),
        ),
    ]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start downloading");
    let target = fixture.work_root("RJ01700554");

    let while_second_downloads = wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading && task.completed_files == 1
    });
    assert!(
        !target.exists(),
        "Work Root must not be visible before every file succeeds"
    );
    assert_eq!(
        while_second_downloads.current_file_path.as_deref(),
        Some("notes.txt")
    );

    let completed = wait_for_terminal(&fixture.api, &started.task_id);
    assert_eq!(completed.state, DownloadTaskState::Completed);
    assert_eq!(completed.completed_files, 2);
    assert_eq!(completed.total_files, 2);
    assert_eq!(completed.transferred_bytes, 16);
    assert_eq!(completed.total_bytes, 16);
    assert_eq!(
        std::fs::read(target.join("disc/one.mp3")).expect("first file"),
        b"audio-bytes"
    );
    assert_eq!(
        std::fs::read(target.join("notes.txt")).expect("second file"),
        b"notes"
    );
    assert_eq!(
        relative_files(&target),
        vec![PathBuf::from("disc/one.mp3"), PathBuf::from("notes.txt")]
    );
    assert_eq!(
        std::fs::read(fixture.finalize_directory.join("unrelated.txt"))
            .expect("unrelated finalize file"),
        b"keep"
    );
    first.assert();
    second.assert();
}

#[test]
fn backslash_separated_remote_paths_are_normalized_inside_the_work_root() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/normalized.mp3");
        then.status(200).body("ok");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        r"folder\nested\file.mp3",
        "file.mp3",
        2,
        false,
        2,
        Some(format!("{}/normalized.mp3", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("normalizable path should start");
    let completed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(completed.state, DownloadTaskState::Completed);
    assert_eq!(
        std::fs::read(
            fixture
                .work_root("RJ01700554")
                .join("folder/nested/file.mp3")
        )
        .expect("normalized nested file"),
        b"ok"
    );
}

#[test]
fn failed_download_keeps_recoverable_staging_and_never_exposes_a_partial_work_root() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/first.mp3");
        then.status(200).body("ok");
    });
    server.mock(|when, then| {
        when.method(GET).path("/second.mp3");
        then.status(500).body("upstream failed");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![
        entry(
            "first.mp3",
            "first.mp3",
            0,
            false,
            2,
            Some(format!("{}/first.mp3", server.base_url())),
        ),
        entry(
            "second.mp3",
            "second.mp3",
            0,
            false,
            2,
            Some(format!("{}/second.mp3", server.base_url())),
        ),
    ]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert_eq!(failed.error_code.as_deref(), Some("download_http_error"));
    assert!(
        failed
            .error_message
            .as_deref()
            .is_some_and(|message| message.contains("500")),
        "failure should be actionable: {failed:?}"
    );
    assert!(!fixture.work_root("RJ01700554").exists());
    let staging = PathBuf::from(failed.staging_path.as_deref().expect("staging path"));
    assert!(staging.is_dir(), "staging should remain recoverable");
    assert_eq!(
        std::fs::read(staging.join("first.mp3")).expect("completed staged file"),
        b"ok"
    );
}

#[test]
fn content_size_mismatch_fails_without_committing_the_work_root() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/wrong.mp3");
        then.status(200).body("short");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "wrong.mp3",
        "wrong.mp3",
        0,
        false,
        99,
        Some(format!("{}/wrong.mp3", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert_eq!(failed.error_code.as_deref(), Some("size_mismatch"));
    assert!(!fixture.work_root("RJ01700554").exists());
    assert!(Path::new(failed.staging_path.as_deref().expect("staging path")).is_dir());
}

#[test]
fn unsafe_remote_paths_are_rejected_before_a_task_or_library_write_starts() {
    let cases = [
        ("traversal", "../escape.mp3", "escape.mp3"),
        ("absolute unix", "/escape.mp3", "escape.mp3"),
        ("absolute windows", r"C:\escape.mp3", "escape.mp3"),
        ("forbidden character", "bad?.mp3", "bad?.mp3"),
        ("reserved device", "CON.mp3", "CON.mp3"),
        ("trailing space", "bad.mp3 ", "bad.mp3 "),
    ];

    for (case_name, path, name) in cases {
        let server = MockServer::start();
        let fixture = DownloadFixture::new();
        let work = work(vec![entry(
            path,
            name,
            0,
            false,
            1,
            Some(format!("{}/file.mp3", server.base_url())),
        )]);

        let error = fixture
            .api
            .start_manual_download(work)
            .expect_err("unsafe path must be rejected");

        assert_eq!(error.code, "invalid_remote_path", "{case_name}: {error:?}");
        assert!(
            !fixture.work_root("RJ01700554").exists(),
            "{case_name} must not write a Work Root"
        );
        assert_eq!(
            std::fs::read_dir(&fixture.library_root)
                .expect("library root")
                .count(),
            0,
            "{case_name} must leave the Library Root untouched"
        );
    }
}

#[test]
fn case_insensitive_duplicate_remote_paths_are_rejected() {
    let server = MockServer::start();
    let fixture = DownloadFixture::new();
    let work = work(vec![
        entry(
            "Folder/first.mp3",
            "first.mp3",
            1,
            false,
            1,
            Some(format!("{}/first.mp3", server.base_url())),
        ),
        entry(
            "folder/second.mp3",
            "second.mp3",
            1,
            false,
            1,
            Some(format!("{}/second.mp3", server.base_url())),
        ),
    ]);

    let error = fixture
        .api
        .start_manual_download(work)
        .expect_err("case-insensitive duplicate folders must be rejected");

    assert_eq!(error.code, "invalid_remote_path");
    assert!(!fixture.work_root("RJ01700554").exists());
}

#[test]
fn an_existing_exact_work_root_fails_before_downloading_and_is_not_modified() {
    let server = MockServer::start();
    let fixture = DownloadFixture::new();
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(&target).expect("existing Work Root");
    std::fs::write(target.join("keep.txt"), b"existing").expect("existing file");
    let work = work(vec![entry(
        "new.mp3",
        "new.mp3",
        0,
        false,
        1,
        Some(format!("{}/new.mp3", server.base_url())),
    )]);

    let error = fixture
        .api
        .start_manual_download(work)
        .expect_err("existing Work Root must reject first download");

    assert_eq!(error.code, "work_root_exists");
    assert_eq!(
        std::fs::read(target.join("keep.txt")).expect("existing file"),
        b"existing"
    );
    assert!(!target.join("new.mp3").exists());
}

#[test]
fn download_requires_valid_saved_library_and_finalize_settings() {
    let program_dir = TempDir::new().expect("program directory");
    let api = ApplicationApi::initialize_with_dependencies(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("application should initialize");
    let work = work(vec![entry(
        "new.mp3",
        "new.mp3",
        0,
        false,
        1,
        Some("https://example.invalid/new.mp3".to_owned()),
    )]);

    let error = api
        .start_manual_download(work)
        .expect_err("missing settings must fail before starting");

    assert_eq!(error.code, "invalid_download_settings");
}

#[test]
fn cancellation_leaves_no_final_work_root_and_keeps_staging() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/slow.mp3");
        then.status(200)
            .delay(Duration::from_millis(750))
            .body("slow");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "slow.mp3",
        "slow.mp3",
        0,
        false,
        4,
        Some(format!("{}/slow.mp3", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    let cancelling = fixture
        .api
        .cancel_download(started.task_id.clone())
        .expect("active task should be cancellable");
    assert!(
        matches!(
            cancelling.state,
            DownloadTaskState::Cancelling | DownloadTaskState::Cancelled
        ),
        "cancellation should be acknowledged before completion: {cancelling:?}"
    );
    let cancelled = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(cancelled.state, DownloadTaskState::Cancelled);
    assert!(!fixture.work_root("RJ01700554").exists());
    assert!(Path::new(cancelled.staging_path.as_deref().expect("staging path")).is_dir());
}
