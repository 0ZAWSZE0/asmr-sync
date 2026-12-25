use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Barrier};
use std::thread;
use std::time::{Duration, Instant};

use httpmock::prelude::*;
use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, DownloadTaskState, DownloadTaskView, ExclusionRuleInput,
    ExclusionRuleKind, LogQueryView, RemoteFileEntry, WorkDetail,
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
    api: ApplicationApi,
}

impl DownloadFixture {
    fn new() -> Self {
        let program_dir = TempDir::new().expect("program directory");
        let library_root = program_dir.path().join("library");
        let api = ApplicationApi::initialize_with_dependencies(
            program_dir.path().to_string_lossy().into_owned(),
            Arc::new(PlatformVolumeResolver),
            Arc::new(OfflineAsmrOneApi),
            Arc::new(EmptyCredentialVault),
        )
        .expect("application should initialize");
        api.save_settings(library_root.to_string_lossy().into_owned(), String::new())
            .expect("library settings should be accepted");
        Self {
            _program_dir: program_dir,
            library_root,
            api,
        }
    }

    fn work_root(&self, work_id: &str) -> PathBuf {
        self.library_root.join(work_id)
    }

    fn overlay_staging_root(&self) -> PathBuf {
        self._program_dir.path().join(".asmr-sync-overlay")
    }

    fn reopen(&self) -> ApplicationApi {
        ApplicationApi::initialize_with_dependencies(
            self._program_dir.path().to_string_lossy().into_owned(),
            Arc::new(PlatformVolumeResolver),
            Arc::new(OfflineAsmrOneApi),
            Arc::new(EmptyCredentialVault),
        )
        .expect("application should reopen")
    }
}

fn start_four_way_download_barrier_server() -> (String, thread::JoinHandle<()>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("parallel download test server");
    let base_url = format!(
        "http://{}",
        listener.local_addr().expect("parallel test server address")
    );
    let barrier = Arc::new(Barrier::new(4));
    let server = thread::spawn(move || {
        let mut workers = Vec::with_capacity(4);
        for _ in 0..4 {
            let (mut stream, _) = listener.accept().expect("parallel download connection");
            let barrier = Arc::clone(&barrier);
            workers.push(thread::spawn(move || {
                stream
                    .set_read_timeout(Some(Duration::from_secs(20)))
                    .expect("request timeout");
                let mut request = [0_u8; 4096];
                let bytes_read = stream.read(&mut request).expect("download request headers");
                assert!(
                    bytes_read > 0,
                    "client closed before sending request headers"
                );
                barrier.wait();
                stream
                    .write_all(
                        b"HTTP/1.1 200 OK\r\nContent-Length: 1\r\nConnection: close\r\n\r\nx",
                    )
                    .expect("download response");
                stream.flush().expect("flush download response");
            }));
        }
        for worker in workers {
            worker.join().expect("parallel download worker");
        }
    });
    (base_url, server)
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
    work_with_id("RJ01700554", entries)
}

fn work_with_id(work_id: &str, entries: Vec<RemoteFileEntry>) -> WorkDetail {
    let file_count = entries.iter().filter(|entry| !entry.is_directory).count();
    let total_size_bytes = entries
        .iter()
        .filter(|entry| !entry.is_directory)
        .map(|entry| entry.size_bytes)
        .sum();
    WorkDetail {
        work_id: work_id.to_owned(),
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

fn assert_no_download_artifacts(root: &Path) {
    fn visit(root: &Path, current: &Path) {
        for entry in std::fs::read_dir(current).expect("directory entries") {
            let path = entry.expect("directory entry").path();
            let name = path
                .file_name()
                .expect("entry name")
                .to_string_lossy()
                .to_ascii_lowercase();
            assert!(
                !name.starts_with(".asmr-sync")
                    && !name.contains("asmr-sync")
                    && !name.ends_with(".part")
                    && !name.ends_with(".tmp")
                    && !name.contains("backup")
                    && name != "manifest.json",
                "download artifact was left inside the Work Root: {}",
                path.strip_prefix(root).unwrap_or(&path).display()
            );
            if path.is_dir() {
                visit(root, &path);
            }
        }
    }

    if root.is_dir() {
        visit(root, root);
    }
}

fn contains_download_artifact(root: &Path, marker: &str) -> bool {
    fn visit(current: &Path, marker: &str) -> bool {
        let Ok(entries) = std::fs::read_dir(current) else {
            return false;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path
                .file_name()
                .is_some_and(|name| name.to_string_lossy().contains(marker))
            {
                return true;
            }
            if path.is_dir() && visit(&path, marker) {
                return true;
            }
        }
        false
    }
    root.is_dir() && visit(root, marker)
}

#[test]
fn manual_selection_plan_rejects_empty_and_unknown_file_selections() {
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "known.mp3",
        "known.mp3",
        0,
        false,
        7,
        Some("https://fixture.invalid/known.mp3".to_owned()),
    )]);

    let empty = fixture
        .api
        .plan_manual_download(work.clone(), Vec::new())
        .expect_err("an empty selection must be rejected");
    assert_eq!(empty.code, "empty_download_selection");

    let unknown = fixture
        .api
        .plan_manual_download(work, vec!["outside.mp3".to_owned()])
        .expect_err("a path absent from the Remote File Tree must be rejected");
    assert_eq!(unknown.code, "invalid_download_selection");
}

#[test]
fn audio_priority_falls_back_to_wav_then_flac_with_matching_variant_assets() {
    let fixture = DownloadFixture::new();
    let wav_and_flac = work(vec![
        entry(
            "track.wav",
            "track.wav",
            0,
            false,
            20,
            Some("https://fixture.invalid/track.wav".to_owned()),
        ),
        entry(
            "track.wav.vtt",
            "track.wav.vtt",
            0,
            false,
            2,
            Some("https://fixture.invalid/track.wav.vtt".to_owned()),
        ),
        entry(
            "track.flac",
            "track.flac",
            0,
            false,
            30,
            Some("https://fixture.invalid/track.flac".to_owned()),
        ),
        entry(
            "track.flac.txt",
            "track.flac.txt",
            0,
            false,
            3,
            Some("https://fixture.invalid/track.flac.txt".to_owned()),
        ),
        entry(
            "cover.jpg",
            "cover.jpg",
            0,
            false,
            5,
            Some("https://fixture.invalid/cover.jpg".to_owned()),
        ),
    ]);
    let wav_plan = fixture
        .api
        .plan_audio_priority_download(wav_and_flac)
        .expect("WAV should be selected when MP3 is absent");
    assert_eq!(
        wav_plan.selected_paths,
        vec![
            "track.wav".to_owned(),
            "track.wav.vtt".to_owned(),
            "cover.jpg".to_owned(),
        ]
    );

    let flac_only = work(vec![
        entry(
            "track.flac",
            "track.flac",
            0,
            false,
            30,
            Some("https://fixture.invalid/track.flac".to_owned()),
        ),
        entry(
            "track.flac.vtt",
            "track.flac.vtt",
            0,
            false,
            3,
            Some("https://fixture.invalid/track.flac.vtt".to_owned()),
        ),
        entry(
            "script.txt",
            "script.txt",
            0,
            false,
            4,
            Some("https://fixture.invalid/script.txt".to_owned()),
        ),
    ]);
    let flac_plan = fixture
        .api
        .plan_audio_priority_download(flac_only)
        .expect("FLAC should be selected when MP3 and WAV are absent");
    assert_eq!(
        flac_plan.selected_paths,
        vec![
            "track.flac".to_owned(),
            "track.flac.vtt".to_owned(),
            "script.txt".to_owned(),
        ]
    );
}

