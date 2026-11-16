use std::path::Path;
use std::sync::{Arc, Mutex};

use tempfile::TempDir;

use httpmock::prelude::*;

use super::{
    AccountStatus, AppError, ApplicationApi, AutomaticCandidateStatus, AutomaticSourceConfigView,
    AutomaticSourceKind, AutomaticSourcePreviewState,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::automatic_source::HttpAutomaticSourceService;
use crate::catalog::CatalogClient;
use crate::credential_vault::CredentialVault;

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("automatic-source tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("automatic-source tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("automatic-source tests do not write credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("automatic-source tests have no credentials to delete")
    }
}

fn initialize_test_api(program_dir: &Path) -> Result<ApplicationApi, AppError> {
    ApplicationApi::initialize_with_dependencies(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
}

fn popular_config() -> AutomaticSourceConfigView {
    AutomaticSourceConfigView {
        kind: AutomaticSourceKind::Popular,
        enabled: true,
        top_n: 37,
        page_start: 2,
        page_end: 3,
        subtitle_only: true,
        age_categories: vec!["r15".to_owned()],
        release_from: Some("2026-01-01".to_owned()),
        release_to: Some("2026-12-31".to_owned()),
        circles: vec!["Fixture circle".to_owned()],
        voice_actors: vec!["Fixture VA".to_owned()],
        tags: vec!["耳舐め".to_owned()],
        min_rating: Some(4.5),
        min_sales: Some(1000),
        exclusion_rules: vec![],
    }
}

#[test]
fn automatic_source_defaults_are_observable_and_configuration_survives_restart() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");

    let defaults = api.snapshot().automatic_sources;
    assert_eq!(defaults.len(), 2);
    let popular = defaults
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Popular)
        .expect("popular source should exist by default");
    let recommended = defaults
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Recommended)
        .expect("recommended source should exist by default");
    assert!(!popular.enabled);
    assert_eq!(popular.top_n, 100);
    assert_eq!((popular.page_start, popular.page_end), (1, 1));
    assert!(popular.subtitle_only);
    assert!(popular.exclusion_rules.is_empty());
    assert!(!recommended.enabled);
    assert_eq!(recommended.top_n, 100);
    assert!(recommended.subtitle_only);

    let saved = api
        .save_automatic_source(popular_config())
        .expect("valid popular configuration should save");
    let saved_popular = saved
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Popular)
        .expect("popular source should remain visible");
    assert_eq!(saved_popular, &popular_config());

    let mut recommended = popular_config();
    recommended.kind = AutomaticSourceKind::Recommended;
    recommended.top_n = 14;
    recommended.page_start = 3;
    recommended.page_end = 3;
    recommended.subtitle_only = false;
    let saved = api
        .save_automatic_source(recommended.clone())
        .expect("valid recommendation configuration should save");
    assert!(
        saved
            .iter()
            .any(|source| source.kind == AutomaticSourceKind::Recommended
                && source == &recommended)
    );

    let restarted = initialize_test_api(program_dir.path()).expect("application should restart");
    let restarted_sources = restarted.snapshot().automatic_sources;
    assert_eq!(
        restarted_sources
            .iter()
            .find(|source| source.kind == AutomaticSourceKind::Popular)
            .expect("popular source should persist"),
        &popular_config()
    );
    assert_eq!(
        restarted_sources
            .iter()
            .find(|source| source.kind == AutomaticSourceKind::Recommended)
            .expect("recommendation source should persist"),
        &recommended
    );
}

#[test]
fn automatic_source_configuration_rejects_invalid_ranges_and_dates() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");

    let mut invalid = popular_config();
    invalid.top_n = 0;
    assert_eq!(
        api.save_automatic_source(invalid)
            .expect_err("Top N zero must be rejected")
            .code,
        "invalid_automatic_source"
    );

    let mut invalid = popular_config();
    invalid.page_start = 4;
    invalid.page_end = 3;
    assert_eq!(
        api.save_automatic_source(invalid)
            .expect_err("inverted page ranges must be rejected")
            .code,
        "invalid_automatic_source"
    );

    let mut invalid = popular_config();
    invalid.release_from = Some("2026-02-30".to_owned());
    assert_eq!(
        api.save_automatic_source(invalid)
            .expect_err("invalid calendar dates must be rejected")
            .code,
        "invalid_automatic_source"
    );
}

