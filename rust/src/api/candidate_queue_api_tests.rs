use std::collections::HashMap;
use std::path::Path;
use std::sync::{Arc, Mutex};

use async_trait::async_trait;
use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, AutomaticCandidateQueueStatus, AutomaticCandidateSkipKind,
    AutomaticSourceConfigView, AutomaticSourceFilterView, AutomaticSourceKind,
    PlaylistSourceConfigView, RemoteFileEntry, SavedSearchRuleInputView, WorkDetail, WorkSummary,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::automatic_source::{AutomaticSourceError, AutomaticSourceService, SourceCandidate};
use crate::catalog::CatalogService;
use crate::credential_vault::CredentialVault;

struct AuthenticatedAsmrOneApi;

impl AsmrOneApi for AuthenticatedAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("ticket 11 tests restore an existing fixture session")
    }

    fn current_user(&self, token: &str) -> Result<Option<UserState>, AsmrOneError> {
        assert_eq!(token, "fixture-jwt");
        Ok(Some(UserState {
            name: "fixture-user".to_owned(),
            recommender_uuid: Some("fixture-recommender".to_owned()),
        }))
    }
}

#[derive(Default)]
struct FixtureCredentialVault {
    token: Mutex<Option<String>>,
}

impl CredentialVault for FixtureCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(self
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone())
    }

    fn write_token(&self, token: &str) -> Result<(), AppError> {
        *self
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(token.to_owned());
        Ok(())
    }

    fn delete_token(&self) -> Result<(), AppError> {
        *self
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
        Ok(())
    }
}

#[derive(Default)]
struct AllSourcesService;

#[async_trait]
impl AutomaticSourceService for AllSourcesService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(vec![candidate(1_700_001, "RJ01700001", 1)])
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(vec![candidate(1_700_001, "RJ01700001", 2)])
    }

    async fn scan_playlist(
        &self,
        _config: &PlaylistSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(vec![candidate(1_700_002, "RJ01700002", 1)])
    }

    async fn scan_saved_search(
        &self,
        _rule: &super::SavedSearchRuleView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(vec![candidate(1_700_003, "RJ01700003", 1)])
    }
}

fn candidate(internal_work_id: i64, work_id: &str, source_rank: i32) -> SourceCandidate {
    SourceCandidate {
        internal_work_id,
        work_id: work_id.to_owned(),
        title: format!("Fixture {work_id}"),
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
        source_rank,
        included: true,
        filter_reasons: vec![],
    }
}

#[derive(Default)]
struct FixtureCatalog {
    requests: Mutex<HashMap<i64, usize>>,
}

impl FixtureCatalog {
    fn request_count(&self, internal_work_id: i64) -> usize {
        self.requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(&internal_work_id)
            .copied()
            .unwrap_or_default()
    }
}

#[async_trait]
impl CatalogService for FixtureCatalog {
    async fn resolve_work(&self, _input: &str) -> Result<WorkDetail, AppError> {
        unreachable!("candidate queue tests only load candidate Remote File Trees")
    }