#[test]
fn audio_priority_rejects_a_work_without_supported_audio() {
    let fixture = DownloadFixture::new();
    let work = work(vec![
        entry(
            "cover.jpg",
            "cover.jpg",
            0,
            false,
            8,
            Some("https://fixture.invalid/cover.jpg".to_owned()),
        ),
        entry(
            "script.txt",
            "script.txt",
            0,
            false,
            4,
            Some("https://fixture.invalid/script.txt".to_owned()),
        ),
    ]);

    let error = fixture
        .api
        .plan_audio_priority_download(work)
        .expect_err("audio priority needs one supported audio format");

    assert_eq!(error.code, "no_audio_format_available");
}

#[test]
fn audio_priority_selects_mp3_and_keeps_only_its_variant_and_independent_assets() {
    let fixture = DownloadFixture::new();
    let work = work(vec![
        entry(
            "cover.jpg",
            "cover.jpg",
            0,
            false,
            100,
            Some("https://fixture.invalid/cover.jpg".to_owned()),
        ),
        entry("disc", "disc", 0, true, 0, None),
        entry(
            "disc/track.mp3",
            "track.mp3",
            1,
            false,
            10,
            Some("https://fixture.invalid/disc/track.mp3".to_owned()),
        ),
        entry(
            "disc/track.wav",
            "track.wav",
            1,
            false,
            20,
            Some("https://fixture.invalid/disc/track.wav".to_owned()),
        ),
        entry(
            "disc/track.flac",
            "track.flac",
            1,
            false,
            30,
            Some("https://fixture.invalid/disc/track.flac".to_owned()),
        ),
        entry(
            "disc/track.wav.vtt",
            "track.wav.vtt",
            1,
            false,
            1,
            Some("https://fixture.invalid/disc/track.wav.vtt".to_owned()),
        ),
        entry(
            "disc/track.wav.txt",
            "track.wav.txt",
            1,
            false,
            2,
            Some("https://fixture.invalid/disc/track.wav.txt".to_owned()),
        ),
        entry(
            "disc/track.mp3.vtt",
            "track.mp3.vtt",
            1,
            false,
            3,
            Some("https://fixture.invalid/disc/track.mp3.vtt".to_owned()),
        ),
        entry(
            "readme.txt",
            "readme.txt",
            0,
            false,
            4,
            Some("https://fixture.invalid/readme.txt".to_owned()),
        ),
        entry(
            "reading.pdf",
            "reading.pdf",
            0,
            false,
            5,
            Some("https://fixture.invalid/reading.pdf".to_owned()),
        ),
    ]);

    let plan = fixture
        .api
        .plan_audio_priority_download(work)
        .expect("the Work has an MP3 variant");

    assert_eq!(
        plan.selected_paths,
        vec![
            "cover.jpg".to_owned(),
            "disc/track.mp3".to_owned(),
            "disc/track.mp3.vtt".to_owned(),
            "readme.txt".to_owned(),
            "reading.pdf".to_owned(),
        ]
    );
    assert_eq!(plan.selected_count, 5);
    assert_eq!(plan.selected_size_bytes, 122);
}

#[test]
fn selected_manual_download_rejects_an_empty_selection_before_creating_a_task() {
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "track.mp3",
        "track.mp3",
        0,
        false,
        7,
        Some("https://fixture.invalid/track.mp3".to_owned()),
    )]);

    let error = fixture
        .api
        .start_selected_manual_download(work, Vec::new())
        .expect_err("an empty manual selection must not start");

    assert_eq!(error.code, "empty_download_selection");
    assert!(fixture.api.download_tasks().is_empty());
    assert!(!fixture.work_root("RJ01700554").exists());
}

#[test]
fn selected_manual_download_downloads_only_the_chosen_subset_without_subtitle_filtering() {
    let server = MockServer::start();
    let audio = server.mock(|when, then| {
        when.method(GET).path("/disc/one.mp3");
        then.status(200).body("audio-bytes");
    });
    let notes = server.mock(|when, then| {
        when.method(GET).path("/notes.txt");
        then.status(200)
            .delay(Duration::from_millis(250))
            .body("notes");
    });
    let unselected = server.mock(|when, then| {
        when.method(GET).path("/skip.flac");
        then.status(200).body("must-not-download");
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 1,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
    let mut selected_work = work(vec![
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
        entry(
            "skip.flac",
            "skip.flac",
            0,
            false,
            4,
            Some(format!("{}/skip.flac", server.base_url())),
        ),
    ]);
    selected_work.has_subtitle = false;

    let started = fixture
        .api
        .start_selected_manual_download(
            selected_work,
            vec!["disc/one.mp3".to_owned(), "notes.txt".to_owned()],
        )
        .expect("a manual selection should not be blocked by subtitle state");
    let target = fixture.work_root("RJ01700554");

    let while_notes_downloads = wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
            && task.completed_files == 1
            && task.current_file_path.as_deref() == Some("notes.txt")
    });
    assert!(
        !target.exists(),
        "Work Root must not appear before every selected file succeeds"
    );
    assert_eq!(while_notes_downloads.total_files, 2);
    assert_eq!(while_notes_downloads.total_bytes, 16);

    let completed = wait_for_terminal(&fixture.api, &started.task_id);
    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert_eq!(completed.completed_files, 2);
    assert_eq!(completed.total_files, 2);
    assert_eq!(
        relative_files(&target),
        vec![PathBuf::from("disc/one.mp3"), PathBuf::from("notes.txt")]
    );
    audio.assert_calls(1);
    notes.assert_calls(1);
    unselected.assert_calls(0);
}

#[test]
fn manual_selection_plan_reports_known_files_once_with_their_total_size() {
    let fixture = DownloadFixture::new();
    let work = work(vec![
        entry("disc", "disc", 0, true, 0, None),
        entry(
            "disc/one.mp3",
            "one.mp3",
            1,
            false,
            11,
            Some("https://fixture.invalid/disc/one.mp3".to_owned()),
        ),
        entry(
            "notes.txt",
            "notes.txt",
            0,
            false,
            5,
            Some("https://fixture.invalid/notes.txt".to_owned()),
        ),
    ]);

    let plan = fixture
        .api
        .plan_manual_download(
            work,
            vec![
                "disc/one.mp3".to_owned(),
                "notes.txt".to_owned(),
                r"DISC\ONE.MP3".to_owned(),
            ],
        )
        .expect("known selected files should form a valid plan");

    assert_eq!(
        plan.selected_paths,
        vec!["disc/one.mp3".to_owned(), "notes.txt".to_owned()]
    );
    assert_eq!(plan.selected_count, 2);
    assert_eq!(plan.selected_size_bytes, 16);
}

