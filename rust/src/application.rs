use std::collections::{HashMap, HashSet};
use std::fs::{self, OpenOptions};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::thread::JoinHandle;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};

use crate::account_session::AccountSession;
use crate::api::{
    AccountView, AppError, AppSnapshot, AutomaticCandidateExecutionView,
    AutomaticCandidateQueueItemView, AutomaticCandidateQueueStatus, AutomaticCandidateRefreshView,
    AutomaticCandidateSkipKind, AutomaticCandidateSkipView, AutomaticCandidateStatus,
    AutomaticCandidateView, AutomaticSourceConfigView, AutomaticSourceFilterView,
    AutomaticSourceKind, AutomaticSourcePreviewState, AutomaticSourcePreviewView,
    AutomaticSourceResultView, CandidateExcludedFileView, CandidateSizeBasis, DownloadSettingsView,
    DownloadTaskView, ExclusionRuleInput, ExclusionRuleKind, ExclusionRuleView,
    LibraryStorageInfoView, LogLevelView, LogPageView, LogQueryView, PlaylistOptionView,
    PlaylistSourceConfigView, RemoteFileEntry, SavedSearchRuleInputView, SavedSearchRuleView,
    SettingsView, ShutdownReportView, WorkDetail, WorkSummary,
};
use crate::asmr_one::AsmrOneApi;
use crate::automatic_budget::{
    consume_automatic_start_budget, load_budget_usage, record_automatic_network_usage,
};
use crate::automatic_source::{
    AutomaticSourceErrorKind, AutomaticSourceService, DEFAULT_AUTOMATIC_SOURCE_BASE_URL,
    HttpAutomaticSourceService, SourceCandidate, is_valid_playlist_id,
};
use crate::catalog::{CatalogClient, CatalogService};
use crate::credential_vault::CredentialVault;
use crate::download::{DownloadLifecycleObserver, DownloadManager, TransferReservation};
use crate::exclusion::{
    NormalizedExclusionRule, append_supplemental_rules, matching_rules, normalize_exclusion_rule,
    normalized_rule_from_view,
};
use crate::frb_generated::StreamSink;
use crate::logging::{LogService, system_time_epoch_seconds, validate_retention_days};
use crate::schedule::{
    AutomaticScheduleRuntime, Clock, SystemClock, next_run_epoch_seconds, schedule_status,
    shanghai_day_key, validate_schedule_config,
};

const DATABASE_FILE_NAME: &str = "asmr_sync.sqlite3";

struct PlanningObservation {
    source: AutomaticSourceKind,
    source_key: String,
    source_label: String,
    candidate: SourceCandidate,
    rules: Vec<NormalizedExclusionRule>,
}

struct PlannedAutomaticCandidate {
    view: AutomaticCandidateView,
    internal_work_id: i64,
    tree: Vec<RemoteFileEntry>,
    planned_selection: crate::api::DownloadSelectionPlan,
}

struct AutomaticPlanningResult {
    planned: Vec<PlannedAutomaticCandidate>,
    skipped: Vec<AutomaticCandidateSkipView>,
    sources: Vec<AutomaticSourceResultView>,
}

enum PersistPendingCandidateOutcome {
    Inserted,
    Existing(AutomaticCandidateQueueStatus),
}

#[derive(Serialize, Deserialize)]
struct StoredAutomaticCandidateQueueItem {
    internal_work_id: i64,
    item: AutomaticCandidateQueueItemView,
    #[serde(default)]
    tree_fingerprint: Vec<AutomaticCandidateTreeEntry>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct AutomaticCandidateTreeEntry {
    path: String,
    size_bytes: i64,
    is_directory: bool,
}

#[derive(Deserialize)]
#[serde(untagged)]
enum StoredAutomaticCandidatePayload {
    Current(StoredAutomaticCandidateQueueItem),
    Legacy(AutomaticCandidateQueueItemView),
}

struct LoadedAutomaticCandidate {
    internal_work_id: Option<i64>,
    item: AutomaticCandidateQueueItemView,
    tree_fingerprint: Vec<AutomaticCandidateTreeEntry>,
}

pub(crate) trait VolumeResolver: Send + Sync {
    #[allow(dead_code)]
    fn volume_key(&self, path: &Path) -> Result<String, AppError>;
}

pub(crate) struct PlatformVolumeResolver;

impl VolumeResolver for PlatformVolumeResolver {
    fn volume_key(&self, path: &Path) -> Result<String, AppError> {
        platform_volume_key(path)
    }
}

#[derive(Default)]
struct AutomaticTransferReservations {
    day: String,
    reserved_bytes: u64,
}

struct AutomaticCandidateLifecycleObserver {
    database_path: PathBuf,
    automatic_schedule: Arc<Mutex<crate::api::AutomaticScheduleConfigView>>,
    clock: Arc<dyn Clock>,
    logs: Arc<LogService>,
    last_logged_states: Mutex<HashMap<String, crate::api::DownloadTaskState>>,
    transfer_reservations: Mutex<AutomaticTransferReservations>,
}

impl DownloadLifecycleObserver for AutomaticCandidateLifecycleObserver {
    fn started(&self, queue_id: i64, task: &DownloadTaskView) -> Result<(), AppError> {
        update_automatic_candidate_state(
            &self.database_path,
            queue_id,
            AutomaticCandidateQueueStatus::Active,
            None,
            Some(task.task_id.clone()),
        )
        .map(|_| ())
    }

    fn reserve_transfer(
        &self,
        _queue_id: i64,
        _task_id: &str,
        requested_bytes: u64,
    ) -> Result<TransferReservation, AppError> {
        let day = shanghai_day_key(self.clock.now_epoch_seconds());
        let config = self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let connection = open_database(&self.database_path)?;
        let usage = load_budget_usage(&connection, &day)?;
        let mut reservations = self
            .transfer_reservations
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if reservations.day != day {
            reservations.day = day.clone();
            reservations.reserved_bytes = 0;
        }
        let reserved = i64::try_from(reservations.reserved_bytes).unwrap_or(i64::MAX);
        let remaining = config
            .max_download_bytes_per_day
            .saturating_sub(usage.downloaded_bytes)
            .saturating_sub(reserved)
            .max(0);
        let exhausted_message = format!(
            "自动同步已达到 {day} 的 {} 字节下载预算，任务已暂停并保留暂存文件。",
            config.max_download_bytes_per_day
        );
        if remaining == 0 {
            return Ok(TransferReservation::Exhausted(exhausted_message));
        }
        let bytes = requested_bytes.min(u64::try_from(remaining).unwrap_or(u64::MAX));
        reservations.reserved_bytes = reservations.reserved_bytes.saturating_add(bytes);
        Ok(TransferReservation::Limited {
            bytes,
            exhausted_message,
        })
    }

    fn settle_transfer(
        &self,
        queue_id: i64,
        task_id: &str,
        reserved_bytes: u64,
        network_transferred_bytes: u64,
    ) -> Result<(), AppError> {
        let mut reservations = self
            .transfer_reservations
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        reservations.reserved_bytes = reservations.reserved_bytes.saturating_sub(reserved_bytes);
        let day = shanghai_day_key(self.clock.now_epoch_seconds());
        let mut connection = open_database(&self.database_path)?;
        record_automatic_network_usage(
            &mut connection,
            &day,
            queue_id,
            task_id,
            network_transferred_bytes,
        )?;
        let config = self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let usage = load_budget_usage(&connection, &day)?;
        if usage.downloaded_bytes > config.max_download_bytes_per_day {
            return Err(AppError::new(
                "automatic_download_budget_accounting_error",
                "Automatic download accounting exceeded the reserved daily budget.",
            ));
        }
        Ok(())
    }

    fn task_started(&self, task: &DownloadTaskView) {
        self.logs.record_best_effort(
            LogLevelView::Info,
            "download_started",
            "下载任务已启动。",
            Some(&task.task_id),
            Some(&task.work_id),
        );
    }

    fn task_observed(&self, task: &DownloadTaskView) {
        let should_log = {
            let states = self
                .last_logged_states
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            states.get(&task.task_id) != Some(&task.state)
        };
        if !should_log {
            return;
        }
        self.last_logged_states
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(task.task_id.clone(), task.state);
        let user_reason = download_task_user_reason(task);
        let (level, event_code, message) = match task.state {
            crate::api::DownloadTaskState::Queued => (
                LogLevelView::Info,
                "download_queued",
                "下载任务已进入队列。",
            ),
            crate::api::DownloadTaskState::Preparing => (
                LogLevelView::Info,
                "download_preparing",
                "正在准备下载暂存目录。",
            ),
            crate::api::DownloadTaskState::Downloading => (
                LogLevelView::Info,
                "download_progress",
                "下载任务正在执行。",
            ),
            crate::api::DownloadTaskState::Paused => (
                LogLevelView::Warning,
                "download_paused",
                user_reason.as_str(),
            ),
            crate::api::DownloadTaskState::Finalizing => (
                LogLevelView::Info,
                "download_finalizing",
                "正在提交下载文件。",
            ),
            crate::api::DownloadTaskState::Completed => {
                (LogLevelView::Info, "download_completed", "下载任务已完成。")
            }
            crate::api::DownloadTaskState::Failed => (
                LogLevelView::Error,
                task.error_code.as_deref().unwrap_or("download_failed"),
                user_reason.as_str(),
            ),
            crate::api::DownloadTaskState::Cancelling => (
                LogLevelView::Warning,
                "download_cancelling",
                "正在取消下载任务。",
            ),
            crate::api::DownloadTaskState::Cancelled => (
                LogLevelView::Warning,
                "download_cancelled",
                user_reason.as_str(),
            ),
        };
        self.logs.record_best_effort(
            level,
            event_code,
            message,
            Some(&task.task_id),
            Some(&task.work_id),
        );
    }

    fn observe(&self, queue_id: i64, task: &DownloadTaskView) {
        let (status, reason) = match task.state {
            crate::api::DownloadTaskState::Queued
            | crate::api::DownloadTaskState::Preparing
            | crate::api::DownloadTaskState::Downloading
            | crate::api::DownloadTaskState::Cancelling => {
                (AutomaticCandidateQueueStatus::Active, None)
            }
            crate::api::DownloadTaskState::Paused => (
                AutomaticCandidateQueueStatus::Active,
                Some(download_task_user_reason(task)),
            ),
            crate::api::DownloadTaskState::Finalizing => {
                (AutomaticCandidateQueueStatus::Finalizing, None)
            }
            crate::api::DownloadTaskState::Completed => {
                (AutomaticCandidateQueueStatus::Completed, None)
            }
            crate::api::DownloadTaskState::Failed | crate::api::DownloadTaskState::Cancelled => (
                AutomaticCandidateQueueStatus::Failed,
                Some(download_task_user_reason(task)),
            ),
        };
        let _ = update_automatic_candidate_state(
            &self.database_path,
            queue_id,
            status,
            reason,
            Some(task.task_id.clone()),
        );
    }
}

pub(crate) struct ApplicationCore {
    data_directory: PathBuf,
    temp_directory: PathBuf,
    database_path: PathBuf,
    settings: Mutex<SettingsView>,
    automatic_sources: Mutex<Vec<AutomaticSourceConfigView>>,
    playlist_sources: Mutex<Vec<PlaylistSourceConfigView>>,
    saved_search_rules: Mutex<Vec<SavedSearchRuleView>>,
    download_settings: Arc<Mutex<DownloadSettingsView>>,
    automatic_schedule: Arc<Mutex<crate::api::AutomaticScheduleConfigView>>,
    schedule_runtime: AutomaticScheduleRuntime,
    clock: Arc<dyn Clock>,
    account: AccountSession,
    #[allow(dead_code)]
    volume_resolver: Arc<dyn VolumeResolver>,
    catalog: Arc<dyn CatalogService>,
    automatic_source_service: Arc<dyn AutomaticSourceService>,
    // Preview populates this so a subsequent planning refresh reuses the same Remote File Tree.
    candidate_tree_cache: Mutex<HashMap<i64, Vec<RemoteFileEntry>>>,
    downloads: DownloadManager,
    logs: Arc<LogService>,
    shutdown_requested: AtomicBool,
    shutdown_complete: AtomicBool,
    shutdown_lock: Mutex<()>,
    scheduler_thread: Mutex<Option<JoinHandle<()>>>,
}

impl ApplicationCore {
    pub(crate) fn initialize(
        program_directory: String,
        volume_resolver: Arc<dyn VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
    ) -> Result<Self, AppError> {
        let catalog = Arc::new(CatalogClient::new()?);
        Self::initialize_with_catalog(
            program_directory,
            volume_resolver,
            asmr_one_api,
            credential_vault,
            catalog,
        )
    }

    pub(crate) fn initialize_with_catalog(
        program_directory: String,
        volume_resolver: Arc<dyn VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
        catalog: Arc<dyn CatalogService>,
    ) -> Result<Self, AppError> {
        let automatic_source_service = Arc::new(HttpAutomaticSourceService::new(
            DEFAULT_AUTOMATIC_SOURCE_BASE_URL,
        ));
        Self::initialize_with_services(
            program_directory,
            volume_resolver,
            asmr_one_api,
            credential_vault,
            catalog,
            automatic_source_service,
        )
    }