    async fn search_works(&self, _query: &str) -> Result<Vec<WorkSummary>, AppError> {
        unreachable!("candidate queue tests only load candidate Remote File Trees")
    }

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        *self
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .entry(internal_work_id)
            .or_default() += 1;
        match internal_work_id {
            1_700_001 => Ok(vec![
                file("disc/track.mp3", 10),
                file("disc/track.mp3.vtt", 1),
                file("disc/track.wav", 20),
                file("disc/track.wav.vtt", 2),
                file("disc/track.flac", 30),
                file("disc/track.flac.txt", 3),
                file("cover.jpg", 4),
                file("script.txt", 5),
            ]),
            1_700_002 => Ok(vec![file("track.mp3", 7)]),
            1_700_003 => Ok(vec![file("track.wav", 8)]),
            _ => Err(AppError::new(
                "catalog_malformed",
                "unexpected fixture Work",
            )),
        }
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

fn source_config(kind: AutomaticSourceKind) -> AutomaticSourceConfigView {
    AutomaticSourceConfigView {
        kind,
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
    let vault = Arc::new(FixtureCredentialVault::default());
    *vault
        .token
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("fixture-jwt".to_owned());
    ApplicationApi::initialize_with_dependencies_services(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        vault,
        catalog,
        Arc::new(AllSourcesService),
    )
    .expect("fixture application should initialize")
}

#[tokio::test]
async fn refresh_deduplicates_all_source_kinds_and_persists_planned_selection() {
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

    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Recommended))
        .expect("recommended source should save");
    api.save_playlist_sources(vec![PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000011".to_owned(),
        name_snapshot: "Fixture playlist".to_owned(),
        max_pages: 1,
        filters: AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    }])
    .expect("playlist source should save");
    api.create_saved_search_rule(SavedSearchRuleInputView {
        name: "Fixture saved search".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate refresh should succeed");

    assert_eq!(
        refreshed
            .pending
            .iter()
            .map(|item| item.candidate.work_id.as_str())
            .collect::<Vec<_>>(),
        vec!["RJ01700001", "RJ01700002", "RJ01700003"]
    );
    assert!(refreshed.pending.iter().all(|item| {
        item.status == AutomaticCandidateQueueStatus::Pending && item.reason.is_none()
    }));
    assert_eq!(refreshed.pending[0].planned_selection.selected_count, 4);
    assert_eq!(
        refreshed.pending[0].planned_selection.selected_size_bytes,
        20
    );
    assert_eq!(
        refreshed.pending[0].planned_selection.selected_paths,
        vec![
            "disc/track.mp3",
            "disc/track.mp3.vtt",
            "cover.jpg",
            "script.txt"
        ]
    );
    assert_eq!(
        refreshed.pending[1].candidate.source,
        AutomaticSourceKind::Playlist
    );
    assert_eq!(
        refreshed.pending[2].candidate.source,
        AutomaticSourceKind::SavedSearch
    );

    let duplicate = refreshed
        .skipped
        .iter()
        .find(|item| item.candidate.work_id == "RJ01700001")
        .expect("the later recommendation occurrence should be observable");
    assert_eq!(duplicate.kind, AutomaticCandidateSkipKind::Duplicate);
    assert_eq!(duplicate.candidate.source, AutomaticSourceKind::Recommended);
    assert!(duplicate.reason.contains("重复"));

    assert_eq!(catalog.request_count(1_700_001), 1);
    assert_eq!(
        api.automatic_candidate_queue()
            .expect("persisted queue should load"),
        refreshed.pending
    );
}

#[tokio::test]
async fn clear_queues_removes_candidate_history_and_stays_empty_after_restart() {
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
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate refresh should succeed");
    assert!(!refreshed.pending.is_empty());

    api.clear_queues()
        .expect("combined queue clearing should succeed");
    assert!(
        api.automatic_candidate_queue()
            .expect("candidate queue should load")
            .is_empty()
    );
    assert!(api.download_tasks().is_empty());

    let restarted = initialize_api(program_dir.path(), catalog);
    assert!(
        restarted
            .automatic_candidate_queue()
            .expect("candidate queue should load after restart")
            .is_empty()
    );
}

#[tokio::test]
async fn preview_uses_queue_planning_and_reports_planned_selection_size() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(FixtureCatalog::default());
    let api = initialize_api(program_dir.path(), catalog);
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Recommended))
        .expect("recommended source should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should use the same planning path as refresh");

    assert_eq!(preview.candidates.len(), 1);
    let candidate = &preview.candidates[0];
    assert_eq!(candidate.work_id, "RJ01700001");
    assert_eq!(candidate.estimated_size_bytes, Some(20));
    assert_eq!(
        candidate.size_basis,
        super::CandidateSizeBasis::PlannedSelection
    );
    assert_eq!(
        preview
            .skipped
            .iter()
            .filter(|item| item.kind == AutomaticCandidateSkipKind::Duplicate)
            .count(),
        1,
        "the later source occurrence must be visible as a duplicate skip"
    );
}