#[test]
fn manual_download_submission_keeps_an_excluded_file_selected_for_this_task_only() {
    let fixture = DownloadFixture::new();
    fixture
        .api
        .add_exclusion_rule(ExclusionRuleInput {
            kind: ExclusionRuleKind::FileExtension,
            value: "mp3".to_owned(),
        })
        .expect("global exclusion should save");
    let work = work(vec![
        entry(
            "track.mp3",
            "track.mp3",
            0,
            false,
            10,
            Some("https://fixture.invalid/track.mp3".to_owned()),
        ),
        entry(
            "notes.txt",
            "notes.txt",
            0,
            false,
            5,
            Some("https://fixture.invalid/notes.txt".to_owned()),
        ),
    ]);

    let defaults = fixture
        .api
        .plan_manual_download_defaults(work.clone(), Vec::new())
        .expect("defaults should exclude MP3");
    assert_eq!(defaults.selected_paths, vec!["notes.txt"]);

    let task = fixture
        .api
        .start_selected_manual_download(work, vec!["track.mp3".to_owned()])
        .expect("an explicit manual override should be accepted");
    assert_eq!(task.total_files, 1);
    assert_eq!(task.total_bytes, 10);
    assert_eq!(
        fixture.api.exclusion_rules().expect("rules should survive"),
        vec![super::ExclusionRuleView {
            id: 1,
            kind: ExclusionRuleKind::FileExtension,
            value: "mp3".to_owned(),
        }],
        "starting an override must not mutate global rules"
    );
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
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 1,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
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
    assert!(
        !started.overlay_download,
        "a new Work Root must use the staging/finalize commit path"
    );
    let target = fixture.work_root("RJ01700554");

    let while_second_downloads = wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
            && task.completed_files == 1
            && task.current_file_path.as_deref() == Some("notes.txt")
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
    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert!(!completed.overlay_download);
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

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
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
fn overlay_size_mismatch_keeps_every_existing_file_unchanged() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/too-short.mp3");
        then.status(200).body("short");
    });
    let fixture = DownloadFixture::new();
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(&target).expect("existing Work Root");
    std::fs::write(target.join("too-short.mp3"), b"old-selected").expect("old selected file");
    std::fs::write(target.join("keep.txt"), b"old-unselected").expect("old unselected file");
    let work = work(vec![entry(
        "too-short.mp3",
        "too-short.mp3",
        0,
        false,
        99,
        Some(format!("{}/too-short.mp3", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_selected_manual_download(work, vec!["too-short.mp3".to_owned()])
        .expect("overlay task should start");
    assert!(started.overlay_download);
    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert!(failed.overlay_download);
    assert_eq!(failed.error_code.as_deref(), Some("size_mismatch"));
    assert_eq!(
        std::fs::read(target.join("too-short.mp3")).expect("old selected file"),
        b"old-selected"
    );
    assert_eq!(
        std::fs::read(target.join("keep.txt")).expect("old unselected file"),
        b"old-unselected"
    );
    assert_no_download_artifacts(&target);
}

#[test]
fn overlay_download_failure_before_finalizing_keeps_old_selected_files() {
    let server = MockServer::start();
    let first = server.mock(|when, then| {
        when.method(GET).path("/first.bin");
        then.status(200).body("first");
    });
    let second = server.mock(|when, then| {
        when.method(GET).path("/second.bin");
        then.status(500).body("upstream failed");
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 1,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(&target).expect("existing Work Root");
    std::fs::write(target.join("first.bin"), b"old-first").expect("old first file");
    std::fs::write(target.join("second.bin"), b"old-second").expect("old second file");
    std::fs::write(target.join("keep.txt"), b"old-keep").expect("old unselected file");
    let work = work(vec![
        entry(
            "first.bin",
            "first.bin",
            0,
            false,
            5,
            Some(format!("{}/first.bin", server.base_url())),
        ),
        entry(
            "second.bin",
            "second.bin",
            0,
            false,
            5,
            Some(format!("{}/second.bin", server.base_url())),
        ),
    ]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("overlay task should start");
    assert!(started.overlay_download);
    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert!(failed.overlay_download);
    assert_eq!(failed.error_code.as_deref(), Some("download_http_error"));
    assert_eq!(
        std::fs::read(target.join("first.bin")).expect("old first file"),
        b"old-first"
    );
    assert_eq!(
        std::fs::read(target.join("second.bin")).expect("old second file"),
        b"old-second"
    );
    assert_eq!(
        std::fs::read(target.join("keep.txt")).expect("old unselected file"),
        b"old-keep"
    );
    assert_no_download_artifacts(&target);
    assert!(Path::new(failed.staging_path.as_deref().expect("staging path")).is_dir());
    first.assert_calls(1);
    second.assert_calls(1);
}

#[test]
fn overlay_finalize_failure_keeps_unreplaced_files_and_cleans_temporary_files() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/first.bin");
        then.status(200).body("new-first");
    });
    server.mock(|when, then| {
        when.method(GET).path("/conflict/file.mp3");
        then.status(200).body("new-nested");
    });
    let fixture = DownloadFixture::new();
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(&target).expect("existing Work Root");
    std::fs::write(target.join("first.bin"), b"old-first").expect("old first file");
    std::fs::write(target.join("conflict"), b"old-conflict-file").expect("conflicting parent file");
    std::fs::write(target.join("keep.txt"), b"old-keep").expect("old unselected file");
    let work = work(vec![
        entry(
            "first.bin",
            "first.bin",
            0,
            false,
            9,
            Some(format!("{}/first.bin", server.base_url())),
        ),
        entry(
            "conflict/file.mp3",
            "file.mp3",
            1,
            false,
            10,
            Some(format!("{}/conflict/file.mp3", server.base_url())),
        ),
    ]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("overlay task should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert!(failed.overlay_download);
    assert_eq!(
        failed.error_code.as_deref(),
        Some("overlay_parent_not_directory")
    );
    assert_eq!(
        std::fs::read(target.join("first.bin")).expect("already replaced file"),
        b"new-first"
    );
    assert_eq!(
        std::fs::read(target.join("conflict")).expect("conflicting old file"),
        b"old-conflict-file"
    );
    assert_eq!(
        std::fs::read(target.join("keep.txt")).expect("old unselected file"),
        b"old-keep"
    );
    assert_no_download_artifacts(&target);
    assert!(
        !fixture.overlay_staging_root().exists(),
        "overlay replacement staging must be cleaned outside the Library Root"
    );
}

#[test]
fn overlay_replacement_staging_stays_outside_the_work_root_during_finalize() {
    let server = MockServer::start();
    let request = server.mock(|when, then| {
        when.method(GET).path_matches(r"^/batch/\d{3}\.bin$");
        then.status(200).body("x");
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 8,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(&target).expect("existing Work Root");
    let files = (0..128)
        .map(|index| {
            let path = format!("batch/{index:03}.bin");
            entry(
                &path,
                &format!("{index:03}.bin"),
                1,
                false,
                1,
                Some(format!("{}/{}", server.base_url(), path)),
            )
        })
        .collect::<Vec<_>>();
    let external_staging = fixture.overlay_staging_root();
    let stop = Arc::new(AtomicBool::new(false));
    let observed_external_staging = Arc::new(AtomicBool::new(false));
    let observed_work_root_artifact = Arc::new(AtomicBool::new(false));
    let watcher = {
        let stop = Arc::clone(&stop);
        let observed_external_staging = Arc::clone(&observed_external_staging);
        let observed_work_root_artifact = Arc::clone(&observed_work_root_artifact);
        let target = target.clone();
        let external_staging = external_staging.clone();
        thread::spawn(move || {
            while !stop.load(Ordering::SeqCst) {
                if external_staging.exists() {
                    observed_external_staging.store(true, Ordering::SeqCst);
                }
                if contains_download_artifact(&target, "asmr-sync-overlay") {
                    observed_work_root_artifact.store(true, Ordering::SeqCst);
                }
                thread::sleep(Duration::from_millis(1));
            }
        })
    };

    let started = fixture
        .api
        .start_manual_download(work(files))
        .expect("overlay task should start");
    let completed = wait_for_terminal(&fixture.api, &started.task_id);
    stop.store(true, Ordering::SeqCst);
    watcher.join().expect("overlay staging watcher");

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert!(
        observed_external_staging.load(Ordering::SeqCst),
        "finalize must use a same-volume replacement area outside the Work Root"
    );
    assert!(
        !observed_work_root_artifact.load(Ordering::SeqCst),
        "overlay temporary files must never appear in the media Library Root"
    );
    assert!(!external_staging.exists());
    assert_no_download_artifacts(&target);
    request.assert_calls(128);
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
fn manual_download_into_an_existing_work_root_replaces_only_selected_files() {
    let server = MockServer::start();
    let selected = server.mock(|when, then| {
        when.method(GET).path("/disc/selected.mp3");
        then.status(200).body("new-audio");
    });
    let added = server.mock(|when, then| {
        when.method(GET).path("/new/sub/added.mp3");
        then.status(200).body("new-addition");
    });
    let unselected = server.mock(|when, then| {
        when.method(GET).path("/unselected.flac");
        then.status(200).body("must-not-download");
    });
    let fixture = DownloadFixture::new();
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(target.join("disc")).expect("existing selected folder");
    std::fs::create_dir_all(target.join("untracked")).expect("existing unselected folder");
    std::fs::write(target.join("keep.txt"), b"keep-root").expect("unselected root file");
    std::fs::write(target.join("disc/selected.mp3"), b"old-audio")
        .expect("selected file to replace");
    std::fs::write(target.join("disc/keep.flac"), b"keep-nested").expect("unselected nested file");
    std::fs::write(target.join("untracked/treasure.bin"), b"keep-untracked")
        .expect("unselected existing folder file");
    let work = work(vec![
        entry("disc", "disc", 0, true, 0, None),
        entry(
            "disc/selected.mp3",
            "selected.mp3",
            1,
            false,
            9,
            Some(format!("{}/disc/selected.mp3", server.base_url())),
        ),
        entry(
            "unselected.flac",
            "unselected.flac",
            0,
            false,
            17,
            Some(format!("{}/unselected.flac", server.base_url())),
        ),
        entry(
            "new/sub/added.mp3",
            "added.mp3",
            2,
            false,
            12,
            Some(format!("{}/new/sub/added.mp3", server.base_url())),
        ),
    ]);

    let started = fixture
        .api
        .start_selected_manual_download(
            work,
            vec![
                "disc/selected.mp3".to_owned(),
                "new/sub/added.mp3".to_owned(),
            ],
        )
        .expect("an existing Work Root should enter Overlay Download mode");

    assert!(started.overlay_download);
    let completed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert!(completed.overlay_download);
    assert_eq!(
        std::fs::read(target.join("disc/selected.mp3")).expect("replaced selected file"),
        b"new-audio"
    );
    assert_eq!(
        std::fs::read(target.join("new/sub/added.mp3")).expect("new selected file"),
        b"new-addition"
    );
    assert_eq!(
        std::fs::read(target.join("keep.txt")).expect("unselected root file"),
        b"keep-root"
    );
    assert_eq!(
        std::fs::read(target.join("disc/keep.flac")).expect("unselected nested file"),
        b"keep-nested"
    );
    assert_eq!(
        std::fs::read(target.join("untracked/treasure.bin")).expect("unselected folder file"),
        b"keep-untracked"
    );
    assert_eq!(
        relative_files(&target),
        vec![
            PathBuf::from("disc/keep.flac"),
            PathBuf::from("disc/selected.mp3"),
            PathBuf::from("keep.txt"),
            PathBuf::from("new/sub/added.mp3"),
            PathBuf::from("untracked/treasure.bin"),
        ]
    );
    assert_no_download_artifacts(&target);
    selected.assert_calls(1);
    added.assert_calls(1);
    unselected.assert_calls(0);
}

#[test]
fn a_non_directory_at_the_exact_work_root_path_fails_clearly() {
    let server = MockServer::start();
    let download = server.mock(|when, then| {
        when.method(GET).path("/file.mp3");
        then.status(200).body("new");
    });
    let fixture = DownloadFixture::new();
    let target = fixture.work_root("RJ01700554");
    std::fs::write(&target, b"not-a-directory").expect("conflicting Work Root path");
    let work = work(vec![entry(
        "file.mp3",
        "file.mp3",
        0,
        false,
        3,
        Some(format!("{}/file.mp3", server.base_url())),
    )]);

    let error = fixture
        .api
        .start_selected_manual_download(work, vec!["file.mp3".to_owned()])
        .expect_err("a file at the exact Work Root path must be rejected");

    assert_eq!(error.code, "work_root_not_directory");
    assert!(
        error.message.contains("not a directory"),
        "error should explain the path-type conflict: {error:?}"
    );
    assert_eq!(
        std::fs::read(&target).expect("conflicting Work Root path"),
        b"not-a-directory"
    );
    download.assert_calls(0);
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
fn unavailable_log_storage_does_not_break_the_download_path() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/logs-unavailable.mp3");
        then.status(200).body("download-still-works");
    });
    let program_dir = TempDir::new().expect("program directory");
    let data_dir = program_dir.path().join("data");
    std::fs::create_dir_all(&data_dir).expect("data directory");
    std::fs::write(data_dir.join("logs"), b"not-a-directory").expect("blocking log file");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = ApplicationApi::initialize_with_dependencies(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("log failure must not fail application startup");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    let work = work(vec![entry(
        "logs-unavailable.mp3",
        "logs-unavailable.mp3",
        0,
        false,
        20,
        Some(format!("{}/logs-unavailable.mp3", server.base_url())),
    )]);

    let started = api
        .start_manual_download(work)
        .expect("download should start despite unavailable logs");
    let completed = wait_for_terminal(&api, &started.task_id);

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "download failed when logs were unavailable: {completed:?}"
    );
    assert_eq!(
        std::fs::read(library_root.join("RJ01700554/logs-unavailable.mp3"))
            .expect("downloaded file"),
        b"download-still-works"
    );
    let error = api
        .query_logs(LogQueryView {
            minimum_level: None,
            event_code: None,
            keyword: None,
            cursor: None,
            limit: 20,
        })
        .expect_err("log storage should remain independently diagnosable");
    assert_eq!(error.code, "log_storage_unavailable");
    api.shutdown().expect("shutdown should succeed");
}

#[test]
fn shutdown_pauses_active_download_preserves_staging_and_is_idempotent() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/shutdown.mp3");
        then.status(200)
            .delay(Duration::from_millis(900))
            .body("shutdown");
    });
    let fixture = DownloadFixture::new();
    let first_work = work(vec![entry(
        "shutdown.mp3",
        "shutdown.mp3",
        0,
        false,
        8,
        Some(format!("{}/shutdown.mp3", server.base_url())),
    )]);
    let started = fixture
        .api
        .start_manual_download(first_work)
        .expect("download should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });

    let report = fixture.api.shutdown().expect("shutdown should succeed");
    let task = fixture
        .api
        .download_task(started.task_id.clone())
        .expect("task lookup")
        .expect("task should remain persisted");

    assert!(report.scheduler_stopped);
    assert!(report.active_downloads_finished);
    assert!(report.staging_preserved);
    assert!(!report.idempotent_replay);
    assert_eq!(task.state, DownloadTaskState::Paused);
    assert!(
        Path::new(task.staging_path.as_deref().expect("staging path")).is_dir(),
        "shutdown must preserve staging"
    );
    assert!(
        !fixture.work_root("RJ01700554").exists(),
        "shutdown must not expose a partial Work Root"
    );

    let task_logs = fixture
        .api
        .query_logs(LogQueryView {
            minimum_level: None,
            event_code: None,
            keyword: Some(started.task_id.clone()),
            cursor: None,
            limit: 100,
        })
        .expect("task logs should be queryable");
    assert!(
        task_logs
            .entries
            .iter()
            .any(|entry| entry.event_code == "download_started")
    );
    assert!(
        task_logs
            .entries
            .iter()
            .any(|entry| entry.event_code == "download_paused")
    );
    let shutdown_logs = fixture
        .api
        .query_logs(LogQueryView {
            minimum_level: None,
            event_code: None,
            keyword: Some("shutdown".to_owned()),
            cursor: None,
            limit: 100,
        })
        .expect("shutdown logs should be queryable");
    assert!(
        shutdown_logs
            .entries
            .iter()
            .any(|entry| { entry.event_code == "application_shutdown_started" })
    );
    assert!(
        shutdown_logs
            .entries
            .iter()
            .any(|entry| { entry.event_code == "application_shutdown_finished" })
    );

    let repeated = fixture.api.shutdown().expect("repeated shutdown");
    assert!(repeated.idempotent_replay);
    let error = fixture
        .api
        .start_manual_download(work(vec![entry(
            "second.mp3",
            "second.mp3",
            0,
            false,
            1,
            Some(format!("{}/second.mp3", server.base_url())),
        )]))
        .expect_err("shutdown must reject new work");
    assert_eq!(error.code, "application_shutting_down");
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

#[test]
fn overlay_cancellation_keeps_old_files_and_leaves_no_work_root_artifacts() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/slow.mp3");
        then.status(200)
            .delay(Duration::from_millis(750))
            .body("slow");
    });
    let fixture = DownloadFixture::new();
    let target = fixture.work_root("RJ01700554");
    std::fs::create_dir_all(&target).expect("existing Work Root");
    std::fs::write(target.join("slow.mp3"), b"old-slow").expect("old selected file");
    std::fs::write(target.join("keep.txt"), b"old-keep").expect("old unselected file");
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
        .start_selected_manual_download(work, vec!["slow.mp3".to_owned()])
        .expect("overlay task should start");
    assert!(started.overlay_download);
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    fixture
        .api
        .cancel_download(started.task_id.clone())
        .expect("active overlay task should be cancellable");
    let cancelled = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(cancelled.state, DownloadTaskState::Cancelled);
    assert!(cancelled.overlay_download);
    assert_eq!(
        std::fs::read(target.join("slow.mp3")).expect("old selected file"),
        b"old-slow"
    );
    assert_eq!(
        std::fs::read(target.join("keep.txt")).expect("old unselected file"),
        b"old-keep"
    );
    assert_no_download_artifacts(&target);
    assert!(Path::new(cancelled.staging_path.as_deref().expect("staging path")).is_dir());
    assert!(
        !fixture.overlay_staging_root().exists(),
        "cancelled Overlay Download must clean external replacement staging"
    );
}

#[test]
fn pause_and_resume_preserve_completed_files_and_range_download_the_partial_file() {
    let server = MockServer::start();
    let completed_file = server.mock(|when, then| {
        when.method(GET).path("/done.bin").header_missing("range");
        then.status(200).body("done!");
    });
    let initial_partial_request = server.mock(|when, then| {
        when.method(GET).path("/resume.bin").header_missing("range");
        then.status(200)
            .delay(Duration::from_millis(1_000))
            .body("0123456789");
    });
    let ranged_request = server.mock(|when, then| {
        when.method(GET)
            .path("/resume.bin")
            .header("range", "bytes=4-");
        then.status(206)
            .header("content-range", "bytes 4-9/10")
            .header("content-length", "6")
            .body("456789");
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 1,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
    let work = work(vec![
        entry(
            "done.bin",
            "done.bin",
            0,
            false,
            5,
            Some(format!("{}/done.bin", server.base_url())),
        ),
        entry(
            "resume.bin",
            "resume.bin",
            0,
            false,
            10,
            Some(format!("{}/resume.bin", server.base_url())),
        ),
    ]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
            && task.completed_files == 1
            && task.current_file_path.as_deref() == Some("resume.bin")
    });
    fixture
        .api
        .pause_download(started.task_id.clone())
        .expect("running task should pause");
    let paused = wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Paused && task.active_files == 0
    });
    assert_eq!(paused.completed_files, 1);
    assert!(!fixture.work_root("RJ01700554").exists());

    let staging = PathBuf::from(paused.staging_path.as_deref().expect("staging path"));
    assert_eq!(
        std::fs::read(staging.join("done.bin")).expect("completed staged file"),
        b"done!"
    );
    std::fs::write(staging.join(".resume.bin.asmr-sync.part"), b"0123")
        .expect("seed interrupted partial file");

    let resumed = fixture
        .api
        .pause_download(started.task_id.clone())
        .expect_err("pausing an already paused task should not start work");
    assert_eq!(resumed.code, "download_not_running");

    fixture
        .api
        .resume_download(started.task_id.clone())
        .expect("paused task should resume");
    let completed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert_eq!(completed.transferred_bytes, 15);
    assert_eq!(
        std::fs::read(fixture.work_root("RJ01700554").join("resume.bin")).expect("resumed file"),
        b"0123456789"
    );
    assert_eq!(
        std::fs::read(fixture.work_root("RJ01700554").join("done.bin"))
            .expect("already completed file"),
        b"done!"
    );
    completed_file.assert_calls(1);
    assert!(initial_partial_request.calls() <= 1);
    ranged_request.assert_calls(1);
}

#[test]
fn cancellation_preserves_staging_until_explicit_cleanup_is_requested() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/cleanup.mp3");
        then.status(200)
            .delay(Duration::from_millis(500))
            .body("cleanup");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "cleanup.mp3",
        "cleanup.mp3",
        0,
        false,
        7,
        Some(format!("{}/cleanup.mp3", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    fixture
        .api
        .cancel_download(started.task_id.clone())
        .expect("running task should cancel");
    let cancelled = wait_for_terminal(&fixture.api, &started.task_id);
    let staging_root = PathBuf::from(cancelled.staging_path.as_deref().expect("staging path"));
    assert!(staging_root.is_dir(), "cancellation must preserve staging");

    let cleaned = fixture
        .api
        .cleanup_download_staging(started.task_id.clone())
        .expect("cancelled staging should be explicitly cleanable");

    assert_eq!(cleaned.state, DownloadTaskState::Cancelled);
    assert_eq!(cleaned.staging_path, None);
    assert!(
        !staging_root.exists(),
        "cleanup must remove the Work staging directory"
    );
    assert!(!fixture.work_root("RJ01700554").exists());
    assert_eq!(
        std::fs::read_dir(&fixture.library_root)
            .expect("library root")
            .count(),
        0
    );
}

#[test]
fn retryable_http_failures_use_exponential_backoff_and_exhaust_the_configured_retries() {
    let server = MockServer::start();
    let failed_request = server.mock(|when, then| {
        when.method(GET).path("/transient.mp3");
        then.status(503).body("temporarily unavailable");
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 2,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 3,
        })
        .expect("download settings should save");
    let work = work(vec![entry(
        "transient.mp3",
        "transient.mp3",
        0,
        false,
        4,
        Some(format!("{}/transient.mp3", server.base_url())),
    )]);

    let started_at = Instant::now();
    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);
    let elapsed = started_at.elapsed();

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert_eq!(failed.error_code.as_deref(), Some("download_http_error"));
    assert_eq!(failed.retry_attempt, 3);
    assert_eq!(failed.max_retries, 3);
    assert!(
        failed
            .error_message
            .as_deref()
            .is_some_and(|message| message.contains("3")),
        "retry exhaustion should explain how many retries were used: {failed:?}"
    );
    failed_request.assert_calls(4);
    assert!(
        elapsed >= Duration::from_millis(600),
        "three exponential backoff delays should exceed a linear one-delay-per-retry pattern: {elapsed:?}"
    );
    assert!(!fixture.work_root("RJ01700554").exists());
}

#[test]
fn permanent_http_failures_stop_without_retrying() {
    let server = MockServer::start();
    let rejected_request = server.mock(|when, then| {
        when.method(GET).path("/permanent.mp3");
        then.status(403).body("forbidden");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "permanent.mp3",
        "permanent.mp3",
        0,
        false,
        4,
        Some(format!("{}/permanent.mp3", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert_eq!(failed.error_code.as_deref(), Some("download_http_error"));
    assert_eq!(failed.retry_attempt, 0);
    assert!(
        failed
            .error_message
            .as_deref()
            .is_some_and(|message| message.contains("403")),
        "permanent failure should preserve the HTTP reason: {failed:?}"
    );
    rejected_request.assert_calls(1);
    assert!(!fixture.work_root("RJ01700554").exists());
}

#[test]
fn configured_work_and_per_work_file_parallelism_are_observable() {
    let (base_url, server) = start_four_way_download_barrier_server();
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 2,
            files_per_work: 2,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
    let first_work = work_with_id(
        "RJ00000001",
        vec![
            entry(
                "a1.bin",
                "a1.bin",
                0,
                false,
                1,
                Some(format!("{base_url}/a1.bin")),
            ),
            entry(
                "a2.bin",
                "a2.bin",
                0,
                false,
                1,
                Some(format!("{base_url}/a2.bin")),
            ),
        ],
    );
    let second_work = work_with_id(
        "RJ00000002",
        vec![
            entry(
                "b1.bin",
                "b1.bin",
                0,
                false,
                1,
                Some(format!("{base_url}/b1.bin")),
            ),
            entry(
                "b2.bin",
                "b2.bin",
                0,
                false,
                1,
                Some(format!("{base_url}/b2.bin")),
            ),
        ],
    );

    let first = fixture
        .api
        .start_manual_download(first_work)
        .expect("first Work should start");
    let second = fixture
        .api
        .start_manual_download(second_work)
        .expect("second Work should enter the configured concurrency slot");
    assert_eq!(second.state, DownloadTaskState::Queued);

    assert!(!fixture.library_root.join("RJ00000001").exists());
    assert!(!fixture.library_root.join("RJ00000002").exists());

    let first_terminal = wait_for_terminal(&fixture.api, &first.task_id);
    let second_terminal = wait_for_terminal(&fixture.api, &second.task_id);
    assert_eq!(
        first_terminal.state,
        DownloadTaskState::Completed,
        "{first_terminal:?}"
    );
    assert_eq!(
        second_terminal.state,
        DownloadTaskState::Completed,
        "{second_terminal:?}"
    );
    assert!(fixture.library_root.join("RJ00000001").is_dir());
    assert!(fixture.library_root.join("RJ00000002").is_dir());
    server.join().expect("parallel download server");
}

#[test]
fn overlay_download_starts_without_a_saved_finalize_directory() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/overlay-no-finalize.mp3");
        then.status(200).body("new-audio");
    });
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    std::fs::create_dir(&library_root).expect("library root");
    let work_root = library_root.join("RJ01700554");
    std::fs::create_dir(&work_root).expect("existing Work Root");
    std::fs::write(work_root.join("keep.txt"), b"keep").expect("unselected file");

    let api = ApplicationApi::initialize_with_dependencies(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("application should initialize");
    let saved = api
        .save_settings(library_root.to_string_lossy().into_owned(), String::new())
        .expect("Library Root only settings should be accepted");
    assert_eq!(saved.settings.finalize_directory, None);
    let work = work(vec![entry(
        "overlay-no-finalize.mp3",
        "overlay-no-finalize.mp3",
        0,
        false,
        9,
        Some(format!("{}/overlay-no-finalize.mp3", server.base_url())),
    )]);

    let started = api
        .start_manual_download(work)
        .expect("an existing Work Root must allow Overlay Download without finalize settings");
    assert!(started.overlay_download);
    let completed = wait_for_terminal(&api, &started.task_id);
    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert_eq!(
        std::fs::read(work_root.join("overlay-no-finalize.mp3")).expect("replaced file"),
        b"new-audio"
    );
    assert_eq!(
        std::fs::read(work_root.join("keep.txt")).expect("unselected file"),
        b"keep"
    );
    assert!(
        !program_dir.path().join(".asmr-sync-overlay").exists(),
        "successful Overlay Download must clean external replacement staging"
    );
}

#[test]
fn new_work_downloads_directly_without_finalize_directory() {
    let server = MockServer::start();
    let request = server.mock(|when, then| {
        when.method(GET).path("/direct-copy.mp3");
        then.status(200).body("direct-audio");
    });
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let api = ApplicationApi::initialize_with_dependencies(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("application should initialize");
    api.save_settings(library_root.to_string_lossy().into_owned(), String::new())
        .expect("Library Root only settings should be accepted");
    let work = work(vec![entry(
        "direct-copy.mp3",
        "direct-copy.mp3",
        0,
        false,
        12,
        Some(format!("{}/direct-copy.mp3", server.base_url())),
    )]);

    let started = api
        .start_manual_download(work)
        .expect("a new Work Root should download directly without finalize settings");
    let completed = wait_for_terminal(&api, &started.task_id);
    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    request.assert_calls(1);
    assert!(!program_dir.path().join("temp/RJ01700554").exists());
    assert_eq!(
        std::fs::read(library_root.join("RJ01700554/direct-copy.mp3")).expect("copied file"),
        b"direct-audio"
    );
}

#[test]
fn restart_cleans_orphaned_overlay_staging_without_touching_library_work_roots() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/short.bin");
        then.status(200).body("short");
    });
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let work_root = library_root.join("RJ01700554");
    std::fs::create_dir_all(&work_root).expect("existing Work Root");
    std::fs::write(work_root.join("keep.txt"), b"keep").expect("unselected file");
    let api = ApplicationApi::initialize_with_dependencies(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("application should initialize");
    api.save_settings(library_root.to_string_lossy().into_owned(), String::new())
        .expect("Library Root only settings should be accepted");
    let work = work(vec![entry(
        "short.bin",
        "short.bin",
        0,
        false,
        99,
        Some(format!("{}/short.bin", server.base_url())),
    )]);
    let started = api
        .start_manual_download(work)
        .expect("overlay task should start");
    let failed = wait_for_terminal(&api, &started.task_id);
    assert_eq!(failed.state, DownloadTaskState::Failed);
    drop(api);

    let orphaned_staging = program_dir
        .path()
        .join(".asmr-sync-overlay")
        .join(&started.task_id);
    std::fs::create_dir_all(orphaned_staging.join("nested"))
        .expect("simulated crash staging directory");
    std::fs::write(orphaned_staging.join("nested/partial.bin"), b"partial")
        .expect("simulated crash staging file");

    let restarted = ApplicationApi::initialize_with_dependencies(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("application should restart");

    assert!(
        !program_dir.path().join(".asmr-sync-overlay").exists(),
        "startup must clean orphaned Overlay Download staging outside the Library Root"
    );
    assert_eq!(
        std::fs::read(work_root.join("keep.txt")).expect("unselected file"),
        b"keep"
    );
    assert_eq!(
        std::fs::read_dir(&library_root)
            .expect("library root")
            .count(),
        1,
        "startup cleanup must not scan or modify unrelated Library Root contents"
    );
    assert_eq!(
        restarted
            .download_task(started.task_id.clone())
            .expect("persisted task")
            .expect("download task")
            .state,
        DownloadTaskState::Failed
    );
}

#[test]
fn a_second_download_for_the_same_work_is_rejected_while_staging_is_owned() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/same-work.bin");
        then.status(200)
            .delay(Duration::from_millis(500))
            .body("data");
    });
    let fixture = DownloadFixture::new();
    let make_work = || {
        work(vec![entry(
            "same-work.bin",
            "same-work.bin",
            0,
            false,
            4,
            Some(format!("{}/same-work.bin", server.base_url())),
        )])
    };

    let first = fixture
        .api
        .start_manual_download(make_work())
        .expect("first Work download should start");
    let error = fixture
        .api
        .start_manual_download(make_work())
        .expect_err("a second task for the same staging Work must be rejected");
    assert_eq!(error.code, "staging_work_exists");
    assert!(error.message.contains(&first.task_id));

    wait_for_task(&fixture.api, &first.task_id, |task| {
        task.staging_path
            .as_deref()
            .is_some_and(|path| Path::new(path).is_dir())
    });

    fixture
        .api
        .cancel_download(first.task_id.clone())
        .expect("first task should cancel");
    let cancelled = wait_for_terminal(&fixture.api, &first.task_id);
    assert!(Path::new(cancelled.staging_path.as_deref().expect("staging path")).is_dir());
}

#[test]
fn clearing_queues_rejects_active_downloads_and_preserves_staging_for_terminal_tasks() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/clear-queue.mp3");
        then.status(200)
            .delay(Duration::from_millis(500))
            .body("clear");
    });
    let fixture = DownloadFixture::new();
    let started = fixture
        .api
        .start_manual_download(work(vec![entry(
            "clear-queue.mp3",
            "clear-queue.mp3",
            0,
            false,
            5,
            Some(format!("{}/clear-queue.mp3", server.base_url())),
        )]))
        .expect("valid Work should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });

    let error = fixture
        .api
        .clear_queues()
        .expect_err("active downloads must block queue clearing");
    assert_eq!(error.code, "download_queue_active");

    fixture
        .api
        .cancel_download(started.task_id.clone())
        .expect("active task should cancel");
    let cancelled = wait_for_terminal(&fixture.api, &started.task_id);
    let staging_path = PathBuf::from(
        cancelled
            .staging_path
            .as_deref()
            .expect("cancelled task keeps a staging path"),
    );
    assert!(staging_path.is_dir());

    fixture
        .api
        .clear_queues()
        .expect("terminal download queue should clear");
    assert!(fixture.api.download_tasks().is_empty());
    assert!(
        staging_path.is_dir(),
        "clearing queue records must not delete staged files"
    );
    let database_path = fixture.api.snapshot().database_path;
    let connection = rusqlite::Connection::open(database_path).expect("queue database");
    let persisted: i64 = connection
        .query_row("SELECT COUNT(*) FROM download_tasks", [], |row| row.get(0))
        .expect("download task count");
    assert_eq!(persisted, 0);
}

