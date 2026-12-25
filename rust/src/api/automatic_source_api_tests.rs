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
        filters: crate::api::AutomaticSourceFilterView {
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
        },
    }
}

#[test]
fn automatic_source_defaults_are_observable_and_configuration_survives_restart() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");

    let defaults = api.snapshot().automatic_sources;
    assert_eq!(defaults.len(), 3);
    let popular = defaults
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Popular)
        .expect("popular source should exist by default");
    let recommended = defaults
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Recommended)
        .expect("recommended source should exist by default");
    let all_works = defaults
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::AllWorks)
        .expect("all works source should exist by default");
    assert!(!popular.enabled);
    assert_eq!(popular.top_n, 100);
    assert_eq!((popular.page_start, popular.page_end), (1, 1));
    assert!(popular.filters.subtitle_only);
    assert!(popular.filters.exclusion_rules.is_empty());
    assert!(!recommended.enabled);
    assert_eq!(recommended.top_n, 100);
    assert!(recommended.filters.subtitle_only);
    assert!(!all_works.enabled);
    assert_eq!(all_works.top_n, 100);
    assert_eq!((all_works.page_start, all_works.page_end), (1, 1));
    assert!(all_works.filters.subtitle_only);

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
    recommended.filters.subtitle_only = false;
    let saved = api
        .save_automatic_source(recommended.clone())
        .expect("valid recommendation configuration should save");
    assert!(
        saved
            .iter()
            .any(|source| source.kind == AutomaticSourceKind::Recommended
                && source == &recommended)
    );

    let mut all_works = popular_config();
    all_works.kind = AutomaticSourceKind::AllWorks;
    all_works.top_n = 25;
    all_works.page_start = 2;
    all_works.page_end = 2;
    let saved = api
        .save_automatic_source(all_works.clone())
        .expect("valid All Works configuration should save");
    assert!(saved.iter().any(|source| source == &all_works));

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
    assert_eq!(
        restarted_sources
            .iter()
            .find(|source| source.kind == AutomaticSourceKind::AllWorks)
            .expect("All Works source should persist"),
        &all_works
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
    invalid.filters.release_from = Some("2026-02-30".to_owned());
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
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(HttpAutomaticSourceService::new(format!(
            "{}/api",
            server.base_url()
        ))),
    )
    .expect("application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");

    let mut config = popular_config();
    config.top_n = 20;
    config.page_start = 1;
    config.page_end = 1;
    config.filters.age_categories.clear();
    config.filters.release_from = None;
    config.filters.release_to = None;
    config.filters.circles.clear();
    config.filters.voice_actors.clear();
    config.filters.tags.clear();
    config.filters.min_rating = None;
    config.filters.min_sales = None;
    api.save_automatic_source(config)
        .expect("popular source should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("candidate preview should not use a live service");

    popular.assert_async().await;
    assert_eq!(preview.candidates.len(), 1);
    assert_eq!(
        preview.candidates[0].status,
        AutomaticCandidateStatus::Included
    );
    assert_eq!(preview.skipped.len(), 1);
    assert_eq!(
        preview.skipped[0].candidate.status,
        AutomaticCandidateStatus::Filtered
    );
    assert_eq!(preview.skipped[0].candidate.filter_reasons.len(), 1);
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
    popular_config.filters.subtitle_only = false;
    popular_config.filters.age_categories.clear();
    popular_config.filters.release_from = None;
    popular_config.filters.release_to = None;
    popular_config.filters.circles.clear();
    popular_config.filters.voice_actors.clear();
    popular_config.filters.tags.clear();
    popular_config.filters.min_rating = None;
    popular_config.filters.min_sales = None;
    api.save_automatic_source(popular_config)
        .expect("popular config should save");

    let mut recommended_config = super::AutomaticSourceConfigView {
        kind: AutomaticSourceKind::Recommended,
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
    assert!(preview.candidates.is_empty());
    assert_eq!(preview.skipped[0].candidate.work_id, "RJ01700001");
    let recommendation_result = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Recommended)
        .expect("recommendation result");
    assert_eq!(
        recommendation_result.state,
        AutomaticSourcePreviewState::LoginRequired
    );
    assert_eq!(
        recommendation_result.error_code.as_deref(),
        Some("login_required")
    );
    assert!(
        recommendation_result
            .message
            .as_deref()
            .is_some_and(|message| message.contains("登录已失效"))
    );
    assert!(
        recommendation_result
            .message
            .as_deref()
            .is_none_or(|message| !message.contains("jwt expired"))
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

#[tokio::test]
async fn playlist_auth_failure_isolates_saved_search_preview_and_pauses_account_sources() {
    let server = MockServer::start_async().await;
    let playlist = server
        .mock_async(|when, then| {
            when.method(GET)
                .path("/api/playlist/get-playlist-works")
                .query_param("id", "00000000-0000-0000-0000-000000000002")
                .query_param("page", "1")
                .query_param("pageSize", "100")
                .header("authorization", "Bearer jwt-session-secret");
            then.status(401)
                .json_body(serde_json::json!({ "error": "jwt expired" }));
        })
        .await;
    let public_search = server
        .mock_async(|when, then| {
            when.method(GET)
                .path("/api/search/fixture")
                .header_missing("authorization")
                .query_param("order", "create_date")
                .query_param("sort", "desc")
                .query_param("page", "1")
                .query_param("pageSize", "100")
                .query_param("subtitle", "0")
                .query_param("includeTranslationWorks", "true");
            then.status(200).json_body(serde_json::json!({
                "works": [preview_work(1700554, "RJ01700554", "Public search survives", true)],
                "pagination": { "currentPage": 1, "pageSize": 100, "totalCount": 1 }
            }));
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
        vault,
        Arc::new(CatalogClient::new().expect("catalog client")),
        Arc::new(HttpAutomaticSourceService::new(format!(
            "{}/api",
            server.base_url()
        ))),
    )
    .expect("application should initialize");

    api.save_playlist_sources(vec![super::PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000002".to_owned(),
        name_snapshot: "fixture playlist".to_owned(),
        max_pages: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    }])
    .expect("playlist selection should save");
    api.create_saved_search_rule(super::SavedSearchRuleInputView {
        name: "公开搜索".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("a playlist auth failure must not fail the entire preview");

    playlist.assert_async().await;
    public_search.assert_async().await;
    let playlist_result = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Playlist)
        .expect("playlist source result");
    assert_eq!(
        playlist_result.state,
        AutomaticSourcePreviewState::LoginRequired
    );
    let search_result = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::SavedSearch)
        .expect("saved search source result");
    assert_eq!(search_result.state, AutomaticSourcePreviewState::Ready);
    assert_eq!(search_result.candidate_count, 1);
    assert!(preview.candidates.is_empty());
    assert_eq!(preview.skipped.len(), 1);
    assert_eq!(preview.skipped[0].candidate.work_id, "RJ01700554");
    assert_eq!(
        preview.skipped[0].candidate.source,
        AutomaticSourceKind::SavedSearch
    );
    assert_eq!(preview.account.status, AccountStatus::LoginExpired);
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

    async fn scan_playlist(
        &self,
        _config: &super::PlaylistSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        Ok(vec![static_candidate(
            1700003,
            "RJ01700003",
            "Playlist candidate",
        )])
    }

    async fn scan_saved_search(
        &self,
        _rule: &super::SavedSearchRuleView,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        Ok(vec![static_candidate(
            1700004,
            "RJ01700004",
            "Saved search candidate",
        )])
    }
}

struct CrossSourceDeduplicationService {
    popular_included: bool,
}

#[async_trait::async_trait]
impl crate::automatic_source::AutomaticSourceService for CrossSourceDeduplicationService {
    async fn scan_popular(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        let mut candidate = static_candidate(1700001, "RJ01700001", "Popular occurrence");
        candidate.included = self.popular_included;
        candidate.filter_reasons = if self.popular_included {
            Vec::new()
        } else {
            vec![super::CandidateFilterReasonView {
                kind: super::CandidateFilterKind::Subtitle,
                message: "热门来源未通过字幕筛选。".to_owned(),
            }]
        };
        Ok(vec![candidate])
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

    async fn scan_playlist(
        &self,
        _config: &super::PlaylistSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        unreachable!("playlist source is not configured in this test")
    }

    async fn scan_saved_search(
        &self,
        _rule: &super::SavedSearchRuleView,
    ) -> Result<
        Vec<crate::automatic_source::SourceCandidate>,
        crate::automatic_source::AutomaticSourceError,
    > {
        Ok(vec![static_candidate(
            1700001,
            "RJ01700001",
            "Saved search occurrence",
        )])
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

#[tokio::test]
async fn filtered_source_occurrence_does_not_consume_cross_source_deduplication() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(CrossSourceDeduplicationService {
            popular_included: false,
        }),
    )
    .expect("application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(popular_config())
        .expect("popular source should save");
    api.create_saved_search_rule(super::SavedSearchRuleInputView {
        name: "跨来源去重".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should evaluate both sources");

    assert_eq!(preview.candidates.len(), 1);
    assert_eq!(preview.candidates[0].work_id, "RJ01700001");
    assert_eq!(
        preview.candidates[0].source,
        AutomaticSourceKind::SavedSearch,
        "a filtered occurrence must not consume the Work ID before a later source accepts it"
    );
    let filtered = preview
        .skipped
        .iter()
        .find(|skip| skip.candidate.source == AutomaticSourceKind::Popular)
        .expect("filtered popular occurrence should remain observable");
    assert_eq!(filtered.kind, super::AutomaticCandidateSkipKind::Filtered);
}

#[tokio::test]
async fn accepted_cross_source_duplicate_keeps_only_the_first_source() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(CrossSourceDeduplicationService {
            popular_included: true,
        }),
    )
    .expect("application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.save_automatic_source(popular_config())
        .expect("popular source should save");
    api.create_saved_search_rule(super::SavedSearchRuleInputView {
        name: "跨来源去重".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should evaluate both sources");

    assert_eq!(preview.candidates.len(), 1);
    assert_eq!(
        preview.candidates[0].source,
        AutomaticSourceKind::Popular,
        "the first accepted source should own the deduplicated candidate"
    );
    let duplicate = preview
        .skipped
        .iter()
        .find(|skip| skip.candidate.source == AutomaticSourceKind::SavedSearch)
        .expect("later accepted occurrence should be reported as duplicate");
    assert_eq!(duplicate.kind, super::AutomaticCandidateSkipKind::Duplicate);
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

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<super::RemoteFileEntry>, AppError> {
        let files: Vec<(&str, i64)> = match internal_work_id {
            1700001 => vec![("disc/track.mp3", 15), ("cover.jpg", 1)],
            1700002 => vec![("keep.flac", 20)],
            1700003 => vec![("disc/track.mp3", 30)],
            1700004 => vec![("cover.txt", 40)],
            _ => {
                return Err(AppError::new(
                    "catalog_malformed",
                    "unexpected fixture Work",
                ));
            }
        };
        Ok(files
            .into_iter()
            .map(|(path, size_bytes)| super::RemoteFileEntry {
                path: path.to_owned(),
                name: path.rsplit('/').next().expect("fixture name").to_owned(),
                depth: i32::try_from(path.matches('/').count()).expect("fixture depth"),
                is_directory: false,
                size_bytes,
                download_url: Some(format!("https://fixture.invalid/{path}")),
            })
            .collect())
    }
}

#[tokio::test]
async fn preview_always_loads_the_remote_tree_and_keeps_candidates_with_usable_audio() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(StaticAutomaticSourceService),
    )
    .expect("application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    let mut config = popular_config();
    config.top_n = 20;
    config.page_start = 1;
    config.page_end = 1;
    config.filters.age_categories.clear();
    config.filters.release_from = None;
    config.filters.release_to = None;
    config.filters.circles.clear();
    config.filters.voice_actors.clear();
    config.filters.tags.clear();
    config.filters.min_rating = None;
    config.filters.min_sales = None;
    api.save_automatic_source(config)
        .expect("popular source should save");

    let without_rules = api
        .preview_automatic_sources()
        .await
        .expect("preview should read candidate file trees even without exclusions");
    let included = without_rules
        .candidates
        .iter()
        .find(|candidate| candidate.work_id == "RJ01700001")
        .expect("audio candidate");
    assert_eq!(included.status, AutomaticCandidateStatus::Included);
    assert_eq!(included.estimated_size_bytes, Some(16));
    assert_eq!(
        included.size_basis,
        super::CandidateSizeBasis::PlannedSelection
    );

    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FileExtension,
        value: "jpg".to_owned(),
    })
    .expect("cover exclusion should save");
    let with_cover_excluded = api
        .preview_automatic_sources()
        .await
        .expect("preview should evaluate exclusion rules");
    let candidate = with_cover_excluded
        .candidates
        .iter()
        .find(|candidate| candidate.work_id == "RJ01700001")
        .expect("audio candidate");
    assert_eq!(
        candidate.status,
        AutomaticCandidateStatus::Included,
        "excluding a cover must not exclude the whole candidate while audio remains"
    );
    assert_eq!(candidate.excluded_files.len(), 1);
    assert_eq!(candidate.excluded_files[0].path, "cover.jpg");
    assert_eq!(candidate.estimated_size_bytes, Some(15));
}

#[tokio::test]
async fn source_exclusions_supplement_global_rules_for_preview_without_mutating_global_rules() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(StaticAutomaticSourceService),
    )
    .expect("application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FileExtension,
        value: "txt".to_owned(),
    })
    .expect("global rule should save");
    let mut config = popular_config();
    config.top_n = 20;
    config.page_start = 1;
    config.page_end = 1;
    config.filters.age_categories.clear();
    config.filters.release_from = None;
    config.filters.release_to = None;
    config.filters.circles.clear();
    config.filters.voice_actors.clear();
    config.filters.tags.clear();
    config.filters.min_rating = None;
    config.filters.min_sales = None;
    config.filters.exclusion_rules = vec![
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
        popular.filters.exclusion_rules,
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

    assert_eq!(preview.candidates.len(), 1);
    let excluded = preview
        .skipped
        .iter()
        .find(|item| item.candidate.work_id == "RJ01700001")
        .expect("excluded candidate should be observable");
    assert_eq!(
        excluded.candidate.status,
        AutomaticCandidateStatus::Excluded
    );
    assert_eq!(excluded.candidate.excluded_files.len(), 1);
    assert_eq!(excluded.candidate.excluded_files[0].path, "disc/track.mp3");
    assert_eq!(
        excluded.candidate.excluded_files[0].matched_rules,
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
        preview.candidates[0].status,
        AutomaticCandidateStatus::Included
    );
    assert_eq!(preview.candidates[0].estimated_size_bytes, Some(20));
    assert_eq!(
        preview.candidates[0].size_basis,
        super::CandidateSizeBasis::PlannedSelection
    );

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
async fn playlist_and_saved_search_reuse_global_and_source_level_exclusion_evaluation() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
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
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");
    api.add_exclusion_rule(super::ExclusionRuleInput {
        kind: super::ExclusionRuleKind::FileExtension,
        value: "txt".to_owned(),
    })
    .expect("global exclusion should save");
    api.save_playlist_sources(vec![super::PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000020".to_owned(),
        name_snapshot: "fixture playlist".to_owned(),
        max_pages: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            exclusion_rules: vec![
                super::ExclusionRuleInput {
                    kind: super::ExclusionRuleKind::FileExtension,
                    value: "mp3".to_owned(),
                },
                super::ExclusionRuleInput {
                    kind: super::ExclusionRuleKind::FolderPrefix,
                    value: "disc".to_owned(),
                },
            ],
            ..Default::default()
        },
    }])
    .expect("playlist source should save");
    api.create_saved_search_rule(super::SavedSearchRuleInputView {
        name: "公开搜索".to_owned(),
        enabled: true,
        keywords: vec!["fixture".to_owned()],
        top_n: 20,
        page_start: 1,
        page_end: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    })
    .expect("saved search should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("preview should evaluate both new source kinds");
    assert!(preview.candidates.is_empty());
    assert_eq!(preview.skipped.len(), 2);
    let playlist = preview
        .skipped
        .iter()
        .find(|item| item.candidate.source == AutomaticSourceKind::Playlist)
        .expect("playlist candidate");
    assert_eq!(
        playlist.candidate.status,
        AutomaticCandidateStatus::Excluded
    );
    assert_eq!(playlist.candidate.excluded_files[0].path, "disc/track.mp3");
    assert_eq!(
        playlist.candidate.excluded_files[0].matched_rules.len(),
        2,
        "source and global rules combine without changing global rules"
    );
    let search = preview
        .skipped
        .iter()
        .find(|item| item.candidate.source == AutomaticSourceKind::SavedSearch)
        .expect("saved search candidate");
    assert_eq!(search.candidate.status, AutomaticCandidateStatus::Excluded);
    assert_eq!(search.candidate.excluded_files[0].path, "cover.txt");
    assert_eq!(
        search.candidate.excluded_files[0].matched_rules[0].value, "txt",
        "global exclusions apply to public saved searches"
    );
    assert_eq!(api.exclusion_rules().expect("global rules remain").len(), 1);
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
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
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
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");

    let mut popular = popular_config();
    popular.top_n = 20;
    popular.page_start = 1;
    popular.page_end = 1;
    popular.filters.subtitle_only = false;
    popular.filters.age_categories.clear();
    popular.filters.release_from = None;
    popular.filters.release_to = None;
    popular.filters.circles.clear();
    popular.filters.voice_actors.clear();
    popular.filters.tags.clear();
    popular.filters.min_rating = None;
    popular.filters.min_sales = None;
    api.save_automatic_source(popular)
        .expect("popular config should save");
    let mut recommended = popular_config();
    recommended.kind = AutomaticSourceKind::Recommended;
    recommended.top_n = 20;
    recommended.page_start = 1;
    recommended.page_end = 1;
    recommended.filters.subtitle_only = false;
    recommended.filters.age_categories.clear();
    recommended.filters.release_from = None;
    recommended.filters.release_to = None;
    recommended.filters.circles.clear();
    recommended.filters.voice_actors.clear();
    recommended.filters.tags.clear();
    recommended.filters.min_rating = None;
    recommended.filters.min_sales = None;
    api.save_automatic_source(recommended)
        .expect("recommended config should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("credential cleanup failure must stay source-local");
    assert!(preview.candidates.is_empty());
    assert_eq!(preview.skipped.len(), 1);
    assert_eq!(preview.skipped[0].candidate.work_id, "RJ01700001");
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

fn saved_search_rule_input() -> super::SavedSearchRuleInputView {
    super::SavedSearchRuleInputView {
        name: "社团新作".to_owned(),
        enabled: true,
        keywords: vec!["耳舐め".to_owned()],
        top_n: 25,
        page_start: 1,
        page_end: 3,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: true,
            age_categories: vec!["adult".to_owned()],
            release_from: Some("2026-01-01".to_owned()),
            release_to: Some("2026-12-31".to_owned()),
            circles: vec!["HONEY NOIR".to_owned()],
            voice_actors: vec!["Fixture VA".to_owned()],
            tags: vec!["耳舐め".to_owned()],
            min_rating: Some(4.5),
            min_sales: Some(1000),
            exclusion_rules: vec![super::ExclusionRuleInput {
                kind: super::ExclusionRuleKind::FileExtension,
                value: ".VTT".to_owned(),
            }],
        },
    }
}

#[test]
fn playlist_selection_and_saved_search_rules_persist_and_support_crud() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let marked = super::PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000001".to_owned(),
        name_snapshot: "__SYS_PLAYLIST_MARKED".to_owned(),
        max_pages: 2,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: true,
            exclusion_rules: vec![super::ExclusionRuleInput {
                kind: super::ExclusionRuleKind::FolderPrefix,
                value: "特典".to_owned(),
            }],
            ..Default::default()
        },
    };
    let liked = super::PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000003".to_owned(),
        name_snapshot: "__SYS_PLAYLIST_LIKED".to_owned(),
        max_pages: 5,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    };
    let saved_playlists = api
        .save_playlist_sources(vec![marked.clone(), liked.clone()])
        .expect("playlist selection should save");
    assert_eq!(saved_playlists, vec![marked.clone(), liked.clone()]);

    let rules = api
        .create_saved_search_rule(saved_search_rule_input())
        .expect("saved search rule should be created");
    assert_eq!(rules.len(), 1);
    let rule = rules[0].clone();
    assert!(rule.id > 0);
    assert_eq!(rule.name, "社团新作");
    assert_eq!(
        rule.filters.exclusion_rules[0].value, "vtt",
        "source-level exclusions should use the shared normalizer"
    );

    let mut updated = saved_search_rule_input();
    updated.name = "社团新作（已编辑）".to_owned();
    updated.top_n = 12;
    updated.page_start = 2;
    updated.page_end = 4;
    let rules = api
        .update_saved_search_rule(rule.id, updated.clone())
        .expect("saved search rule should be updated");
    assert_eq!(rules[0].name, updated.name);
    assert_eq!(rules[0].top_n, 12);

    let rules = api
        .set_saved_search_rule_enabled(rule.id, false)
        .expect("saved search rule should toggle");
    assert!(!rules[0].enabled);

    let restarted = initialize_test_api(program_dir.path()).expect("application should restart");
    let snapshot = restarted.snapshot();
    assert_eq!(snapshot.playlist_sources, vec![marked, liked]);
    assert_eq!(snapshot.saved_search_rules.len(), 1);
    assert_eq!(snapshot.saved_search_rules[0].name, updated.name);
    assert!(!snapshot.saved_search_rules[0].enabled);

    let rules = restarted
        .delete_saved_search_rule(rule.id)
        .expect("saved search rule should be deleted");
    assert!(rules.is_empty());
    let restarted_again =
        initialize_test_api(program_dir.path()).expect("application should restart after delete");
    assert!(restarted_again.snapshot().saved_search_rules.is_empty());
}