#[tokio::test]
async fn preview_reuses_pending_and_downloaded_skip_semantics() {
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
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Recommended))
        .expect("recommended source should save");
    api.save_playlist_sources(vec![PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000011".to_owned(),
        name_snapshot: "Fixture playlist".to_owned(),
        max_pages: 1,
        filters: AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    }])
    .expect("playlist source should save");
    api.create_saved_search_rule(SavedSearchRuleInputView {
        name: "Fixture saved search".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");
    std::fs::create_dir_all(library_root.join("RJ01700001")).expect("Downloaded Work");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("refresh should persist the remaining candidates");
    assert_eq!(refreshed.pending.len(), 2);

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should reuse queue planning");
    assert!(preview.candidates.is_empty());
    assert!(preview.skipped.iter().any(|item| {
        item.candidate.work_id == "RJ01700001"
            && item.kind == AutomaticCandidateSkipKind::AlreadyDownloaded
    }));
    assert!(preview.skipped.iter().any(|item| {
        item.candidate.work_id == "RJ01700002"
            && item.kind == AutomaticCandidateSkipKind::Duplicate
            && item.reason.contains("待处理")
    }));
    assert_eq!(catalog.request_count(1_700_002), 1);
    assert_eq!(catalog.request_count(1_700_003), 1);
}

#[tokio::test]
async fn downloaded_detection_uses_only_an_exact_direct_child_directory() {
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
    std::fs::create_dir_all(library_root.join("RJ01700001")).expect("direct Work Root");
    std::fs::create_dir_all(library_root.join("nested").join("RJ01700002"))
        .expect("nested Work Root lookalike");

    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    api.save_playlist_sources(vec![PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000011".to_owned(),
        name_snapshot: "Fixture playlist".to_owned(),
        max_pages: 1,
        filters: AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    }])
    .expect("playlist source should save");
    api.create_saved_search_rule(SavedSearchRuleInputView {
        name: "Fixture saved search".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate refresh should succeed");

    assert_eq!(
        refreshed
            .pending
            .iter()
            .map(|item| item.candidate.work_id.as_str())
            .collect::<Vec<_>>(),
        vec!["RJ01700002", "RJ01700003"]
    );
    let downloaded = refreshed
        .skipped
        .iter()
        .find(|item| item.candidate.work_id == "RJ01700001")
        .expect("downloaded Work should be reported");
    assert_eq!(
        downloaded.kind,
        AutomaticCandidateSkipKind::AlreadyDownloaded
    );
    assert!(downloaded.reason.contains("直接子目录"));
    assert_eq!(catalog.request_count(1_700_001), 0);
    assert_eq!(catalog.request_count(1_700_002), 1);
}

#[tokio::test]
async fn missing_library_root_safely_skips_instead_of_queueing_an_unverified_candidate() {
    let program_dir = TempDir::new().expect("program directory");
    let catalog = Arc::new(FixtureCatalog::default());
    let api = initialize_api(program_dir.path(), catalog.clone());
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("missing Library Root should be a candidate-level skip");

    assert!(refreshed.pending.is_empty());
    let skipped = refreshed
        .skipped
        .iter()
        .find(|item| item.candidate.work_id == "RJ01700001")
        .expect("unverified candidate should be explained");
    assert_eq!(skipped.kind, AutomaticCandidateSkipKind::LibraryUnavailable);
    assert!(skipped.reason.contains("媒体库根目录"));
    assert_eq!(catalog.request_count(1_700_001), 0);

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview must safely defer candidates without a Library Root");
    assert!(preview.candidates.is_empty());
    let skipped = preview
        .skipped
        .iter()
        .find(|item| item.candidate.work_id == "RJ01700001")
        .expect("preview should explain the unavailable Library Root");
    assert_eq!(skipped.kind, AutomaticCandidateSkipKind::LibraryUnavailable);
    assert!(skipped.reason.contains("媒体库根目录"));
}

struct AudioPlanningSourceService;

#[async_trait]
impl AutomaticSourceService for AudioPlanningSourceService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        let mut filtered = candidate(1_710_004, "RJ01710004", 4);
        filtered.included = false;
        filtered.filter_reasons = vec![super::CandidateFilterReasonView {
            kind: super::CandidateFilterKind::Sales,
            message: "销量低于来源门槛。".to_owned(),
        }];
        Ok(vec![
            candidate(1_710_001, "RJ01710001", 1),
            candidate(1_710_002, "RJ01710002", 2),
            candidate(1_710_003, "RJ01710003", 3),
            filtered,
            candidate(1_710_005, "RJ01710005", 5),
        ])
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        unreachable!("recommendation source is disabled")
    }
}