#[test]
fn staging_work_root_uses_the_program_temp_directory_and_is_removed_after_commit() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/temp-layout.bin");
        then.status(200).body("data");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "temp-layout.bin",
        "temp-layout.bin",
        0,
        false,
        4,
        Some(format!("{}/temp-layout.bin", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    assert_eq!(
        started.staging_path.as_deref(),
        Some(
            fixture
                ._program_dir
                .path()
                .join("temp")
                .join("RJ01700554")
                .to_string_lossy()
                .as_ref()
        ),
        "staging must be exactly program-directory temp/<RJxxxx>"
    );

    let completed = wait_for_terminal(&fixture.api, &started.task_id);
    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert!(!fixture._program_dir.path().join("temp/RJ01700554").exists());
    assert!(
        fixture
            .work_root("RJ01700554")
            .join("temp-layout.bin")
            .is_file()
    );
}

#[test]
fn insufficient_free_space_fails_before_task_creation_or_network_access() {
    let server = MockServer::start();
    let file_request = server.mock(|when, then| {
        when.method(GET).path("/too-large.bin");
        then.status(200).body("never requested");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "too-large.bin",
        "too-large.bin",
        0,
        false,
        i64::MAX,
        Some(format!("{}/too-large.bin", server.base_url())),
    )]);

    let error = fixture
        .api
        .start_manual_download(work)
        .expect_err("a task larger than available disk space must be rejected");

    assert_eq!(error.code, "insufficient_disk_space");
    assert!(
        error.message.contains("space") || error.message.contains("磁盘"),
        "insufficient-space failure must be clear: {error:?}"
    );
    file_request.assert_calls(0);
    assert_eq!(
        std::fs::read_dir(&fixture.library_root)
            .expect("library root")
            .count(),
        0
    );
    let staging = fixture._program_dir.path().join("temp/RJ01700554");
    assert!(
        !staging.exists(),
        "preflight rejection must not leave a Work staging directory"
    );
}

