use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicI64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use async_trait::async_trait;
use httpmock::prelude::*;
use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, AutomaticScheduleConfigView, AutomaticSourceConfigView,
    AutomaticSourceKind, DownloadTaskState, DownloadTaskView, RemoteFileEntry, WorkDetail,
    WorkSummary,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::automatic_source::{AutomaticSourceError, AutomaticSourceService, SourceCandidate};
use crate::catalog::CatalogService;
use crate::credential_vault::CredentialVault;
use crate::schedule::Clock;

struct FixedClock(AtomicI64);

impl FixedClock {
    fn at(epoch_seconds: i64) -> Self {
        Self(AtomicI64::new(epoch_seconds))
    }

    fn set(&self, epoch_seconds: i64) {
        self.0.store(epoch_seconds, Ordering::SeqCst);
    }
}

impl Clock for FixedClock {
    fn now_epoch_seconds(&self) -> i64 {
        self.0.load(Ordering::SeqCst)
    }
}

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("schedule tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("schedule tests do not restore a session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("schedule tests do not persist credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("schedule tests do not delete credentials")
    }
}

struct FixtureSourceService {
    candidates: Vec<SourceCandidate>,
}

impl FixtureSourceService {
    fn empty() -> Self {
        Self {
            candidates: Vec::new(),
        }
    }

    fn with_count(count: i64) -> Self {
        Self {
            candidates: (1..=count).map(candidate).collect(),
        }
    }
}

#[async_trait]
impl AutomaticSourceService for FixtureSourceService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(self.candidates.clone())
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        unreachable!("schedule tests only use the popular source")
    }
}

fn candidate(index: i64) -> SourceCandidate {
    let work_id = format!("RJ{:08}", 1_740_000 + index);
    SourceCandidate {
        internal_work_id: 1_740_000 + index,
        work_id,
        title: format!("Schedule fixture {index}"),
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
        source_rank: i32::try_from(index).expect("fixture rank"),
        included: true,
        filter_reasons: vec![],
    }
}

#[derive(Default)]
struct FixtureCatalog {
    trees: Mutex<HashMap<i64, Vec<RemoteFileEntry>>>,
}

impl FixtureCatalog {
    fn with_download_url(base_url: &str, count: i64) -> Self {
        let trees = (1..=count)
            .map(|index| {
                (
                    1_740_000 + index,
                    vec![RemoteFileEntry {
                        path: "track.mp3".to_owned(),
                        name: "track.mp3".to_owned(),
                        depth: 0,
                        is_directory: false,
                        size_bytes: 1,
                        download_url: Some(format!("{base_url}/track.mp3")),
                    }],
                )
            })
            .collect();
        Self {
            trees: Mutex::new(trees),
        }
    }
}

#[async_trait]
impl CatalogService for FixtureCatalog {
    async fn resolve_work(&self, _input: &str) -> Result<WorkDetail, AppError> {
        unreachable!("schedule tests do not resolve manual works")
    }

    async fn search_works(&self, _query: &str) -> Result<Vec<WorkSummary>, AppError> {
        unreachable!("schedule tests do not search manual works")
    }

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        self.trees
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(&internal_work_id)
            .cloned()
            .ok_or_else(|| AppError::new("catalog_malformed", "unknown fixture Work"))
    }
}

fn initialize_api(
    program_dir: &Path,
    clock: Arc<FixedClock>,
    catalog: Arc<FixtureCatalog>,
    sources: Arc<dyn AutomaticSourceService>,
) -> ApplicationApi {
    ApplicationApi::initialize_with_dependencies_services_and_clock(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        catalog,
        sources,
        clock,
        false,
    )
    .expect("fixture application should initialize")
}

