use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use async_trait::async_trait;
use httpmock::prelude::*;
use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, AutomaticCandidateQueueStatus, AutomaticSourceConfigView,
    AutomaticSourceKind, DownloadTaskState, DownloadTaskView, RemoteFileEntry, WorkDetail,
    WorkSummary,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::automatic_source::{AutomaticSourceError, AutomaticSourceService, SourceCandidate};
use crate::catalog::CatalogService;
use crate::credential_vault::CredentialVault;

const INTERNAL_WORK_ID: i64 = 1_730_001;
const WORK_ID: &str = "RJ01730001";

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("automatic execution tests use a popular source")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("automatic execution tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("automatic execution tests do not log in")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("automatic execution tests do not log out")
    }
}

struct FixtureSourceService;

#[async_trait]
impl AutomaticSourceService for FixtureSourceService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(vec![SourceCandidate {
            internal_work_id: INTERNAL_WORK_ID,
            work_id: WORK_ID.to_owned(),
            title: "Automatic execution fixture".to_owned(),
            circle: "Fixture circle".to_owned(),
            cover_url: "https://fixture.invalid/cover.jpg".to_owned(),
            has_subtitle: true,
            release_date: Some("2026-08-29".to_owned()),
            create_date: Some("2026-10-11".to_owned()),
            age_category: Some("r15".to_owned()),
            duration_seconds: Some(603),
            price: Some(1320),
            download_count: Some(7960),
            rating: Some(4.87),
            review_count: Some(6),
            tags: vec!["fixture-tag".to_owned()],
            voice_actors: vec!["Fixture VA".to_owned()],
            circle_match_keys: vec!["fixture circle".to_owned()],
            tag_match_keys: vec!["fixture-tag".to_owned()],
            voice_actor_match_keys: vec!["fixture va".to_owned()],
            source_rank: 1,
            included: true,
            filter_reasons: vec![],
        }])
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        unreachable!("only the popular source is enabled")
    }
}

struct FixtureCatalog {
    tree_requests: Mutex<usize>,
    tree: Mutex<Vec<RemoteFileEntry>>,
    tree_error: Mutex<Option<AppError>>,
}

impl Default for FixtureCatalog {
    fn default() -> Self {
        Self::new(vec![file("audio/track.mp3", 10), file("cover.jpg", 4)])
    }
}

impl FixtureCatalog {
    fn new(tree: Vec<RemoteFileEntry>) -> Self {
        Self {
            tree_requests: Mutex::new(0),
            tree: Mutex::new(tree),
            tree_error: Mutex::new(None),
        }
    }

    fn tree_requests(&self) -> usize {
        *self
            .tree_requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    fn replace_tree(&self, tree: Vec<RemoteFileEntry>) {
        *self
            .tree
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = tree;
    }

    fn fail_tree_requests(&self, error: AppError) {
        *self
            .tree_error
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(error);
    }
}

#[async_trait]
impl CatalogService for FixtureCatalog {
    async fn resolve_work(&self, _input: &str) -> Result<WorkDetail, AppError> {
        unreachable!("automatic execution does not resolve a manual Work")
    }

    async fn search_works(&self, _query: &str) -> Result<Vec<WorkSummary>, AppError> {
        unreachable!("automatic execution does not search manually")
    }

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        assert_eq!(internal_work_id, INTERNAL_WORK_ID);
        *self
            .tree_requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) += 1;
        if let Some(error) = self
            .tree_error
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone()
        {
            return Err(error);
        }
        Ok(self
            .tree
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone())
    }
}

fn file(path: &str, size_bytes: i64) -> RemoteFileEntry {
    let name = path
        .rsplit('/')
        .next()
        .expect("fixture file name")
        .to_owned();
    RemoteFileEntry {
        path: path.to_owned(),
        name,
        depth: i32::try_from(path.matches('/').count()).expect("fixture depth"),
        is_directory: false,
        size_bytes,
        download_url: Some(format!("https://fixture.invalid/{path}")),
    }
}

fn source_config() -> AutomaticSourceConfigView {
    AutomaticSourceConfigView {
        kind: AutomaticSourceKind::Popular,
        enabled: true,
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: crate::api::AutomaticSourceFilterView {
            subtitle_only: false,
            age_categories: vec![],
            release_from: None,
            release_to: None,
            circles: vec![],
            voice_actors: vec![],
            tags: vec![],
            min_rating: None,
            min_sales: None,
            exclusion_rules: vec![],
        },
    }
}

fn initialize_api(program_dir: &Path, catalog: Arc<FixtureCatalog>) -> ApplicationApi {
    ApplicationApi::initialize_with_dependencies_services(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        catalog,
        Arc::new(FixtureSourceService),
    )
    .expect("fixture application should initialize")
}