#[test]
fn paused_task_metadata_and_range_progress_survive_application_restart() {
    let server = MockServer::start();
    let initial_request = server.mock(|when, then| {
        when.method(GET)
            .path("/restart.bin")
            .header_missing("range");
        then.status(200)
            .delay(Duration::from_millis(350))
            .body("abcdefghij");
    });
    let ranged_request = server.mock(|when, then| {
        when.method(GET)
            .path("/restart.bin")
            .header("range", "bytes=4-");
        then.status(206)
            .header("content-range", "bytes 4-9/10")
            .header("content-length", "6")
            .body("efghij");
    });
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let initialize = || {
        ApplicationApi::initialize_with_dependencies(
            program_dir.path().to_string_lossy().into_owned(),
            Arc::new(PlatformVolumeResolver),
            Arc::new(OfflineAsmrOneApi),
            Arc::new(EmptyCredentialVault),
        )
        .expect("application should initialize")
    };
    let api = initialize();
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    let work = work(vec![entry(
        "restart.bin",
        "restart.bin",
        0,
        false,
        10,
        Some(format!("{}/restart.bin", server.base_url())),
    )]);
    let started = api
        .start_manual_download(work)
        .expect("valid Work should start");
    wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    api.pause_download(started.task_id.clone())
        .expect("download should pause");
    let paused = wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Paused && task.active_files == 0
    });
    let staging = PathBuf::from(paused.staging_path.as_deref().expect("staging path"));
    std::fs::write(staging.join(".restart.bin.asmr-sync.part"), b"abcd")
        .expect("seed persisted partial file");
    drop(api);

    let restarted = initialize();
    let restored = restarted
        .download_tasks()
        .into_iter()
        .find(|task| task.task_id == started.task_id)
        .expect("paused task should be restored from SQLite");
    assert_eq!(restored.state, DownloadTaskState::Paused);
    assert_eq!(
        restored.staging_path.as_deref(),
        Some(staging.to_string_lossy().as_ref())
    );
    assert!(!library_root.join("RJ01700554").exists());

    restarted
        .resume_download(started.task_id.clone())
        .expect("restored task should resume");
    let completed = wait_for_terminal(&restarted, &started.task_id);
    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert_eq!(
        std::fs::read(library_root.join("RJ01700554/restart.bin"))
            .expect("resumed file after restart"),
        b"abcdefghij"
    );
    assert!(initial_request.calls() <= 1);
    ranged_request.assert_calls(1);
}