    pub(crate) fn initialize_with_services(
        program_directory: String,
        volume_resolver: Arc<dyn VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
        catalog: Arc<dyn CatalogService>,
        automatic_source_service: Arc<dyn AutomaticSourceService>,
    ) -> Result<Self, AppError> {
        Self::initialize_with_services_and_clock(
            program_directory,
            volume_resolver,
            asmr_one_api,
            credential_vault,
            catalog,
            automatic_source_service,
            Arc::new(SystemClock),
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub(crate) fn initialize_with_services_and_clock(
        program_directory: String,
        volume_resolver: Arc<dyn VolumeResolver>,
        asmr_one_api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
        catalog: Arc<dyn CatalogService>,
        automatic_source_service: Arc<dyn AutomaticSourceService>,
        clock: Arc<dyn Clock>,
    ) -> Result<Self, AppError> {
        let program_directory = PathBuf::from(program_directory);
        if program_directory.as_os_str().is_empty() {
            return Err(AppError::new(
                "invalid_program_directory",
                "The portable application directory cannot be empty.",
            ));
        }

        fs::create_dir_all(&program_directory).map_err(|error| {
            AppError::new(
                "storage_unavailable",
                format!("Cannot create the portable application directory: {error}"),
            )
        })?;

        let data_directory = program_directory.join("data");
        let temp_directory = program_directory.join("temp");
        ensure_writable_directory(&data_directory)?;
        ensure_writable_directory(&temp_directory)?;
        let logs = Arc::new(LogService::open(&data_directory, clock.clone()));

        let database_path = data_directory.join(DATABASE_FILE_NAME);
        let connection = open_database(&database_path)?;
        initialize_schema(&connection)?;
        let settings = load_settings(&connection)?;
        let _ = logs.apply_retention(settings.log_retention_days);
        let automatic_schedule = load_automatic_schedule(&connection)?;
        let schedule_runtime =
            AutomaticScheduleRuntime::new(&automatic_schedule, clock.now_epoch_seconds());
        let automatic_schedule = Arc::new(Mutex::new(automatic_schedule));
        let automatic_sources = load_automatic_sources(&connection)?;
        let playlist_sources = load_playlist_sources(&connection)?;
        let saved_search_rules = load_saved_search_rules(&connection)?;
        let download_settings = Arc::new(Mutex::new(settings.download.clone()));
        let (account, account_restore_warning) =
            AccountSession::restore(asmr_one_api, credential_vault)?;
        if let Some(error) = account_restore_warning {
            logs.record_best_effort(
                LogLevelView::Warning,
                "account_session_restore_failed",
                &format!(
                    "无法验证已保存的登录状态（{}）：{}",
                    error.code, error.message
                ),
                None,
                None,
            );
        }
        if account.view().status == crate::api::AccountStatus::LoginExpired {
            logs.record_best_effort(
                LogLevelView::Warning,
                "account_login_expired",
                "ASMR.one 登录已失效；推荐和账户来源将暂停。",
                None,
                None,
            );
        }
        let lifecycle_observer = Arc::new(AutomaticCandidateLifecycleObserver {
            database_path: database_path.clone(),
            automatic_schedule: automatic_schedule.clone(),
            clock: clock.clone(),
            logs: logs.clone(),
            last_logged_states: Mutex::new(HashMap::new()),
            transfer_reservations: Mutex::new(AutomaticTransferReservations::default()),
        });

        Ok(Self {
            data_directory,
            temp_directory,
            database_path: database_path.clone(),
            settings: Mutex::new(settings),
            automatic_sources: Mutex::new(automatic_sources),
            playlist_sources: Mutex::new(playlist_sources),
            saved_search_rules: Mutex::new(saved_search_rules),
            download_settings: download_settings.clone(),
            automatic_schedule,
            schedule_runtime,
            clock,
            account,
            volume_resolver,
            catalog,
            automatic_source_service,
            candidate_tree_cache: Mutex::new(HashMap::new()),
            downloads: DownloadManager::new(
                download_settings,
                database_path.clone(),
                Some(lifecycle_observer),
            )?,
            logs,
            shutdown_requested: AtomicBool::new(false),
            shutdown_complete: AtomicBool::new(false),
            shutdown_lock: Mutex::new(()),
            scheduler_thread: Mutex::new(None),
        })
    }

    pub(crate) fn start_background_scheduler(self: &Arc<Self>) {
        if self.shutdown_requested.load(Ordering::SeqCst) {
            return;
        }
        let mut slot = self
            .scheduler_thread
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if slot.is_some() {
            return;
        }
        let weak = Arc::downgrade(self);
        let handle = std::thread::Builder::new()
            .name("asmr-schedule".to_owned())
            .spawn(move || {
                let runtime = match tokio::runtime::Builder::new_current_thread()
                    .enable_all()
                    .build()
                {
                    Ok(runtime) => runtime,
                    Err(_) => return,
                };
                loop {
                    for _ in 0..50 {
                        if weak
                            .upgrade()
                            .is_none_or(|core| core.shutdown_requested.load(Ordering::SeqCst))
                        {
                            return;
                        }
                        std::thread::sleep(Duration::from_millis(100));
                    }
                    let Some(core) = weak.upgrade() else {
                        return;
                    };
                    if core.shutdown_requested.load(Ordering::SeqCst) {
                        return;
                    }
                    let _ = runtime.block_on(core.run_scheduled_sync_if_due());
                }
            })
            .ok();
        *slot = handle;
    }

    pub(crate) fn snapshot(&self) -> AppSnapshot {
        AppSnapshot {
            data_directory: self.data_directory.to_string_lossy().into_owned(),
            temp_directory: self.temp_directory.to_string_lossy().into_owned(),
            database_path: self.database_path.to_string_lossy().into_owned(),
            logs_directory: self.logs.directory().to_string_lossy().into_owned(),
            log_database_path: self.logs.database_path().to_string_lossy().into_owned(),
            settings: self
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone(),
            account: self.account.view(),
            automatic_sources: self
                .automatic_sources
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone(),
            playlist_sources: self
                .playlist_sources
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone(),
            saved_search_rules: self
                .saved_search_rules
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone(),
        }
    }

    pub(crate) fn automatic_schedule_status(
        &self,
    ) -> Result<crate::api::AutomaticScheduleStatusView, AppError> {
        let config = self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let next_run = *self
            .schedule_runtime
            .next_scheduled_run_epoch_seconds
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let day = shanghai_day_key(self.clock.now_epoch_seconds());
        let connection = open_database(&self.database_path)?;
        let usage = load_budget_usage(&connection, &day)?;
        let last_run = load_last_run_summary(&connection)?;
        Ok(schedule_status(config, next_run, last_run, usage))
    }

    pub(crate) fn save_automatic_schedule(
        &self,
        config: crate::api::AutomaticScheduleConfigView,
    ) -> Result<crate::api::AutomaticScheduleStatusView, AppError> {
        let Some(_lease) = self.schedule_runtime.try_begin_sync() else {
            return Err(AppError::new(
                "automatic_sync_in_progress",
                "The automatic schedule cannot be edited while synchronization is running.",
            ));
        };
        validate_schedule_config(&config)?;
        let connection = open_database(&self.database_path)?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin saving automatic schedule settings: {error}"),
            )
        })?;
        for (key, value) in automatic_schedule_setting_values(&config) {
            transaction
                .execute(
                    "INSERT INTO app_settings (key, value) VALUES (?1, ?2)
                     ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    [key, value.as_str()],
                )
                .map_err(|error| {
                    AppError::new(
                        "database_unavailable",
                        format!("Cannot save automatic schedule settings: {error}"),
                    )
                })?;
        }
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot commit automatic schedule settings: {error}"),
            )
        })?;
        *self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = config.clone();
        *self
            .schedule_runtime
            .next_scheduled_run_epoch_seconds
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) =
            next_run_epoch_seconds(&config, self.clock.now_epoch_seconds());
        self.automatic_schedule_status()
    }

    pub(crate) async fn sync_now(
        &self,
    ) -> Result<crate::api::AutomaticScheduleStatusView, AppError> {
        if self.shutdown_requested.load(Ordering::SeqCst) {
            return Err(AppError::new(
                "application_shutting_down",
                "The application is shutting down and cannot start synchronization.",
            ));
        }
        self.run_automatic_sync(crate::api::AutomaticSyncTrigger::SyncNow, false)
            .await
    }

    pub(crate) async fn run_scheduled_sync_if_due(&self) -> Result<bool, AppError> {
        if self.shutdown_requested.load(Ordering::SeqCst) {
            return Ok(false);
        }
        let config = self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        if !config.enabled {
            *self
                .schedule_runtime
                .next_scheduled_run_epoch_seconds
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
            return Ok(false);
        }
        let now = self.clock.now_epoch_seconds();
        let next_run = *self
            .schedule_runtime
            .next_scheduled_run_epoch_seconds
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if next_run.is_none_or(|next_run| now < next_run) {
            return Ok(false);
        }
        self.run_automatic_sync(crate::api::AutomaticSyncTrigger::Scheduled, true)
            .await?;
        Ok(true)
    }

    async fn run_automatic_sync(
        &self,
        trigger: crate::api::AutomaticSyncTrigger,
        update_next_scheduled_run: bool,
    ) -> Result<crate::api::AutomaticScheduleStatusView, AppError> {
        let Some(_lease) = self.schedule_runtime.try_begin_sync() else {
            return Err(AppError::new(
                "automatic_sync_in_progress",
                "An automatic synchronization is already running.",
            ));
        };
        let started_at = self.clock.now_epoch_seconds();
        self.logs.record_best_effort(
            LogLevelView::Info,
            "automatic_sync_started",
            &format!("自动同步已开始（{trigger:?}）。"),
            None,
            None,
        );
        let mut summary = crate::api::AutomaticSyncRunSummaryView {
            trigger,
            status: crate::api::AutomaticSyncRunStatus::Completed,
            started_at_epoch_seconds: started_at,
            finished_at_epoch_seconds: started_at,
            resumed_tasks: 0,
            started_new_works: 0,
            skipped_candidates: 0,
            message: String::new(),
        };
        let outcome = self.execute_automatic_sync_body(&mut summary).await;
        summary.finished_at_epoch_seconds = self.clock.now_epoch_seconds();
        if let Err(error) = &outcome {
            summary.status = crate::api::AutomaticSyncRunStatus::Failed;
            summary.message = automatic_sync_error_message(error);
        }
        self.logs.record_best_effort(
            if summary.status == crate::api::AutomaticSyncRunStatus::Failed {
                LogLevelView::Error
            } else {
                LogLevelView::Info
            },
            "automatic_sync_finished",
            &format!("自动同步结束（{:?}）：{}", summary.status, summary.message),
            None,
            None,
        );
        let connection = open_database(&self.database_path)?;
        save_last_run_summary(&connection, &summary)?;
        if update_next_scheduled_run {
            let config = self
                .automatic_schedule
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone();
            *self
                .schedule_runtime
                .next_scheduled_run_epoch_seconds
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()) =
                next_run_epoch_seconds(&config, self.clock.now_epoch_seconds());
        }
        outcome?;
        self.automatic_schedule_status()
    }

    async fn execute_automatic_sync_body(
        &self,
        summary: &mut crate::api::AutomaticSyncRunSummaryView,
    ) -> Result<(), AppError> {
        let paused = self.downloads.automatic_paused_tasks();
        for (_queue_id, task) in paused {
            let estimated_remaining = task
                .total_bytes
                .saturating_sub(task.transferred_bytes)
                .max(0);
            if let Some(reason) = self.automatic_byte_budget_stop(estimated_remaining)? {
                self.downloads
                    .mark_automatic_task_budget_paused(&task.task_id, &reason)?;
                summary.status = crate::api::AutomaticSyncRunStatus::BudgetExhausted;
                summary.skipped_candidates = summary.skipped_candidates.saturating_add(1);
                summary.message = reason;
                return Ok(());
            }
            let resumed = self.downloads.resume(&task.task_id)?;
            summary.resumed_tasks = summary.resumed_tasks.saturating_add(1);
            let finished = self.wait_for_download_terminal(&resumed.task_id).await?;
            if finished.state == crate::api::DownloadTaskState::Paused {
                let budget_pause =
                    finished.error_code.as_deref() == Some("automatic_download_budget_exhausted");
                summary.status = if budget_pause {
                    crate::api::AutomaticSyncRunStatus::BudgetExhausted
                } else {
                    crate::api::AutomaticSyncRunStatus::Paused
                };
                summary.message = download_task_user_reason(&finished);
                return Ok(());
            }
        }

        let old_pending = {
            let connection = open_database(&self.database_path)?;
            load_pending_candidates(&connection)?
        };
        for candidate in old_pending {
            match self.start_automatic_candidate(candidate.queue_id).await {
                Ok(execution) => {
                    if !self.finish_automatic_execution(summary, execution).await? {
                        return Ok(());
                    }
                }
                Err(error) if automatic_budget_error(&error) => {
                    summary.status = crate::api::AutomaticSyncRunStatus::BudgetExhausted;
                    summary.skipped_candidates = summary.skipped_candidates.saturating_add(1);
                    summary.message = automatic_sync_error_message(&error);
                    return Ok(());
                }
                Err(error) => return Err(error),
            }
        }

        let existing_queue_ids = {
            let connection = open_database(&self.database_path)?;
            load_all_candidates(&connection)?
                .into_iter()
                .map(|candidate| candidate.queue_id)
                .collect::<HashSet<_>>()
        };
        let refreshed = self.refresh_automatic_candidates().await?;
        summary.skipped_candidates = summary
            .skipped_candidates
            .saturating_add(i32::try_from(refreshed.skipped.len()).unwrap_or(i32::MAX));
        let new_pending = {
            let connection = open_database(&self.database_path)?;
            load_pending_candidates(&connection)?
                .into_iter()
                .filter(|candidate| !existing_queue_ids.contains(&candidate.queue_id))
                .collect::<Vec<_>>()
        };
        for candidate in new_pending {
            match self.start_automatic_candidate(candidate.queue_id).await {
                Ok(execution) => {
                    if !self.finish_automatic_execution(summary, execution).await? {
                        return Ok(());
                    }
                }
                Err(error) if automatic_budget_error(&error) => {
                    summary.status = crate::api::AutomaticSyncRunStatus::BudgetExhausted;
                    summary.skipped_candidates = summary.skipped_candidates.saturating_add(1);
                    summary.message = automatic_sync_error_message(&error);
                    return Ok(());
                }
                Err(error) => return Err(error),
            }
        }

        if summary.status == crate::api::AutomaticSyncRunStatus::Completed {
            summary.message = format!(
                "自动同步完成：恢复 {} 个任务，启动 {} 个新自动作品。",
                summary.resumed_tasks, summary.started_new_works
            );
        }
        Ok(())
    }

    async fn finish_automatic_execution(
        &self,
        summary: &mut crate::api::AutomaticSyncRunSummaryView,
        execution: crate::api::AutomaticCandidateExecutionView,
    ) -> Result<bool, AppError> {
        let Some(task) = execution.task else {
            summary.skipped_candidates = summary.skipped_candidates.saturating_add(1);
            return Ok(true);
        };
        summary.started_new_works = summary.started_new_works.saturating_add(1);
        let finished = self.wait_for_download_terminal(&task.task_id).await?;
        if finished.state == crate::api::DownloadTaskState::Paused {
            let budget_pause =
                finished.error_code.as_deref() == Some("automatic_download_budget_exhausted");
            summary.status = if budget_pause {
                crate::api::AutomaticSyncRunStatus::BudgetExhausted
            } else {
                crate::api::AutomaticSyncRunStatus::Paused
            };
            summary.message = download_task_user_reason(&finished);
            return Ok(false);
        }
        if matches!(
            finished.state,
            crate::api::DownloadTaskState::Failed | crate::api::DownloadTaskState::Cancelled
        ) {
            summary.status = crate::api::AutomaticSyncRunStatus::Failed;
            summary.message = download_task_user_reason(&finished);
            let error_code = finished
                .error_code
                .as_deref()
                .unwrap_or("automatic_download_failed");
            return Err(AppError::new(error_code, summary.message.clone()));
        }
        Ok(true)
    }

    async fn wait_for_download_terminal(
        &self,
        task_id: &str,
    ) -> Result<DownloadTaskView, AppError> {
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(6 * 60 * 60);
        loop {
            let task = self.download_task(task_id).ok_or_else(|| {
                AppError::new("download_task_not_found", "Download task not found.")
            })?;
            if matches!(
                task.state,
                crate::api::DownloadTaskState::Completed | crate::api::DownloadTaskState::Failed
            ) {
                let candidates = {
                    let connection = open_database(&self.database_path)?;
                    load_all_candidates(&connection)?
                };
                let candidate_state = candidates
                    .into_iter()
                    .find(|candidate| candidate.task_id.as_deref() == Some(task_id))
                    .map(|candidate| candidate.status);
                let state_visible = match task.state {
                    crate::api::DownloadTaskState::Completed => {
                        candidate_state
                            == Some(crate::api::AutomaticCandidateQueueStatus::Completed)
                    }
                    crate::api::DownloadTaskState::Failed => {
                        candidate_state == Some(crate::api::AutomaticCandidateQueueStatus::Failed)
                    }
                    _ => true,
                };
                if state_visible {
                    return Ok(task);
                }
            } else if matches!(
                task.state,
                crate::api::DownloadTaskState::Paused | crate::api::DownloadTaskState::Cancelled
            ) {
                return Ok(task);
            }
            if std::time::Instant::now() >= deadline {
                return Err(AppError::new(
                    "automatic_sync_timeout",
                    "The automatic download did not reach a terminal state.",
                ));
            }
            std::thread::sleep(std::time::Duration::from_millis(20));
        }
    }

    fn automatic_byte_budget_stop(
        &self,
        estimated_remaining_bytes: i64,
    ) -> Result<Option<String>, AppError> {
        let config = self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let day = shanghai_day_key(self.clock.now_epoch_seconds());
        let connection = open_database(&self.database_path)?;
        let usage = load_budget_usage(&connection, &day)?;
        let remaining = config
            .max_download_bytes_per_day
            .saturating_sub(usage.downloaded_bytes);
        if estimated_remaining_bytes > remaining {
            Ok(Some(format!(
                "自动同步达到 {day} 的字节预算限制：剩余 {remaining} 字节，但下一任务至少还需 {estimated_remaining_bytes} 字节；任务保持暂停或待处理。"
            )))
        } else {
            Ok(None)
        }
    }

    pub(crate) fn save_automatic_source(
        &self,
        config: AutomaticSourceConfigView,
    ) -> Result<Vec<AutomaticSourceConfigView>, AppError> {
        if !matches!(
            config.kind,
            AutomaticSourceKind::Popular
                | AutomaticSourceKind::Recommended
                | AutomaticSourceKind::AllWorks
        ) {
            return Err(invalid_automatic_source(
                "Only feed Automatic Source configurations use this API.",
            ));
        }
        let config = normalize_automatic_source_config(config)?;
        let config_json = serde_json::to_string(&config).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot serialize the Automatic Source configuration: {error}"),
            )
        })?;
        let connection = open_database(&self.database_path)?;
        connection
            .execute(
                "INSERT INTO automatic_sources (source_kind, config_json)
                 VALUES (?1, ?2)
                 ON CONFLICT(source_kind) DO UPDATE SET config_json = excluded.config_json",
                [automatic_source_kind_storage(config.kind), &config_json],
            )
            .map_err(automatic_source_storage_error)?;
        let mut sources = self
            .automatic_sources
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if let Some(existing) = sources.iter_mut().find(|source| source.kind == config.kind) {
            *existing = config;
        } else {
            sources.push(config);
            sources.sort_by_key(|source| automatic_source_sort_key(source.kind));
        }
        Ok(sources.clone())
    }

    pub(crate) async fn list_playlists(&self) -> Result<Vec<PlaylistOptionView>, AppError> {
        let credentials = self.account.credentials().ok_or_else(|| {
            AppError::new(
                "login_required",
                "Loading playlists requires an ASMR.one login session.",
            )
        })?;
        match self
            .automatic_source_service
            .list_playlists(&credentials)
            .await
        {
            Ok(options) => Ok(options
                .into_iter()
                .map(|option| PlaylistOptionView {
                    playlist_id: option.playlist_id,
                    name: option.name,
                    is_system: option.is_system,
                })
                .collect()),
            Err(error) => {
                let kind = error.kind;
                if kind == AutomaticSourceErrorKind::LoginRequired {
                    let _ = self.mark_login_expired();
                    Err(AppError::new(
                        "login_required",
                        "The ASMR.one session expired while loading playlists.",
                    ))
                } else {
                    Err(map_automatic_source_error(kind, error.detail))
                }
            }
        }
    }

    pub(crate) async fn preview_automatic_sources(
        &self,
    ) -> Result<AutomaticSourcePreviewView, AppError> {
        self.candidate_tree_cache
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        let (observations, sources) = self.scan_automatic_sources_for_planning().await?;
        let planning = self
            .plan_automatic_candidates(observations, sources)
            .await?;
        Ok(AutomaticSourcePreviewView {
            candidates: planning
                .planned
                .into_iter()
                .map(|candidate| candidate.view)
                .collect(),
            skipped: planning.skipped,
            sources: planning.sources,
            account: self.account.view(),
        })
    }

    pub(crate) async fn refresh_automatic_candidates(
        &self,
    ) -> Result<AutomaticCandidateRefreshView, AppError> {
        let (observations, sources) = self.scan_automatic_sources_for_planning().await?;
        let planning = self
            .plan_automatic_candidates(observations, sources)
            .await?;
        let mut skipped = planning.skipped;
        for planned in planning.planned {
            let queue_item = AutomaticCandidateQueueItemView {
                queue_id: 0,
                candidate: planned.view.clone(),
                status: AutomaticCandidateQueueStatus::Pending,
                reason: None,
                planned_selection: planned.planned_selection,
                task_id: None,
            };
            match self.persist_pending_candidate(
                queue_item,
                planned.internal_work_id,
                &planned.tree,
            )? {
                PersistPendingCandidateOutcome::Inserted => {}
                PersistPendingCandidateOutcome::Existing(status) => {
                    skipped.push(AutomaticCandidateSkipView {
                        reason: format!(
                            "该 Work ID 已有{}候选，既有状态、payload 和任务关联保持不变；本次刷新未重新排队。",
                            automatic_candidate_queue_status_label(status)
                        ),
                        candidate: planned.view,
                        kind: AutomaticCandidateSkipKind::Duplicate,
                    });
                }
            }
        }

        let pending = {
            let connection = open_database(&self.database_path)?;
            load_pending_candidates(&connection)?
        };
        self.candidate_tree_cache
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        Ok(AutomaticCandidateRefreshView {
            pending,
            skipped,
            sources: planning.sources,
            account: self.account.view(),
        })
    }

    pub(crate) fn automatic_candidate_queue(
        &self,
    ) -> Result<Vec<AutomaticCandidateQueueItemView>, AppError> {
        let connection = open_database(&self.database_path)?;
        load_all_candidates(&connection)
    }

    pub(crate) fn clear_queues(&self) -> Result<(), AppError> {
        let Some(_lease) = self.schedule_runtime.try_begin_exclusive_operation() else {
            return Err(AppError::new(
                "automatic_sync_in_progress",
                "Automatic synchronization is running and cannot be cleared.",
            ));
        };
        self.downloads.clear_queue()?;
        let connection = open_database(&self.database_path)?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin clearing the automatic candidate queue: {error}"),
            )
        })?;
        transaction
            .execute("DELETE FROM automatic_candidate_queue", [])
            .map_err(candidate_queue_storage_error)?;
        transaction
            .execute("DELETE FROM automatic_task_network_usage", [])
            .map_err(candidate_queue_storage_error)?;
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot finish clearing the automatic candidate queue: {error}"),
            )
        })?;
        self.candidate_tree_cache
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        self.logs.record_best_effort(
            LogLevelView::Info,
            "queues_cleared",
            "下载队列与自动候选队列已清空。",
            None,
            None,
        );
        Ok(())
    }

    pub(crate) fn clear_completed_downloads(&self) -> Result<i32, AppError> {
        let removed = self.downloads.clear_completed()?;
        if removed > 0 {
            self.logs.record_best_effort(
                LogLevelView::Info,
                "completed_downloads_cleared",
                &format!("已清除 {removed} 条已完成下载记录。"),
                None,
                None,
            );
        }
        Ok(i32::try_from(removed).unwrap_or(i32::MAX))
    }

    pub(crate) fn delete_pending_candidate(
        &self,
        queue_id: i64,
    ) -> Result<Vec<AutomaticCandidateQueueItemView>, AppError> {
        let connection = open_database(&self.database_path)?;
        let candidate = load_loaded_candidate(&connection, queue_id)?.ok_or_else(|| {
            AppError::new(
                "pending_candidate_not_found",
                "The pending candidate no longer exists.",
            )
        })?;
        if candidate.item.status != AutomaticCandidateQueueStatus::Pending {
            return Err(AppError::new(
                "pending_candidate_not_found",
                "Only a pending candidate can be deleted.",
            ));
        }
        let deleted = connection
            .execute(
                "DELETE FROM automatic_candidate_queue WHERE queue_id = ?1",
                [queue_id],
            )
            .map_err(candidate_queue_storage_error)?;
        if deleted == 0 {
            return Err(AppError::new(
                "pending_candidate_not_found",
                "The pending candidate no longer exists.",
            ));
        }
        load_all_candidates(&connection)
    }

    pub(crate) async fn start_automatic_candidate(
        &self,
        queue_id: i64,
    ) -> Result<AutomaticCandidateExecutionView, AppError> {
        let connection = open_database(&self.database_path)?;
        let candidate = load_loaded_candidate(&connection, queue_id)?
            .filter(|candidate| candidate.item.status == AutomaticCandidateQueueStatus::Pending)
            .ok_or_else(|| {
                AppError::new(
                    "pending_candidate_not_found",
                    "The pending candidate no longer exists.",
                )
            })?;
        drop(connection);

        let settings = self
            .settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let library_root = settings.library_root.as_deref().ok_or_else(|| {
            AppError::new(
                "invalid_download_settings",
                "Save a valid Library Root before downloading.",
            )
        })?;
        let library_path = validate_existing_writable_directory(library_root, "Library Root")
            .map_err(download_settings_error)?;
        let target_work_root = library_path.join(&candidate.item.candidate.work_id);
        match fs::symlink_metadata(&target_work_root) {
            Ok(metadata) => {
                let reason = if metadata.is_dir() {
                    format!(
                        "媒体库根目录的直接子目录 {} 已存在，自动任务按已下载作品跳过；不会进入 Overlay Download。",
                        candidate.item.candidate.work_id
                    )
                } else {
                    format!(
                        "媒体库根目录中的精确路径 {} 已存在但不是普通目录，自动任务不会覆盖或进入 Overlay Download。",
                        candidate.item.candidate.work_id
                    )
                };
                return self.automatic_candidate_outcome(
                    queue_id,
                    AutomaticCandidateQueueStatus::Skipped,
                    Some(reason),
                );
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => Err(AppError::new(
                "library_unavailable",
                format!(
                    "Cannot inspect the target Work Root {}: {error}",
                    target_work_root.display()
                ),
            ))?,
        }

        let Some(internal_work_id) = candidate.internal_work_id else {
            return self.automatic_candidate_outcome(
                queue_id,
                AutomaticCandidateQueueStatus::Skipped,
                Some(
                    "候选缺少来源内部 Work ID，无法重新读取 Remote File Tree；请删除后重新刷新候选。"
                        .to_owned(),
                ),
            );
        };
        let tree = match self.catalog.candidate_remote_tree(internal_work_id).await {
            Ok(tree) => tree,
            Err(error) => {
                return self.automatic_candidate_outcome(
                    queue_id,
                    AutomaticCandidateQueueStatus::Failed,
                    Some(format!(
                        "无法重新读取作品的 Remote File Tree，请稍后重试（错误码：{}）。",
                        error.code
                    )),
                );
            }
        };
        if !tree
            .iter()
            .any(|entry| !entry.is_directory && is_audio_path(&entry.path))
        {
            return self.automatic_candidate_outcome(
                queue_id,
                AutomaticCandidateQueueStatus::Skipped,
                Some(
                    "Remote File Tree 中已没有可用的 MP3、WAV 或 FLAC 音频，自动任务已跳过且未创建 Work Root。"
                        .to_owned(),
                ),
            );
        }
        if candidate.tree_fingerprint != candidate_tree_fingerprint(&tree) {
            return self.automatic_candidate_outcome(
                queue_id,
                AutomaticCandidateQueueStatus::Skipped,
                Some(
                    "候选规划后 Remote File Tree 已变化，持久化 Download Selection 不再一致；已跳过且未创建 Work Root。"
                        .to_owned(),
                ),
            );
        }
        if !candidate
            .item
            .planned_selection
            .selected_paths
            .iter()
            .any(|path| is_audio_path(path))
        {
            return self.automatic_candidate_outcome(
                queue_id,
                AutomaticCandidateQueueStatus::Skipped,
                Some(
                    "持久化 Download Selection 中没有 MP3、WAV 或 FLAC 音频，自动任务已跳过且未创建 Work Root。"
                        .to_owned(),
                ),
            );
        }

        let work = work_detail_from_candidate(&candidate.item.candidate, tree);
        let planned_selection = match crate::download::plan_download_selection(
            &work,
            &candidate.item.planned_selection.selected_paths,
        ) {
            Ok(selection) => selection,
            Err(error) => {
                return self.automatic_candidate_outcome(
                    queue_id,
                    AutomaticCandidateQueueStatus::Skipped,
                    Some(format!(
                        "持久化 Download Selection 与最新 Remote File Tree 不一致，未创建 Work Root（错误码：{}）。",
                        error.code
                    )),
                );
            }
        };
        if planned_selection != candidate.item.planned_selection {
            return self.automatic_candidate_outcome(
                queue_id,
                AutomaticCandidateQueueStatus::Skipped,
                Some(
                    "持久化 Download Selection 的文件数量或大小与最新 Remote File Tree 不一致；已跳过且未创建 Work Root。"
                        .to_owned(),
                ),
            );
        }
        let selected_work = crate::download::work_detail_for_selection(
            &work,
            &candidate.item.planned_selection.selected_paths,
        )?;
        let config = self
            .automatic_schedule
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let mut connection = open_database(&self.database_path)?;
        consume_automatic_start_budget(
            &mut connection,
            queue_id,
            &shanghai_day_key(self.clock.now_epoch_seconds()),
            &config,
            candidate.item.planned_selection.selected_size_bytes,
        )?;
        match self.downloads.start(
            selected_work,
            &self.temp_directory,
            &library_path,
            false,
            Some(queue_id),
        ) {
            Ok(task) => {
                let item = load_loaded_candidate(&open_database(&self.database_path)?, queue_id)?
                    .map(|candidate| candidate.item)
                    .ok_or_else(|| {
                        AppError::new(
                            "pending_candidate_not_found",
                            "The pending candidate no longer exists.",
                        )
                    })?;
                Ok(AutomaticCandidateExecutionView {
                    candidate: item,
                    task: Some(task),
                })
            }
            Err(error) => self.automatic_candidate_outcome(
                queue_id,
                AutomaticCandidateQueueStatus::Failed,
                Some(format!(
                    "无法启动自动下载，请稍后重试（错误码：{}）。",
                    error.code
                )),
            ),
        }
    }

    fn automatic_candidate_outcome(
        &self,
        queue_id: i64,
        status: AutomaticCandidateQueueStatus,
        reason: Option<String>,
    ) -> Result<AutomaticCandidateExecutionView, AppError> {
        let candidate = self.update_automatic_candidate_state(queue_id, status, reason, None)?;
        Ok(AutomaticCandidateExecutionView {
            candidate,
            task: None,
        })
    }

    fn persist_pending_candidate(
        &self,
        mut item: AutomaticCandidateQueueItemView,
        internal_work_id: i64,
        tree: &[RemoteFileEntry],
    ) -> Result<PersistPendingCandidateOutcome, AppError> {
        let tree_fingerprint = candidate_tree_fingerprint(tree);
        let mut connection = open_database(&self.database_path)?;
        let transaction = connection
            .transaction()
            .map_err(candidate_queue_storage_error)?;
        let placeholder = serde_json::to_string(&StoredAutomaticCandidateQueueItem {
            internal_work_id,
            item: item.clone(),
            tree_fingerprint: tree_fingerprint.clone(),
        })
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot serialize a pending candidate: {error}"),
            )
        })?;
        let inserted = transaction
            .execute(
                "INSERT OR IGNORE INTO automatic_candidate_queue
                    (work_id, payload_json, created_at)
                 VALUES (?1, ?2, unixepoch())",
                [item.candidate.work_id.as_str(), placeholder.as_str()],
            )
            .map_err(candidate_queue_storage_error)?;
        if inserted == 0 {
            let existing = load_loaded_candidates(&transaction)?
                .into_iter()
                .find(|candidate| candidate.item.candidate.work_id == item.candidate.work_id)
                .ok_or_else(|| {
                    AppError::new(
                        "database_unavailable",
                        "The duplicate automatic candidate could not be loaded.",
                    )
                })?;
            transaction
                .commit()
                .map_err(candidate_queue_storage_error)?;
            return Ok(PersistPendingCandidateOutcome::Existing(
                existing.item.status,
            ));
        }
        item.queue_id = transaction.last_insert_rowid();
        let payload = serde_json::to_string(&StoredAutomaticCandidateQueueItem {
            internal_work_id,
            item: item.clone(),
            tree_fingerprint,
        })
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot serialize a pending candidate: {error}"),
            )
        })?;
        transaction
            .execute(
                "UPDATE automatic_candidate_queue SET payload_json = ?1 WHERE queue_id = ?2",
                rusqlite::params![payload, item.queue_id],
            )
            .map_err(candidate_queue_storage_error)?;
        transaction
            .commit()
            .map_err(candidate_queue_storage_error)?;
        Ok(PersistPendingCandidateOutcome::Inserted)
    }

    fn update_automatic_candidate_state(
        &self,
        queue_id: i64,
        status: AutomaticCandidateQueueStatus,
        reason: Option<String>,
        task_id: Option<String>,
    ) -> Result<AutomaticCandidateQueueItemView, AppError> {
        update_automatic_candidate_state(&self.database_path, queue_id, status, reason, task_id)
    }

    async fn scan_automatic_sources_for_planning(
        &self,
    ) -> Result<(Vec<PlanningObservation>, Vec<AutomaticSourceResultView>), AppError> {
        let configs = self
            .automatic_sources
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let playlist_sources = self
            .playlist_sources
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let saved_search_rules = self
            .saved_search_rules
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let mut credentials = self.account.credentials();
        let connection = open_database(&self.database_path)?;
        let global_rules = load_exclusion_rules(&connection)?
            .iter()
            .map(normalized_rule_from_view)
            .collect::<Vec<_>>();
        let mut observations = Vec::new();
        let mut source_results = Vec::new();

        for config in configs {
            let (source_key, source_label) = automatic_source_identity(config.kind);
            if !config.enabled {
                source_results.push(AutomaticSourceResultView {
                    kind: config.kind,
                    source_key,
                    source_label,
                    state: AutomaticSourcePreviewState::Disabled,
                    error_code: None,
                    message: None,
                    candidate_count: 0,
                });
                continue;
            }
            let mut source_rules = global_rules.clone();
            append_supplemental_rules(&mut source_rules, config.filters.exclusion_rules.clone())?;
            let scan = match config.kind {
                AutomaticSourceKind::Popular => {
                    self.automatic_source_service.scan_popular(&config).await
                }
                AutomaticSourceKind::AllWorks => {
                    self.automatic_source_service.scan_all_works(&config).await
                }
                AutomaticSourceKind::Recommended => {
                    let Some(credentials) = credentials.as_ref() else {
                        source_results.push(AutomaticSourceResultView {
                            kind: config.kind,
                            source_key,
                            source_label,
                            state: AutomaticSourcePreviewState::LoginRequired,
                            error_code: Some("login_required".to_owned()),
                            message: Some("个性化推荐需要有效的 ASMR.one 登录会话。".to_owned()),
                            candidate_count: 0,
                        });
                        continue;
                    };
                    self.automatic_source_service
                        .scan_recommended(&config, credentials)
                        .await
                }
                AutomaticSourceKind::Playlist | AutomaticSourceKind::SavedSearch => {
                    unreachable!("playlist and saved search sources use dedicated tables")
                }
            };
            match scan {
                Ok(scanned) => {
                    let candidate_count = i32::try_from(scanned.len()).unwrap_or(i32::MAX);
                    observations.extend(scanned.into_iter().map(|candidate| PlanningObservation {
                        source: config.kind,
                        source_key: source_key.clone(),
                        source_label: source_label.clone(),
                        candidate,
                        rules: source_rules.clone(),
                    }));
                    source_results.push(AutomaticSourceResultView {
                        kind: config.kind,
                        source_key,
                        source_label,
                        state: AutomaticSourcePreviewState::Ready,
                        error_code: None,
                        message: None,
                        candidate_count,
                    });
                }
                Err(error) => {
                    let kind = error.kind;
                    let mut message = automatic_source_error_message(kind).to_owned();
                    if config.kind == AutomaticSourceKind::Recommended
                        && kind == AutomaticSourceErrorKind::LoginRequired
                    {
                        if let Err(cleanup_error) = self.mark_login_expired() {
                            message.push_str(&format!(
                                "；会话已暂停，但无法清除本地凭据（错误码：{}）。",
                                cleanup_error.code
                            ));
                        }
                        credentials = None;
                    }
                    source_results.push(AutomaticSourceResultView {
                        kind: config.kind,
                        source_key,
                        source_label,
                        state: source_preview_state(kind),
                        error_code: Some(automatic_source_error_code(kind).to_owned()),
                        message: Some(message),
                        candidate_count: 0,
                    });
                }
            }
        }

        let mut playlist_paused_message: Option<String> = None;
        for playlist in playlist_sources {
            let source_key = format!("playlist:{}", playlist.playlist_id);
            let source_label = playlist.name_snapshot.clone();
            let mut source_rules = global_rules.clone();
            append_supplemental_rules(&mut source_rules, playlist.filters.exclusion_rules.clone())?;
            let Some(active_credentials) = credentials.as_ref() else {
                source_results.push(AutomaticSourceResultView {
                    kind: AutomaticSourceKind::Playlist,
                    source_key,
                    source_label,
                    state: AutomaticSourcePreviewState::LoginRequired,
                    error_code: Some("login_required".to_owned()),
                    message: Some(playlist_paused_message.clone().unwrap_or_else(|| {
                        "播放列表/收藏夹来源需要有效的 ASMR.one 登录会话。".to_owned()
                    })),
                    candidate_count: 0,
                });
                continue;
            };
            if playlist_paused_message.is_some() {
                source_results.push(AutomaticSourceResultView {
                    kind: AutomaticSourceKind::Playlist,
                    source_key,
                    source_label,
                    state: AutomaticSourcePreviewState::LoginRequired,
                    error_code: Some("login_required".to_owned()),
                    message: playlist_paused_message.clone(),
                    candidate_count: 0,
                });
                continue;
            }
            match self
                .automatic_source_service
                .scan_playlist(&playlist, active_credentials)
                .await
            {
                Ok(scanned) => {
                    let candidate_count = i32::try_from(scanned.len()).unwrap_or(i32::MAX);
                    observations.extend(scanned.into_iter().map(|candidate| PlanningObservation {
                        source: AutomaticSourceKind::Playlist,
                        source_key: source_key.clone(),
                        source_label: source_label.clone(),
                        candidate,
                        rules: source_rules.clone(),
                    }));
                    source_results.push(AutomaticSourceResultView {
                        kind: AutomaticSourceKind::Playlist,
                        source_key,
                        source_label,
                        state: AutomaticSourcePreviewState::Ready,
                        error_code: None,
                        message: None,
                        candidate_count,
                    });
                }
                Err(error) => {
                    let kind = error.kind;
                    let mut message = automatic_source_error_message(kind).to_owned();
                    if kind == AutomaticSourceErrorKind::LoginRequired {
                        if let Err(cleanup_error) = self.mark_login_expired() {
                            message.push_str(&format!(
                                "；会话已暂停，但无法清除本地凭据（错误码：{}）。",
                                cleanup_error.code
                            ));
                        }
                        playlist_paused_message = Some(message.clone());
                        credentials = None;
                    }
                    source_results.push(AutomaticSourceResultView {
                        kind: AutomaticSourceKind::Playlist,
                        source_key,
                        source_label,
                        state: source_preview_state(kind),
                        error_code: Some(automatic_source_error_code(kind).to_owned()),
                        message: Some(message),
                        candidate_count: 0,
                    });
                }
            }
        }

        for rule in saved_search_rules {
            let source_key = format!("saved-search:{}", rule.id);
            let source_label = rule.name.clone();
            if !rule.enabled {
                source_results.push(AutomaticSourceResultView {
                    kind: AutomaticSourceKind::SavedSearch,
                    source_key,
                    source_label,
                    state: AutomaticSourcePreviewState::Disabled,
                    error_code: None,
                    message: None,
                    candidate_count: 0,
                });
                continue;
            }
            let mut source_rules = global_rules.clone();
            append_supplemental_rules(&mut source_rules, rule.filters.exclusion_rules.clone())?;
            match self.automatic_source_service.scan_saved_search(&rule).await {
                Ok(scanned) => {
                    let candidate_count = i32::try_from(scanned.len()).unwrap_or(i32::MAX);
                    observations.extend(scanned.into_iter().map(|candidate| PlanningObservation {
                        source: AutomaticSourceKind::SavedSearch,
                        source_key: source_key.clone(),
                        source_label: source_label.clone(),
                        candidate,
                        rules: source_rules.clone(),
                    }));
                    source_results.push(AutomaticSourceResultView {
                        kind: AutomaticSourceKind::SavedSearch,
                        source_key,
                        source_label,
                        state: AutomaticSourcePreviewState::Ready,
                        error_code: None,
                        message: None,
                        candidate_count,
                    });
                }
                Err(error) => source_results.push(AutomaticSourceResultView {
                    kind: AutomaticSourceKind::SavedSearch,
                    source_key,
                    source_label,
                    state: source_preview_state(error.kind),
                    error_code: Some(automatic_source_error_code(error.kind).to_owned()),
                    message: Some(automatic_source_error_message(error.kind).to_owned()),
                    candidate_count: 0,
                }),
            }
        }

        Ok((observations, source_results))
    }

    async fn plan_automatic_candidates(
        &self,
        observations: Vec<PlanningObservation>,
        sources: Vec<AutomaticSourceResultView>,
    ) -> Result<AutomaticPlanningResult, AppError> {
        let existing_candidates = {
            let connection = open_database(&self.database_path)?;
            load_all_candidates(&connection)?
        };
        let existing_by_work_id = existing_candidates
            .into_iter()
            .map(|item| (item.candidate.work_id.clone(), item))
            .collect::<HashMap<_, _>>();
        let settings = self
            .settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let mut seen_work_ids = HashSet::new();
        let mut planned = Vec::new();
        let mut skipped = Vec::new();

        for observation in observations {
            let internal_work_id = observation.candidate.internal_work_id;
            let rules = observation.rules;
            let mut view = candidate_view(
                observation.source,
                observation.source_key,
                observation.source_label,
                observation.candidate,
            );
            let work_id = view.work_id.clone();

            if view.status != AutomaticCandidateStatus::Included {
                let reason = if view.filter_reasons.is_empty() {
                    "该作品未通过来源筛选。".to_owned()
                } else {
                    view.filter_reasons
                        .iter()
                        .map(|reason| reason.message.as_str())
                        .collect::<Vec<_>>()
                        .join("；")
                };
                skipped.push(AutomaticCandidateSkipView {
                    candidate: view,
                    kind: AutomaticCandidateSkipKind::Filtered,
                    reason,
                });
                continue;
            }
            if let Some(existing) = existing_by_work_id.get(&work_id) {
                skipped.push(AutomaticCandidateSkipView {
                    reason: format!(
                        "该 Work ID 已有{}候选，既有状态、payload 和任务关联保持不变。",
                        automatic_candidate_queue_status_label(existing.status)
                    ),
                    candidate: view,
                    kind: AutomaticCandidateSkipKind::Duplicate,
                });
                continue;
            }

            match check_downloaded_work(settings.library_root.as_deref(), &work_id) {
                DownloadedWorkCheck::Unavailable(reason) => {
                    skipped.push(AutomaticCandidateSkipView {
                        candidate: view,
                        kind: AutomaticCandidateSkipKind::LibraryUnavailable,
                        reason,
                    });
                    continue;
                }
                DownloadedWorkCheck::Downloaded => {
                    skipped.push(AutomaticCandidateSkipView {
                        reason: format!(
                            "媒体库根目录的直接子目录 {work_id} 已存在，按已下载作品跳过。"
                        ),
                        candidate: view,
                        kind: AutomaticCandidateSkipKind::AlreadyDownloaded,
                    });
                    continue;
                }
                DownloadedWorkCheck::NotDownloaded => {}
            }

            let tree = match self.candidate_remote_tree_cached(internal_work_id).await {
                Ok(tree) => tree,
                Err(error) => {
                    skipped.push(AutomaticCandidateSkipView {
                        reason: format!(
                            "无法读取作品的 Remote File Tree（错误码：{}）。",
                            error.code
                        ),
                        candidate: view,
                        kind: AutomaticCandidateSkipKind::PlanningUnavailable,
                    });
                    continue;
                }
            };
            view.excluded_files = excluded_candidate_files(&tree, &rules);
            let work = work_detail_from_candidate(&view, tree.clone());

            match crate::download::plan_audio_priority_selection_with_exclusions(&work, &rules) {
                Ok(planned_selection) => {
                    if !seen_work_ids.insert(work_id.clone()) {
                        skipped.push(AutomaticCandidateSkipView {
                            reason: format!(
                                "本作品已由先扫描到的来源加入本次候选，{} 的后续出现按重复记录。",
                                view.source_label
                            ),
                            candidate: view,
                            kind: AutomaticCandidateSkipKind::Duplicate,
                        });
                        continue;
                    }
                    view.estimated_size_bytes = Some(planned_selection.selected_size_bytes);
                    view.size_basis = CandidateSizeBasis::PlannedSelection;
                    planned.push(PlannedAutomaticCandidate {
                        view,
                        internal_work_id,
                        tree,
                        planned_selection,
                    });
                }
                Err(error) if error.code == "no_audio_format_available" => {
                    let (kind, reason) = classify_unavailable_audio(&tree, &rules);
                    view.status = AutomaticCandidateStatus::Excluded;
                    skipped.push(AutomaticCandidateSkipView {
                        candidate: view,
                        kind,
                        reason,
                    });
                }
                Err(error) => {
                    skipped.push(AutomaticCandidateSkipView {
                        reason: format!(
                            "无法生成自动 Download Selection（错误码：{}）。",
                            error.code
                        ),
                        candidate: view,
                        kind: AutomaticCandidateSkipKind::PlanningUnavailable,
                    });
                }
            }
        }

        Ok(AutomaticPlanningResult {
            planned,
            skipped,
            sources,
        })
    }

    pub(crate) fn save_playlist_sources(
        &self,
        sources: Vec<PlaylistSourceConfigView>,
    ) -> Result<Vec<PlaylistSourceConfigView>, AppError> {
        let sources = normalize_playlist_sources(sources)?;
        let connection = open_database(&self.database_path)?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin saving playlist sources: {error}"),
            )
        })?;
        transaction
            .execute("DELETE FROM playlist_sources", [])
            .map_err(playlist_source_storage_error)?;
        for source in &sources {
            let config_json = serde_json::to_string(source).map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot serialize a playlist source: {error}"),
                )
            })?;
            transaction
                .execute(
                    "INSERT INTO playlist_sources
                     (playlist_id, name_snapshot, max_pages, config_json)
                     VALUES (?1, ?2, ?3, ?4)",
                    rusqlite::params![
                        source.playlist_id,
                        source.name_snapshot,
                        source.max_pages,
                        config_json
                    ],
                )
                .map_err(playlist_source_storage_error)?;
        }
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot commit playlist sources: {error}"),
            )
        })?;
        *self
            .playlist_sources
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = sources.clone();
        Ok(sources)
    }

    pub(crate) fn create_saved_search_rule(
        &self,
        input: SavedSearchRuleInputView,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        let input = normalize_saved_search_rule_input(input)?;
        let config_json = serde_json::to_string(&input).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot serialize a Saved Search Rule: {error}"),
            )
        })?;
        let connection = open_database(&self.database_path)?;
        connection
            .execute(
                "INSERT INTO saved_search_rules (config_json) VALUES (?1)",
                [&config_json],
            )
            .map_err(saved_search_rule_storage_error)?;
        let rules = load_saved_search_rules(&connection)?;
        *self
            .saved_search_rules
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = rules.clone();
        Ok(rules)
    }

    pub(crate) fn update_saved_search_rule(
        &self,
        id: i64,
        input: SavedSearchRuleInputView,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        let input = normalize_saved_search_rule_input(input)?;
        let config_json = serde_json::to_string(&input).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot serialize a Saved Search Rule: {error}"),
            )
        })?;
        let connection = open_database(&self.database_path)?;
        let updated = connection
            .execute(
                "UPDATE saved_search_rules SET config_json = ?1 WHERE id = ?2",
                rusqlite::params![config_json, id],
            )
            .map_err(saved_search_rule_storage_error)?;
        if updated == 0 {
            return Err(AppError::new(
                "saved_search_rule_not_found",
                "The Saved Search Rule no longer exists.",
            ));
        }
        let rules = load_saved_search_rules(&connection)?;
        *self
            .saved_search_rules
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = rules.clone();
        Ok(rules)
    }

    pub(crate) fn set_saved_search_rule_enabled(
        &self,
        id: i64,
        enabled: bool,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        let connection = open_database(&self.database_path)?;
        let current = load_saved_search_rules(&connection)?
            .into_iter()
            .find(|rule| rule.id == id)
            .ok_or_else(|| {
                AppError::new(
                    "saved_search_rule_not_found",
                    "The Saved Search Rule no longer exists.",
                )
            })?;
        let input = SavedSearchRuleInputView {
            name: current.name,
            enabled,
            keywords: current.keywords,
            top_n: current.top_n,
            page_start: current.page_start,
            page_end: current.page_end,
            filters: current.filters,
        };
        self.update_saved_search_rule(id, input)
    }

    pub(crate) fn delete_saved_search_rule(
        &self,
        id: i64,
    ) -> Result<Vec<SavedSearchRuleView>, AppError> {
        let connection = open_database(&self.database_path)?;
        connection
            .execute("DELETE FROM saved_search_rules WHERE id = ?1", [id])
            .map_err(saved_search_rule_storage_error)?;
        let rules = load_saved_search_rules(&connection)?;
        *self
            .saved_search_rules
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = rules.clone();
        Ok(rules)
    }

    pub(crate) fn exclusion_rules(&self) -> Result<Vec<ExclusionRuleView>, AppError> {
        let connection = open_database(&self.database_path)?;
        load_exclusion_rules(&connection)
    }

    pub(crate) fn add_exclusion_rule(
        &self,
        rule: ExclusionRuleInput,
    ) -> Result<Vec<ExclusionRuleView>, AppError> {
        let rule = normalize_exclusion_rule(&rule)?;
        let connection = open_database(&self.database_path)?;
        connection
            .execute(
                "INSERT INTO exclusion_rules (rule_kind, value) VALUES (?1, ?2)",
                [rule_kind_storage(rule.kind), rule.value.as_str()],
            )
            .map_err(exclusion_rule_storage_error)?;
        load_exclusion_rules(&connection)
    }

    pub(crate) fn update_exclusion_rule(
        &self,
        id: i64,
        rule: ExclusionRuleInput,
    ) -> Result<Vec<ExclusionRuleView>, AppError> {
        let rule = normalize_exclusion_rule(&rule)?;
        let connection = open_database(&self.database_path)?;
        let updated = connection
            .execute(
                "UPDATE exclusion_rules SET rule_kind = ?1, value = ?2 WHERE id = ?3",
                rusqlite::params![rule_kind_storage(rule.kind), rule.value, id],
            )
            .map_err(exclusion_rule_storage_error)?;
        if updated == 0 {
            return Err(AppError::new(
                "exclusion_rule_not_found",
                "The exclusion rule no longer exists.",
            ));
        }
        load_exclusion_rules(&connection)
    }

    pub(crate) fn delete_exclusion_rule(
        &self,
        id: i64,
    ) -> Result<Vec<ExclusionRuleView>, AppError> {
        let connection = open_database(&self.database_path)?;
        connection
            .execute("DELETE FROM exclusion_rules WHERE id = ?1", [id])
            .map_err(exclusion_rule_storage_error)?;
        load_exclusion_rules(&connection)
    }

    pub(crate) fn plan_manual_download_defaults(
        &self,
        work: WorkDetail,
        supplemental_rules: Vec<ExclusionRuleInput>,
    ) -> Result<crate::api::ManualSelectionPlanView, AppError> {
        let connection = open_database(&self.database_path)?;
        let mut rules = load_exclusion_rules(&connection)?
            .iter()
            .map(normalized_rule_from_view)
            .collect::<Vec<_>>();
        append_supplemental_rules(&mut rules, supplemental_rules)?;
        crate::download::plan_manual_selection_with_exclusions(&work, &rules)
    }

    pub(crate) fn plan_audio_priority_download(
        &self,
        work: WorkDetail,
        supplemental_rules: Vec<ExclusionRuleInput>,
    ) -> Result<crate::api::DownloadSelectionPlan, AppError> {
        let connection = open_database(&self.database_path)?;
        let mut rules = load_exclusion_rules(&connection)?
            .iter()
            .map(normalized_rule_from_view)
            .collect::<Vec<_>>();
        append_supplemental_rules(&mut rules, supplemental_rules)?;
        crate::download::plan_audio_priority_selection_with_exclusions(&work, &rules)
    }

    pub(crate) fn login(&self, name: String, password: String) -> Result<AccountView, AppError> {
        self.account.login(name, password)
    }

    pub(crate) fn logout(&self) -> Result<AccountView, AppError> {
        self.account.logout()
    }

    pub(crate) async fn resolve_work(&self, input: String) -> Result<WorkDetail, AppError> {
        self.catalog.resolve_work(&input).await
    }

    pub(crate) async fn search_works(&self, query: String) -> Result<Vec<WorkSummary>, AppError> {
        self.catalog.search_works(&query).await
    }

    pub(crate) async fn search_works_page(
        &self,
        query: String,
        page: i32,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.catalog.search_works_page(&query, page.max(1)).await
    }

    pub(crate) fn library_storage_info(&self, path: &str) -> LibraryStorageInfoView {
        let trimmed = path.trim();
        if trimmed.is_empty() {
            return LibraryStorageInfoView {
                exists: false,
                available_bytes: None,
                downloaded_work_count: 0,
            };
        }
        let dir = Path::new(trimmed);
        if !dir.is_dir() {
            return LibraryStorageInfoView {
                exists: false,
                available_bytes: None,
                downloaded_work_count: 0,
            };
        }
        let available_bytes = crate::download::available_space(dir)
            .ok()
            .and_then(|bytes| i64::try_from(bytes).ok());
        let mut count: usize = 0;
        let is_work_root_folder_name = |name: &str| -> bool {
            let bytes = name.as_bytes();
            if bytes.len() < 3 {
                return false;
            }
            let prefix_ok = (bytes[0].eq_ignore_ascii_case(&b'R')
                || bytes[0].eq_ignore_ascii_case(&b'V')
                || bytes[0].eq_ignore_ascii_case(&b'B'))
                && bytes[1].eq_ignore_ascii_case(&b'J');
            prefix_ok && bytes[2..].iter().all(|b| b.is_ascii_digit())
        };
        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                if !entry.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                    continue;
                }
                let name = entry.file_name();
                if let Some(text) = name.to_str()
                    && is_work_root_folder_name(text)
                {
                    count = count.saturating_add(1);
                }
            }
        }
        let downloaded_work_count = i32::try_from(count).unwrap_or(i32::MAX);
        LibraryStorageInfoView {
            exists: true,
            available_bytes,
            downloaded_work_count,
        }
    }

    pub(crate) async fn browse_all_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.catalog.browse_all_works(page, subtitle_only).await
    }

    pub(crate) async fn browse_popular_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        let config = discovery_feed_config(AutomaticSourceKind::Popular, page, subtitle_only);
        let candidates = self
            .automatic_source_service
            .scan_popular(&config)
            .await
            .map_err(|error| map_automatic_source_error(error.kind, error.detail))?;
        Ok(candidates
            .into_iter()
            .map(candidate_to_work_summary)
            .collect())
    }

    pub(crate) async fn browse_recommended_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        let credentials = self.account.credentials().ok_or_else(|| {
            AppError::new("login_required", "个性化推荐需要先登录 ASMR.one 账号。")
        })?;
        let config = discovery_feed_config(AutomaticSourceKind::Recommended, page, subtitle_only);
        let candidates = self
            .automatic_source_service
            .scan_recommended(&config, &credentials)
            .await
            .map_err(|error| {
                if error.kind == AutomaticSourceErrorKind::LoginRequired {
                    let _ = self.mark_login_expired();
                }
                map_automatic_source_error(error.kind, error.detail)
            })?;
        Ok(candidates
            .into_iter()
            .map(candidate_to_work_summary)
            .collect())
    }

    pub(crate) fn subscribe_download_tasks(
        &self,
        sink: StreamSink<DownloadTaskView>,
    ) -> Result<(), AppError> {
        self.downloads.subscribe(sink)
    }

    pub(crate) fn start_selected_manual_download(
        &self,
        work: WorkDetail,
        selected_paths: Vec<String>,
    ) -> Result<DownloadTaskView, AppError> {
        let plan = crate::download::plan_download_selection(&work, &selected_paths)?;
        let selected_work =
            crate::download::work_detail_for_selection(&work, &plan.selected_paths)?;
        self.start_manual_download(selected_work)
    }

    pub(crate) fn start_manual_download(
        &self,
        work: WorkDetail,
    ) -> Result<DownloadTaskView, AppError> {
        let settings = self
            .settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let library_root = settings.library_root.as_deref().ok_or_else(|| {
            AppError::new(
                "invalid_download_settings",
                "Save a valid Library Root before downloading.",
            )
        })?;
        let library_path = validate_existing_writable_directory(library_root, "Library Root")
            .map_err(download_settings_error)?;
        self.downloads
            .start(work, &self.temp_directory, &library_path, true, None)
    }

    pub(crate) fn download_task(&self, task_id: &str) -> Option<DownloadTaskView> {
        self.downloads.task(task_id)
    }

    pub(crate) fn download_tasks(&self) -> Vec<DownloadTaskView> {
        self.downloads.tasks()
    }

    pub(crate) fn pause_download(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.downloads.pause(task_id)
    }

    pub(crate) fn resume_download(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.downloads.resume(task_id)
    }

    pub(crate) fn restart_download(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.downloads.restart(task_id)
    }

    pub(crate) fn cancel_download(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.downloads.cancel(task_id)
    }

    pub(crate) fn cleanup_download_staging(
        &self,
        task_id: &str,
    ) -> Result<DownloadTaskView, AppError> {
        self.downloads.cleanup_staging(task_id)
    }

    async fn candidate_remote_tree_cached(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        if let Some(tree) = self
            .candidate_tree_cache
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(&internal_work_id)
            .cloned()
        {
            return Ok(tree);
        }
        let tree = self.catalog.candidate_remote_tree(internal_work_id).await?;
        self.candidate_tree_cache
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(internal_work_id, tree.clone());
        Ok(tree)
    }

    pub(crate) fn save_settings(
        &self,
        library_root: String,
        _finalize_directory: String,
    ) -> Result<AppSnapshot, AppError> {
        let library_root = library_root.trim().to_owned();
        let absolute_library = absolute_configured_path(&library_root, "Library Root")?;
        let absolute_data = std::path::absolute(&self.data_directory).map_err(|error| {
            AppError::new(
                "storage_unavailable",
                format!("Cannot resolve application data storage: {error}"),
            )
        })?;
        if absolute_data.starts_with(&absolute_library) {
            return Err(AppError::new(
                "invalid_library_root",
                "The Library Root cannot contain the application data directory.",
            ));
        }

        let library_path = validate_configured_directory(Path::new(&library_root), "Library Root")?;
        let canonical_data = fs::canonicalize(&self.data_directory).map_err(|error| {
            AppError::new(
                "storage_unavailable",
                format!("Cannot resolve application data storage: {error}"),
            )
        })?;

        if canonical_data.starts_with(&library_path) {
            return Err(AppError::new(
                "invalid_library_root",
                "The Library Root cannot contain the application data directory.",
            ));
        }

        let current_settings = self
            .settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        let settings = SettingsView {
            library_root: Some(library_root),
            finalize_directory: None,
            download: current_settings.download,
            auto_start_enabled: current_settings.auto_start_enabled,
            notifications_enabled: current_settings.notifications_enabled,
            log_retention_days: current_settings.log_retention_days,
        };
        let connection = open_database(&self.database_path)?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin saving settings: {error}"),
            )
        })?;
        transaction
            .execute(
                "INSERT INTO app_settings (key, value) VALUES ('library_root', ?1)
                 ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                [settings.library_root.as_deref().unwrap_or_default()],
            )
            .and_then(|_| {
                transaction.execute(
                    "INSERT INTO app_settings (key, value) VALUES ('finalize_directory', ?1)
                     ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    [""],
                )
            })
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot save application settings: {error}"),
                )
            })?;
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot commit application settings: {error}"),
            )
        })?;

        *self
            .settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = settings;
        Ok(self.snapshot())
    }

    pub(crate) fn save_download_settings(
        &self,
        download: DownloadSettingsView,
    ) -> Result<AppSnapshot, AppError> {
        validate_download_settings(&download)?;
        let connection = open_database(&self.database_path)?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin saving download settings: {error}"),
            )
        })?;
        for (key, value) in download_setting_values(&download) {
            transaction
                .execute(
                    "INSERT INTO app_settings (key, value) VALUES (?1, ?2)
                     ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    [key, value.as_str()],
                )
                .map_err(|error| {
                    AppError::new(
                        "database_unavailable",
                        format!("Cannot save download settings: {error}"),
                    )
                })?;
        }
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot commit download settings: {error}"),
            )
        })?;

        self.settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .download = download.clone();
        *self
            .download_settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = download;
        self.downloads.schedule()?;
        Ok(self.snapshot())
    }

    pub(crate) fn save_desktop_preferences(
        &self,
        auto_start_enabled: bool,
        notifications_enabled: bool,
        log_retention_days: i32,
    ) -> Result<AppSnapshot, AppError> {
        validate_retention_days(log_retention_days)?;
        let connection = open_database(&self.database_path)?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin saving desktop preferences: {error}"),
            )
        })?;
        for (key, value) in [
            ("auto_start_enabled", bool_storage(auto_start_enabled)),
            ("notifications_enabled", bool_storage(notifications_enabled)),
            ("log_retention_days", log_retention_days.to_string()),
        ] {
            transaction
                .execute(
                    "INSERT INTO app_settings (key, value) VALUES (?1, ?2)
                     ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    [key, value.as_str()],
                )
                .map_err(|error| {
                    AppError::new(
                        "database_unavailable",
                        format!("Cannot save desktop preferences: {error}"),
                    )
                })?;
        }
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot commit desktop preferences: {error}"),
            )
        })?;
        {
            let mut settings = self
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            settings.auto_start_enabled = auto_start_enabled;
            settings.notifications_enabled = notifications_enabled;
            settings.log_retention_days = log_retention_days;
        }
        Ok(self.snapshot())
    }

    pub(crate) fn apply_log_retention(&self, days: i32) -> Result<AppSnapshot, AppError> {
        validate_retention_days(days)?;
        let (auto_start_enabled, notifications_enabled) = {
            let settings = self
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            (settings.auto_start_enabled, settings.notifications_enabled)
        };
        let snapshot =
            self.save_desktop_preferences(auto_start_enabled, notifications_enabled, days)?;
        self.logs.apply_retention(days)?;
        Ok(snapshot)
    }

    pub(crate) fn append_log(
        &self,
        level: LogLevelView,
        event_code: String,
        message: String,
        task_id: Option<String>,
        work_id: Option<String>,
    ) -> Result<i64, AppError> {
        self.logs.record_at(
            level,
            &event_code,
            &message,
            task_id.as_deref(),
            work_id.as_deref(),
            system_time_epoch_seconds(),
        )
    }

    pub(crate) fn query_logs(&self, query: LogQueryView) -> Result<LogPageView, AppError> {
        self.logs.query(query)
    }

    pub(crate) fn flush_logs(&self) -> Result<(), AppError> {
        self.logs.flush()
    }

    pub(crate) fn notification_delivery_contains(&self, dedupe_key: &str) -> bool {
        let Ok(connection) = open_database(&self.database_path) else {
            return false;
        };
        connection
            .query_row(
                "SELECT 1 FROM notification_delivery_state
                 WHERE dedupe_key = ?1
                   AND (delivered_at_epoch_seconds IS NOT NULL
                        OR suppressed_at_epoch_seconds IS NOT NULL)",
                [dedupe_key],
                |_| Ok(()),
            )
            .optional()
            .ok()
            .flatten()
            .is_some()
    }

    pub(crate) fn mark_notification_delivered(
        &self,
        dedupe_key: &str,
        at_epoch_seconds: i64,
    ) -> Result<(), AppError> {
        let connection = open_database(&self.database_path)?;
        connection
            .execute(
                "INSERT INTO notification_delivery_state
                    (dedupe_key, delivered_at_epoch_seconds, suppressed_at_epoch_seconds, updated_at_epoch_seconds)
                 VALUES (?1, ?2, NULL, ?2)
                 ON CONFLICT(dedupe_key) DO UPDATE SET
                    delivered_at_epoch_seconds = excluded.delivered_at_epoch_seconds,
                    suppressed_at_epoch_seconds = NULL,
                    updated_at_epoch_seconds = excluded.updated_at_epoch_seconds",
                params![dedupe_key, at_epoch_seconds],
            )
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot mark notification delivery: {error}"),
                )
            })?;
        Ok(())
    }

    pub(crate) fn mark_notification_suppressed(
        &self,
        dedupe_key: &str,
        at_epoch_seconds: i64,
    ) -> Result<(), AppError> {
        let connection = open_database(&self.database_path)?;
        connection
            .execute(
                "INSERT INTO notification_delivery_state
                    (dedupe_key, delivered_at_epoch_seconds, suppressed_at_epoch_seconds, updated_at_epoch_seconds)
                 VALUES (?1, NULL, ?2, ?2)
                 ON CONFLICT(dedupe_key) DO UPDATE SET
                    suppressed_at_epoch_seconds = COALESCE(
                        notification_delivery_state.suppressed_at_epoch_seconds,
                        excluded.suppressed_at_epoch_seconds
                    ),
                    updated_at_epoch_seconds = excluded.updated_at_epoch_seconds",
                params![dedupe_key, at_epoch_seconds],
            )
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot mark suppressed notification: {error}"),
                )
            })?;
        Ok(())
    }

    fn mark_login_expired(&self) -> Result<(), AppError> {
        let result = self.account.mark_login_expired();
        if result.is_ok() {
            self.logs.record_best_effort(
                LogLevelView::Warning,
                "account_login_expired",
                "ASMR.one 登录已失效；推荐和账户来源将暂停。",
                None,
                None,
            );
        }
        result
    }

    pub(crate) fn shutdown(&self) -> Result<ShutdownReportView, AppError> {
        let _shutdown_guard = self
            .shutdown_lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if self.shutdown_complete.load(Ordering::SeqCst) {
            return Ok(ShutdownReportView {
                scheduler_stopped: true,
                active_downloads_paused: 0,
                active_downloads_finished: true,
                staging_preserved: true,
                idempotent_replay: true,
            });
        }

        self.shutdown_requested.store(true, Ordering::SeqCst);
        self.logs.record_best_effort(
            LogLevelView::Info,
            "application_shutdown_started",
            "应用正在停止后台调度和活动下载。",
            None,
            None,
        );
        let scheduler_stopped = self.stop_scheduler(Duration::from_secs(5));
        let active_downloads_paused = self.downloads.begin_shutdown();
        let active_downloads_finished = self.downloads.wait_for_idle(Duration::from_secs(5));
        self.logs.record_best_effort(
            if active_downloads_finished {
                LogLevelView::Info
            } else {
                LogLevelView::Warning
            },
            "application_shutdown_finished",
            &format!(
                "调度线程已停止：{}；暂停活动下载：{}；下载线程已结束：{}；暂存文件已保留。",
                scheduler_stopped, active_downloads_paused, active_downloads_finished
            ),
            None,
            None,
        );
        let _ = self.logs.flush();
        self.shutdown_complete.store(true, Ordering::SeqCst);
        Ok(ShutdownReportView {
            scheduler_stopped,
            active_downloads_paused: i32::try_from(active_downloads_paused).unwrap_or(i32::MAX),
            active_downloads_finished,
            staging_preserved: true,
            idempotent_replay: false,
        })
    }

    fn stop_scheduler(&self, timeout: Duration) -> bool {
        let handle = self
            .scheduler_thread
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .take();
        let Some(handle) = handle else {
            return true;
        };
        let (sender, receiver) = mpsc::channel();
        let _ = std::thread::Builder::new()
            .name("asmr-schedule-stop".to_owned())
            .spawn(move || {
                let _ = sender.send(handle.join().is_ok());
            });
        receiver.recv_timeout(timeout).unwrap_or(false)
    }
}