fn start_retrying_download_server() -> (String, std::thread::JoinHandle<()>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("retry budget server");
    let base_url = format!(
        "http://{}",
        listener.local_addr().expect("retry budget server address")
    );
    let handle = std::thread::spawn(move || {
        for attempt in 0..2 {
            let (mut stream, _) = listener.accept().expect("retry budget connection");
            stream
                .set_read_timeout(Some(Duration::from_secs(10)))
                .expect("retry budget timeout");
            let mut request = [0_u8; 4096];
            let read = stream
                .read(&mut request)
                .expect("retry budget request headers");
            assert!(read > 0, "download client closed before sending headers");
            if attempt == 1 {
                let request = String::from_utf8_lossy(&request[..read]);
                assert!(
                    request.to_ascii_lowercase().contains("range: bytes=4-"),
                    "the retry should request the preserved byte range: {request}"
                );
            }
            let body: &[u8] = if attempt == 0 { b"abcd" } else { b"abcdefgh" };
            write!(
                stream,
                "HTTP/1.1 200 OK\r\nContent-Length: 8\r\nConnection: close\r\n\r\n"
            )
            .expect("retry budget headers");
            stream.write_all(body).expect("retry budget body");
            stream.flush().expect("retry budget flush");
        }
    });
    (base_url, handle)
}

fn start_short_body_server() -> (String, std::thread::JoinHandle<()>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("short response server");
    let base_url = format!(
        "http://{}",
        listener
            .local_addr()
            .expect("short response server address")
    );
    let handle = std::thread::spawn(move || {
        for _ in 0..4 {
            let (mut stream, _) = listener.accept().expect("short response connection");
            stream
                .set_read_timeout(Some(Duration::from_secs(10)))
                .expect("short response timeout");
            let mut request = [0_u8; 4096];
            let read = stream
                .read(&mut request)
                .expect("short response request headers");
            assert!(read > 0, "download client closed before sending headers");
            write!(stream, "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nabc")
                .expect("short response");
            stream.flush().expect("short response flush");
        }
    });
    (base_url, handle)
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

fn wait_for_candidate_status(
    api: &ApplicationApi,
    queue_id: i64,
    expected: AutomaticCandidateQueueStatus,
) -> super::AutomaticCandidateQueueItemView {
    let deadline = Instant::now() + Duration::from_secs(15);
    loop {
        if let Some(candidate) = api
            .automatic_candidate_queue()
            .expect("candidate queue should load")
            .into_iter()
            .find(|candidate| candidate.queue_id == queue_id)
        {
            if candidate.status == expected {
                return candidate;
            }
        }
        assert!(
            Instant::now() < deadline,
            "timed out waiting for candidate status {expected:?}"
        );
        std::thread::sleep(Duration::from_millis(10));
    }
}

#[tokio::test]
async fn execution_skips_when_the_exact_work_root_appears_after_planning_without_overlay() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::default());
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let queue_id = refreshed.pending[0].queue_id;

    let work_root = library_root.join(WORK_ID);
    std::fs::create_dir(&work_root).expect("existing Work Root");
    std::fs::write(work_root.join("keep.txt"), b"keep").expect("existing file");

    let execution = api
        .start_automatic_candidate(queue_id)
        .await
        .expect("known skip should be returned as candidate state");

    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Skipped
    );
    assert!(execution.task.is_none());
    assert!(
        execution
            .candidate
            .reason
            .as_deref()
            .is_some_and(|reason| reason.contains("直接子目录"))
    );
    assert_eq!(catalog.tree_requests(), 1);
    assert_eq!(
        std::fs::read(work_root.join("keep.txt")).expect("existing file must remain"),
        b"keep"
    );
    assert_eq!(std::fs::read_dir(&work_root).expect("Work Root").count(), 1);
    assert!(
        api.automatic_candidate_queue()
            .expect("queue should load")
            .iter()
            .all(|candidate| candidate.status != AutomaticCandidateQueueStatus::Pending)
    );
}

#[tokio::test]
async fn execution_tree_failure_reports_chinese_reason_and_error_code_without_upstream_english() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::default());
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let queue_id = refreshed.pending[0].queue_id;

    catalog.fail_tree_requests(AppError::new(
        "catalog_unavailable",
        "Failed to load the Remote File Tree: upstream returned HTTP 503",
    ));
    let execution = api
        .start_automatic_candidate(queue_id)
        .await
        .expect("known tree failure should be returned as candidate state");

    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Failed
    );
    assert!(execution.task.is_none());
    let reason = execution
        .candidate
        .reason
        .as_deref()
        .expect("failed execution should expose a user-visible reason");
    assert!(reason.contains("无法重新读取作品的 Remote File Tree"));
    assert!(reason.contains("catalog_unavailable"));
    assert!(!reason.contains("Failed to load"));
    assert!(!reason.contains("HTTP 503"));
    assert!(!library_root.join(WORK_ID).exists());
}