#[test]
fn failed_task_can_restart_from_preserved_staging_without_a_partial_work_root() {
    let server = MockServer::start();
    let mut rejected = server.mock(|when, then| {
        when.method(GET).path("/restart-after-failure.bin");
        then.status(403).body("temporary fixture rejection");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "restart-after-failure.bin",
        "restart-after-failure.bin",
        0,
        false,
        4,
        Some(format!("{}/restart-after-failure.bin", server.base_url())),
    )]);
    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);
    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert!(Path::new(failed.staging_path.as_deref().expect("staging path")).is_dir());
    assert!(!fixture.work_root("RJ01700554").exists());
    rejected.delete();

    let accepted = server.mock(|when, then| {
        when.method(GET).path("/restart-after-failure.bin");
        then.status(200).body("done");
    });
    let restarted = fixture
        .api
        .restart_download(started.task_id.clone())
        .expect("failed task should restart");
    assert!(
        matches!(
            restarted.state,
            DownloadTaskState::Queued
                | DownloadTaskState::Preparing
                | DownloadTaskState::Downloading
        ),
        "restart should requeue the task: {restarted:?}"
    );
    let completed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    accepted.assert_calls(1);
    assert_eq!(
        std::fs::read(
            fixture
                .work_root("RJ01700554")
                .join("restart-after-failure.bin")
        )
        .expect("restarted file"),
        b"done"
    );
}