fn bool_storage(value: bool) -> String {
    if value { "1" } else { "0" }.to_owned()
}

fn automatic_source_identity(kind: AutomaticSourceKind) -> (String, String) {
    match kind {
        AutomaticSourceKind::Popular => ("popular".to_owned(), "热门".to_owned()),
        AutomaticSourceKind::Recommended => ("recommended".to_owned(), "推荐".to_owned()),
        AutomaticSourceKind::AllWorks => ("all-works".to_owned(), "全部作品".to_owned()),
        AutomaticSourceKind::Playlist => ("playlist".to_owned(), "播放列表".to_owned()),
        AutomaticSourceKind::SavedSearch => ("saved-search".to_owned(), "保存搜索".to_owned()),
    }
}

fn source_preview_state(kind: AutomaticSourceErrorKind) -> AutomaticSourcePreviewState {
    match kind {
        AutomaticSourceErrorKind::LoginRequired | AutomaticSourceErrorKind::AccessDenied => {
            AutomaticSourcePreviewState::LoginRequired
        }
        AutomaticSourceErrorKind::QueryInvalid
        | AutomaticSourceErrorKind::NotFound
        | AutomaticSourceErrorKind::Unavailable
        | AutomaticSourceErrorKind::InvalidResponse => AutomaticSourcePreviewState::Unavailable,
    }
}