#[tokio::test]
async fn automatic_source_preview_returns_included_and_filtered_candidates_and_isolates_disabled_sources()
 {
    let server = MockServer::start_async().await;
    let popular = server
        .mock_async(|when, then| {
            when.method(POST)
                .path("/api/recommender/popular")
                .header_missing("authorization")
                .json_body(serde_json::json!({
                    "keyword": " ",
                    "page": 1,
                    "pageSize": 20,
                    "subtitle": 1,
                    "localSubtitledWorks": [],
                    "withPlaylistStatus": []
                }));
            then.status(200).json_body(serde_json::json!({
                "works": [
                    preview_work(1700001, "RJ01700001", "With subtitle", true),
                    preview_work(1700002, "RJ01700002", "Without subtitle", false)
                ],
                "pagination": { "currentPage": 1, "pageSize": 20, "totalCount": 2 }
            }));
        })
        .await;
    let program_dir = TempDir::new().expect("program directory");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(CatalogClient::new().expect("catalog client")),
        Arc::new(HttpAutomaticSourceService::new(format!(
            "{}/api",
            server.base_url()
        ))),
    )
    .expect("application should initialize");

    let mut config = popular_config();
    config.top_n = 20;
    config.page_start = 1;
    config.page_end = 1;
    config.age_categories.clear();
    config.release_from = None;
    config.release_to = None;
    config.circles.clear();
    config.voice_actors.clear();
    config.tags.clear();
    config.min_rating = None;
    config.min_sales = None;
    api.save_automatic_source(config)
        .expect("popular source should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("candidate preview should not use a live service");

    popular.assert_async().await;
    assert_eq!(preview.candidates.len(), 2);
    assert_eq!(
        preview.candidates[0].status,
        AutomaticCandidateStatus::Included
    );
    assert_eq!(
        preview.candidates[1].status,
        AutomaticCandidateStatus::Filtered
    );
    assert_eq!(preview.candidates[1].filter_reasons.len(), 1);
    let popular_result = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Popular)
        .expect("popular source result");
    assert_eq!(popular_result.state, AutomaticSourcePreviewState::Ready);
    assert_eq!(popular_result.candidate_count, 2);
    let recommended_result = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Recommended)
        .expect("recommended source result");
    assert_eq!(
        recommended_result.state,
        AutomaticSourcePreviewState::Disabled
    );
    assert_eq!(preview.account.status, super::AccountStatus::LoggedOut);
}

fn preview_work(id: u64, source_id: &str, title: &str, has_subtitle: bool) -> serde_json::Value {
    serde_json::json!({
        "id": id,
        "source_id": source_id,
        "title": title,
        "name": "Fixture circle",
        "circle": { "id": 1004347, "name": "Fixture circle" },
        "release": "2026-08-29",
        "create_date": "2026-10-11",
        "age_category_string": "r15",
        "has_subtitle": has_subtitle,
        "duration": 603,
        "price": 1320,
        "dl_count": 7960,
        "rate_average_2dp": 4.87,
        "review_count": 6,
        "mainCoverUrl": "https://fixture.invalid/cover.jpg",
        "tags": [],
        "vas": []
    })
}

struct AuthenticatedAsmrOneApi;

impl AsmrOneApi for AuthenticatedAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("automatic-source tests restore an existing session")
    }

    fn current_user(&self, token: &str) -> Result<Option<UserState>, AsmrOneError> {
        assert_eq!(token, "jwt-session-secret");
        Ok(Some(UserState {
            name: "fixture-user".to_owned(),
            recommender_uuid: Some("recommender-user-secret".to_owned()),
        }))
    }
}

#[derive(Default)]
struct MutableCredentialVault {
    token: Mutex<Option<String>>,
}