struct AudioPlanningCatalog;

#[async_trait]
impl CatalogService for AudioPlanningCatalog {
    async fn resolve_work(&self, _input: &str) -> Result<WorkDetail, AppError> {
        unreachable!("audio planning tests only load candidate trees")
    }

    async fn search_works(&self, _query: &str) -> Result<Vec<WorkSummary>, AppError> {
        unreachable!("audio planning tests only load candidate trees")
    }

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        match internal_work_id {
            1_710_001 => Ok(vec![
                file("disc/track.mp3", 10),
                file("disc/track.mp3.vtt", 1),
                file("disc/track.wav", 20),
                file("disc/track.wav.vtt", 2),
                file("disc/track.flac", 30),
                file("cover.jpg", 4),
                file("script.txt", 5),
                file("bonus/omake.mp3", 3),
            ]),
            1_710_002 => Ok(vec![
                file("blocked/track.mp3", 10),
                file("blocked/track.wav", 20),
                file("blocked/track.flac", 30),
            ]),
            1_710_003 => Ok(vec![file("cover.jpg", 4), file("script.txt", 5)]),
            1_710_004 => panic!("filtered candidates must not request a Remote File Tree"),
            _ => Err(AppError::new(
                "catalog_unavailable",
                "fixture tree unavailable",
            )),
        }
    }
}

#[tokio::test]
async fn refresh_applies_exclusions_before_audio_priority_and_explains_every_skip() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let vault = Arc::new(FixtureCredentialVault::default());
    *vault
        .token
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("fixture-jwt".to_owned());
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        vault,
        Arc::new(AudioPlanningCatalog),
        Arc::new(AudioPlanningSourceService),
    )
    .expect("fixture application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FileExtension,
        value: "mp3".to_owned(),
    })
    .expect("global MP3 exclusion should save");
    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FileExtension,
        value: "flac".to_owned(),
    })
    .expect("global FLAC exclusion should save");
    let mut config = source_config(AutomaticSourceKind::Popular);
    config.filters.exclusion_rules = vec![
        super::ExclusionRuleInput {
            kind: super::ExclusionRuleKind::FolderPrefix,
            value: "bonus".to_owned(),
        },
        super::ExclusionRuleInput {
            kind: super::ExclusionRuleKind::FolderPrefix,
            value: "blocked".to_owned(),
        },
    ];
    api.save_automatic_source(config)
        .expect("popular source should save");

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("candidate refresh should isolate per-Work planning failures");

    assert_eq!(refreshed.pending.len(), 1);
    let planned = &refreshed.pending[0];
    assert_eq!(planned.candidate.work_id, "RJ01710001");
    assert_eq!(
        planned.planned_selection.selected_paths,
        vec![
            "disc/track.wav",
            "disc/track.wav.vtt",
            "cover.jpg",
            "script.txt"
        ]
    );
    assert_eq!(planned.planned_selection.selected_count, 4);
    assert_eq!(planned.planned_selection.selected_size_bytes, 31);
    assert_eq!(planned.candidate.excluded_files.len(), 3);
    assert!(planned.candidate.excluded_files.iter().any(|file| {
        file.path == "disc/track.mp3"
            && file.matched_rules.iter().any(|rule| {
                rule.kind == super::ExclusionRuleKind::FileExtension && rule.value == "mp3"
            })
    }));

    let skipped = |work_id: &str| {
        refreshed
            .skipped
            .iter()
            .find(|item| item.candidate.work_id == work_id)
            .expect("fixture skip should be reported")
    };
    assert_eq!(
        skipped("RJ01710002").kind,
        AutomaticCandidateSkipKind::Excluded
    );
    assert!(skipped("RJ01710002").reason.contains("全部 3 个可用音频"));
    assert_eq!(
        skipped("RJ01710003").kind,
        AutomaticCandidateSkipKind::NoAudioFormat
    );
    assert!(skipped("RJ01710003").reason.contains("MP3、WAV 或 FLAC"));
    assert_eq!(
        skipped("RJ01710004").kind,
        AutomaticCandidateSkipKind::Filtered
    );
    assert!(skipped("RJ01710004").reason.contains("销量低于来源门槛"));
    assert_eq!(
        skipped("RJ01710005").kind,
        AutomaticCandidateSkipKind::PlanningUnavailable
    );
    assert!(skipped("RJ01710005").reason.contains("Remote File Tree"));
}