fn automatic_source_error_code(kind: AutomaticSourceErrorKind) -> &'static str {
    match kind {
        AutomaticSourceErrorKind::LoginRequired => "login_required",
        AutomaticSourceErrorKind::AccessDenied => "playlist_access_denied",
        AutomaticSourceErrorKind::QueryInvalid => "source_query_invalid",
        AutomaticSourceErrorKind::NotFound => "playlist_not_found",
        AutomaticSourceErrorKind::Unavailable => "asmr_one_unavailable",
        AutomaticSourceErrorKind::InvalidResponse => "asmr_one_invalid_response",
    }
}

fn automatic_source_error_message(kind: AutomaticSourceErrorKind) -> &'static str {
    match kind {
        AutomaticSourceErrorKind::LoginRequired => "ASMR.one 登录已失效，请重新登录。",
        AutomaticSourceErrorKind::AccessDenied => "当前账号无权访问该来源。",
        AutomaticSourceErrorKind::QueryInvalid => "来源请求无效，请检查筛选与分页配置。",
        AutomaticSourceErrorKind::NotFound => "来源不存在或当前账号不可见。",
        AutomaticSourceErrorKind::Unavailable => "无法连接 ASMR.one，请稍后重试。",
        AutomaticSourceErrorKind::InvalidResponse => "ASMR.one 返回了无法识别的来源数据。",
    }
}