fn initialize_empty_api(program_dir: &Path, clock: Arc<FixedClock>) -> ApplicationApi {
    initialize_api(
        program_dir,
        clock,
        Arc::new(FixtureCatalog::default()),
        Arc::new(FixtureSourceService::empty()),
    )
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

fn wait_for_task(
    api: &ApplicationApi,
    task_id: &str,
    expected: DownloadTaskState,
) -> DownloadTaskView {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let task = api
            .download_task(task_id.to_owned())
            .expect("task lookup should succeed")
            .expect("task should exist");
        if task.state == expected {
            return task;
        }
        assert!(
            Instant::now() < deadline,
            "timed out waiting for {expected:?}; last state: {task:?}"
        );
        std::thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn automatic_schedule_defaults_to_enabled_0300_shanghai_and_survives_restart() {
    let program_dir = TempDir::new().expect("program directory");
    // 2026-11-16 01:30 UTC is 09:30 in Asia/Shanghai.
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let api = initialize_empty_api(program_dir.path(), clock.clone());

    let status = api
        .automatic_schedule_status()
        .expect("default schedule status should load");

    assert!(status.config.enabled);
    assert_eq!(status.config.time_of_day, "03:00");
    assert_eq!(status.config.timezone, "Asia/Shanghai");
    assert_eq!(status.config.max_new_works_per_day, 5);
    assert_eq!(
        status.config.max_download_bytes_per_day,
        20 * 1024 * 1024 * 1024
    );
    // The next 03:00 Asia/Shanghai is 2026-11-16 19:00 UTC.
    assert_eq!(status.next_run_at_epoch_seconds, Some(1_794_855_600));
    assert_eq!(status.usage.day, "2026-11-16");
    assert_eq!(status.usage.new_works_started, 0);
    assert_eq!(status.usage.downloaded_bytes, 0);
    assert!(status.last_run.is_none());

    drop(api);
    let restarted = initialize_empty_api(program_dir.path(), clock);
    let restarted_status = restarted
        .automatic_schedule_status()
        .expect("schedule status should load after restart");

    assert_eq!(restarted_status.config, status.config);
    assert_eq!(
        restarted_status.next_run_at_epoch_seconds,
        status.next_run_at_epoch_seconds
    );
    assert_eq!(restarted_status.usage, status.usage);
}

#[test]
fn automatic_schedule_config_persists_and_budget_usage_rolls_over_at_shanghai_midnight() {
    let program_dir = TempDir::new().expect("program directory");
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let api = initialize_empty_api(program_dir.path(), clock.clone());
    let config = super::AutomaticScheduleConfigView {
        enabled: true,
        time_of_day: "04:15".to_owned(),
        timezone: "Asia/Shanghai".to_owned(),
        max_new_works_per_day: 2,
        max_download_bytes_per_day: 1_234_567,
    };

    let saved = api
        .save_automatic_schedule(config.clone())
        .expect("schedule config should save");
    assert_eq!(saved.config, config);
    assert_eq!(saved.next_run_at_epoch_seconds, Some(1_794_860_100));

    let disabled = AutomaticScheduleConfigView {
        enabled: false,
        ..config.clone()
    };
    let disabled_status = api
        .save_automatic_schedule(disabled)
        .expect("disabled schedule should save");
    assert!(!disabled_status.config.enabled);
    assert_eq!(disabled_status.next_run_at_epoch_seconds, None);
    api.save_automatic_schedule(config.clone())
        .expect("enabled schedule should save again");

    drop(api);
    let restarted = initialize_empty_api(program_dir.path(), clock.clone());
    assert_eq!(
        restarted
            .automatic_schedule_status()
            .expect("schedule status should load")
            .config,
        config
    );

    clock.set(1_794_844_740); // 2026-11-16 23:59 Asia/Shanghai.
    assert_eq!(
        restarted
            .automatic_schedule_status()
            .expect("pre-midnight status")
            .usage
            .day,
        "2026-11-16"
    );
    clock.set(1_794_844_800); // 2026-11-17 00:00 Asia/Shanghai.
    let rolled = restarted
        .automatic_schedule_status()
        .expect("post-midnight status");
    assert_eq!(rolled.usage.day, "2026-11-17");
    assert_eq!(rolled.usage.new_works_started, 0);
    assert_eq!(rolled.usage.downloaded_bytes, 0);
}

#[tokio::test]
async fn fifth_new_work_uses_the_last_slot_and_the_sixth_stays_pending() {
    let server = MockServer::start_async().await;
    server
        .mock_async(|when, then| {
            when.method(GET).path("/track.mp3");
            then.status(200).body("m");
        })
        .await;
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let catalog = Arc::new(FixtureCatalog::with_download_url(
        server.base_url().as_str(),
        6,
    ));
    let api = initialize_api(
        program_dir.path(),
        clock.clone(),
        catalog.clone(),
        Arc::new(FixtureSourceService::with_count(6)),
    );
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_schedule(AutomaticScheduleConfigView {
        max_new_works_per_day: 5,
        max_download_bytes_per_day: 1_000,
        ..AutomaticScheduleConfigView::default()
    })
    .expect("schedule should save");
    api.save_automatic_source(source_config())
        .expect("source should save");
    let pending = api
        .refresh_automatic_candidates()
        .await
        .expect("candidates should be planned")
        .pending;
    assert_eq!(pending.len(), 6);

    for candidate in pending.iter().take(5) {
        let execution = api
            .start_automatic_candidate(candidate.queue_id)
            .await
            .expect("first five candidates should start");
        let task = execution.task.expect("automatic task");
        wait_for_task(&api, &task.task_id, DownloadTaskState::Completed);
    }

    let error = api
        .start_automatic_candidate(pending[5].queue_id)
        .await
        .expect_err("sixth candidate must exceed the new-Work budget");
    assert_eq!(error.code, "automatic_new_work_budget_exhausted");
    let status = api
        .automatic_schedule_status()
        .expect("schedule status should load");
    assert_eq!(status.usage.new_works_started, 5);
    assert_eq!(
        api.automatic_candidate_queue()
            .expect("queue should load")
            .into_iter()
            .find(|candidate| candidate.queue_id == pending[5].queue_id)
            .expect("sixth candidate should remain persisted")
            .status,
        super::AutomaticCandidateQueueStatus::Pending
    );

    drop(api);
    let restarted = initialize_api(
        program_dir.path(),
        clock,
        catalog,
        Arc::new(FixtureSourceService::with_count(6)),
    );
    assert_eq!(
        restarted
            .automatic_schedule_status()
            .expect("status should load after restart")
            .usage
            .new_works_started,
        5
    );
}

#[tokio::test]
async fn automatic_transfer_bytes_are_counted_but_manual_downloads_are_exempt() {
    let server = MockServer::start_async().await;
    server
        .mock_async(|when, then| {
            when.method(GET).path("/automatic.mp3");
            then.status(200).body("automatic");
        })
        .await;
    server
        .mock_async(|when, then| {
            when.method(GET).path("/manual.mp3");
            then.status(200).body("manual");
        })
        .await;
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let catalog = Arc::new(FixtureCatalog::default());
    {
        let mut trees = catalog
            .trees
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        trees.insert(
            1_740_001,
            vec![RemoteFileEntry {
                path: "track.mp3".to_owned(),
                name: "track.mp3".to_owned(),
                depth: 0,
                is_directory: false,
                size_bytes: 9,
                download_url: Some(format!("{}/automatic.mp3", server.base_url())),
            }],
        );
    }
    let api = initialize_api(
        program_dir.path(),
        clock.clone(),
        catalog.clone(),
        Arc::new(FixtureSourceService::with_count(1)),
    );
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_schedule(AutomaticScheduleConfigView {
        max_download_bytes_per_day: 100,
        ..AutomaticScheduleConfigView::default()
    })
    .expect("schedule should save");
    api.save_automatic_source(source_config())
        .expect("source should save");
    let pending = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should plan")
        .pending;
    let automatic = api
        .start_automatic_candidate(pending[0].queue_id)
        .await
        .expect("automatic task should start")
        .task
        .expect("automatic task");
    wait_for_task(&api, &automatic.task_id, DownloadTaskState::Completed);

    let manual_work = WorkDetail {
        work_id: "RJ01749999".to_owned(),
        title: "Manual fixture".to_owned(),
        circle: "Fixture circle".to_owned(),
        cover_url: "https://fixture.invalid/cover.jpg".to_owned(),
        has_subtitle: true,
        file_count: 1,
        total_size_bytes: 6,
        tree: vec![RemoteFileEntry {
            path: "manual.mp3".to_owned(),
            name: "manual.mp3".to_owned(),
            depth: 0,
            is_directory: false,
            size_bytes: 6,
            download_url: Some(format!("{}/manual.mp3", server.base_url())),
        }],
    };
    let manual = api
        .start_manual_download(manual_work)
        .expect("manual task should start");
    wait_for_task(&api, &manual.task_id, DownloadTaskState::Completed);

    let status = api
        .automatic_schedule_status()
        .expect("schedule status should load");
    assert_eq!(status.usage.new_works_started, 1);
    assert_eq!(status.usage.downloaded_bytes, 9);
}

#[tokio::test]
async fn paused_automatic_task_resumes_without_another_slot_and_counts_new_bytes() {
    let server = MockServer::start_async().await;
    let body = "r".repeat(512 * 1024);
    server
        .mock_async(|when, then| {
            when.method(GET).path("/resume.mp3");
            then.status(200).body(body.clone());
        })
        .await;
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let catalog = Arc::new(FixtureCatalog::default());
    {
        let mut trees = catalog
            .trees
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        trees.insert(
            1_740_001,
            vec![RemoteFileEntry {
                path: "resume.mp3".to_owned(),
                name: "resume.mp3".to_owned(),
                depth: 0,
                is_directory: false,
                size_bytes: i64::try_from(body.len()).expect("fixture size"),
                download_url: Some(format!("{}/resume.mp3", server.base_url())),
            }],
        );
    }
    let api = initialize_api(
        program_dir.path(),
        clock.clone(),
        catalog.clone(),
        Arc::new(FixtureSourceService::with_count(1)),
    );
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_download_settings(super::DownloadSettingsView {
        speed_limit_bytes_per_second: 128 * 1024,
        files_per_work: 1,
        ..super::DownloadSettingsView::default()
    })
    .expect("download settings should save");
    api.save_automatic_schedule(AutomaticScheduleConfigView {
        max_download_bytes_per_day: 10 * 1024 * 1024,
        ..AutomaticScheduleConfigView::default()
    })
    .expect("schedule should save");
    api.save_automatic_source(source_config())
        .expect("source should save");
    let pending = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate should plan")
        .pending;
    let task = api
        .start_automatic_candidate(pending[0].queue_id)
        .await
        .expect("automatic task should start")
        .task
        .expect("automatic task");

    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        let current = api
            .download_task(task.task_id.clone())
            .expect("task lookup")
            .expect("task");
        if current.state == DownloadTaskState::Downloading && current.transferred_bytes > 0 {
            break;
        }
        assert!(
            Instant::now() < deadline,
            "timed out waiting for a partial transfer: {current:?}"
        );
        std::thread::sleep(Duration::from_millis(10));
    }
    api.pause_download(task.task_id.clone())
        .expect("task should pause");
    let paused = wait_for_task(&api, &task.task_id, DownloadTaskState::Paused);
    assert!(paused.transferred_bytes > 0);
    let partial_usage = api
        .automatic_schedule_status()
        .expect("schedule status should load")
        .usage
        .downloaded_bytes;
    assert!(partial_usage > 0);

    drop(api);
    let restarted = initialize_api(
        program_dir.path(),
        clock,
        catalog,
        Arc::new(FixtureSourceService::with_count(1)),
    );
    let restored_status = restarted
        .automatic_schedule_status()
        .expect("budget ledger should survive restart");
    assert_eq!(restored_status.usage.downloaded_bytes, partial_usage);
    assert_eq!(restored_status.usage.new_works_started, 1);

    restarted
        .save_download_settings(super::DownloadSettingsView {
            speed_limit_bytes_per_second: 0,
            files_per_work: 1,
            ..super::DownloadSettingsView::default()
        })
        .expect("speed limit should clear");
    restarted
        .resume_download(task.task_id.clone())
        .expect("task should resume");
    wait_for_task(&restarted, &task.task_id, DownloadTaskState::Completed);
    let status = restarted
        .automatic_schedule_status()
        .expect("schedule status should load");
    assert_eq!(status.usage.new_works_started, 1);
    assert!(
        status.usage.downloaded_bytes >= i64::try_from(body.len()).expect("fixture size"),
        "resume must retain partial bytes and count all newly transferred bytes: {}",
        status.usage.downloaded_bytes
    );
}

struct RecordingSourceService {
    scans: Mutex<usize>,
    events: Arc<Mutex<Vec<String>>>,
}

#[async_trait]
impl AutomaticSourceService for RecordingSourceService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        let scan = {
            let mut scans = self
                .scans
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            *scans += 1;
            *scans
        };
        self.events
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .push(format!("scan:{scan}"));
        let count = if scan == 1 { 2 } else { 3 };
        Ok((1..=count).map(candidate).collect())
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        unreachable!("order test only uses the popular source")
    }
}