#[tokio::test]
async fn successful_execution_uses_the_persisted_plan_and_commits_only_after_finalize() {
    let server = MockServer::start_async().await;
    let mp3_body = "m".repeat(2048);
    let mp3 = server
        .mock_async(|when, then| {
            when.method(GET).path("/audio/track.mp3");
            then.status(200)
                .delay(Duration::from_millis(300))
                .body(mp3_body.clone());
        })
        .await;
    let subtitle = server
        .mock_async(|when, then| {
            when.method(GET).path("/audio/track.mp3.vtt");
            then.status(200).body("vtt");
        })
        .await;
    let cover = server
        .mock_async(|when, then| {
            when.method(GET).path("/cover.jpg");
            then.status(200).body("jpeg");
        })
        .await;
    let unselected_wav = server
        .mock_async(|when, then| {
            when.method(GET).path("/audio/track.wav");
            then.status(200).body("w".repeat(4096));
        })
        .await;

    let catalog = Arc::new(FixtureCatalog::new(vec![
        file_with_url(
            "audio/track.mp3",
            mp3_body.len() as i64,
            format!("{}/audio/track.mp3", server.base_url()),
        ),
        file_with_url(
            "audio/track.mp3.vtt",
            3,
            format!("{}/audio/track.mp3.vtt", server.base_url()),
        ),
        file_with_url(
            "audio/track.wav",
            4096,
            format!("{}/audio/track.wav", server.base_url()),
        ),
        file_with_url(
            "audio/track.wav.vtt",
            3,
            format!("{}/audio/track.wav.vtt", server.base_url()),
        ),
        file_with_url("cover.jpg", 4, format!("{}/cover.jpg", server.base_url())),
    ]));
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let planned = refreshed.pending[0].clone();
    assert_eq!(
        planned.planned_selection.selected_paths,
        vec!["audio/track.mp3", "audio/track.mp3.vtt", "cover.jpg"]
    );

    let execution = api
        .start_automatic_candidate(planned.queue_id)
        .await
        .expect("automatic download should start");
    let started = execution
        .task
        .expect("automatic execution should create a task");
    assert_eq!(started.work_id, WORK_ID);
    assert!(!started.overlay_download);
    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Active
    );

    let downloading = wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Downloading
    });
    assert!(!library_root.join(WORK_ID).exists());
    assert!(
        downloading.staging_path.as_deref().is_some_and(|path| {
            Path::new(path) == program_dir.path().join("temp").join(WORK_ID)
        })
    );

    let completed = wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Completed
    });
    assert_eq!(completed.state, DownloadTaskState::Completed);
    wait_for_candidate_status(
        &api,
        planned.queue_id,
        AutomaticCandidateQueueStatus::Completed,
    );
    assert!(library_root.join(WORK_ID).join("audio/track.mp3").is_file());
    assert!(
        library_root
            .join(WORK_ID)
            .join("audio/track.mp3.vtt")
            .is_file()
    );
    assert!(library_root.join(WORK_ID).join("cover.jpg").is_file());
    assert!(!library_root.join(WORK_ID).join("audio/track.wav").exists());
    unselected_wav.assert_calls_async(0).await;
    mp3.assert_calls_async(1).await;
    subtitle.assert_calls_async(1).await;
    cover.assert_calls_async(1).await;
    assert_no_download_artifacts(&library_root.join(WORK_ID));

    let restarted = initialize_api(program_dir.path(), catalog);
    let persisted = restarted
        .automatic_candidate_queue()
        .expect("queue should load after restart")
        .into_iter()
        .find(|candidate| candidate.queue_id == planned.queue_id)
        .expect("candidate state should persist");
    assert_eq!(persisted.status, AutomaticCandidateQueueStatus::Completed);
    assert_eq!(persisted.task_id.as_deref(), Some(started.task_id.as_str()));
    assert!(persisted.reason.is_none());
}

fn file_with_url(path: &str, size_bytes: i64, download_url: String) -> RemoteFileEntry {
    let mut entry = file(path, size_bytes);
    entry.download_url = Some(download_url);
    entry
}