fn map_automatic_source_error(kind: AutomaticSourceErrorKind, detail: String) -> AppError {
    AppError::new(automatic_source_error_code(kind), detail)
}

fn discovery_feed_config(
    kind: AutomaticSourceKind,
    page: i32,
    subtitle_only: bool,
) -> AutomaticSourceConfigView {
    let page = page.max(1);
    AutomaticSourceConfigView {
        kind,
        enabled: true,
        top_n: 20,
        page_start: page,
        page_end: page,
        filters: AutomaticSourceFilterView {
            subtitle_only,
            ..AutomaticSourceFilterView::default()
        },
    }
}

fn candidate_to_work_summary(candidate: SourceCandidate) -> WorkSummary {
    WorkSummary {
        work_id: candidate.work_id,
        title: candidate.title,
        circle: candidate.circle,
        cover_url: candidate.cover_url,
        has_subtitle: candidate.has_subtitle,
    }
}

fn ensure_writable_directory(path: &Path) -> Result<(), AppError> {
    fs::create_dir_all(path).map_err(|error| {
        AppError::new(
            "storage_unavailable",
            format!(
                "Cannot create application storage at {}: {error}",
                path.display()
            ),
        )
    })?;

    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or_default();
    let probe = path.join(format!(
        ".asmr-sync-write-probe-{}-{nonce}",
        std::process::id()
    ));

    match OpenOptions::new().write(true).create_new(true).open(&probe) {
        Ok(_) => {
            fs::remove_file(&probe).map_err(|error| {
                AppError::new(
                    "storage_unavailable",
                    format!(
                        "Cannot clean up the storage probe at {}: {error}",
                        probe.display()
                    ),
                )
            })?;
            Ok(())
        }
        Err(error) => Err(AppError::new(
            "storage_unavailable",
            format!(
                "Application storage at {} is not writable: {error}",
                path.display()
            ),
        )),
    }
}