#[derive(Default)]
struct MutablePopularSourceService {
    candidates: Mutex<Vec<SourceCandidate>>,
}

impl MutablePopularSourceService {
    fn replace(&self, candidates: Vec<SourceCandidate>) {
        *self
            .candidates
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = candidates;
    }
}

#[async_trait]
impl AutomaticSourceService for MutablePopularSourceService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Ok(self
            .candidates
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone())
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        unreachable!("recommendation source is disabled")
    }
}

#[derive(Default)]
struct QueueLifecycleCatalog {
    requests: Mutex<HashMap<i64, usize>>,
}

impl QueueLifecycleCatalog {
    fn request_count(&self, internal_work_id: i64) -> usize {
        self.requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(&internal_work_id)
            .copied()
            .unwrap_or_default()
    }
}

#[async_trait]
impl CatalogService for QueueLifecycleCatalog {
    async fn resolve_work(&self, _input: &str) -> Result<WorkDetail, AppError> {
        unreachable!("queue lifecycle tests only load candidate trees")
    }

    async fn search_works(&self, _query: &str) -> Result<Vec<WorkSummary>, AppError> {
        unreachable!("queue lifecycle tests only load candidate trees")
    }

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        *self
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .entry(internal_work_id)
            .or_default() += 1;
        match internal_work_id {
            1_720_001 => Ok(vec![file("original.mp3", 11)]),
            1_720_002 => Ok(vec![file("second.wav", 22)]),
            1_720_003 => Ok(vec![file("third.mp3", 33)]),
            _ => Err(AppError::new(
                "catalog_malformed",
                "unexpected lifecycle fixture Work",
            )),
        }
    }
}

fn initialize_api_with_source_service<S>(
    program_dir: &Path,
    catalog: Arc<dyn CatalogService>,
    source_service: Arc<S>,
) -> ApplicationApi
where
    S: AutomaticSourceService + 'static,
{
    let vault = Arc::new(FixtureCredentialVault::default());
    *vault
        .token
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("fixture-jwt".to_owned());
    ApplicationApi::initialize_with_dependencies_services(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        vault,
        catalog,
        source_service,
    )
    .expect("fixture application should initialize")
}

fn set_stored_candidate_status(database_path: &Path, queue_id: i64, status: &str) {
    let connection = rusqlite::Connection::open(database_path).expect("open queue database");
    let payload: String = connection
        .query_row(
            "SELECT payload_json FROM automatic_candidate_queue WHERE queue_id = ?1",
            [queue_id],
            |row| row.get(0),
        )
        .expect("stored candidate payload");
    let mut value: serde_json::Value =
        serde_json::from_str(&payload).expect("candidate payload JSON");
    value["item"]["status"] = serde_json::Value::String(status.to_owned());
    connection
        .execute(
            "UPDATE automatic_candidate_queue SET payload_json = ?1 WHERE queue_id = ?2",
            rusqlite::params![value.to_string(), queue_id],
        )
        .expect("update stored candidate status");
}