fn assert_no_download_artifacts(root: &Path) {
    fn visit(current: &Path) {
        for entry in std::fs::read_dir(current).expect("directory entries") {
            let path = entry.expect("directory entry").path();
            let name = path
                .file_name()
                .expect("entry name")
                .to_string_lossy()
                .to_ascii_lowercase();
            assert!(
                !name.starts_with(".asmr-sync")
                    && !name.ends_with(".part")
                    && !name.ends_with(".tmp")
                    && name != "manifest.json",
                "automatic download left state inside the Work Root: {}",
                path.display()
            );
            if path.is_dir() {
                visit(&path);
            }
        }
    }
    visit(root);
}

#[tokio::test]
async fn failed_execution_keeps_no_final_root_and_persists_a_readable_failure() {
    let server = MockServer::start_async().await;
    let rejected = server
        .mock_async(|when, then| {
            when.method(GET).path("/failed/track.mp3");
            then.status(403).body("fixture failure");
        })
        .await;
    server
        .mock_async(|when, then| {
            when.method(GET).path("/failed/cover.jpg");
            then.status(200).body("jpeg");
        })
        .await;
    let catalog = Arc::new(FixtureCatalog::new(vec![
        file_with_url(
            "failed/track.mp3",
            13,
            format!("{}/failed/track.mp3", server.base_url()),
        ),
        file_with_url(
            "failed/cover.jpg",
            4,
            format!("{}/failed/cover.jpg", server.base_url()),
        ),
    ]));
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let planned = refreshed.pending[0].clone();

    let execution = api
        .start_automatic_candidate(planned.queue_id)
        .await
        .expect("automatic task should start");
    let started = execution.task.expect("task should exist");
    let failed = wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Failed
    });
    assert_eq!(failed.error_code.as_deref(), Some("download_http_error"));
    let candidate = wait_for_candidate_status(
        &api,
        planned.queue_id,
        AutomaticCandidateQueueStatus::Failed,
    );
    assert!(candidate.reason.as_deref().is_some_and(
        |reason| reason.contains("下载任务未完成") && reason.contains("download_http_error")
    ));
    assert!(!library_root.join(WORK_ID).exists());
    assert_eq!(
        std::fs::read_dir(&library_root)
            .expect("library root")
            .count(),
        0
    );
    rejected.assert_calls_async(1).await;

    let restarted = initialize_api(program_dir.path(), catalog);
    let persisted = restarted
        .automatic_candidate_queue()
        .expect("queue should load after restart")
        .into_iter()
        .find(|candidate| candidate.queue_id == planned.queue_id)
        .expect("failed candidate should persist");
    assert_eq!(persisted.status, AutomaticCandidateQueueStatus::Failed);
    assert!(persisted.reason.as_deref().is_some_and(
        |reason| reason.contains("下载任务未完成") && reason.contains("download_http_error")
    ));
    assert!(
        persisted
            .reason
            .as_deref()
            .is_none_or(|reason| !reason.contains("403"))
    );

    let replanned = restarted
        .refresh_automatic_candidates()
        .await
        .expect("refresh must preserve the failed candidate");
    assert!(replanned.pending.is_empty());
    let preserved = restarted
        .automatic_candidate_queue()
        .expect("queue should load")
        .into_iter()
        .find(|candidate| candidate.queue_id == planned.queue_id)
        .expect("failed candidate should retain its queue ID");
    assert_eq!(preserved.status, AutomaticCandidateQueueStatus::Failed);
    assert_eq!(preserved.task_id.as_deref(), Some(started.task_id.as_str()));
    assert!(preserved.reason.is_some());
    assert!(replanned.skipped.iter().any(|item| {
        item.candidate.work_id == WORK_ID
            && item.kind == super::AutomaticCandidateSkipKind::Duplicate
    }));
}

#[tokio::test]
async fn execution_skips_without_creating_a_root_when_the_current_tree_has_no_supported_audio() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::default());
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let queue_id = refreshed.pending[0].queue_id;
    catalog.replace_tree(vec![file("cover.jpg", 4), file("script.txt", 5)]);

    let execution = api
        .start_automatic_candidate(queue_id)
        .await
        .expect("known skip should be returned");

    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Skipped
    );
    assert!(execution.task.is_none());
    assert!(
        execution
            .candidate
            .reason
            .as_deref()
            .is_some_and(|reason| reason.contains("MP3、WAV 或 FLAC"))
    );
    assert!(!library_root.join(WORK_ID).exists());
    assert_eq!(catalog.tree_requests(), 2);
}