struct RecordingHttpServer {
    base_url: String,
    stop: Arc<AtomicBool>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl RecordingHttpServer {
    fn start(events: Arc<Mutex<Vec<String>>>) -> Self {
        let listener = TcpListener::bind(("127.0.0.1", 0)).expect("fixture HTTP listener");
        let address = listener.local_addr().expect("fixture address");
        let stop = Arc::new(AtomicBool::new(false));
        let thread_stop = stop.clone();
        let thread = std::thread::spawn(move || {
            loop {
                let (mut stream, _) = match listener.accept() {
                    Ok(connection) => connection,
                    Err(_) if thread_stop.load(Ordering::SeqCst) => break,
                    Err(error) => panic!("fixture HTTP accept failed: {error}"),
                };
                if thread_stop.load(Ordering::SeqCst) {
                    break;
                }
                let mut request = Vec::new();
                let mut buffer = [0_u8; 4096];
                loop {
                    let read = match stream.read(&mut buffer) {
                        Ok(read) => read,
                        Err(_) => break,
                    };
                    if read == 0 {
                        break;
                    }
                    request.extend_from_slice(&buffer[..read]);
                    if request.windows(4).any(|window| window == b"\r\n\r\n") {
                        break;
                    }
                }
                if request.is_empty() {
                    continue;
                }
                let request_line = String::from_utf8_lossy(&request);
                let path = request_line
                    .lines()
                    .next()
                    .and_then(|line| line.split_whitespace().nth(1))
                    .unwrap_or("/")
                    .to_owned();
                events
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .push(format!("http:{path}"));
                let body = match path.as_str() {
                    "/a.mp3" => vec![b'a'; 512 * 1024],
                    "/b.mp3" => vec![b'b'; 8],
                    "/c.mp3" => vec![b'c'; 8],
                    _ => vec![b'x'; 8],
                };
                write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                )
                .expect("fixture response header");
                stream.write_all(&body).expect("fixture response body");
                stream.flush().expect("fixture response flush");
            }
        });
        Self {
            base_url: format!("http://{address}"),
            stop,
            thread: Some(thread),
        }
    }
}