#[tokio::test]
async fn queue_survives_restart_keeps_old_payload_and_appends_new_candidates_stably() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(QueueLifecycleCatalog::default());
    let source_service = Arc::new(MutablePopularSourceService::default());
    let mut original_a = candidate(1_720_001, "RJ01720001", 1);
    original_a.title = "Original candidate A".to_owned();
    let original_b = candidate(1_720_002, "RJ01720002", 2);
    source_service.replace(vec![original_a, original_b]);

    let api = initialize_api_with_source_service(
        program_dir.path(),
        catalog.clone(),
        source_service.clone(),
    );
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    let first = api
        .refresh_automatic_candidates()
        .await
        .expect("first refresh should succeed");
    assert_eq!(first.pending.len(), 2);
    let original_a_item = first.pending[0].clone();
    let original_b_item = first.pending[1].clone();
    assert!(original_a_item.queue_id < original_b_item.queue_id);
    assert_eq!(
        original_a_item.planned_selection.selected_paths,
        vec!["original.mp3"]
    );

    let restarted = initialize_api_with_source_service(
        program_dir.path(),
        catalog.clone(),
        source_service.clone(),
    );
    assert_eq!(
        restarted
            .automatic_candidate_queue()
            .expect("queue should load after restart"),
        first.pending
    );

    let mut changed_a = candidate(1_720_001, "RJ01720001", 9);
    changed_a.title = "Changed candidate A payload".to_owned();
    source_service.replace(vec![changed_a, candidate(1_720_003, "RJ01720003", 1)]);
    let second = restarted
        .refresh_automatic_candidates()
        .await
        .expect("second refresh should succeed");

    assert_eq!(
        second
            .pending
            .iter()
            .map(|item| item.candidate.work_id.as_str())
            .collect::<Vec<_>>(),
        vec!["RJ01720001", "RJ01720002", "RJ01720003"]
    );
    assert_eq!(second.pending[0], original_a_item);
    assert_eq!(second.pending[1], original_b_item);
    assert!(second.pending[2].queue_id > original_b_item.queue_id);
    let duplicate = second
        .skipped
        .iter()
        .find(|item| item.candidate.work_id == "RJ01720001")
        .expect("existing pending candidate should be reported as duplicate");
    assert_eq!(duplicate.kind, AutomaticCandidateSkipKind::Duplicate);
    assert_eq!(catalog.request_count(1_720_001), 1);

    let after_delete = restarted
        .delete_pending_candidate(original_b_item.queue_id)
        .expect("pending candidate should be removable");
    assert_eq!(
        after_delete
            .iter()
            .map(|item| item.candidate.work_id.as_str())
            .collect::<Vec<_>>(),
        vec!["RJ01720001", "RJ01720003"]
    );

    let restarted_again =
        initialize_api_with_source_service(program_dir.path(), catalog, source_service);
    assert_eq!(
        restarted_again
            .automatic_candidate_queue()
            .expect("deleted queue item should stay deleted"),
        after_delete
    );
}