impl CredentialVault for MutableCredentialVault {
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

#[tokio::test]
async fn recommendation_auth_failure_pauses_only_recommendations_and_keeps_popular_results() {
    let server = MockServer::start_async().await;
    let popular = server
        .mock_async(|when, then| {
            when.method(POST)
                .path("/api/recommender/popular")
                .header_missing("authorization");
            then.status(200).json_body(serde_json::json!({
                "works": [preview_work(1700001, "RJ01700001", "Popular survives", true)],
                "pagination": { "currentPage": 1, "pageSize": 20, "totalCount": 1 }
            }));
        })
        .await;
    let recommendation = server
        .mock_async(|when, then| {
            when.method(POST)
                .path("/api/recommender/recommend-for-user")
                .header("authorization", "Bearer jwt-session-secret")
                .json_body(serde_json::json!({
                    "keyword": " ",
                    "recommenderUuid": "recommender-user-secret",
                    "page": 1,
                    "pageSize": 20,
                    "subtitle": 0,
                    "localSubtitledWorks": [],
                    "withPlaylistStatus": []
                }));
            then.status(401)
                .json_body(serde_json::json!({ "error": "jwt expired" }));
        })
        .await;

    let program_dir = TempDir::new().expect("program directory");
    let vault = Arc::new(MutableCredentialVault::default());
    *vault
        .token
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("jwt-session-secret".to_owned());
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        vault.clone(),
        Arc::new(CatalogClient::new().expect("catalog client")),
        Arc::new(HttpAutomaticSourceService::new(format!(
            "{}/api",
            server.base_url()
        ))),
    )
    .expect("application should initialize");
    assert_eq!(api.snapshot().account.status, AccountStatus::Authenticated);

    let mut popular_config = popular_config();
    popular_config.top_n = 20;
    popular_config.page_start = 1;
    popular_config.page_end = 1;
    popular_config.subtitle_only = false;
    popular_config.age_categories.clear();
    popular_config.release_from = None;
    popular_config.release_to = None;
    popular_config.circles.clear();
    popular_config.voice_actors.clear();
    popular_config.tags.clear();
    popular_config.min_rating = None;
    popular_config.min_sales = None;
    api.save_automatic_source(popular_config)
        .expect("popular config should save");

    let mut recommended_config = super::AutomaticSourceConfigView {
        kind: AutomaticSourceKind::Recommended,
        enabled: true,
        top_n: 20,
        page_start: 1,
        page_end: 1,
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
    };
    recommended_config.kind = AutomaticSourceKind::Recommended;
    api.save_automatic_source(recommended_config)
        .expect("recommended config should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("one account-backed failure must not fail the whole preview");

    popular.assert_async().await;
    recommendation.assert_async().await;
    assert_eq!(preview.candidates.len(), 1);
    assert_eq!(preview.candidates[0].work_id, "RJ01700001");
    let recommendation_result = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Recommended)
        .expect("recommendation result");
    assert_eq!(
        recommendation_result.state,
        AutomaticSourcePreviewState::LoginRequired
    );
    assert_eq!(preview.account.status, AccountStatus::LoginExpired);
    assert!(
        vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .is_none(),
        "an auth rejection must clear the stored JWT"
    );
}

struct StaticAutomaticSourceService;

#[async_trait::async_trait]
impl crate::automatic_source::AutomaticSourceService for StaticAutomaticSourceService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        Ok(vec![
            static_candidate(1700001, "RJ01700001", "Excluded by source rule"),
            static_candidate(1700002, "RJ01700002", "Kept candidate"),
        ])
    }

    async fn scan_recommended(
        &self,
        _config: &AutomaticSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        unreachable!("recommendation source is disabled in this test")
    }
}

fn static_candidate(
    internal_work_id: i64,
    work_id: &str,
    title: &str,
) -> crate::automatic_source::SourceCandidate {
    crate::automatic_source::SourceCandidate {
        internal_work_id,
        work_id: work_id.to_owned(),
        title: title.to_owned(),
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
        tags: vec![],
        voice_actors: vec![],
        circle_match_keys: vec!["Fixture circle".to_owned()],
        tag_match_keys: vec![],
        voice_actor_match_keys: vec![],
        source_rank: 1,
        included: true,
        filter_reasons: vec![],
    }
}

struct StaticCatalog;

#[async_trait::async_trait]
impl crate::catalog::CatalogService for StaticCatalog {
    async fn resolve_work(&self, _input: &str) -> Result<super::WorkDetail, AppError> {
        unreachable!("automatic-source preview only requests candidate file trees")
    }