fn open_database(path: &Path) -> Result<Connection, AppError> {
    let connection = Connection::open(path).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot open the application database: {error}"),
        )
    })?;
    connection
        .busy_timeout(std::time::Duration::from_secs(5))
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot configure the application database: {error}"),
            )
        })?;
    connection
        .execute_batch("PRAGMA synchronous = NORMAL;")
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot configure SQLite durability mode: {error}"),
            )
        })?;
    Ok(connection)
}

fn initialize_schema(connection: &Connection) -> Result<(), AppError> {
    connection
        .execute_batch(
            "PRAGMA journal_mode = WAL;
             CREATE TABLE IF NOT EXISTS app_settings (
                 key TEXT PRIMARY KEY NOT NULL,
                 value TEXT NOT NULL
             );
             CREATE TABLE IF NOT EXISTS download_tasks (
                 task_id TEXT PRIMARY KEY NOT NULL,
                 payload TEXT NOT NULL,
                 updated_at TEXT NOT NULL
             );
             CREATE TABLE IF NOT EXISTS exclusion_rules (
                 id INTEGER PRIMARY KEY AUTOINCREMENT,
                 rule_kind TEXT NOT NULL CHECK (rule_kind IN ('extension', 'folder_prefix', 'path_contains')),
                 value TEXT NOT NULL,
                 UNIQUE(rule_kind, value)
             );
             CREATE TABLE IF NOT EXISTS automatic_sources (
                 source_kind TEXT PRIMARY KEY NOT NULL,
                 config_json TEXT NOT NULL
             );
             CREATE TABLE IF NOT EXISTS playlist_sources (
                 playlist_id TEXT PRIMARY KEY NOT NULL,
                 name_snapshot TEXT NOT NULL,
                 max_pages INTEGER NOT NULL,
                 config_json TEXT NOT NULL
             );
             CREATE TABLE IF NOT EXISTS saved_search_rules (
                 id INTEGER PRIMARY KEY AUTOINCREMENT,
                 config_json TEXT NOT NULL
             );
             CREATE TABLE IF NOT EXISTS automatic_candidate_queue (
                 queue_id INTEGER PRIMARY KEY AUTOINCREMENT,
                 work_id TEXT NOT NULL UNIQUE,
                 payload_json TEXT NOT NULL,
                 created_at INTEGER NOT NULL
             );
             CREATE TABLE IF NOT EXISTS automatic_daily_usage (
                 day TEXT PRIMARY KEY NOT NULL,
                 new_works_started INTEGER NOT NULL DEFAULT 0,
                 downloaded_bytes INTEGER NOT NULL DEFAULT 0
             );
             CREATE TABLE IF NOT EXISTS automatic_new_work_slots (
                 queue_id INTEGER PRIMARY KEY NOT NULL,
                 day TEXT NOT NULL
             );
             CREATE TABLE IF NOT EXISTS automatic_task_network_usage (
                 task_id TEXT PRIMARY KEY NOT NULL,
                 queue_id INTEGER NOT NULL,
                 transferred_bytes INTEGER NOT NULL DEFAULT 0
             );
             CREATE TABLE IF NOT EXISTS notification_delivery_state (
                 dedupe_key TEXT PRIMARY KEY NOT NULL,
                 delivered_at_epoch_seconds INTEGER,
                 suppressed_at_epoch_seconds INTEGER,
                 updated_at_epoch_seconds INTEGER NOT NULL
             );",
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot initialize the application database: {error}"),
            )
        })?;
    let exclusion_rules_sql: Option<String> = connection
        .query_row(
            "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'exclusion_rules'",
            [],
            |row| row.get(0),
        )
        .optional()
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot inspect exclusion_rules schema: {error}"),
            )
        })?;
    if exclusion_rules_sql
        .as_deref()
        .is_some_and(|sql| !sql.contains("path_contains"))
    {
        connection
            .execute_batch(
                "BEGIN IMMEDIATE;
                 CREATE TABLE exclusion_rules_new (
                     id INTEGER PRIMARY KEY AUTOINCREMENT,
                     rule_kind TEXT NOT NULL CHECK (rule_kind IN ('extension', 'folder_prefix', 'path_contains')),
                     value TEXT NOT NULL,
                     UNIQUE(rule_kind, value)
                 );
                 INSERT INTO exclusion_rules_new (id, rule_kind, value)
                 SELECT id, rule_kind, value FROM exclusion_rules;
                 DROP TABLE exclusion_rules;
                 ALTER TABLE exclusion_rules_new RENAME TO exclusion_rules;
                 COMMIT;",
            )
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot migrate exclusion_rules schema: {error}"),
                )
            })?;
    }
    let automatic_sources_sql: Option<String> = connection
        .query_row(
            "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'automatic_sources'",
            [],
            |row| row.get(0),
        )
        .optional()
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot inspect automatic_sources schema: {error}"),
            )
        })?;
    if automatic_sources_sql
        .as_deref()
        .is_some_and(|sql| sql.contains("CHECK") && !sql.contains("all_works"))
    {
        connection
            .execute_batch(
                "BEGIN IMMEDIATE;
                 CREATE TABLE automatic_sources_new (
                     source_kind TEXT PRIMARY KEY NOT NULL,
                     config_json TEXT NOT NULL
                 );
                 INSERT INTO automatic_sources_new (source_kind, config_json)
                 SELECT source_kind, config_json FROM automatic_sources;
                 DROP TABLE automatic_sources;
                 ALTER TABLE automatic_sources_new RENAME TO automatic_sources;
                 COMMIT;",
            )
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot migrate automatic_sources schema: {error}"),
                )
            })?;
    }
    Ok(())
}

fn candidate_view(
    source: AutomaticSourceKind,
    source_key: String,
    source_label: String,
    candidate: SourceCandidate,
) -> AutomaticCandidateView {
    AutomaticCandidateView {
        source,
        source_key,
        source_label,
        source_rank: candidate.source_rank,
        work_id: candidate.work_id,
        title: candidate.title,
        circle: candidate.circle,
        cover_url: candidate.cover_url,
        has_subtitle: candidate.has_subtitle,
        release_date: candidate.release_date,
        create_date: candidate.create_date,
        age_category: candidate.age_category,
        duration_seconds: candidate.duration_seconds,
        price: candidate.price,
        download_count: candidate.download_count,
        rating: candidate.rating,
        review_count: candidate.review_count,
        tags: candidate.tags,
        voice_actors: candidate.voice_actors,
        status: if candidate.included {
            AutomaticCandidateStatus::Included
        } else {
            AutomaticCandidateStatus::Filtered
        },
        filter_reasons: candidate.filter_reasons,
        excluded_files: Vec::new(),
        estimated_size_bytes: None,
        size_basis: CandidateSizeBasis::Unavailable,
    }
}

enum DownloadedWorkCheck {
    Downloaded,
    NotDownloaded,
    Unavailable(String),
}

fn check_downloaded_work(library_root: Option<&str>, work_id: &str) -> DownloadedWorkCheck {
    let Some(library_root) = library_root
        .map(str::trim)
        .filter(|value| !value.is_empty())
    else {
        return DownloadedWorkCheck::Unavailable(
            "尚未配置媒体库根目录，无法确认作品是否已下载；已安全暂缓该候选。".to_owned(),
        );
    };
    if !is_safe_work_id(work_id) {
        return DownloadedWorkCheck::Unavailable(format!(
            "Work ID {work_id} 无法安全映射为媒体库直接子目录；已暂缓该候选。"
        ));
    }
    let root = Path::new(library_root);
    match fs::metadata(root) {
        Ok(metadata) if metadata.is_dir() => {}
        Ok(_) => {
            return DownloadedWorkCheck::Unavailable(
                "媒体库根目录不是目录，无法确认作品是否已下载；已安全暂缓该候选。".to_owned(),
            );
        }
        Err(_) => {
            return DownloadedWorkCheck::Unavailable(
                "无法读取媒体库根目录，无法确认作品是否已下载；已安全暂缓该候选（错误码：library_unavailable）。"
                    .to_owned(),
            );
        }
    }
    match fs::metadata(root.join(work_id)) {
        Ok(metadata) if metadata.is_dir() => DownloadedWorkCheck::Downloaded,
        Ok(_) => DownloadedWorkCheck::NotDownloaded,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            DownloadedWorkCheck::NotDownloaded
        }
        Err(_) => DownloadedWorkCheck::Unavailable(format!(
            "无法检查媒体库直接子目录 {work_id}，无法确认作品是否已下载；已安全暂缓该候选（错误码：library_unavailable）。"
        )),
    }
}

fn is_safe_work_id(work_id: &str) -> bool {
    let Some((prefix, digits)) = work_id.split_at_checked(2) else {
        return false;
    };
    matches!(prefix.to_ascii_uppercase().as_str(), "RJ" | "VJ" | "BJ")
        && !digits.is_empty()
        && digits.bytes().all(|byte| byte.is_ascii_digit())
}

fn total_file_size(tree: &[RemoteFileEntry]) -> i64 {
    tree.iter()
        .filter(|entry| !entry.is_directory)
        .fold(0_i64, |total, entry| {
            total.saturating_add(entry.size_bytes.max(0))
        })
}

fn excluded_candidate_files(
    tree: &[RemoteFileEntry],
    rules: &[NormalizedExclusionRule],
) -> Vec<CandidateExcludedFileView> {
    tree.iter()
        .filter(|entry| !entry.is_directory)
        .filter_map(|entry| {
            let matched_rules = matching_rules(&entry.path, rules);
            if matched_rules.is_empty() {
                None
            } else {
                Some(CandidateExcludedFileView {
                    path: entry.path.clone(),
                    matched_rules,
                })
            }
        })
        .collect()
}

