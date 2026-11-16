use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};

use httpmock::prelude::*;
use serde_json::json;
use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, AutomaticCandidateQueueStatus, AutomaticSourceConfigView,
    AutomaticSourceKind, DownloadTaskState, DownloadTaskView,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::catalog::CatalogClient;
use crate::credential_vault::CredentialVault;

const INTERNAL_WORK_ID: i64 = 1_740_001;
const WORK_ID: &str = "RJ01740001";

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("acceptance tests use a public popular source")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("acceptance tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("acceptance tests do not log in")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("acceptance tests do not log out")
    }
}

fn initialize_http_api(program_dir: &Path, server: &MockServer) -> ApplicationApi {
    let base_url = server.base_url();
    ApplicationApi::initialize_with_dependencies_services(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(
            CatalogClient::with_base_url(&format!("{base_url}/")).expect("fixture catalog client"),
        ),
        Arc::new(crate::automatic_source::HttpAutomaticSourceService::new(
            format!("{base_url}/api"),
        )),
    )
    .expect("fixture application should initialize")
}

fn popular_source_config() -> AutomaticSourceConfigView {
    AutomaticSourceConfigView {
        kind: AutomaticSourceKind::Popular,
        enabled: true,
        top_n: 1,
        page_start: 1,
        page_end: 1,
        filters: crate::api::AutomaticSourceFilterView {
            subtitle_only: true,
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

fn relative_entries(root: &Path) -> Vec<(PathBuf, bool)> {
    fn visit(root: &Path, current: &Path, output: &mut Vec<(PathBuf, bool)>) {
        for entry in std::fs::read_dir(current).expect("directory entries") {
            let path = entry.expect("directory entry").path();
            let relative = path.strip_prefix(root).expect("relative path").to_owned();
            let is_directory = path.is_dir();
            output.push((relative, is_directory));
            if is_directory {
                visit(root, &path, output);
            }
        }
    }

    let mut output = Vec::new();
    visit(root, root, &mut output);
    output.sort();
    output
}

#[tokio::test]
async fn application_api_acceptance_runs_http_planning_queue_download_and_exact_work_root() {
    let server = MockServer::start_async().await;
    let popular = server
        .mock_async(|when, then| {
            when.method(POST)
                .path("/api/recommender/popular")
                .json_body(json!({
                    "keyword": " ",
                    "page": 1,
                    "pageSize": 1,
                    "subtitle": 1,
                    "localSubtitledWorks": [],
                    "withPlaylistStatus": []
                }));
            then.status(200).json_body(json!({
                "works": [{
                    "id": INTERNAL_WORK_ID,
                    "source_id": WORK_ID,
                    "title": "Acceptance fixture Work",
                    "name": "Acceptance circle",
                    "circle": { "id": 1, "name": "Acceptance circle" },
                    "release": "2026-08-29",
                    "create_date": "2026-10-11",
                    "age_category_string": "r15",
                    "has_subtitle": true,
                    "duration": 603,
                    "price": 1320,
                    "dl_count": 7960,
                    "rate_average_2dp": 4.87,
                    "review_count": 6,
                    "mainCoverUrl": "https://fixture.invalid/cover.jpg",
                    "tags": [],
                    "vas": []
                }],
                "pagination": { "currentPage": 1, "pageSize": 1, "totalCount": 1 }
            }));
        })
        .await;

    let mp3_body = b"mp3-acceptance";
    let subtitle_body = b"vtt";
    let cover_body = b"jpeg";
    let tracks = server
        .mock_async(|when, then| {
            when.method(GET)
                .path(format!("/api/tracks/{INTERNAL_WORK_ID}"))
                .query_param("v", "2");
            then.status(200).json_body(json!([
                {
                    "type": "folder",
                    "title": "audio",
                    "children": [
                        {
                            "type": "audio",
                            "title": "track.mp3",
                            "size": mp3_body.len(),
                            "mediaDownloadUrl": format!("{}/files/track.mp3", server.base_url())
                        },
                        {
                            "type": "text",
                            "title": "track.mp3.vtt",
                            "size": subtitle_body.len(),
                            "mediaDownloadUrl": format!("{}/files/track.mp3.vtt", server.base_url())
                        },
                        {
                            "type": "audio",
                            "title": "track.wav",
                            "size": 8,
                            "mediaDownloadUrl": format!("{}/files/track.wav", server.base_url())
                        },
                        {
                            "type": "text",
                            "title": "track.wav.vtt",
                            "size": 4,
                            "mediaDownloadUrl": format!("{}/files/track.wav.vtt", server.base_url())
                        }
                    ]
                },
                {
                    "type": "image",
                    "title": "cover.jpg",
                    "size": cover_body.len(),
                    "mediaDownloadUrl": format!("{}/files/cover.jpg", server.base_url())
                }
            ]));
        })
        .await;
    let mp3 = server
        .mock_async(|when, then| {
            when.method(GET).path("/files/track.mp3");
            then.status(200).body(mp3_body);
        })
        .await;
    let subtitle = server
        .mock_async(|when, then| {
            when.method(GET).path("/files/track.mp3.vtt");
            then.status(200).body(subtitle_body);
        })
        .await;
    let cover = server
        .mock_async(|when, then| {
            when.method(GET).path("/files/cover.jpg");
            then.status(200).body(cover_body);
        })
        .await;
    let unselected_wav = server
        .mock_async(|when, then| {
            when.method(GET).path("/files/track.wav");
            then.status(200).body("unselected");
        })
        .await;
    let unselected_wav_subtitle = server
        .mock_async(|when, then| {
            when.method(GET).path("/files/track.wav.vtt");
            then.status(200).body("skip");
        })
        .await;

    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = initialize_http_api(program_dir.path(), &server);
    let snapshot = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect("directory settings should save");
    assert!(!Path::new(&snapshot.database_path).starts_with(&library_root));
    api.save_automatic_source(popular_source_config())
        .expect("popular source should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("fixture source should plan without the live service");
    assert_eq!(refreshed.pending.len(), 1);
    let planned = refreshed.pending[0].clone();
    assert_eq!(planned.status, AutomaticCandidateQueueStatus::Pending);
    assert_eq!(planned.candidate.work_id, WORK_ID);
    let mut selected_paths = planned.planned_selection.selected_paths.clone();
    selected_paths.sort();
    assert_eq!(
        selected_paths,
        vec!["audio/track.mp3", "audio/track.mp3.vtt", "cover.jpg"]
    );
    assert_eq!(planned.planned_selection.selected_count, 3);
    assert_eq!(
        planned.planned_selection.selected_size_bytes,
        i64::try_from(mp3_body.len() + subtitle_body.len() + cover_body.len())
            .expect("fixture size")
    );
    let persisted_pending = api
        .automatic_candidate_queue()
        .expect("pending queue should be persisted");
    assert_eq!(persisted_pending.len(), 1);
    assert_eq!(persisted_pending[0].queue_id, planned.queue_id);

    let execution = api
        .start_automatic_candidate(planned.queue_id)
        .await
        .expect("pending automatic candidate should start");
    let started = execution.task.expect("automatic download task");
    assert_eq!(
        execution.candidate.status,
        AutomaticCandidateQueueStatus::Active
    );
    assert_eq!(started.work_id, WORK_ID);
    assert!(!started.overlay_download);
    assert!(!library_root.join(WORK_ID).exists());

    let completed = wait_for_task(&api, &started.task_id, |task| {
        task.state == DownloadTaskState::Completed
    });
    assert_eq!(completed.state, DownloadTaskState::Completed);
    wait_for_candidate_status(
        &api,
        planned.queue_id,
        AutomaticCandidateQueueStatus::Completed,
    );

    let work_root = library_root.join(WORK_ID);
    let mut expected_entries = vec![
        (PathBuf::from("audio"), true),
        (PathBuf::from("audio/track.mp3"), false),
        (PathBuf::from("audio/track.mp3.vtt"), false),
        (PathBuf::from("cover.jpg"), false),
    ];
    expected_entries.sort();
    assert_eq!(relative_entries(&work_root), expected_entries);
    assert_eq!(
        std::fs::read(work_root.join("audio/track.mp3")).expect("selected mp3"),
        mp3_body
    );
    assert_eq!(
        std::fs::read(work_root.join("audio/track.mp3.vtt")).expect("selected subtitle"),
        subtitle_body
    );
    assert_eq!(
        std::fs::read(work_root.join("cover.jpg")).expect("independent cover"),
        cover_body
    );
    assert_eq!(
        std::fs::read_dir(&library_root)
            .expect("Library Root")
            .count(),
        1
    );
    assert_eq!(
        std::fs::read_dir(&finalize_directory)
            .expect("finalize directory")
            .count(),
        0
    );

    popular.assert_calls_async(1).await;
    tracks.assert_calls_async(2).await;
    mp3.assert_calls_async(1).await;
    subtitle.assert_calls_async(1).await;
    cover.assert_calls_async(1).await;
    unselected_wav.assert_calls_async(0).await;
    unselected_wav_subtitle.assert_calls_async(0).await;

    drop(api);
    let restarted = initialize_http_api(program_dir.path(), &server);
    let persisted_completed = restarted
        .automatic_candidate_queue()
        .expect("completed queue should survive restart")
        .into_iter()
        .find(|candidate| candidate.queue_id == planned.queue_id)
        .expect("completed candidate should be persisted");
    assert_eq!(
        persisted_completed.status,
        AutomaticCandidateQueueStatus::Completed
    );
    assert_eq!(
        persisted_completed.task_id.as_deref(),
        Some(started.task_id.as_str())
    );
    assert_eq!(relative_entries(&work_root), expected_entries);
}