#[test]
fn stored_source_configs_from_the_previous_schema_migrate_on_load() {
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
    let database_path = api.snapshot().database_path;
    drop(api);

    let connection = rusqlite::Connection::open(database_path).expect("open fixture database");
    connection
        .execute_batch(
            "DROP TABLE automatic_sources;
             CREATE TABLE automatic_sources (
                 source_kind TEXT PRIMARY KEY NOT NULL
                     CHECK (source_kind IN ('popular', 'recommended')),
                 config_json TEXT NOT NULL
             );",
        )
        .expect("recreate legacy automatic_sources schema");
    let old_automatic = serde_json::json!({
        "kind": "Popular",
        "enabled": true,
        "top_n": 73,
        "page_start": 2,
        "page_end": 4,
        "subtitle_only": false,
        "age_categories": ["r15"],
        "release_from": "2025-01-02",
        "release_to": null,
        "circles": ["Old circle"],
        "voice_actors": [],
        "tags": ["old-tag"],
        "min_rating": 4.5,
        "min_sales": 99,
        "exclusion_rules": [{"kind": "FileExtension", "value": "wav"}]
    });
    connection
        .execute(
            "INSERT INTO automatic_sources (source_kind, config_json) VALUES ('popular', ?1)
             ON CONFLICT(source_kind) DO UPDATE SET config_json = excluded.config_json",
            [old_automatic.to_string()],
        )
        .expect("insert legacy Automatic Source");
    let old_saved_search = serde_json::json!({
        "name": "Old nested search",
        "enabled": true,
        "keywords": ["legacy"],
        "top_n": 41,
        "page_start": 3,
        "page_end": 5,
        "filters": {
            "subtitle_only": false,
            "age_categories": ["adult"],
            "release_from": null,
            "release_to": "2026-01-01",
            "circles": ["Nested circle"],
            "voice_actors": ["Nested VA"],
            "tags": ["nested-tag"],
            "min_rating": 3.5,
            "min_sales": 12,
            "exclusion_rules": [{"kind": "FolderPrefix", "value": "bonus"}]
        }
    });
    connection
        .execute(
            "INSERT INTO saved_search_rules (config_json) VALUES (?1)",
            [old_saved_search.to_string()],
        )
        .expect("insert legacy Saved Search Rule");
    drop(connection);

    let restarted = ApplicationApi::initialize_with_dependencies_services(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        Arc::new(StaticCatalog),
        Arc::new(StaticAutomaticSourceService),
    )
    .expect("legacy source rows must not make startup fail");
    let snapshot = restarted.snapshot();
    let popular = snapshot
        .automatic_sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Popular)
        .expect("migrated popular source");
    assert!(popular.enabled);
    assert_eq!(popular.top_n, 73);
    assert!(!popular.filters.subtitle_only);
    assert_eq!(popular.filters.circles, vec!["Old circle"]);
    assert_eq!(popular.filters.min_sales, Some(99));
    assert_eq!(popular.filters.exclusion_rules[0].value, "wav");

    let saved_search = snapshot
        .saved_search_rules
        .first()
        .expect("migrated Saved Search Rule");
    assert_eq!(saved_search.name, "Old nested search");
    assert_eq!(saved_search.top_n, 41);
    assert!(!saved_search.filters.subtitle_only);
    assert_eq!(saved_search.filters.circles, vec!["Nested circle"]);
    assert_eq!(saved_search.filters.exclusion_rules[0].value, "bonus");
}