impl Drop for RecordingHttpServer {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
        let address = self.base_url.trim_start_matches("http://");
        let _ = std::net::TcpStream::connect(address);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

#[tokio::test]
async fn sync_now_resumes_paused_then_runs_old_pending_then_discovers_new_candidates() {
    let events = Arc::new(Mutex::new(Vec::new()));
    let server = RecordingHttpServer::start(events.clone());
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let catalog = Arc::new(FixtureCatalog::default());
    {
        let mut trees = catalog
            .trees
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        for (index, path, size) in [
            (1_i64, "a.mp3", 512 * 1024_i64),
            (2, "b.mp3", 8),
            (3, "c.mp3", 8),
        ] {
            trees.insert(
                1_740_000 + index,
                vec![RemoteFileEntry {
                    path: path.to_owned(),
                    name: path.to_owned(),
                    depth: 0,
                    is_directory: false,
                    size_bytes: size,
                    download_url: Some(format!("{}/{path}", server.base_url)),
                }],
            );
        }
    }
    let sources = Arc::new(RecordingSourceService {
        scans: Mutex::new(0),
        events: events.clone(),
    });
    let api = initialize_api(program_dir.path(), clock, catalog, sources);
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_download_settings(super::DownloadSettingsView {
        speed_limit_bytes_per_second: 64 * 1024,
        files_per_work: 1,
        ..super::DownloadSettingsView::default()
    })
    .expect("download settings should save");
    api.save_automatic_schedule(AutomaticScheduleConfigView {
        max_download_bytes_per_day: 10 * 1024 * 1024,
        ..AutomaticScheduleConfigView::default()
    })
    .expect("schedule should save");
    api.save_automatic_source(source_config())
        .expect("source should save");
    let pending = api
        .refresh_automatic_candidates()
        .await
        .expect("initial candidates should plan")
        .pending;
    assert_eq!(pending.len(), 2);
    let first = api
        .start_automatic_candidate(pending[0].queue_id)
        .await
        .expect("first automatic task should start")
        .task
        .expect("first task");
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        let current = api
            .download_task(first.task_id.clone())
            .expect("task lookup")
            .expect("task");
        if current.state == DownloadTaskState::Downloading && current.transferred_bytes > 0 {
            break;
        }
        assert!(
            Instant::now() < deadline,
            "timed out waiting for the first task to transfer: {current:?}"
        );
        std::thread::sleep(Duration::from_millis(10));
    }
    api.pause_download(first.task_id.clone())
        .expect("first task should pause");
    wait_for_task(&api, &first.task_id, DownloadTaskState::Paused);
    api.save_download_settings(super::DownloadSettingsView {
        speed_limit_bytes_per_second: 0,
        files_per_work: 1,
        ..super::DownloadSettingsView::default()
    })
    .expect("speed limit should clear");
    events
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clear();