#[tokio::test]
async fn execution_skips_when_the_persisted_plan_no_longer_matches_the_remote_tree() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::default());
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let queue_id = refreshed.pending[0].queue_id;
    catalog.replace_tree(vec![file("audio/track.mp3", 11), file("cover.jpg", 4)]);

    let execution = api
        .start_automatic_candidate(queue_id)
        .await
        .expect("known mismatch should be returned");

    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Skipped
    );
    assert!(execution.task.is_none());
    assert!(
        execution
            .candidate
            .reason
            .as_deref()
            .is_some_and(|reason| reason.contains("Remote File Tree 已变化"))
    );
    assert!(!library_root.join(WORK_ID).exists());
    assert_eq!(catalog.tree_requests(), 2);
}

#[tokio::test]
async fn execution_never_switches_away_from_a_persisted_audio_format_after_planning() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::new(vec![
        file("audio/track.wav", 20),
        file("cover.jpg", 4),
    ]));
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let planned = refreshed.pending[0].clone();
    assert_eq!(
        planned.planned_selection.selected_paths,
        vec!["audio/track.wav", "cover.jpg"]
    );
    catalog.replace_tree(vec![
        file("audio/track.mp3", 10),
        file("audio/track.wav", 20),
        file("cover.jpg", 4),
    ]);

    let execution = api
        .start_automatic_candidate(planned.queue_id)
        .await
        .expect("changed plan should be reported as a skip");

    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Skipped
    );
    assert!(execution.task.is_none());
    assert!(
        execution
            .candidate
            .reason
            .as_deref()
            .is_some_and(|reason| reason.contains("Remote File Tree 已变化"))
    );
    assert!(!library_root.join(WORK_ID).exists());
}

#[tokio::test]
async fn automatic_byte_budget_is_reserved_before_each_network_chunk_and_never_exceeded() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let (base_url, server) = start_retrying_download_server();
    let catalog = Arc::new(FixtureCatalog::new(vec![RemoteFileEntry {
        path: "audio/track.mp3".to_owned(),
        name: "track.mp3".to_owned(),
        depth: 1,
        is_directory: false,
        size_bytes: 8,
        download_url: Some(format!("{base_url}/track.mp3")),
    }]));
    let api = initialize_api(program_dir.path(), catalog);
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    api.save_automatic_schedule(super::AutomaticScheduleConfigView {
        max_download_bytes_per_day: 10,
        ..super::AutomaticScheduleConfigView::default()
    })
    .expect("small daily budget should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let queue_id = refreshed.pending[0].queue_id;
    let execution = api
        .start_automatic_candidate(queue_id)
        .await
        .expect("automatic task should start");
    let task = execution.task.expect("task should be created");
    let paused = wait_for_task(&api, &task.task_id, |task| {
        task.state == DownloadTaskState::Paused
    });
    assert_eq!(
        paused.error_code.as_deref(),
        Some("automatic_download_budget_exhausted")
    );

    let usage = api
        .automatic_schedule_status()
        .expect("schedule status")
        .usage;
    assert_eq!(
        usage.downloaded_bytes, 10,
        "the retry must be stopped at the exact remaining budget"
    );
    assert!(!library_root.join(WORK_ID).exists());
    let staging = Path::new(paused.staging_path.as_deref().expect("staging path"));
    assert!(staging.is_dir());
    let partial = staging.join("audio/.track.mp3.asmr-sync.part");
    assert_eq!(
        std::fs::metadata(partial).expect("partial file").len(),
        6,
        "the retry may only write the six bytes left in the daily budget"
    );
    server.join().expect("retry server");
}

#[tokio::test]
async fn automatic_short_http_response_is_not_reported_as_budget_exhaustion() {
    let (base_url, server) = start_short_body_server();
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::new(vec![RemoteFileEntry {
        path: "audio/track.mp3".to_owned(),
        name: "track.mp3".to_owned(),
        depth: 1,
        is_directory: false,
        size_bytes: 8,
        download_url: Some(format!("{base_url}/short-response.mp3")),
    }]));
    let api = initialize_api(program_dir.path(), catalog);
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config())
        .expect("popular source should save");
    api.save_automatic_schedule(super::AutomaticScheduleConfigView {
        max_download_bytes_per_day: 1024,
        ..super::AutomaticScheduleConfigView::default()
    })
    .expect("budget should remain above the advertised file size");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should be planned");
    let execution = api
        .start_automatic_candidate(refreshed.pending[0].queue_id)
        .await
        .expect("automatic task should start");
    let started = execution.task.expect("task should be created");
    let failed = wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Failed
    });

    assert_eq!(failed.error_code.as_deref(), Some("size_mismatch"));
    assert_ne!(
        failed.error_code.as_deref(),
        Some("automatic_download_budget_exhausted")
    );
    assert!(!library_root.join(WORK_ID).exists());
    server.join().expect("short response server");
}