    async fn search_works(&self, _query: &str) -> Result<Vec<super::WorkSummary>, AppError> {
        unreachable!("automatic-source preview only requests candidate file trees")
    }

    async fn candidate_file_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<crate::catalog::CatalogCandidateFiles, AppError> {
        match internal_work_id {
            1700001 => Ok(crate::catalog::CatalogCandidateFiles {
                file_paths: vec!["disc/track.mp3".to_owned(), "cover.jpg".to_owned()],
                total_size_bytes: 16,
            }),
            1700002 => Ok(crate::catalog::CatalogCandidateFiles {
                file_paths: vec!["keep.flac".to_owned()],
                total_size_bytes: 20,
            }),
            _ => Err(AppError::new(
                "catalog_malformed",
                "unexpected fixture Work",
            )),
        }
    }
}

#[tokio::test]
async fn source_exclusions_supplement_global_rules_for_preview_without_mutating_global_rules() {
    let program_dir = TempDir::new().expect("program directory");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(StaticAutomaticSourceService),
    )
    .expect("application should initialize");
    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FileExtension,
        value: "txt".to_owned(),
    })
    .expect("global rule should save");
    let mut config = popular_config();
    config.top_n = 20;
    config.page_start = 1;
    config.page_end = 1;
    config.age_categories.clear();
    config.release_from = None;
    config.release_to = None;
    config.circles.clear();
    config.voice_actors.clear();
    config.tags.clear();
    config.min_rating = None;
    config.min_sales = None;
    config.exclusion_rules = vec![
        super::ExclusionRuleInput {
            kind: super::ExclusionRuleKind::FileExtension,
            value: ".MP3".to_owned(),
        },
        super::ExclusionRuleInput {
            kind: super::ExclusionRuleKind::FolderPrefix,
            value: r"DISC\".to_owned(),
        },
    ];
    let saved = api
        .save_automatic_source(config)
        .expect("source-level rules should save");
    let popular = saved
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Popular)
        .expect("popular source");
    assert_eq!(
        popular.exclusion_rules,
        vec![
            super::ExclusionRuleInput {
                kind: super::ExclusionRuleKind::FileExtension,
                value: "mp3".to_owned(),
            },
            super::ExclusionRuleInput {
                kind: super::ExclusionRuleKind::FolderPrefix,
                value: "disc".to_owned(),
            },
        ]
    );

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should combine global and source-level rules");

    assert_eq!(preview.candidates.len(), 2);
    assert_eq!(
        preview.candidates[0].status,
        AutomaticCandidateStatus::Excluded
    );
    assert_eq!(preview.candidates[0].excluded_files.len(), 1);
    assert_eq!(
        preview.candidates[0].excluded_files[0].path,
        "disc/track.mp3"
    );
    assert_eq!(
        preview.candidates[0].excluded_files[0].matched_rules,
        vec![
            super::ExclusionRuleMatch {
                kind: super::ExclusionRuleKind::FileExtension,
                value: "mp3".to_owned(),
            },
            super::ExclusionRuleMatch {
                kind: super::ExclusionRuleKind::FolderPrefix,
                value: "disc".to_owned(),
            },
        ]
    );
    assert_eq!(
        preview.candidates[0].estimated_size_bytes,
        Some(16),
        "the remote file-tree total is a reliable preview size"
    );
    assert_eq!(
        preview.candidates[0].size_basis,
        super::CandidateSizeBasis::RemoteFileTreeTotal
    );
    assert_eq!(
        preview.candidates[1].status,
        AutomaticCandidateStatus::Included
    );
    assert_eq!(preview.candidates[1].estimated_size_bytes, Some(20));

    assert_eq!(
        api.exclusion_rules().expect("global rules should remain"),
        vec![super::ExclusionRuleView {
            id: 1,
            kind: super::ExclusionRuleKind::FileExtension,
            value: "txt".to_owned(),
        }],
        "saving source-level rules must not modify global rules"
    );
}

