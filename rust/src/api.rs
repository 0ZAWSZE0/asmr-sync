use std::sync::Arc;

use flutter_rust_bridge::frb;
use serde::{Deserialize, Serialize};

use crate::application::{ApplicationCore, PlatformVolumeResolver};
use crate::asmr_one::{AsmrOneApi, DEFAULT_ASMR_ONE_API_BASE_URL, HttpAsmrOneApi};
use crate::credential_vault::{CredentialVault, PlatformCredentialVault};
use crate::frb_generated::StreamSink;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AppError {
    pub code: String,
    pub message: String,
}

impl AppError {
    pub(crate) fn new(code: &str, message: impl Into<String>) -> Self {
        Self {
            code: code.to_owned(),
            message: message.into(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AccountStatus {
    LoggedOut,
    Authenticated,
    LoginExpired,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AccountView {
    pub status: AccountStatus,
    pub user_name: Option<String>,
}

impl AccountView {
    pub(crate) fn logged_out() -> Self {
        Self {
            status: AccountStatus::LoggedOut,
            user_name: None,
        }
    }

    pub(crate) fn authenticated(user_name: String) -> Self {
        Self {
            status: AccountStatus::Authenticated,
            user_name: Some(user_name),
        }
    }

    pub(crate) fn login_expired() -> Self {
        Self {
            status: AccountStatus::LoginExpired,
            user_name: None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadSelectionPlan {
    pub selected_paths: Vec<String>,
    pub selected_count: i32,
    pub selected_size_bytes: i64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ExclusionRuleKind {
    FileExtension,
    FolderPrefix,
    PathContains,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExclusionRuleInput {
    pub kind: ExclusionRuleKind,
    pub value: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ExclusionRuleView {
    pub id: i64,
    pub kind: ExclusionRuleKind,
    pub value: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExclusionRuleMatch {
    pub kind: ExclusionRuleKind,
    pub value: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ExcludedFileView {
    pub path: String,
    pub matched_rules: Vec<ExclusionRuleMatch>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AutomaticSourceKind {
    Popular,
    Recommended,
    AllWorks,
    Playlist,
    SavedSearch,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct AutomaticSourceFilterView {
    pub subtitle_only: bool,
    pub age_categories: Vec<String>,
    pub release_from: Option<String>,
    pub release_to: Option<String>,
    pub circles: Vec<String>,
    pub voice_actors: Vec<String>,
    pub tags: Vec<String>,
    pub min_rating: Option<f64>,
    pub min_sales: Option<i64>,
    pub exclusion_rules: Vec<ExclusionRuleInput>,
}

impl Default for AutomaticSourceFilterView {
    fn default() -> Self {
        Self {
            subtitle_only: true,
            age_categories: Vec::new(),
            release_from: None,
            release_to: None,
            circles: Vec::new(),
            voice_actors: Vec::new(),
            tags: Vec::new(),
            min_rating: None,
            min_sales: None,
            exclusion_rules: Vec::new(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct SavedSearchRuleInputView {
    pub name: String,
    pub enabled: bool,
    pub keywords: Vec<String>,
    pub top_n: i32,
    pub page_start: i32,
    pub page_end: i32,
    #[serde(flatten)]
    pub filters: AutomaticSourceFilterView,
}

#[derive(Deserialize)]
struct SavedSearchRuleInputRepr {
    name: String,
    enabled: bool,
    keywords: Vec<String>,
    top_n: i32,
    page_start: i32,
    page_end: i32,
    #[serde(default)]
    filters: Option<AutomaticSourceFilterView>,
    #[serde(flatten)]
    flat_filters: AutomaticSourceFilterView,
}

impl<'de> Deserialize<'de> for SavedSearchRuleInputView {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        let repr = SavedSearchRuleInputRepr::deserialize(deserializer)?;
        Ok(Self {
            name: repr.name,
            enabled: repr.enabled,
            keywords: repr.keywords,
            top_n: repr.top_n,
            page_start: repr.page_start,
            page_end: repr.page_end,
            filters: repr.filters.unwrap_or(repr.flat_filters),
        })
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SavedSearchRuleView {
    pub id: i64,
    pub name: String,
    pub enabled: bool,
    pub keywords: Vec<String>,
    pub top_n: i32,
    pub page_start: i32,
    pub page_end: i32,
    pub filters: AutomaticSourceFilterView,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PlaylistOptionView {
    pub playlist_id: String,
    pub name: String,
    pub is_system: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PlaylistSourceConfigView {
    pub playlist_id: String,
    pub name_snapshot: String,
    pub max_pages: i32,
    pub filters: AutomaticSourceFilterView,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct AutomaticSourceConfigView {
    pub kind: AutomaticSourceKind,
    pub enabled: bool,
    pub top_n: i32,
    pub page_start: i32,
    pub page_end: i32,
    pub filters: AutomaticSourceFilterView,
}

#[derive(Deserialize)]
struct AutomaticSourceConfigRepr {
    kind: AutomaticSourceKind,
    enabled: bool,
    top_n: i32,
    page_start: i32,
    page_end: i32,
    #[serde(default)]
    filters: Option<AutomaticSourceFilterView>,
    #[serde(flatten)]
    flat_filters: AutomaticSourceFilterView,
}

impl<'de> Deserialize<'de> for AutomaticSourceConfigView {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        let repr = AutomaticSourceConfigRepr::deserialize(deserializer)?;
        Ok(Self {
            kind: repr.kind,
            enabled: repr.enabled,
            top_n: repr.top_n,
            page_start: repr.page_start,
            page_end: repr.page_end,
            filters: repr.filters.unwrap_or(repr.flat_filters),
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CandidateFilterKind {
    Subtitle,
    Age,
    ReleaseDate,
    Circle,
    VoiceActor,
    Tag,
    Rating,
    Sales,
    NoAudioFormat,
    ExclusionEvaluationUnavailable,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CandidateFilterReasonView {
    pub kind: CandidateFilterKind,
    pub message: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AutomaticSourcePreviewState {
    Disabled,
    Ready,
    LoginRequired,
    Unavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum AutomaticCandidateStatus {
    Included,
    Filtered,
    Excluded,
    EvaluationUnavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CandidateSizeBasis {
    RemoteFileTreeTotal,
    PlannedSelection,
    Unavailable,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CandidateExcludedFileView {
    pub path: String,
    pub matched_rules: Vec<ExclusionRuleMatch>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct AutomaticCandidateView {
    pub source: AutomaticSourceKind,
    pub source_key: String,
    pub source_label: String,
    pub source_rank: i32,
    pub work_id: String,
    pub title: String,
    pub circle: String,
    pub cover_url: String,
    pub has_subtitle: bool,
    pub release_date: Option<String>,
    pub create_date: Option<String>,
    pub age_category: Option<String>,
    pub duration_seconds: Option<i64>,
    pub price: Option<i64>,
    pub download_count: Option<i64>,
    pub rating: Option<f64>,
    pub review_count: Option<i64>,
    pub tags: Vec<String>,
    pub voice_actors: Vec<String>,
    pub status: AutomaticCandidateStatus,
    pub filter_reasons: Vec<CandidateFilterReasonView>,
    pub excluded_files: Vec<CandidateExcludedFileView>,
    pub estimated_size_bytes: Option<i64>,
    pub size_basis: CandidateSizeBasis,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AutomaticSourceResultView {
    pub kind: AutomaticSourceKind,
    pub source_key: String,
    pub source_label: String,
    pub state: AutomaticSourcePreviewState,
    pub error_code: Option<String>,
    pub message: Option<String>,
    pub candidate_count: i32,
}

#[derive(Clone, Debug, PartialEq)]
pub struct AutomaticSourcePreviewView {
    pub candidates: Vec<AutomaticCandidateView>,
    pub skipped: Vec<AutomaticCandidateSkipView>,
    pub sources: Vec<AutomaticSourceResultView>,
    pub account: AccountView,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum AutomaticCandidateQueueStatus {
    Pending,
    Active,
    Finalizing,
    Completed,
    Failed,
    Skipped,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AutomaticCandidateSkipKind {
    Filtered,
    Excluded,
    NoAudioFormat,
    Duplicate,
    AlreadyDownloaded,
    LibraryUnavailable,
    PlanningUnavailable,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct AutomaticCandidateQueueItemView {
    pub queue_id: i64,
    pub candidate: AutomaticCandidateView,
    pub status: AutomaticCandidateQueueStatus,
    pub reason: Option<String>,
    pub planned_selection: DownloadSelectionPlan,
    #[serde(default)]
    pub task_id: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct AutomaticCandidateExecutionView {
    pub candidate: AutomaticCandidateQueueItemView,
    pub task: Option<DownloadTaskView>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct AutomaticCandidateSkipView {
    pub candidate: AutomaticCandidateView,
    pub kind: AutomaticCandidateSkipKind,
    pub reason: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct AutomaticCandidateRefreshView {
    pub pending: Vec<AutomaticCandidateQueueItemView>,
    pub skipped: Vec<AutomaticCandidateSkipView>,
    pub sources: Vec<AutomaticSourceResultView>,
    pub account: AccountView,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ManualSelectionPlanView {
    pub selected_paths: Vec<String>,
    pub selected_count: i32,
    pub selected_size_bytes: i64,
    pub excluded_files: Vec<ExcludedFileView>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DownloadSettingsView {
    pub max_concurrent_works: i32,
    pub files_per_work: i32,
    pub timeout_seconds: i32,
    pub speed_limit_bytes_per_second: i32,
    pub max_retries: i32,
}

impl Default for DownloadSettingsView {
    fn default() -> Self {
        Self {
            max_concurrent_works: 1,
            files_per_work: 2,
            timeout_seconds: 300,
            speed_limit_bytes_per_second: 0,
            max_retries: 3,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LogLevelView {
    Debug,
    Info,
    Warning,
    Error,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LogQueryView {
    pub minimum_level: Option<LogLevelView>,
    pub event_code: Option<String>,
    pub keyword: Option<String>,
    pub cursor: Option<i64>,
    pub limit: i32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LogEntryView {
    pub id: i64,
    pub occurred_at_epoch_seconds: i64,
    pub level: LogLevelView,
    pub event_code: String,
    pub message: String,
    pub task_id: Option<String>,
    pub work_id: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LogPageView {
    pub entries: Vec<LogEntryView>,
    pub next_cursor: Option<i64>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ShutdownReportView {
    pub scheduler_stopped: bool,
    pub active_downloads_paused: i32,
    pub active_downloads_finished: bool,
    pub staging_preserved: bool,
    pub idempotent_replay: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AutomaticScheduleConfigView {
    pub enabled: bool,
    pub time_of_day: String,
    pub timezone: String,
    pub max_new_works_per_day: i32,
    pub max_download_bytes_per_day: i64,
}

impl Default for AutomaticScheduleConfigView {
    fn default() -> Self {
        Self {
            enabled: true,
            time_of_day: "03:00".to_owned(),
            timezone: "Asia/Shanghai".to_owned(),
            max_new_works_per_day: 5,
            max_download_bytes_per_day: 20 * 1024 * 1024 * 1024,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum AutomaticSyncTrigger {
    Scheduled,
    SyncNow,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum AutomaticSyncRunStatus {
    Completed,
    BudgetExhausted,
    Paused,
    Failed,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AutomaticSyncRunSummaryView {
    pub trigger: AutomaticSyncTrigger,
    pub status: AutomaticSyncRunStatus,
    pub started_at_epoch_seconds: i64,
    pub finished_at_epoch_seconds: i64,
    pub resumed_tasks: i32,
    pub started_new_works: i32,
    pub skipped_candidates: i32,
    pub message: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AutomaticBudgetUsageView {
    pub day: String,
    pub new_works_started: i32,
    pub downloaded_bytes: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AutomaticScheduleStatusView {
    pub config: AutomaticScheduleConfigView,
    pub next_run_at_epoch_seconds: Option<i64>,
    pub last_run: Option<AutomaticSyncRunSummaryView>,
    pub usage: AutomaticBudgetUsageView,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SettingsView {
    pub library_root: Option<String>,
    pub finalize_directory: Option<String>,
    pub download: DownloadSettingsView,
    pub auto_start_enabled: bool,
    pub notifications_enabled: bool,
    pub log_retention_days: i32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WorkSummary {
    pub work_id: String,
    pub title: String,
    pub circle: String,
    pub cover_url: String,
    pub has_subtitle: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RemoteFileEntry {
    pub path: String,
    pub name: String,
    pub depth: i32,
    pub is_directory: bool,
    pub size_bytes: i64,
    pub download_url: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WorkDetail {
    pub work_id: String,
    pub title: String,
    pub circle: String,
    pub cover_url: String,
    pub has_subtitle: bool,
    pub file_count: i32,
    pub total_size_bytes: i64,
    pub tree: Vec<RemoteFileEntry>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum DownloadTaskState {
    Queued,
    Preparing,
    Downloading,
    Paused,
    Finalizing,
    Completed,
    Failed,
    Cancelling,
    Cancelled,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadTaskView {
    pub task_id: String,
    pub work_id: String,
    #[serde(default)]
    pub overlay_download: bool,
    pub state: DownloadTaskState,
    pub current_file_path: Option<String>,
    pub completed_files: i32,
    pub total_files: i32,
    pub transferred_bytes: i64,
    pub total_bytes: i64,
    pub current_file_bytes: i64,
    pub current_file_size_bytes: i64,
    pub active_files: i32,
    pub retry_attempt: i32,
    pub max_retries: i32,
    pub staging_path: Option<String>,
    pub error_code: Option<String>,
    pub error_message: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LibraryStorageInfoView {
    pub exists: bool,
    pub available_bytes: Option<i64>,
    pub downloaded_work_count: i32,
}

#[derive(Clone, Debug, PartialEq)]
pub struct AppSnapshot {
    pub data_directory: String,
    pub temp_directory: String,
    pub database_path: String,
    pub logs_directory: String,
    pub log_database_path: String,
    pub settings: SettingsView,
    pub account: AccountView,
    pub automatic_sources: Vec<AutomaticSourceConfigView>,
    pub playlist_sources: Vec<PlaylistSourceConfigView>,
    pub saved_search_rules: Vec<SavedSearchRuleView>,
}

#[frb(opaque)]
pub struct ApplicationApi {
    inner: Arc<ApplicationCore>,
}

impl ApplicationApi {
    pub fn initialize(program_directory: String) -> Result<Self, AppError> {
        Self::initialize_with_dependencies(
            program_directory,
            Arc::new(PlatformVolumeResolver),
            Arc::new(HttpAsmrOneApi::new(DEFAULT_ASMR_ONE_API_BASE_URL)),
            Arc::new(PlatformCredentialVault),
        )
    }

    fn initialize_with_dependencies(
        program_directory: String,
        volume_resolver: Arc<dyn crate::application::VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
    ) -> Result<Self, AppError> {
        let inner = Arc::new(ApplicationCore::initialize(
            program_directory,
            volume_resolver,
            asmr_one_api,
            credential_vault,
        )?);
        inner.start_background_scheduler();
        Ok(Self { inner })
    }

    #[cfg(test)]
    fn initialize_with_dependencies_and_catalog(
        program_directory: String,
        volume_resolver: Arc<dyn crate::application::VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
        catalog: Arc<dyn crate::catalog::CatalogService>,
    ) -> Result<Self, AppError> {
        Ok(Self {
            inner: Arc::new(ApplicationCore::initialize_with_catalog(
                program_directory,
                volume_resolver,
                asmr_one_api,
                credential_vault,
                catalog,
            )?),
        })
    }

    #[cfg(test)]
    fn initialize_with_dependencies_services(
        program_directory: String,
        volume_resolver: Arc<dyn crate::application::VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
        catalog: Arc<dyn crate::catalog::CatalogService>,
        automatic_source_service: Arc<dyn crate::automatic_source::AutomaticSourceService>,
    ) -> Result<Self, AppError> {
        Ok(Self {
            inner: Arc::new(ApplicationCore::initialize_with_services(
                program_directory,
                volume_resolver,
                asmr_one_api,
                credential_vault,
                catalog,
                automatic_source_service,
            )?),
        })
    }

    #[cfg(test)]
    #[allow(clippy::too_many_arguments)]
    fn initialize_with_dependencies_services_and_clock(
        program_directory: String,
        volume_resolver: Arc<dyn crate::application::VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
        catalog: Arc<dyn crate::catalog::CatalogService>,
        automatic_source_service: Arc<dyn crate::automatic_source::AutomaticSourceService>,
        clock: Arc<dyn crate::schedule::Clock>,
        start_background_scheduler: bool,
    ) -> Result<Self, AppError> {
        let inner = Arc::new(ApplicationCore::initialize_with_services_and_clock(
            program_directory,
            volume_resolver,
            asmr_one_api,
            credential_vault,
            catalog,
            automatic_source_service,
            clock,
        )?);
        if start_background_scheduler {
            inner.start_background_scheduler();
        }
        Ok(Self { inner })
    }

    pub fn snapshot(&self) -> AppSnapshot {
        self.inner.snapshot()
    }

    pub fn automatic_schedule_status(&self) -> Result<AutomaticScheduleStatusView, AppError> {
        self.inner.automatic_schedule_status()
    }

    pub fn save_automatic_schedule(
        &self,
        config: AutomaticScheduleConfigView,
    ) -> Result<AutomaticScheduleStatusView, AppError> {
        self.inner.save_automatic_schedule(config)
    }

    pub async fn sync_now(&self) -> Result<AutomaticScheduleStatusView, AppError> {
        self.inner.sync_now().await
    }

    #[cfg(test)]
    async fn run_scheduled_sync_if_due(&self) -> Result<bool, AppError> {
        self.inner.run_scheduled_sync_if_due().await
    }

    pub fn save_automatic_source(
        &self,
        config: AutomaticSourceConfigView,
    ) -> Result<Vec<AutomaticSourceConfigView>, AppError> {
        self.inner.save_automatic_source(config)
    }

    pub async fn list_playlists(&self) -> Result<Vec<PlaylistOptionView>, AppError> {
        self.inner.list_playlists().await
    }

    pub async fn preview_automatic_sources(&self) -> Result<AutomaticSourcePreviewView, AppError> {
        self.inner.preview_automatic_sources().await
    }

    pub async fn refresh_automatic_candidates(
        &self,
    ) -> Result<AutomaticCandidateRefreshView, AppError> {
        self.inner.refresh_automatic_candidates().await
    }

    pub fn automatic_candidate_queue(
        &self,
    ) -> Result<Vec<AutomaticCandidateQueueItemView>, AppError> {
        self.inner.automatic_candidate_queue()
    }

    pub fn delete_pending_candidate(
        &self,
        queue_id: i64,
    ) -> Result<Vec<AutomaticCandidateQueueItemView>, AppError> {
        self.inner.delete_pending_candidate(queue_id)
    }

    pub async fn start_automatic_candidate(
        &self,
        queue_id: i64,
    ) -> Result<AutomaticCandidateExecutionView, AppError> {
        self.inner.start_automatic_candidate(queue_id).await
    }

    pub fn save_playlist_sources(
        &self,
        sources: Vec<PlaylistSourceConfigView>,
    ) -> Result<Vec<PlaylistSourceConfigView>, AppError> {
        self.inner.save_playlist_sources(sources)
    }

    pub fn create_saved_search_rule(
        &self,
        input: SavedSearchRuleInputView,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        self.inner.create_saved_search_rule(input)
    }

    pub fn update_saved_search_rule(
        &self,
        id: i64,
        input: SavedSearchRuleInputView,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        self.inner.update_saved_search_rule(id, input)
    }

    pub fn set_saved_search_rule_enabled(
        &self,
        id: i64,
        enabled: bool,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        self.inner.set_saved_search_rule_enabled(id, enabled)
    }

    pub fn delete_saved_search_rule(&self, id: i64) -> Result<Vec<SavedSearchRuleView>, AppError> {
        self.inner.delete_saved_search_rule(id)
    }

    pub fn login(&self, name: String, password: String) -> Result<AccountView, AppError> {
        self.inner.login(name, password)
    }

    pub fn logout(&self) -> Result<AccountView, AppError> {
        self.inner.logout()
    }

    pub fn save_settings(
        &self,
        library_root: String,
        finalize_directory: String,
    ) -> Result<AppSnapshot, AppError> {
        self.inner.save_settings(library_root, finalize_directory)
    }

    pub fn save_download_settings(
        &self,
        settings: DownloadSettingsView,
    ) -> Result<AppSnapshot, AppError> {
        self.inner.save_download_settings(settings)
    }

    pub async fn resolve_work(&self, input: String) -> Result<WorkDetail, AppError> {
        self.inner.resolve_work(input).await
    }

    pub async fn search_works(&self, query: String) -> Result<Vec<WorkSummary>, AppError> {
        self.inner.search_works(query).await
    }

    pub async fn search_works_page(
        &self,
        query: String,
        page: i32,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.inner.search_works_page(query, page).await
    }

    pub fn library_storage_info(&self, path: String) -> LibraryStorageInfoView {
        self.inner.library_storage_info(&path)
    }

    pub async fn browse_all_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.inner.browse_all_works(page, subtitle_only).await
    }

    pub async fn browse_popular_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.inner.browse_popular_works(page, subtitle_only).await
    }

    pub async fn browse_recommended_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.inner
            .browse_recommended_works(page, subtitle_only)
            .await
    }

    #[flutter_rust_bridge::frb(stream_dart_await)]
    pub async fn subscribe_download_tasks(
        &self,
        sink: StreamSink<DownloadTaskView>,
    ) -> Result<(), AppError> {
        self.inner.subscribe_download_tasks(sink)
    }

    pub fn plan_manual_download(
        &self,
        work: WorkDetail,
        selected_paths: Vec<String>,
    ) -> Result<DownloadSelectionPlan, AppError> {
        crate::download::plan_download_selection(&work, &selected_paths)
    }

    pub fn plan_audio_priority_download(
        &self,
        work: WorkDetail,
    ) -> Result<DownloadSelectionPlan, AppError> {
        self.inner.plan_audio_priority_download(work, Vec::new())
    }

    pub fn plan_audio_priority_download_with_supplemental_rules(
        &self,
        work: WorkDetail,
        supplemental_rules: Vec<ExclusionRuleInput>,
    ) -> Result<DownloadSelectionPlan, AppError> {
        self.inner
            .plan_audio_priority_download(work, supplemental_rules)
    }

    pub fn exclusion_rules(&self) -> Result<Vec<ExclusionRuleView>, AppError> {
        self.inner.exclusion_rules()
    }

    pub fn add_exclusion_rule(
        &self,
        rule: ExclusionRuleInput,
    ) -> Result<Vec<ExclusionRuleView>, AppError> {
        self.inner.add_exclusion_rule(rule)
    }

    pub fn update_exclusion_rule(
        &self,
        id: i64,
        rule: ExclusionRuleInput,
    ) -> Result<Vec<ExclusionRuleView>, AppError> {
        self.inner.update_exclusion_rule(id, rule)
    }

    pub fn delete_exclusion_rule(&self, id: i64) -> Result<Vec<ExclusionRuleView>, AppError> {
        self.inner.delete_exclusion_rule(id)
    }

    pub fn plan_manual_download_defaults(
        &self,
        work: WorkDetail,
        supplemental_rules: Vec<ExclusionRuleInput>,
    ) -> Result<ManualSelectionPlanView, AppError> {
        self.inner
            .plan_manual_download_defaults(work, supplemental_rules)
    }

    pub fn start_selected_manual_download(
        &self,
        work: WorkDetail,
        selected_paths: Vec<String>,
    ) -> Result<DownloadTaskView, AppError> {
        self.inner
            .start_selected_manual_download(work, selected_paths)
    }

    pub fn start_manual_download(&self, work: WorkDetail) -> Result<DownloadTaskView, AppError> {
        self.inner.start_manual_download(work)
    }

    pub fn download_task(&self, task_id: String) -> Result<Option<DownloadTaskView>, AppError> {
        Ok(self.inner.download_task(&task_id))
    }

    pub fn clear_queues(&self) -> Result<(), AppError> {
        self.inner.clear_queues()
    }

    pub fn clear_completed_downloads(&self) -> Result<i32, AppError> {
        self.inner.clear_completed_downloads()
    }

    pub fn download_tasks(&self) -> Vec<DownloadTaskView> {
        self.inner.download_tasks()
    }

    pub fn pause_download(&self, task_id: String) -> Result<DownloadTaskView, AppError> {
        self.inner.pause_download(&task_id)
    }

    pub fn resume_download(&self, task_id: String) -> Result<DownloadTaskView, AppError> {
        self.inner.resume_download(&task_id)
    }

    pub fn restart_download(&self, task_id: String) -> Result<DownloadTaskView, AppError> {
        self.inner.restart_download(&task_id)
    }

    pub fn cancel_download(&self, task_id: String) -> Result<DownloadTaskView, AppError> {
        self.inner.cancel_download(&task_id)
    }

    pub fn cleanup_download_staging(&self, task_id: String) -> Result<DownloadTaskView, AppError> {
        self.inner.cleanup_download_staging(&task_id)
    }

    pub fn save_desktop_preferences(
        &self,
        auto_start_enabled: bool,
        notifications_enabled: bool,
        log_retention_days: i32,
    ) -> Result<AppSnapshot, AppError> {
        self.inner.save_desktop_preferences(
            auto_start_enabled,
            notifications_enabled,
            log_retention_days,
        )
    }

    pub fn apply_log_retention(&self, days: i32) -> Result<AppSnapshot, AppError> {
        self.inner.apply_log_retention(days)
    }

    pub fn append_log(
        &self,
        level: LogLevelView,
        event_code: String,
        message: String,
        task_id: Option<String>,
        work_id: Option<String>,
    ) -> Result<i64, AppError> {
        self.inner
            .append_log(level, event_code, message, task_id, work_id)
    }

    pub fn query_logs(&self, query: LogQueryView) -> Result<LogPageView, AppError> {
        self.inner.query_logs(query)
    }

    pub fn flush_logs(&self) -> Result<(), AppError> {
        self.inner.flush_logs()
    }

    pub fn notification_delivery_contains(&self, dedupe_key: String) -> bool {
        self.inner.notification_delivery_contains(&dedupe_key)
    }

    pub fn mark_notification_delivered(
        &self,
        dedupe_key: String,
        at_epoch_seconds: i64,
    ) -> Result<(), AppError> {
        self.inner
            .mark_notification_delivered(&dedupe_key, at_epoch_seconds)
    }

    pub fn mark_notification_suppressed(
        &self,
        dedupe_key: String,
        at_epoch_seconds: i64,
    ) -> Result<(), AppError> {
        self.inner
            .mark_notification_suppressed(&dedupe_key, at_epoch_seconds)
    }

    pub fn shutdown(&self) -> Result<ShutdownReportView, AppError> {
        self.inner.shutdown()
    }
}

#[cfg(test)]
mod application_api_tests;

#[cfg(test)]
mod download_api_tests;

#[cfg(test)]
mod catalog_api_tests;

#[cfg(test)]
mod exclusion_api_tests;

#[cfg(test)]
mod automatic_source_api_tests;

#[cfg(test)]
mod candidate_queue_api_tests;

#[cfg(test)]
mod automatic_execution_api_tests;

#[cfg(test)]
mod daily_schedule_api_tests;

#[cfg(test)]
mod windows_integration_api_tests;

#[cfg(test)]
mod acceptance_release_api_tests;

#[cfg(test)]
mod tests {
    use std::path::Path;
    use std::sync::{Arc, Mutex};

    use httpmock::prelude::*;
    use serde_json::json;
    use tempfile::TempDir;

    use crate::application::VolumeResolver;
    use crate::asmr_one::HttpAsmrOneApi;
    use crate::credential_vault::CredentialVault;

    use super::*;

    #[derive(Default)]
    struct FakeCredentialVault {
        token: Mutex<Option<String>>,
    }

    impl CredentialVault for FakeCredentialVault {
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

    struct FakeVolumeResolver;

    impl VolumeResolver for FakeVolumeResolver {
        fn volume_key(&self, path: &Path) -> Result<String, AppError> {
            let value = path.to_string_lossy();
            if value.contains("library") {
                Ok("volume-a".to_owned())
            } else if value.contains("finalize") {
                Ok("volume-b".to_owned())
            } else {
                Ok("application-volume".to_owned())
            }
        }
    }

    #[test]
    fn login_stores_the_jwt_and_never_persists_the_password() {
        let server = MockServer::start();
        let login = server.mock(|when, then| {
            when.method(POST)
                .path("/api/auth/me")
                .header("content-type", "application/json")
                .header_missing("authorization")
                .json_body(json!({
                    "name": "alice",
                    "password": "correct horse battery staple"
                }));
            then.status(200).json_body(json!({
                "token": "jwt-alice",
                "user": {
                    "loggedIn": true,
                    "name": "alice",
                    "group": "user",
                    "recommenderUuid": "recommender-alice"
                }
            }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        let program_dir = TempDir::new().expect("program directory");
        let api = test_api(program_dir.path(), &server, vault.clone());

        let account = api
            .login(
                "alice".to_owned(),
                "correct horse battery staple".to_owned(),
            )
            .expect("valid credentials should log in");

        assert_eq!(account.status, AccountStatus::Authenticated);
        assert_eq!(account.user_name.as_deref(), Some("alice"));
        assert_eq!(
            vault
                .token
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .as_deref(),
            Some("jwt-alice")
        );
        login.assert();
        assert_program_directory_does_not_contain(
            program_dir.path(),
            "correct horse battery staple",
        );
    }

    fn test_api(
        program_dir: &Path,
        server: &MockServer,
        vault: Arc<FakeCredentialVault>,
    ) -> ApplicationApi {
        let base_url = format!("{}/api", server.base_url());
        ApplicationApi::initialize_with_dependencies(
            program_dir.to_string_lossy().into_owned(),
            Arc::new(FakeVolumeResolver),
            Arc::new(HttpAsmrOneApi::new(base_url)),
            vault,
        )
        .expect("application should initialize")
    }

    fn assert_program_directory_does_not_contain(root: &Path, secret: &str) {
        let mut pending = vec![root.to_path_buf()];
        while let Some(path) = pending.pop() {
            if path.is_dir() {
                pending.extend(
                    std::fs::read_dir(path)
                        .expect("program directory entry")
                        .map(|entry| entry.expect("directory entry").path()),
                );
            } else if path.is_file() {
                let contents = std::fs::read(&path).expect("program file");
                assert!(
                    !contents
                        .windows(secret.len())
                        .any(|window| window == secret.as_bytes()),
                    "password was persisted in {}",
                    path.display()
                );
            }
        }
    }

    #[test]
    fn invalid_credentials_return_a_clear_error_without_storing_a_token() {
        let server = MockServer::start();
        let login = server.mock(|when, then| {
            when.method(POST).path("/api/auth/me");
            then.status(401).json_body(json!({
                "errors": [{ "msg": "用户名或密码错误" }]
            }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        let program_dir = TempDir::new().expect("program directory");
        let api = test_api(program_dir.path(), &server, vault.clone());

        let error = api
            .login("alice".to_owned(), "wrong password".to_owned())
            .expect_err("invalid credentials must be rejected");

        assert_eq!(error.code, "invalid_credentials");
        assert!(
            vault
                .token
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .is_none()
        );
        assert_eq!(api.snapshot().account.status, AccountStatus::LoggedOut);
        login.assert();
    }

    #[test]
    fn startup_restores_an_authenticated_session_from_the_credential_vault() {
        let server = MockServer::start();
        let current_user = server.mock(|when, then| {
            when.method(GET)
                .path("/api/auth/me")
                .header("authorization", "Bearer saved-jwt");
            then.status(200).json_body(json!({
                "user": {
                    "loggedIn": true,
                    "name": "alice",
                    "group": "user",
                    "recommenderUuid": "recommender-alice"
                },
                "auth": true,
                "reg": true
            }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        *vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("saved-jwt".to_owned());
        let program_dir = TempDir::new().expect("program directory");

        let api = test_api(program_dir.path(), &server, vault);

        let account = api.snapshot().account;
        assert_eq!(account.status, AccountStatus::Authenticated);
        assert_eq!(account.user_name.as_deref(), Some("alice"));
        current_user.assert();
    }

    #[test]
    fn unavailable_startup_validation_opens_logged_out_and_keeps_the_token() {
        let server = MockServer::start();
        let current_user = server.mock(|when, then| {
            when.method(GET)
                .path("/api/auth/me")
                .header("authorization", "Bearer saved-jwt");
            then.status(503)
                .json_body(json!({ "message": "temporarily unavailable" }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        *vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("saved-jwt".to_owned());
        let program_dir = TempDir::new().expect("program directory");

        let api = test_api(program_dir.path(), &server, vault.clone());

        assert_eq!(api.snapshot().account.status, AccountStatus::LoggedOut);
        assert_eq!(
            vault
                .token
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .as_deref(),
            Some("saved-jwt")
        );
        current_user.assert();
    }

    #[test]
    fn rejected_startup_session_becomes_login_expired_and_clears_the_token() {
        let server = MockServer::start();
        let current_user = server.mock(|when, then| {
            when.method(GET)
                .path("/api/auth/me")
                .header("authorization", "Bearer expired-jwt");
            then.status(401)
                .json_body(json!({ "message": "jwt expired" }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        *vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("expired-jwt".to_owned());
        let program_dir = TempDir::new().expect("program directory");

        let api = test_api(program_dir.path(), &server, vault.clone());

        assert_eq!(api.snapshot().account.status, AccountStatus::LoginExpired);
        assert!(
            vault
                .token
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .is_none()
        );
        current_user.assert();
    }

    #[test]
    fn logged_out_auth_me_response_expires_the_stored_session() {
        let server = MockServer::start();
        let current_user = server.mock(|when, then| {
            when.method(GET)
                .path("/api/auth/me")
                .header("authorization", "Bearer expired-jwt");
            then.status(200).json_body(json!({
                "user": { "loggedIn": false },
                "auth": true,
                "reg": true
            }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        *vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("expired-jwt".to_owned());
        let program_dir = TempDir::new().expect("program directory");

        let api = test_api(program_dir.path(), &server, vault.clone());

        assert_eq!(api.snapshot().account.status, AccountStatus::LoginExpired);
        assert!(
            vault
                .token
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .is_none()
        );
        current_user.assert();
    }

    #[test]
    fn logout_clears_the_stored_token_and_returns_to_logged_out() {
        let server = MockServer::start();
        server.mock(|when, then| {
            when.method(GET)
                .path("/api/auth/me")
                .header("authorization", "Bearer saved-jwt");
            then.status(200).json_body(json!({
                "user": {
                    "loggedIn": true,
                    "name": "alice",
                    "group": "user",
                    "recommenderUuid": "recommender-alice"
                },
                "auth": true,
                "reg": true
            }));
        });
        let vault = Arc::new(FakeCredentialVault::default());
        *vault
            .token
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some("saved-jwt".to_owned());
        let program_dir = TempDir::new().expect("program directory");
        let api = test_api(program_dir.path(), &server, vault.clone());

        let account = api.logout().expect("logout should succeed");

        assert_eq!(account.status, AccountStatus::LoggedOut);
        assert_eq!(account.user_name, None);
        assert!(
            vault
                .token
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .is_none()
        );
        assert_eq!(api.snapshot().account.status, AccountStatus::LoggedOut);
    }
}