    let status = api.sync_now().await.expect("sync now should complete");

    assert_eq!(
        events
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone(),
        vec!["http:/a.mp3", "http:/b.mp3", "scan:2", "http:/c.mp3"]
    );
    let last_run = status.last_run.expect("sync-now summary should persist");
    assert_eq!(last_run.trigger, super::AutomaticSyncTrigger::SyncNow);
    assert_eq!(last_run.status, super::AutomaticSyncRunStatus::Completed);
    assert_eq!(last_run.resumed_tasks, 1);
    assert_eq!(last_run.started_new_works, 2);
    assert_eq!(status.usage.new_works_started, 3);
    let queue = api
        .automatic_candidate_queue()
        .expect("candidate queue should load");
    for work_id in ["RJ01740001", "RJ01740002", "RJ01740003"] {
        assert_eq!(
            queue
                .iter()
                .find(|candidate| candidate.candidate.work_id == work_id)
                .expect("candidate should persist")
                .status,
            super::AutomaticCandidateQueueStatus::Completed
        );
    }
}

#[tokio::test]
async fn scheduled_sync_fires_at_0300_shanghai_and_advances_next_run() {
    let program_dir = TempDir::new().expect("program directory");
    let clock = Arc::new(FixedClock::at(1_794_769_140)); // 02:59 Asia/Shanghai.
    let api = initialize_empty_api(program_dir.path(), clock.clone());

    assert!(
        !api.run_scheduled_sync_if_due()
            .await
            .expect("pre-schedule tick should succeed")
    );
    assert!(
        api.automatic_schedule_status()
            .expect("schedule status")
            .last_run
            .is_none()
    );

    clock.set(1_794_769_200); // 03:00 Asia/Shanghai.
    assert!(
        api.run_scheduled_sync_if_due()
            .await
            .expect("scheduled tick should succeed")
    );
    let status = api
        .automatic_schedule_status()
        .expect("schedule status after run");
    let last_run = status.last_run.expect("scheduled run should be summarized");
    assert_eq!(last_run.trigger, super::AutomaticSyncTrigger::Scheduled);
    assert_eq!(last_run.status, super::AutomaticSyncRunStatus::Completed);
    assert_eq!(status.next_run_at_epoch_seconds, Some(1_794_855_600));
    assert!(
        !api.run_scheduled_sync_if_due()
            .await
            .expect("same-day second tick should not rerun")
    );
}