fn work_detail_from_candidate(
    candidate: &AutomaticCandidateView,
    tree: Vec<RemoteFileEntry>,
) -> WorkDetail {
    let files = tree.iter().filter(|entry| !entry.is_directory).count();
    WorkDetail {
        work_id: candidate.work_id.clone(),
        title: candidate.title.clone(),
        circle: candidate.circle.clone(),
        cover_url: candidate.cover_url.clone(),
        has_subtitle: candidate.has_subtitle,
        file_count: i32::try_from(files).unwrap_or(i32::MAX),
        total_size_bytes: total_file_size(&tree),
        tree,
    }
}

fn classify_unavailable_audio(
    tree: &[RemoteFileEntry],
    rules: &[NormalizedExclusionRule],
) -> (AutomaticCandidateSkipKind, String) {
    let audio_files = tree
        .iter()
        .filter(|entry| !entry.is_directory)
        .filter(|entry| is_audio_path(&entry.path))
        .collect::<Vec<_>>();
    if audio_files.is_empty() {
        return (
            AutomaticCandidateSkipKind::NoAudioFormat,
            "作品的 Remote File Tree 中没有 MP3、WAV 或 FLAC 音频文件。".to_owned(),
        );
    }
    let excluded_audio = audio_files
        .iter()
        .filter(|entry| !matching_rules(&entry.path, rules).is_empty())
        .count();
    if excluded_audio == audio_files.len() {
        return (
            AutomaticCandidateSkipKind::Excluded,
            format!(
                "排除规则移除了全部 {} 个可用音频文件，无法生成自动 Download Selection。",
                audio_files.len()
            ),
        );
    }
    (
        AutomaticCandidateSkipKind::PlanningUnavailable,
        "Remote File Tree 含音频文件，但自动 Download Selection 未能选出可用音频格式。".to_owned(),
    )
}

fn is_audio_path(path: &str) -> bool {
    Path::new(path).extension().is_some_and(|extension| {
        ["mp3", "wav", "flac"]
            .iter()
            .any(|format| extension.eq_ignore_ascii_case(format))
    })
}

fn load_pending_candidates(
    connection: &Connection,
) -> Result<Vec<AutomaticCandidateQueueItemView>, AppError> {
    Ok(load_loaded_candidates(connection)?
        .into_iter()
        .filter(|candidate| candidate.item.status == AutomaticCandidateQueueStatus::Pending)
        .map(|candidate| candidate.item)
        .collect())
}

fn load_loaded_candidates(
    connection: &Connection,
) -> Result<Vec<LoadedAutomaticCandidate>, AppError> {
    let mut statement = connection
        .prepare(
            "SELECT queue_id, payload_json
             FROM automatic_candidate_queue
             ORDER BY queue_id ASC",
        )
        .map_err(candidate_queue_storage_error)?;
    let rows = statement
        .query_map([], |row| {
            Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
        })
        .map_err(candidate_queue_storage_error)?;
    let mut candidates = Vec::new();
    for row in rows {
        let (queue_id, payload_json) = row.map_err(candidate_queue_storage_error)?;
        candidates.push(decode_loaded_candidate(queue_id, &payload_json)?);
    }
    Ok(candidates)
}

fn load_loaded_candidate(
    connection: &Connection,
    queue_id: i64,
) -> Result<Option<LoadedAutomaticCandidate>, AppError> {
    let payload_json = connection
        .query_row(
            "SELECT payload_json FROM automatic_candidate_queue WHERE queue_id = ?1",
            [queue_id],
            |row| row.get::<_, String>(0),
        )
        .optional()
        .map_err(candidate_queue_storage_error)?;
    payload_json
        .as_deref()
        .map(|payload| decode_loaded_candidate(queue_id, payload))
        .transpose()
}

fn decode_loaded_candidate(
    queue_id: i64,
    payload_json: &str,
) -> Result<LoadedAutomaticCandidate, AppError> {
    let payload =
        serde_json::from_str::<StoredAutomaticCandidatePayload>(payload_json).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Stored pending candidate is invalid: {error}"),
            )
        })?;
    let (internal_work_id, tree_fingerprint, mut item) = match payload {
        StoredAutomaticCandidatePayload::Current(stored) => (
            Some(stored.internal_work_id),
            stored.tree_fingerprint,
            stored.item,
        ),
        StoredAutomaticCandidatePayload::Legacy(item) => (None, Vec::new(), item),
    };
    item.queue_id = queue_id;
    Ok(LoadedAutomaticCandidate {
        internal_work_id,
        item,
        tree_fingerprint,
    })
}

fn load_all_candidates(
    connection: &Connection,
) -> Result<Vec<AutomaticCandidateQueueItemView>, AppError> {
    Ok(load_loaded_candidates(connection)?
        .into_iter()
        .map(|candidate| candidate.item)
        .collect())
}

fn candidate_tree_fingerprint(tree: &[RemoteFileEntry]) -> Vec<AutomaticCandidateTreeEntry> {
    tree.iter()
        .map(|entry| AutomaticCandidateTreeEntry {
            path: entry.path.clone(),
            size_bytes: entry.size_bytes,
            is_directory: entry.is_directory,
        })
        .collect()
}

fn update_automatic_candidate_state(
    database_path: &Path,
    queue_id: i64,
    status: AutomaticCandidateQueueStatus,
    reason: Option<String>,
    task_id: Option<String>,
) -> Result<AutomaticCandidateQueueItemView, AppError> {
    let connection = open_database(database_path)?;
    let mut candidate = load_loaded_candidate(&connection, queue_id)?.ok_or_else(|| {
        AppError::new(
            "pending_candidate_not_found",
            "The pending candidate no longer exists.",
        )
    })?;
    if candidate.item.status == status
        && candidate.item.reason == reason
        && candidate.item.task_id == task_id
    {
        return Ok(candidate.item);
    }
    candidate.item.status = status;
    candidate.item.reason = reason;
    candidate.item.task_id = task_id;
    let payload = serde_json::to_string(&StoredAutomaticCandidateQueueItem {
        internal_work_id: candidate.internal_work_id.unwrap_or_default(),
        item: candidate.item.clone(),
        tree_fingerprint: candidate.tree_fingerprint,
    })
    .map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot serialize the candidate state: {error}"),
        )
    })?;
    let updated = connection
        .execute(
            "UPDATE automatic_candidate_queue SET payload_json = ?1 WHERE queue_id = ?2",
            rusqlite::params![payload, queue_id],
        )
        .map_err(candidate_queue_storage_error)?;
    if updated == 0 {
        return Err(AppError::new(
            "pending_candidate_not_found",
            "The pending candidate no longer exists.",
        ));
    }
    Ok(candidate.item)
}

fn candidate_queue_storage_error(error: rusqlite::Error) -> AppError {
    AppError::new(
        "database_unavailable",
        format!("Cannot access the automatic candidate queue: {error}"),
    )
}

fn default_automatic_source(kind: AutomaticSourceKind) -> AutomaticSourceConfigView {
    AutomaticSourceConfigView {
        kind,
        enabled: false,
        top_n: 100,
        page_start: 1,
        page_end: 1,
        filters: AutomaticSourceFilterView::default(),
    }
}

fn load_automatic_sources(
    connection: &Connection,
) -> Result<Vec<AutomaticSourceConfigView>, AppError> {
    let mut sources = vec![
        default_automatic_source(AutomaticSourceKind::Popular),
        default_automatic_source(AutomaticSourceKind::Recommended),
        default_automatic_source(AutomaticSourceKind::AllWorks),
    ];
    let mut statement = connection
        .prepare("SELECT source_kind, config_json FROM automatic_sources")
        .map_err(automatic_source_storage_error)?;
    let rows = statement
        .query_map([], |row| {
            let kind: String = row.get(0)?;
            let config_json: String = row.get(1)?;
            Ok((kind, config_json))
        })
        .map_err(automatic_source_storage_error)?;
    for row in rows {
        let (kind, config_json) = row.map_err(automatic_source_storage_error)?;
        let config =
            serde_json::from_str::<AutomaticSourceConfigView>(&config_json).map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Stored Automatic Source configuration is invalid: {error}"),
                )
            })?;
        let expected_kind = match kind.as_str() {
            "popular" => AutomaticSourceKind::Popular,
            "recommended" => AutomaticSourceKind::Recommended,
            "all_works" => AutomaticSourceKind::AllWorks,
            _ => {
                return Err(AppError::new(
                    "database_unavailable",
                    "Stored Automatic Source kind is invalid.",
                ));
            }
        };
        if config.kind != expected_kind {
            return Err(AppError::new(
                "database_unavailable",
                "Stored Automatic Source kind does not match its configuration.",
            ));
        }
        let config = normalize_automatic_source_config(config)?;
        if let Some(existing) = sources.iter_mut().find(|source| source.kind == config.kind) {
            *existing = config;
        }
    }
    sources.sort_by_key(|source| automatic_source_sort_key(source.kind));
    Ok(sources)
}

fn load_playlist_sources(
    connection: &Connection,
) -> Result<Vec<PlaylistSourceConfigView>, AppError> {
    let mut statement = connection
        .prepare("SELECT config_json FROM playlist_sources ORDER BY rowid")
        .map_err(playlist_source_storage_error)?;
    let rows = statement
        .query_map([], |row| row.get::<_, String>(0))
        .map_err(playlist_source_storage_error)?;
    let mut sources = Vec::new();
    for row in rows {
        let config_json = row.map_err(playlist_source_storage_error)?;
        let source =
            serde_json::from_str::<PlaylistSourceConfigView>(&config_json).map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Stored playlist source configuration is invalid: {error}"),
                )
            })?;
        sources.push(source);
    }
    normalize_playlist_sources(sources)
}

fn load_saved_search_rules(connection: &Connection) -> Result<Vec<SavedSearchRuleView>, AppError> {
    let mut statement = connection
        .prepare("SELECT id, config_json FROM saved_search_rules ORDER BY id")
        .map_err(saved_search_rule_storage_error)?;
    let rows = statement
        .query_map([], |row| {
            Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
        })
        .map_err(saved_search_rule_storage_error)?;
    let mut rules = Vec::new();
    for row in rows {
        let (id, config_json) = row.map_err(saved_search_rule_storage_error)?;
        let input =
            serde_json::from_str::<SavedSearchRuleInputView>(&config_json).map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Stored Saved Search Rule configuration is invalid: {error}"),
                )
            })?;
        let input = normalize_saved_search_rule_input(input)?;
        rules.push(SavedSearchRuleView {
            id,
            name: input.name,
            enabled: input.enabled,
            keywords: input.keywords,
            top_n: input.top_n,
            page_start: input.page_start,
            page_end: input.page_end,
            filters: input.filters,
        });
    }
    Ok(rules)
}

fn normalize_playlist_sources(
    sources: Vec<PlaylistSourceConfigView>,
) -> Result<Vec<PlaylistSourceConfigView>, AppError> {
    let mut seen = HashSet::new();
    let mut normalized = Vec::new();
    for mut source in sources {
        source.playlist_id = source.playlist_id.trim().to_owned();
        source.name_snapshot = source.name_snapshot.trim().to_owned();
        if !is_valid_playlist_id(&source.playlist_id) || source.name_snapshot.is_empty() {
            return Err(AppError::new(
                "invalid_playlist_source",
                "A selected playlist needs its account-visible UUID ID and a non-empty name snapshot.",
            ));
        }
        if !(1..=1_000).contains(&source.max_pages) {
            return Err(AppError::new(
                "invalid_playlist_source",
                "The per-playlist maximum page count must be between 1 and 1000.",
            ));
        }
        source.filters = normalize_source_filter(source.filters)
            .map_err(|message| AppError::new("invalid_playlist_source", message))?;
        if seen.insert(source.playlist_id.clone()) {
            normalized.push(source);
        }
    }
    Ok(normalized)
}

fn normalize_saved_search_rule_input(
    mut input: SavedSearchRuleInputView,
) -> Result<SavedSearchRuleInputView, AppError> {
    input.name = input.name.trim().to_owned();
    if input.name.is_empty() {
        return Err(invalid_saved_search_rule(
            "A Saved Search Rule needs a name.",
        ));
    }
    input.keywords = normalize_source_values(input.keywords);
    input.filters = normalize_source_filter(input.filters)
        .map_err(|message| invalid_saved_search_rule(message))?;
    if !(1..=1_000).contains(&input.top_n) {
        return Err(invalid_saved_search_rule(
            "Top N must be between 1 and 1000.",
        ));
    }
    if !(1..=1_000).contains(&input.page_start)
        || !(1..=1_000).contains(&input.page_end)
        || input.page_start > input.page_end
    {
        return Err(invalid_saved_search_rule(
            "The page range must be positive and its start must not exceed its end.",
        ));
    }
    if input.keywords.is_empty()
        && input.filters.circles.is_empty()
        && input.filters.voice_actors.is_empty()
        && input.filters.tags.is_empty()
    {
        return Err(invalid_saved_search_rule(
            "A Saved Search Rule needs a keyword, circle, voice actor, or tag.",
        ));
    }
    let contains_operator = input
        .keywords
        .iter()
        .chain(input.filters.circles.iter())
        .chain(input.filters.voice_actors.iter())
        .chain(input.filters.tags.iter())
        .any(|value| value.contains('$'));
    if contains_operator {
        return Err(invalid_saved_search_rule(
            "Search terms cannot contain '$' because operator escaping is not verified.",
        ));
    }
    Ok(input)
}

fn normalize_source_filter(
    mut filter: AutomaticSourceFilterView,
) -> Result<AutomaticSourceFilterView, String> {
    if let Some(value) = filter.min_rating {
        if !value.is_finite() || !(0.0..=5.0).contains(&value) {
            return Err("The minimum rating must be between 0 and 5.".to_owned());
        }
    }
    if filter.min_sales.is_some_and(|value| value < 0) {
        return Err("The minimum sales threshold cannot be negative.".to_owned());
    }
    filter.age_categories = normalize_source_values(filter.age_categories);
    filter.circles = normalize_source_values(filter.circles);
    filter.voice_actors = normalize_source_values(filter.voice_actors);
    filter.tags = normalize_source_values(filter.tags);
    filter.release_from = normalize_optional_date(filter.release_from, "release start")
        .map_err(|error| error.message)?;
    filter.release_to =
        normalize_optional_date(filter.release_to, "release end").map_err(|error| error.message)?;
    if let (Some(from), Some(to)) = (&filter.release_from, &filter.release_to) {
        if from > to {
            return Err("The release-date start must not be after its end.".to_owned());
        }
    }
    let mut seen = HashSet::new();
    let mut normalized_rules = Vec::new();
    for rule in filter.exclusion_rules {
        let rule = normalize_exclusion_rule(&rule).map_err(|error| error.message)?;
        if seen.insert((rule.kind, rule.value.clone())) {
            normalized_rules.push(ExclusionRuleInput {
                kind: rule.kind,
                value: rule.value,
            });
        }
    }
    filter.exclusion_rules = normalized_rules;
    Ok(filter)
}

fn invalid_saved_search_rule(message: impl Into<String>) -> AppError {
    AppError::new("invalid_saved_search_rule", message)
}

fn playlist_source_storage_error(error: rusqlite::Error) -> AppError {
    AppError::new(
        "database_unavailable",
        format!("Cannot access playlist source configuration: {error}"),
    )
}

fn saved_search_rule_storage_error(error: rusqlite::Error) -> AppError {
    AppError::new(
        "database_unavailable",
        format!("Cannot access Saved Search Rule configuration: {error}"),
    )
}

fn normalize_automatic_source_config(
    mut config: AutomaticSourceConfigView,
) -> Result<AutomaticSourceConfigView, AppError> {
    if !(1..=1_000).contains(&config.top_n) {
        return Err(invalid_automatic_source(
            "Top N must be between 1 and 1000.",
        ));
    }
    if !(1..=1_000).contains(&config.page_start)
        || !(1..=1_000).contains(&config.page_end)
        || config.page_start > config.page_end
    {
        return Err(invalid_automatic_source(
            "The page range must be positive and its start must not exceed its end.",
        ));
    }
    config.filters = normalize_source_filter(config.filters)
        .map_err(|message| invalid_automatic_source(message))?;
    Ok(config)
}

fn normalize_source_values(values: Vec<String>) -> Vec<String> {
    let mut seen = HashSet::new();
    values
        .into_iter()
        .map(|value| value.trim().to_owned())
        .filter(|value| !value.is_empty())
        .filter(|value| seen.insert(value.to_lowercase()))
        .collect()
}