#[tokio::test]
async fn playlist_403_is_source_local_and_does_not_claim_the_jwt_expired() {
    let server = MockServer::start_async().await;
    server
        .mock_async(|when, then| {
            when.method(GET)
                .path("/api/playlist/get-playlist-works")
                .query_param("id", "00000000-0000-0000-0000-000000000030")
                .header("authorization", "Bearer jwt-session-secret");
            then.status(403)
                .json_body(serde_json::json!({ "error": "permission denied" }));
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
    api.save_playlist_sources(vec![super::PlaylistSourceConfigView {
        playlist_id: "00000000-0000-0000-0000-000000000030".to_owned(),
        name_snapshot: "restricted playlist".to_owned(),
        max_pages: 1,
        filters: super::AutomaticSourceFilterView {
            subtitle_only: false,
            ..Default::default()
        },
    }])
    .expect("playlist selection should save");

    let preview = api
        .preview_automatic_sources()
        .await
        .expect("403 should remain source-local");
    let playlist = preview
        .sources
        .iter()
        .find(|source| source.kind == AutomaticSourceKind::Playlist)
        .expect("playlist result");
    assert_eq!(playlist.state, AutomaticSourcePreviewState::LoginRequired);
    assert_eq!(preview.account.status, AccountStatus::Authenticated);
    assert!(
        vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .is_some(),
        "403 must not clear a still-valid JWT"
    );
}

#[tokio::test]
async fn application_playlist_listing_requires_the_account_session_and_expires_a_401() {
    let server = MockServer::start_async().await;
    let list = server
        .mock_async(|when, then| {
            when.method(GET)
                .path("/api/playlist/get-playlists")
                .header("authorization", "Bearer jwt-session-secret")
                .query_param("filterBy", "all");
            then.status(401)
                .json_body(serde_json::json!({ "error": "jwt malformed" }));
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

    let error = api
        .list_playlists()
        .await
        .expect_err("expired session must not be shown as an empty playlist list");
    assert_eq!(error.code, "login_required");
    list.assert_async().await;
    assert_eq!(api.snapshot().account.status, AccountStatus::LoginExpired);
    assert!(
        vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .is_none()
    );
}

#[test]
fn ticket_10_configuration_rejects_system_name_ids_empty_queries_and_operator_injection() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");

    let system_name_as_id = super::PlaylistSourceConfigView {
        playlist_id: "__SYS_PLAYLIST_MARKED".to_owned(),
        name_snapshot: "__SYS_PLAYLIST_MARKED".to_owned(),
        max_pages: 1,
        filters: super::AutomaticSourceFilterView::default(),
    };
    assert_eq!(
        api.save_playlist_sources(vec![system_name_as_id])
            .expect_err("system names must never be used as playlist IDs")
            .code,
        "invalid_playlist_source"
    );

    let mut empty = saved_search_rule_input();
    empty.keywords.clear();
    empty.filters.circles.clear();
    empty.filters.voice_actors.clear();
    empty.filters.tags.clear();
    assert_eq!(
        api.create_saved_search_rule(empty)
            .expect_err("an empty saved search would scan the whole catalog")
            .code,
        "invalid_saved_search_rule"
    );

    let mut injected = saved_search_rule_input();
    injected.keywords = vec!["$tag:unexpected$".to_owned()];
    injected.filters.circles.clear();
    injected.filters.voice_actors.clear();
    injected.filters.tags.clear();
    assert_eq!(
        api.create_saved_search_rule(injected)
            .expect_err("unverified operator injection must be rejected")
            .code,
        "invalid_saved_search_rule"
    );
}