#[test]
fn new_work_finalize_failure_leaves_no_partial_root_and_restart_recovers() {
    let server = MockServer::start();
    let download = server.mock(|when, then| {
        when.method(GET).path("/finalize-failure.bin");
        then.status(200)
            .delay(Duration::from_millis(400))
            .body("finalized");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "finalize-failure.bin",
        "finalize-failure.bin",
        0,
        false,
        9,
        Some(format!("{}/finalize-failure.bin", server.base_url())),
    )]);

    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    std::fs::remove_dir_all(&fixture.library_root).expect("remove library root");
    std::fs::write(&fixture.library_root, b"blocked library path")
        .expect("replace library root with a file");

    let failed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert_eq!(failed.error_code.as_deref(), Some("library_unavailable"));
    let staging = Path::new(
        failed
            .staging_path
            .as_deref()
            .expect("preserved staging path"),
    );
    assert!(staging.is_dir());
    assert_eq!(
        std::fs::read(staging.join("finalize-failure.bin")).expect("completed staged file"),
        b"finalized"
    );
    download.assert_calls(1);

    std::fs::remove_file(&fixture.library_root).expect("remove blocking library file");
    std::fs::create_dir(&fixture.library_root).expect("restore library root");
    let restarted = fixture
        .api
        .restart_download(started.task_id.clone())
        .expect("failed task should restart from preserved staging");
    assert!(
        matches!(
            restarted.state,
            DownloadTaskState::Queued
                | DownloadTaskState::Preparing
                | DownloadTaskState::Downloading
        ),
        "restart should requeue the task: {restarted:?}"
    );
    let completed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert_eq!(
        std::fs::read(fixture.work_root("RJ01700554").join("finalize-failure.bin"))
            .expect("recovered final file"),
        b"finalized"
    );
    download.assert_calls(1);
}