#[tokio::test]
async fn byte_budget_stops_before_an_automatic_candidate_starts_and_keeps_it_pending() {
    let server = MockServer::start_async().await;
    server
        .mock_async(|when, then| {
            when.method(GET).path("/budget.mp3");
            then.status(200).body("123456");
        })
        .await;
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let clock = Arc::new(FixedClock::at(1_794_792_600));
    let catalog = Arc::new(FixtureCatalog::default());
    {
        let mut trees = catalog
            .trees
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        for index in 1..=2 {
            trees.insert(
                1_740_000 + index,
                vec![RemoteFileEntry {
                    path: "budget.mp3".to_owned(),
                    name: "budget.mp3".to_owned(),
                    depth: 0,
                    is_directory: false,
                    size_bytes: 6,
                    download_url: Some(format!("{}/budget.mp3", server.base_url())),
                }],
            );
        }
    }
    let api = initialize_api(
        program_dir.path(),
        clock,
        catalog,
        Arc::new(FixtureSourceService::with_count(2)),
    );
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_schedule(AutomaticScheduleConfigView {
        max_download_bytes_per_day: 8,
        ..AutomaticScheduleConfigView::default()
    })
    .expect("schedule should save");
    api.save_automatic_source(source_config())
        .expect("source should save");
    let pending = api
        .refresh_automatic_candidates()
        .await
        .expect("candidates should plan")
        .pending;
    assert_eq!(pending.len(), 2);

    let status = api.sync_now().await.expect("sync should stop cleanly");

    let last_run = status.last_run.expect("budget stop should be summarized");
    assert_eq!(
        last_run.status,
        super::AutomaticSyncRunStatus::BudgetExhausted
    );
    assert!(last_run.message.contains("剩余 2 字节"));
    assert_eq!(status.usage.downloaded_bytes, 6);
    assert_eq!(status.usage.new_works_started, 1);
    assert_eq!(
        api.automatic_candidate_queue()
            .expect("queue should load")
            .into_iter()
            .find(|candidate| candidate.queue_id == pending[1].queue_id)
            .expect("second candidate should persist")
            .status,
        super::AutomaticCandidateQueueStatus::Pending
    );
}