#[tokio::test]
async fn refresh_preserves_active_and_finalizing_candidate_payloads() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let catalog = Arc::new(QueueLifecycleCatalog::default());
    let source_service = Arc::new(MutablePopularSourceService::default());
    source_service.replace(vec![candidate(1_720_001, "RJ01720001", 1)]);
    let api =
        initialize_api_with_source_service(program_dir.path(), catalog, source_service.clone());
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    let first = api
        .refresh_automatic_candidates()
        .await
        .expect("first refresh should persist a candidate");
    let original = first.pending[0].clone();
    let database_path = api.snapshot().database_path;

    for (stored_status, expected_status, label) in [
        ("Active", AutomaticCandidateQueueStatus::Active, "下载中"),
        (
            "Finalizing",
            AutomaticCandidateQueueStatus::Finalizing,
            "正在提交",
        ),
    ] {
        set_stored_candidate_status(Path::new(&database_path), original.queue_id, stored_status);
        let mut changed = candidate(1_720_001, "RJ01720001", 9);
        changed.title = format!("Changed while {stored_status}");
        source_service.replace(vec![changed]);

        let refreshed = api
            .refresh_automatic_candidates()
            .await
            .expect("refresh must preserve a non-pending candidate");
        assert!(refreshed.pending.is_empty());
        let skip = refreshed
            .skipped
            .iter()
            .find(|item| item.candidate.work_id == "RJ01720001")
            .expect("preserved row should be reported as a skip");
        assert_eq!(skip.kind, AutomaticCandidateSkipKind::Duplicate);
        assert!(skip.reason.contains(label));

        let stored = api
            .automatic_candidate_queue()
            .expect("queue should load")
            .into_iter()
            .find(|item| item.queue_id == original.queue_id)
            .expect("original row should remain");
        assert_eq!(stored.status, expected_status);
        assert_eq!(stored.task_id, original.task_id);
        assert_eq!(stored.planned_selection, original.planned_selection);
        assert_eq!(stored.candidate.title, original.candidate.title);
    }
}

#[tokio::test]
async fn refresh_scans_sources_and_candidate_trees_over_local_fake_http() {
    use httpmock::prelude::*;

    let server = MockServer::start_async().await;
    let popular = server
        .mock_async(|when, then| {
            when.method(POST)
                .path("/api/recommender/popular")
                .json_body(serde_json::json!({
                    "keyword": " ",
                    "page": 1,
                    "pageSize": 20,
                    "subtitle": 0,
                    "localSubtitledWorks": [],
                    "withPlaylistStatus": []
                }));
            then.status(200).json_body(serde_json::json!({
                "works": [{
                    "id": 1700554,
                    "source_id": "RJ01700554",
                    "title": "HTTP fixture candidate",
                    "name": "Fixture circle",
                    "circle": { "id": 1004347, "name": "Fixture circle" },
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
                "pagination": { "currentPage": 1, "pageSize": 20, "totalCount": 1 }
            }));
        })
        .await;
    let tracks = server
        .mock_async(|when, then| {
            when.method(GET)
                .path("/api/tracks/1700554")
                .query_param("v", "2");
            then.status(200)
                .body(include_str!("../../tests/fixtures/catalog/tracks_rj.json"));
        })
        .await;

    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let vault = Arc::new(FixtureCredentialVault::default());
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        vault,
        Arc::new(
            crate::catalog::CatalogClient::with_base_url(&format!("{}/", server.base_url()))
                .expect("fixture catalog client"),
        ),
        Arc::new(crate::automatic_source::HttpAutomaticSourceService::new(
            format!("{}/api", server.base_url()),
        )),
    )
    .expect("fixture application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(source_config(AutomaticSourceKind::Popular))
        .expect("popular source should save");
    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FolderPrefix,
        value: "never-matches".to_owned(),
    })
    .expect("a non-matching rule should trigger preview tree evaluation");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should reuse the Remote File Tree cache");
    assert_eq!(preview.candidates.len(), 1);
    assert_eq!(
        preview.candidates[0].estimated_size_bytes,
        Some(175_237_780)
    );

    let refreshed = api
        .refresh_automatic_candidates()
        .await
        .expect("local HTTP refresh should succeed");

    popular.assert_calls_async(2).await;
    tracks.assert_calls_async(1).await;
    assert_eq!(refreshed.pending.len(), 1);
    assert_eq!(
        refreshed.pending[0].planned_selection.selected_paths,
        vec![
            "01_本編/01_体温まで感じる耳はむ_右.wav",
            "02_購入特典/ジャケット.jpg",
            "02_購入特典/台本/台本.txt"
        ]
    );
    assert_eq!(refreshed.pending[0].planned_selection.selected_count, 3);
    assert_eq!(
        refreshed.pending[0].planned_selection.selected_size_bytes,
        175_237_780
    );
}