#[test]
fn configured_speed_limit_is_applied_to_downloaded_bytes() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/limited.bin");
        then.status(200).body("x".repeat(2_000));
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 1,
            timeout_seconds: 30,
            speed_limit_bytes_per_second: 1_000,
            max_retries: 0,
        })
        .expect("download settings should save");
    let work = work(vec![entry(
        "limited.bin",
        "limited.bin",
        0,
        false,
        2_000,
        Some(format!("{}/limited.bin", server.base_url())),
    )]);

    let started_at = Instant::now();
    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let completed = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(
        completed.state,
        DownloadTaskState::Completed,
        "overlay task failed: code={:?} message={:?}",
        completed.error_code,
        completed.error_message
    );
    assert!(
        started_at.elapsed() >= Duration::from_millis(1_700),
        "a 2 KB file at 1 KB/s should take roughly two seconds: {:?}",
        started_at.elapsed()
    );
    assert_eq!(
        std::fs::metadata(fixture.work_root("RJ01700554").join("limited.bin"))
            .expect("limited file")
            .len(),
        2_000
    );
}

#[test]
fn configured_timeout_stops_a_stalled_download() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/timeout.bin");
        then.status(200)
            .delay(Duration::from_millis(3_500))
            .body("late");
    });
    let fixture = DownloadFixture::new();
    fixture
        .api
        .save_download_settings(super::DownloadSettingsView {
            max_concurrent_works: 1,
            files_per_work: 1,
            timeout_seconds: 1,
            speed_limit_bytes_per_second: 0,
            max_retries: 0,
        })
        .expect("download settings should save");
    let work = work(vec![entry(
        "timeout.bin",
        "timeout.bin",
        0,
        false,
        4,
        Some(format!("{}/timeout.bin", server.base_url())),
    )]);

    let started_at = Instant::now();
    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    let failed = wait_for_terminal(&fixture.api, &started.task_id);
    let elapsed = started_at.elapsed();

    assert_eq!(failed.state, DownloadTaskState::Failed);
    assert!(
        matches!(
            failed.error_code.as_deref(),
            Some("download_network_error" | "download_read_error")
        ),
        "timeout should surface as a network failure: {failed:?}"
    );
    assert!(
        elapsed >= Duration::from_millis(800) && elapsed < Duration::from_millis(3_000),
        "configured one-second timeout should stop before the delayed response: {elapsed:?}"
    );
    assert!(!fixture.work_root("RJ01700554").exists());
}

#[test]
fn cancelling_a_paused_but_still_stopping_task_wins_over_the_pause_outcome() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/pause-then-cancel.bin");
        then.status(200)
            .delay(Duration::from_millis(500))
            .body("slow");
    });
    let fixture = DownloadFixture::new();
    let work = work(vec![entry(
        "pause-then-cancel.bin",
        "pause-then-cancel.bin",
        0,
        false,
        4,
        Some(format!("{}/pause-then-cancel.bin", server.base_url())),
    )]);
    let started = fixture
        .api
        .start_manual_download(work)
        .expect("valid Work should start");
    wait_for_task(&fixture.api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    fixture
        .api
        .pause_download(started.task_id.clone())
        .expect("task should pause");
    fixture
        .api
        .cancel_download(started.task_id.clone())
        .expect("paused task that is still stopping should be cancellable");
    let terminal = wait_for_terminal(&fixture.api, &started.task_id);

    assert_eq!(terminal.state, DownloadTaskState::Cancelled);
    assert!(!fixture.work_root("RJ01700554").exists());
    assert!(
        Path::new(terminal.staging_path.as_deref().expect("staging path")).is_dir(),
        "cancellation must still preserve staging"
    );
}

#[test]
fn clear_completed_downloads_removes_only_completed_tasks_and_persists() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/done.bin");
        then.status(200).body("done");
    });
    server.mock(|when, then| {
        when.method(GET).path("/fail.bin");
        then.status(404).body("missing");
    });
    let fixture = DownloadFixture::new();
    let done_work = work(vec![entry(
        "done.bin",
        "done.bin",
        0,
        false,
        4,
        Some(format!("{}/done.bin", server.base_url())),
    )]);
    let done_started = fixture
        .api
        .start_manual_download(done_work)
        .expect("done work should start");
    let done_terminal = wait_for_terminal(&fixture.api, &done_started.task_id);
    assert_eq!(done_terminal.state, DownloadTaskState::Completed);

    let mut failed_work = work(vec![entry(
        "fail.bin",
        "fail.bin",
        0,
        false,
        4,
        Some(format!("{}/fail.bin", server.base_url())),
    )]);
    failed_work.work_id = "RJ01700555".to_owned();
    let failed_started = fixture
        .api
        .start_manual_download(failed_work)
        .expect("failed work should start");
    let failed_terminal = wait_for_terminal(&fixture.api, &failed_started.task_id);
    assert_eq!(failed_terminal.state, DownloadTaskState::Failed);

    let cleared = fixture
        .api
        .clear_completed_downloads()
        .expect("clear completed should succeed");
    assert_eq!(cleared, 1);

    let remaining = fixture.api.download_tasks();
    assert_eq!(remaining.len(), 1);
    assert_eq!(remaining[0].work_id, "RJ01700555");
    assert_eq!(remaining[0].state, DownloadTaskState::Failed);

    // Verify persistence across reopen.
    let reopened = fixture.reopen();
    let persisted = reopened.download_tasks();
    assert_eq!(persisted.len(), 1);
    assert_eq!(persisted[0].work_id, "RJ01700555");
    assert_eq!(
        reopened
            .clear_completed_downloads()
            .expect("second clear should be a no-op"),
        0
    );
}

#[test]
fn terminal_task_state_is_already_persisted_when_observed_in_memory() {
    let server = MockServer::start();
    server.mock(|when, then| {
        when.method(GET).path("/short.bin");
        then.status(200).body("short");
    });
    for iteration in 0..5 {
        let fixture = DownloadFixture::new();
        let failing = work(vec![entry(
            "short.bin",
            "short.bin",
            0,
            false,
            99,
            Some(format!("{}/short.bin", server.base_url())),
        )]);
        let started = fixture
            .api
            .start_manual_download(failing)
            .expect("task should start");
        let terminal = wait_for_terminal(&fixture.api, &started.task_id);
        assert_eq!(
            terminal.state,
            DownloadTaskState::Failed,
            "iteration {iteration}: expected Failed terminal state"
        );
        let reopened = fixture.reopen();
        let persisted = reopened
            .download_task(started.task_id)
            .expect("persisted lookup should succeed")
            .expect("persisted task should exist");
        assert_eq!(
            persisted.state,
            DownloadTaskState::Failed,
            "iteration {iteration}: terminal state must be committed to SQLite before appearing in memory"
        );
    }
}