fn normalize_optional_date(value: Option<String>, label: &str) -> Result<Option<String>, AppError> {
    let Some(value) = value else {
        return Ok(None);
    };
    let value = value.trim();
    if value.is_empty() {
        return Ok(None);
    }
    if !is_valid_iso_date(value) {
        return Err(invalid_automatic_source(format!(
            "The {label} must be a valid YYYY-MM-DD date."
        )));
    }
    Ok(Some(value.to_owned()))
}

fn is_valid_iso_date(value: &str) -> bool {
    let bytes = value.as_bytes();
    if bytes.len() != 10 || bytes[4] != b'-' || bytes[7] != b'-' {
        return false;
    }
    if !bytes
        .iter()
        .enumerate()
        .all(|(index, byte)| matches!(index, 4 | 7) || byte.is_ascii_digit())
    {
        return false;
    }
    let Ok(year) = value[0..4].parse::<i32>() else {
        return false;
    };
    let Ok(month) = value[5..7].parse::<u32>() else {
        return false;
    };
    let Ok(day) = value[8..10].parse::<u32>() else {
        return false;
    };
    let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    let days = match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if leap => 29,
        2 => 28,
        _ => return false,
    };
    (1..=days).contains(&day)
}

fn automatic_source_kind_storage(kind: AutomaticSourceKind) -> &'static str {
    match kind {
        AutomaticSourceKind::Popular => "popular",
        AutomaticSourceKind::Recommended => "recommended",
        AutomaticSourceKind::AllWorks => "all_works",
        AutomaticSourceKind::Playlist => "playlist",
        AutomaticSourceKind::SavedSearch => "saved_search",
    }
}

fn automatic_source_sort_key(kind: AutomaticSourceKind) -> u8 {
    match kind {
        AutomaticSourceKind::Popular => 0,
        AutomaticSourceKind::Recommended => 1,
        AutomaticSourceKind::AllWorks => 2,
        AutomaticSourceKind::Playlist => 3,
        AutomaticSourceKind::SavedSearch => 4,
    }
}

fn invalid_automatic_source(message: impl Into<String>) -> AppError {
    AppError::new("invalid_automatic_source", message)
}

fn automatic_source_storage_error(error: rusqlite::Error) -> AppError {
    AppError::new(
        "database_unavailable",
        format!("Cannot access Automatic Source configuration: {error}"),
    )
}

fn load_exclusion_rules(connection: &Connection) -> Result<Vec<ExclusionRuleView>, AppError> {
    let mut statement = connection
        .prepare(
            "SELECT id, rule_kind, value
             FROM exclusion_rules
             ORDER BY id ASC",
        )
        .map_err(exclusion_rule_storage_error)?;
    let rows = statement
        .query_map([], |row| {
            let kind: String = row.get(1)?;
            Ok(ExclusionRuleView {
                id: row.get(0)?,
                kind: match kind.as_str() {
                    "extension" => ExclusionRuleKind::FileExtension,
                    "path_contains" => ExclusionRuleKind::PathContains,
                    _ => ExclusionRuleKind::FolderPrefix,
                },
                value: row.get(2)?,
            })
        })
        .map_err(exclusion_rule_storage_error)?;
    rows.collect::<Result<Vec<_>, _>>()
        .map_err(exclusion_rule_storage_error)
}

fn rule_kind_storage(kind: ExclusionRuleKind) -> &'static str {
    match kind {
        ExclusionRuleKind::FileExtension => "extension",
        ExclusionRuleKind::FolderPrefix => "folder_prefix",
        ExclusionRuleKind::PathContains => "path_contains",
    }
}

fn exclusion_rule_storage_error(error: rusqlite::Error) -> AppError {
    if matches!(
        error,
        rusqlite::Error::SqliteFailure(ref failure, _)
            if failure.code == rusqlite::ErrorCode::ConstraintViolation
    ) {
        return AppError::new(
            "duplicate_exclusion_rule",
            "An equivalent exclusion rule already exists.",
        );
    }
    AppError::new(
        "database_unavailable",
        format!("Cannot access exclusion rules: {error}"),
    )
}

fn load_settings(connection: &Connection) -> Result<SettingsView, AppError> {
    let library_root = read_setting(connection, "library_root")?;
    let finalize_directory = None;
    let defaults = DownloadSettingsView::default();
    let download = DownloadSettingsView {
        max_concurrent_works: read_i32_setting(
            connection,
            "download_max_concurrent_works",
            defaults.max_concurrent_works,
        )?,
        files_per_work: read_i32_setting(
            connection,
            "download_files_per_work",
            defaults.files_per_work,
        )?,
        timeout_seconds: read_i32_setting(
            connection,
            "download_timeout_seconds",
            defaults.timeout_seconds,
        )?,
        speed_limit_bytes_per_second: read_i32_setting(
            connection,
            "download_speed_limit_bytes_per_second",
            defaults.speed_limit_bytes_per_second,
        )?,
        max_retries: read_i32_setting(connection, "download_max_retries", defaults.max_retries)?,
    };
    validate_download_settings(&download)?;
    let log_retention_days = read_i32_setting(connection, "log_retention_days", 30)?;
    validate_retention_days(log_retention_days)?;
    Ok(SettingsView {
        library_root,
        finalize_directory,
        download,
        auto_start_enabled: read_bool_setting(connection, "auto_start_enabled", true)?,
        notifications_enabled: read_bool_setting(connection, "notifications_enabled", true)?,
        log_retention_days,
    })
}

fn automatic_schedule_setting_values(
    config: &crate::api::AutomaticScheduleConfigView,
) -> [(&'static str, String); 5] {
    [
        (
            "automatic_schedule_enabled",
            if config.enabled { "1" } else { "0" }.to_owned(),
        ),
        ("automatic_schedule_time_of_day", config.time_of_day.clone()),
        ("automatic_schedule_timezone", config.timezone.clone()),
        (
            "automatic_schedule_max_new_works_per_day",
            config.max_new_works_per_day.to_string(),
        ),
        (
            "automatic_schedule_max_download_bytes_per_day",
            config.max_download_bytes_per_day.to_string(),
        ),
    ]
}

fn load_automatic_schedule(
    connection: &Connection,
) -> Result<crate::api::AutomaticScheduleConfigView, AppError> {
    let defaults = crate::api::AutomaticScheduleConfigView::default();
    let config = crate::api::AutomaticScheduleConfigView {
        enabled: read_bool_setting(connection, "automatic_schedule_enabled", defaults.enabled)?,
        time_of_day: read_setting(connection, "automatic_schedule_time_of_day")?
            .unwrap_or(defaults.time_of_day),
        timezone: read_setting(connection, "automatic_schedule_timezone")?
            .unwrap_or(defaults.timezone),
        max_new_works_per_day: read_i32_setting(
            connection,
            "automatic_schedule_max_new_works_per_day",
            defaults.max_new_works_per_day,
        )?,
        max_download_bytes_per_day: read_i64_setting(
            connection,
            "automatic_schedule_max_download_bytes_per_day",
            defaults.max_download_bytes_per_day,
        )?,
    };
    crate::schedule::validate_schedule_config(&config)?;
    Ok(config)
}

fn save_last_run_summary(
    connection: &Connection,
    summary: &crate::api::AutomaticSyncRunSummaryView,
) -> Result<(), AppError> {
    let value = serde_json::to_string(summary).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot serialize the automatic schedule run summary: {error}"),
        )
    })?;
    connection
        .execute(
            "INSERT INTO app_settings (key, value)
             VALUES ('automatic_schedule_last_run', ?1)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            [value],
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot save the automatic schedule run summary: {error}"),
            )
        })?;
    Ok(())
}

fn automatic_budget_error(error: &AppError) -> bool {
    matches!(
        error.code.as_str(),
        "automatic_new_work_budget_exhausted" | "automatic_download_budget_exhausted"
    )
}

fn automatic_sync_error_message(error: &AppError) -> String {
    match error.code.as_str() {
        "automatic_new_work_budget_exhausted" => {
            "今日新自动作品数量已达上限，剩余候选已保留（错误码：automatic_new_work_budget_exhausted）。"
                .to_owned()
        }
        "automatic_download_budget_exhausted" => format!(
            "{}（错误码：automatic_download_budget_exhausted）",
            error.message.trim_end_matches(['。', '；', ';', '.'])
        ),
        _ => format!("自动同步失败，请稍后重试（错误码：{}）。", error.code),
    }
}

fn download_task_user_reason(task: &DownloadTaskView) -> String {
    let error_code = task.error_code.as_deref().unwrap_or("download_failed");
    match error_code {
        "download_paused" => "下载已暂停，可从暂存文件继续（错误码：download_paused）。".to_owned(),
        "download_cancelled" => {
            "下载已取消，暂存文件已保留（错误码：download_cancelled）。".to_owned()
        }
        "automatic_download_budget_exhausted" => {
            "今日自动下载字节预算不足，任务已暂停（错误码：automatic_download_budget_exhausted）。"
                .to_owned()
        }
        "size_mismatch" => {
            "下载文件大小与作品目录不一致，任务已停止（错误码：size_mismatch）。".to_owned()
        }
        _ => format!("下载任务未完成，请查看任务详情（错误码：{error_code}）。"),
    }
}

fn automatic_candidate_queue_status_label(status: AutomaticCandidateQueueStatus) -> &'static str {
    match status {
        AutomaticCandidateQueueStatus::Pending => "待处理",
        AutomaticCandidateQueueStatus::Active => "下载中",
        AutomaticCandidateQueueStatus::Finalizing => "正在提交",
        AutomaticCandidateQueueStatus::Completed => "已完成",
        AutomaticCandidateQueueStatus::Failed => "失败",
        AutomaticCandidateQueueStatus::Skipped => "已跳过",
    }
}

fn load_last_run_summary(
    connection: &Connection,
) -> Result<Option<crate::api::AutomaticSyncRunSummaryView>, AppError> {
    let Some(value) = read_setting(connection, "automatic_schedule_last_run")? else {
        return Ok(None);
    };
    serde_json::from_str(&value).map(Some).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Stored automatic schedule last-run summary is invalid: {error}"),
        )
    })
}

fn read_bool_setting(
    connection: &Connection,
    key: &str,
    default_value: bool,
) -> Result<bool, AppError> {
    read_setting(connection, key)?
        .map(|value| match value.as_str() {
            "1" | "true" => Ok(true),
            "0" | "false" => Ok(false),
            _ => Err(AppError::new(
                "database_unavailable",
                format!("Stored setting {key} is invalid."),
            )),
        })
        .transpose()
        .map(|value| value.unwrap_or(default_value))
}

fn read_i64_setting(
    connection: &Connection,
    key: &str,
    default_value: i64,
) -> Result<i64, AppError> {
    read_setting(connection, key)?
        .map(|value| {
            value.parse::<i64>().map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Stored setting {key} is invalid: {error}"),
                )
            })
        })
        .transpose()
        .map(|value| value.unwrap_or(default_value))
}

fn read_i32_setting(
    connection: &Connection,
    key: &str,
    default_value: i32,
) -> Result<i32, AppError> {
    read_setting(connection, key)?
        .map(|value| {
            value.parse::<i32>().map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Stored setting {key} is invalid: {error}"),
                )
            })
        })
        .transpose()
        .map(|value| value.unwrap_or(default_value))
}

fn validate_download_settings(settings: &DownloadSettingsView) -> Result<(), AppError> {
    if !(1..=8).contains(&settings.max_concurrent_works) {
        return Err(AppError::new(
            "invalid_download_settings",
            "Simultaneous Work count must be between 1 and 8.",
        ));
    }
    if !(1..=16).contains(&settings.files_per_work) {
        return Err(AppError::new(
            "invalid_download_settings",
            "Files per Work must be between 1 and 16.",
        ));
    }
    if !(1..=3_600).contains(&settings.timeout_seconds) {
        return Err(AppError::new(
            "invalid_download_settings",
            "Download timeout must be between 1 and 3600 seconds.",
        ));
    }
    if settings.speed_limit_bytes_per_second < 0 {
        return Err(AppError::new(
            "invalid_download_settings",
            "The speed limit cannot be negative.",
        ));
    }
    if !(0..=10).contains(&settings.max_retries) {
        return Err(AppError::new(
            "invalid_download_settings",
            "Retry count must be between 0 and 10.",
        ));
    }
    Ok(())
}

fn download_setting_values(settings: &DownloadSettingsView) -> [(&'static str, String); 5] {
    [
        (
            "download_max_concurrent_works",
            settings.max_concurrent_works.to_string(),
        ),
        (
            "download_files_per_work",
            settings.files_per_work.to_string(),
        ),
        (
            "download_timeout_seconds",
            settings.timeout_seconds.to_string(),
        ),
        (
            "download_speed_limit_bytes_per_second",
            settings.speed_limit_bytes_per_second.to_string(),
        ),
        ("download_max_retries", settings.max_retries.to_string()),
    ]
}

fn read_setting(connection: &Connection, key: &str) -> Result<Option<String>, AppError> {
    connection
        .query_row(
            "SELECT value FROM app_settings WHERE key = ?1",
            [key],
            |row| row.get(0),
        )
        .optional()
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot read application settings: {error}"),
            )
        })
}

#[cfg(windows)]
pub(crate) fn platform_volume_key(path: &Path) -> Result<String, AppError> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::GetVolumePathNameW;

    let wide_path: Vec<u16> = path
        .as_os_str()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();
    let mut volume_buffer = vec![0u16; 32_768];
    let succeeded = unsafe {
        GetVolumePathNameW(
            wide_path.as_ptr(),
            volume_buffer.as_mut_ptr(),
            volume_buffer.len() as u32,
        )
    };
    if succeeded == 0 {
        return Err(AppError::new(
            "invalid_settings",
            format!("Cannot determine the volume for {}.", path.display()),
        ));
    }

    let length = volume_buffer
        .iter()
        .position(|character| *character == 0)
        .unwrap_or(volume_buffer.len());
    Ok(String::from_utf16_lossy(&volume_buffer[..length]).to_uppercase())
}

#[cfg(not(windows))]
pub(crate) fn platform_volume_key(path: &Path) -> Result<String, AppError> {
    use std::os::unix::fs::MetadataExt;

    let metadata = fs::metadata(path).map_err(|error| {
        AppError::new(
            "invalid_settings",
            format!("Cannot inspect {}: {error}", path.display()),
        )
    })?;
    Ok(format!("device:{}", metadata.dev()))
}

fn absolute_configured_path(path: &str, label: &str) -> Result<PathBuf, AppError> {
    if path.trim().is_empty() {
        return Err(AppError::new(
            "invalid_settings",
            format!("{label} cannot be empty."),
        ));
    }
    std::path::absolute(path).map_err(|error| {
        AppError::new(
            "invalid_settings",
            format!("Cannot resolve {label} at {path}: {error}"),
        )
    })
}

fn validate_configured_directory(path: &Path, label: &str) -> Result<PathBuf, AppError> {
    ensure_writable_directory(path)?;
    fs::canonicalize(path).map_err(|error| {
        AppError::new(
            "invalid_settings",
            format!("Cannot resolve {label} at {}: {error}", path.display()),
        )
    })
}

fn validate_existing_writable_directory(path: &str, label: &str) -> Result<PathBuf, AppError> {
    if path.trim().is_empty() {
        return Err(AppError::new(
            "invalid_settings",
            format!("{label} cannot be empty."),
        ));
    }
    let metadata = fs::metadata(path).map_err(|error| {
        AppError::new(
            "invalid_settings",
            format!("Cannot access {label} at {path}: {error}"),
        )
    })?;
    if !metadata.is_dir() {
        return Err(AppError::new(
            "invalid_settings",
            format!("{label} at {path} is not a directory."),
        ));
    }
    ensure_writable_directory(Path::new(path))?;
    fs::canonicalize(path).map_err(|error| {
        AppError::new(
            "invalid_settings",
            format!("Cannot resolve {label} at {path}: {error}"),
        )
    })
}

fn download_settings_error(error: AppError) -> AppError {
    if error.code == "storage_unavailable" || error.code == "invalid_settings" {
        AppError::new(
            "invalid_download_settings",
            format!("Download directory validation failed: {}", error.message),
        )
    } else {
        error
    }
}