#[tokio::test]
async fn account_secrets_and_recommender_uuid_are_not_persisted_or_exposed_in_dtos() {
    let program_dir = TempDir::new().expect("program directory");
    let vault = Arc::new(MutableCredentialVault::default());
    *vault
        .token
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("jwt-session-secret".to_owned());
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        vault,
        Arc::new(StaticCatalog),
        Arc::new(StaticAutomaticSourceService),
    )
    .expect("application should initialize");
    api.save_automatic_source(popular_config())
        .expect("source configuration should save");

    let snapshot_debug = format!("{:?}", api.snapshot());
    assert!(!snapshot_debug.contains("jwt-session-secret"));
    assert!(!snapshot_debug.contains("recommender-user-secret"));

    let mut pending = vec![program_dir.path().to_path_buf()];
    while let Some(path) = pending.pop() {
        if path.is_dir() {
            pending.extend(
                std::fs::read_dir(path)
                    .expect("program directory entry")
                    .map(|entry| entry.expect("directory entry").path()),
            );
        } else if path.is_file() {
            let contents = std::fs::read(&path).expect("program file");
            for secret in ["jwt-session-secret", "recommender-user-secret"] {
                assert!(
                    !contents
                        .windows(secret.len())
                        .any(|window| window == secret.as_bytes()),
                    "secret {secret} was persisted in {}",
                    path.display()
                );
            }
        }
    }
}

struct DeleteFailingCredentialVault;

impl CredentialVault for DeleteFailingCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(Some("jwt-session-secret".to_owned()))
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("automatic-source tests restore an existing session")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        Err(AppError::new(
            "credential_storage_unavailable",
            "fixture credential cleanup failure",
        ))
    }
}

#[tokio::test]
async fn credential_cleanup_failure_does_not_hide_popular_results_or_unpause_recommendations() {
    let server = MockServer::start_async().await;
    server
        .mock_async(|when, then| {
            when.method(POST).path("/api/recommender/popular");
            then.status(200).json_body(serde_json::json!({
                "works": [preview_work(1700001, "RJ01700001", "Popular survives", true)],
                "pagination": { "currentPage": 1, "pageSize": 20, "totalCount": 1 }
            }));
        })
        .await;
    server
        .mock_async(|when, then| {
            when.method(POST)
                .path("/api/recommender/recommend-for-user")
                .header("authorization", "Bearer jwt-session-secret");
            then.status(401)
                .json_body(serde_json::json!({ "error": "jwt expired" }));
        })
        .await;
    let program_dir = TempDir::new().expect("program directory");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(AuthenticatedAsmrOneApi),
        Arc::new(DeleteFailingCredentialVault),
        Arc::new(CatalogClient::new().expect("catalog client")),
        Arc::new(HttpAutomaticSourceService::new(format!(
            "{}/api",
            server.base_url()
        ))),
    )
    .expect("application should initialize");

    let mut popular = popular_config();
    popular.top_n = 20;
    popular.page_start = 1;
    popular.page_end = 1;
    popular.subtitle_only = false;
    popular.age_categories.clear();
    popular.release_from = None;
    popular.release_to = None;
    popular.circles.clear();
    popular.voice_actors.clear();
    popular.tags.clear();
    popular.min_rating = None;
    popular.min_sales = None;
    api.save_automatic_source(popular)
        .expect("popular config should save");
    let mut recommended = popular_config();
    recommended.kind = AutomaticSourceKind::Recommended;
    recommended.top_n = 20;
    recommended.page_start = 1;
    recommended.page_end = 1;
    recommended.subtitle_only = false;
    recommended.age_categories.clear();
    recommended.release_from = None;
    recommended.release_to = None;
    recommended.circles.clear();
    recommended.voice_actors.clear();
    recommended.tags.clear();
    recommended.min_rating = None;
    recommended.min_sales = None;
    api.save_automatic_source(recommended)
        .expect("recommended config should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("credential cleanup failure must stay source-local");
    assert_eq!(preview.candidates.len(), 1);
    assert_eq!(preview.candidates[0].work_id, "RJ01700001");
    let recommended = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Recommended)
        .expect("recommendation source result");
    assert_eq!(
        recommended.state,
        AutomaticSourcePreviewState::LoginRequired
    );
    assert!(
        recommended
            .message
            .as_deref()
            .is_some_and(|message| message.contains("无法清除"))
    );
    assert_eq!(preview.account.status, AccountStatus::LoginExpired);
}
