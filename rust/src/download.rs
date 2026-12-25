use std::collections::{HashMap, HashSet};
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU8, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use reqwest::Url;
use reqwest::blocking::Client;
use rusqlite::{Connection, params};
use serde::{Deserialize, Serialize};

use crate::api::{
    AppError, DownloadSettingsView, DownloadTaskState, DownloadTaskView, RemoteFileEntry,
    WorkDetail,
};
use crate::frb_generated::StreamSink;

const READ_CHUNK_BYTES: usize = 64 * 1024;
const PROGRESS_INTERVAL: Duration = Duration::from_millis(500);
const OVERLAY_STAGING_ROOT_NAME: &str = ".asmr-sync-overlay";

#[derive(Clone, Debug, Serialize, Deserialize)]
struct DownloadFile {
    relative_path: PathBuf,
    display_path: String,
    size_bytes: u64,
    url: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct DownloadRequest {
    task_id: String,
    work_id: String,
    #[serde(default)]
    automatic_candidate_queue_id: Option<i64>,
    #[serde(default)]
    overlay_download: bool,
    files: Vec<DownloadFile>,
    total_bytes: u64,
    library_root: PathBuf,
    staging_work_root: PathBuf,
    #[serde(default)]
    overlay_staging_directory: Option<PathBuf>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct PersistedDownloadTask {
    request: DownloadRequest,
    task: DownloadTaskView,
    #[serde(default)]
    network_transferred_bytes: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum TransferReservation {
    Unlimited,
    Limited {
        bytes: u64,
        exhausted_message: String,
    },
    Exhausted(String),
}

impl TransferReservation {
    fn granted_bytes(&self) -> Option<u64> {
        match self {
            Self::Unlimited => None,
            Self::Limited { bytes, .. } => Some(*bytes),
            Self::Exhausted(_) => Some(0),
        }
    }
}

pub(crate) trait DownloadLifecycleObserver: Send + Sync {
    fn started(&self, queue_id: i64, task: &DownloadTaskView) -> Result<(), AppError>;
    fn observe(&self, queue_id: i64, task: &DownloadTaskView);
    fn task_started(&self, _task: &DownloadTaskView) {}
    fn task_observed(&self, _task: &DownloadTaskView) {}
    fn reserve_transfer(
        &self,
        _queue_id: i64,
        _task_id: &str,
        _requested_bytes: u64,
    ) -> Result<TransferReservation, AppError> {
        Ok(TransferReservation::Unlimited)
    }

    fn settle_transfer(
        &self,
        _queue_id: i64,
        _task_id: &str,
        _reserved_bytes: u64,
        _network_transferred_bytes: u64,
    ) -> Result<(), AppError> {
        Ok(())
    }
}

pub(crate) struct DownloadManager {
    state: Arc<DownloadManagerState>,
}

struct DownloadManagerState {
    tasks: Mutex<HashMap<String, DownloadTaskView>>,
    requests: Mutex<HashMap<String, Arc<DownloadRequest>>>,
    network_transferred: Mutex<HashMap<String, u64>>,
    controls: Mutex<HashMap<String, Arc<DownloadControl>>>,
    active_tasks: Mutex<HashSet<String>>,
    scheduling: Mutex<()>,
    subscribers: Mutex<Vec<StreamSink<DownloadTaskView>>>,
    settings: Arc<Mutex<DownloadSettingsView>>,
    rate_limiter: RateLimiter,
    database_path: PathBuf,
    lifecycle_observer: Option<Arc<dyn DownloadLifecycleObserver>>,
    start_lock: Mutex<()>,
    sequence: AtomicU64,
    shutting_down: AtomicBool,
}

impl DownloadManager {
    pub(crate) fn new(
        settings: Arc<Mutex<DownloadSettingsView>>,
        database_path: PathBuf,
        lifecycle_observer: Option<Arc<dyn DownloadLifecycleObserver>>,
    ) -> Result<Self, AppError> {
        let mut records = load_download_tasks(&database_path)?;
        let mut tasks = HashMap::new();
        let mut requests = HashMap::new();
        let mut network_transferred = HashMap::new();
        let mut sequence = 1_u64;
        for record in &mut records {
            if record.request.overlay_download {
                if record.request.overlay_staging_directory.is_none() {
                    record.request.overlay_staging_directory = Some(overlay_staging_directory(
                        &record.request.library_root,
                        &record.request.task_id,
                    )?);
                }
                let _ = cleanup_overlay_staging(&record.request);
            }
            let work_root = record.request.library_root.join(&record.request.work_id);
            let all_committed = record.task.state == DownloadTaskState::Finalizing
                && work_root.is_dir()
                && record.request.files.iter().all(|file| {
                    fs::metadata(work_root.join(&file.relative_path))
                        .ok()
                        .is_some_and(|metadata| {
                            metadata.is_file() && metadata.len() == file.size_bytes
                        })
                });
            if record.request.automatic_candidate_queue_id.is_some() && all_committed {
                record.task.state = DownloadTaskState::Completed;
                record.task.current_file_path = None;
                record.task.current_file_bytes = 0;
                record.task.current_file_size_bytes = 0;
                record.task.active_files = 0;
                record.task.transferred_bytes = record.task.total_bytes;
                record.task.completed_files = record.task.total_files;
                record.task.staging_path = None;
                record.task.error_code = None;
                record.task.error_message = None;
                save_download_task(&database_path, record)?;
            } else if !record.request.overlay_download
                && record.task.state == DownloadTaskState::Finalizing
                && work_root.exists()
                && record.request.staging_work_root.is_dir()
            {
                let _ = fs::remove_dir_all(&work_root);
            }
            if !is_terminal(record.task.state) && record.task.state != DownloadTaskState::Paused {
                record.task.state = DownloadTaskState::Paused;
                record.task.active_files = 0;
                record.task.current_file_path = None;
                record.task.current_file_bytes = 0;
                record.task.current_file_size_bytes = 0;
                record.task.error_code = Some("download_interrupted".to_owned());
                record.task.error_message =
                    Some("应用已退出，任务已暂停，可从暂存文件继续。".to_owned());
                save_download_task(&database_path, record)?;
            }
            sequence = sequence.saturating_add(1);
            tasks.insert(record.task.task_id.clone(), record.task.clone());
            requests.insert(
                record.request.task_id.clone(),
                Arc::new(record.request.clone()),
            );
            network_transferred.insert(
                record.request.task_id.clone(),
                record.network_transferred_bytes,
            );
        }
        if let Some(observer) = lifecycle_observer.as_deref() {
            for record in &records {
                if let Some(queue_id) = record.request.automatic_candidate_queue_id {
                    observer.observe(queue_id, &record.task);
                }
            }
        }
        Ok(Self {
            state: Arc::new(DownloadManagerState {
                tasks: Mutex::new(tasks),
                requests: Mutex::new(requests),
                network_transferred: Mutex::new(network_transferred),
                controls: Mutex::new(HashMap::new()),
                active_tasks: Mutex::new(HashSet::new()),
                scheduling: Mutex::new(()),
                subscribers: Mutex::new(Vec::new()),
                settings,
                rate_limiter: RateLimiter::default(),
                database_path,
                lifecycle_observer,
                start_lock: Mutex::new(()),
                sequence: AtomicU64::new(sequence),
                shutting_down: AtomicBool::new(false),
            }),
        })
    }

    pub(crate) fn subscribe(&self, sink: StreamSink<DownloadTaskView>) -> Result<(), AppError> {
        let active: Vec<_> = self
            .state
            .active_tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .iter()
            .cloned()
            .collect();
        for task_id in active {
            if let Some(task) = self.task(&task_id) {
                let _ = sink.add(task);
            }
        }
        self.state
            .subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .push(sink);
        Ok(())
    }

    pub(crate) fn task(&self, task_id: &str) -> Option<DownloadTaskView> {
        self.state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(task_id)
            .cloned()
    }

    pub(crate) fn schedule(&self) -> Result<(), AppError> {
        self.state.schedule_queued()
    }

    pub(crate) fn begin_shutdown(&self) -> usize {
        let _scheduling = self
            .state
            .scheduling
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        self.state.shutting_down.store(true, Ordering::SeqCst);
        let controls = self
            .state
            .controls
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .values()
            .cloned()
            .collect::<Vec<_>>();
        for control in &controls {
            control.request_pause();
        }
        let queued_ids = self
            .state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .values()
            .filter(|task| task.state == DownloadTaskState::Queued)
            .map(|task| task.task_id.clone())
            .collect::<Vec<_>>();
        for task_id in queued_ids {
            let _ = self.state.update_task(&task_id, |task| {
                task.state = DownloadTaskState::Paused;
                task.active_files = 0;
                task.error_code = Some("download_paused_on_shutdown".to_owned());
                task.error_message = Some("应用退出前已暂停下载，暂存文件已保留。".to_owned());
            });
        }
        controls.len()
    }

    pub(crate) fn wait_for_idle(&self, timeout: Duration) -> bool {
        let deadline = Instant::now() + timeout;
        loop {
            if self
                .state
                .active_tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .is_empty()
            {
                return true;
            }
            if Instant::now() >= deadline {
                return false;
            }
            thread::sleep(Duration::from_millis(20));
        }
    }

    pub(crate) fn clear_queue(&self) -> Result<(), AppError> {
        let _start_guard = self
            .state
            .start_lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let has_running_task = self
            .state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .values()
            .any(|task| {
                matches!(
                    task.state,
                    DownloadTaskState::Preparing
                        | DownloadTaskState::Downloading
                        | DownloadTaskState::Finalizing
                        | DownloadTaskState::Cancelling
                )
            });
        if has_running_task
            || (!self.wait_for_idle(Duration::from_secs(2))
                && !self
                    .state
                    .active_tasks
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .is_empty())
        {
            return Err(AppError::new(
                "download_queue_active",
                "Pause or cancel active downloads before clearing the queue.",
            ));
        }
        let connection = Connection::open(&self.state.database_path).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot open the download queue database: {error}"),
            )
        })?;
        connection
            .busy_timeout(Duration::from_secs(5))
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot configure the download queue database: {error}"),
                )
            })?;
        connection
            .execute("DELETE FROM download_tasks", [])
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot clear the download queue: {error}"),
                )
            })?;
        self.state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        self.state
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        self.state
            .network_transferred
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        self.state
            .controls
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clear();
        Ok(())
    }

    pub(crate) fn clear_completed(&self) -> Result<usize, AppError> {
        let _start_guard = self
            .state
            .start_lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let completed_ids: Vec<String> = self
            .state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .values()
            .filter(|task| task.state == DownloadTaskState::Completed)
            .map(|task| task.task_id.clone())
            .collect();
        if completed_ids.is_empty() {
            return Ok(0);
        }
        let connection = Connection::open(&self.state.database_path).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot open the download queue database: {error}"),
            )
        })?;
        connection
            .busy_timeout(Duration::from_secs(5))
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot configure the download queue database: {error}"),
                )
            })?;
        let transaction = connection.unchecked_transaction().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin clearing completed downloads: {error}"),
            )
        })?;
        for task_id in &completed_ids {
            transaction
                .execute(
                    "DELETE FROM download_tasks WHERE task_id = ?1",
                    params![task_id],
                )
                .map_err(|error| {
                    AppError::new(
                        "database_unavailable",
                        format!("Cannot delete completed download {task_id}: {error}"),
                    )
                })?;
        }
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot finish clearing completed downloads: {error}"),
            )
        })?;
        {
            let mut tasks = self
                .state
                .tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            let mut requests = self
                .state
                .requests
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            let mut transferred = self
                .state
                .network_transferred
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            let mut controls = self
                .state
                .controls
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            for task_id in &completed_ids {
                tasks.remove(task_id);
                requests.remove(task_id);
                transferred.remove(task_id);
                controls.remove(task_id);
            }
        }
        Ok(completed_ids.len())
    }

    pub(crate) fn tasks(&self) -> Vec<DownloadTaskView> {
        let mut tasks: Vec<_> = self
            .state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .values()
            .cloned()
            .collect();
        tasks.sort_by(|left, right| left.task_id.cmp(&right.task_id));
        tasks
    }

    pub(crate) fn start(
        &self,
        work: WorkDetail,
        temp_directory: &Path,
        library_root: &Path,
        allow_overlay_download: bool,
        automatic_candidate_queue_id: Option<i64>,
    ) -> Result<DownloadTaskView, AppError> {
        if self.state.shutting_down.load(Ordering::SeqCst) {
            return Err(AppError::new(
                "application_shutting_down",
                "The application is shutting down and cannot start another download.",
            ));
        }
        let _start_guard = self
            .state
            .start_lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let request = Arc::new(prepare_request(
            work,
            temp_directory,
            library_root,
            allow_overlay_download,
            automatic_candidate_queue_id,
            &self.state,
        )?);
        let task = task_view_for_request(
            &request,
            &self
                .state
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone(),
        )?;

        self.state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(request.task_id.clone(), task.clone());
        self.state
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(request.task_id.clone(), request.clone());
        self.state
            .network_transferred
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(request.task_id.clone(), 0);
        self.state.persist_task(&request.task_id)?;
        if let Some(observer) = self.state.lifecycle_observer.as_deref() {
            observer.task_started(&task);
        }
        if let (Some(queue_id), Some(observer)) = (
            request.automatic_candidate_queue_id,
            self.state.lifecycle_observer.as_deref(),
        ) {
            if let Err(error) = observer.started(queue_id, &task) {
                self.state
                    .tasks
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .remove(&request.task_id);
                self.state
                    .requests
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .remove(&request.task_id);
                return Err(error);
            }
        }
        self.state.publish(&task);
        self.schedule_queued()?;
        Ok(task)
    }

    pub(crate) fn pause(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        let task = self.require_task(task_id)?;
        if !matches!(
            task.state,
            DownloadTaskState::Queued
                | DownloadTaskState::Preparing
                | DownloadTaskState::Downloading
                | DownloadTaskState::Finalizing
        ) {
            return Err(AppError::new(
                "download_not_running",
                "The download task is not running and cannot be paused.",
            ));
        }
        if let Some(control) = self.control(task_id) {
            control.request_pause();
        }
        let paused = self
            .state
            .update_task(task_id, |task| {
                task.state = DownloadTaskState::Paused;
                task.error_code = Some("download_paused".to_owned());
                task.error_message = Some("下载已暂停，可从暂存文件继续。".to_owned());
            })
            .ok_or_else(|| task_not_found())?;
        let deadline = Instant::now() + Duration::from_secs(2);
        while self
            .state
            .active_tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .contains(task_id)
        {
            if Instant::now() >= deadline {
                break;
            }
            thread::sleep(Duration::from_millis(10));
        }
        Ok(self.require_task(task_id).unwrap_or(paused))
    }

    pub(crate) fn resume(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.resume_or_restart(task_id, false)
    }

    pub(crate) fn restart(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.resume_or_restart(task_id, true)
    }

    fn resume_or_restart(
        &self,
        task_id: &str,
        allow_restart: bool,
    ) -> Result<DownloadTaskView, AppError> {
        let task = self.require_task(task_id)?;
        let can_run = task.state == DownloadTaskState::Paused
            || (allow_restart
                && matches!(
                    task.state,
                    DownloadTaskState::Failed | DownloadTaskState::Cancelled
                ));
        if !can_run {
            return Err(AppError::new(
                "download_not_resumable",
                if allow_restart {
                    "Only a paused, failed, or cancelled download task can be restarted."
                } else {
                    "Only a paused download task can be resumed."
                },
            ));
        }
        if !self
            .state
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .contains_key(task_id)
        {
            return Err(AppError::new(
                "download_task_not_found",
                "The download task metadata no longer exists.",
            ));
        }

        let deadline = Instant::now() + Duration::from_secs(2);
        loop {
            let is_active = self
                .state
                .active_tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .contains(task_id);
            if !is_active {
                break;
            }
            if Instant::now() >= deadline {
                return Err(AppError::new(
                    "download_stopping",
                    "The previous download worker is still stopping. Try again shortly.",
                ));
            }
            thread::sleep(Duration::from_millis(10));
        }

        let resumed = self
            .state
            .update_task(task_id, |task| {
                task.state = DownloadTaskState::Queued;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.active_files = 0;
                task.retry_attempt = 0;
                task.max_retries = current_max_retries(&self.state);
                task.error_code = None;
                task.error_message = None;
            })
            .ok_or_else(|| task_not_found())?;
        self.state.publish(&resumed);
        self.schedule_queued()?;
        Ok(resumed)
    }

    pub(crate) fn automatic_paused_tasks(&self) -> Vec<(i64, DownloadTaskView)> {
        let tasks = self
            .state
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let requests = self
            .state
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let mut paused = tasks
            .values()
            .filter(|task| task.state == DownloadTaskState::Paused)
            .filter_map(|task| {
                requests
                    .get(&task.task_id)
                    .and_then(|request| request.automatic_candidate_queue_id)
                    .map(|queue_id| (queue_id, task.clone()))
            })
            .collect::<Vec<_>>();
        paused.sort_by_key(|(queue_id, _)| *queue_id);
        paused
    }

    pub(crate) fn mark_automatic_task_budget_paused(
        &self,
        task_id: &str,
        reason: &str,
    ) -> Result<DownloadTaskView, AppError> {
        self.state
            .update_task(task_id, |task| {
                task.state = DownloadTaskState::Paused;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.active_files = 0;
                task.error_code = Some("automatic_download_budget_exhausted".to_owned());
                task.error_message = Some(reason.to_owned());
            })
            .ok_or_else(task_not_found)
    }

    pub(crate) fn cancel(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        let task = self.require_task(task_id)?;
        if is_terminal(task.state) || task.state == DownloadTaskState::Cancelled {
            return Ok(task);
        }
        let control = self.control(task_id);
        if task.state == DownloadTaskState::Paused {
            if let Some(control) = control.as_ref() {
                control.request_cancel();
            }
            let deadline = Instant::now() + Duration::from_secs(2);
            while self
                .state
                .active_tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .contains(task_id)
            {
                if Instant::now() >= deadline {
                    return Err(AppError::new(
                        "download_stopping",
                        "The paused download worker is still stopping. Try cancellation again shortly.",
                    ));
                }
                thread::sleep(Duration::from_millis(10));
            }
            self.cleanup_overlay_staging(task_id);
            return self
                .state
                .update_task(task_id, |task| {
                    task.state = DownloadTaskState::Cancelled;
                    task.current_file_path = None;
                    task.current_file_bytes = 0;
                    task.current_file_size_bytes = 0;
                    task.active_files = 0;
                    task.error_code = Some("download_cancelled".to_owned());
                    task.error_message = Some("下载已取消，暂存文件已保留。".to_owned());
                })
                .ok_or_else(|| task_not_found());
        }
        if task.state == DownloadTaskState::Queued && control.is_none() {
            self.cleanup_overlay_staging(task_id);
            return self
                .state
                .update_task(task_id, |task| {
                    task.state = DownloadTaskState::Cancelled;
                    task.active_files = 0;
                    task.error_code = Some("download_cancelled".to_owned());
                    task.error_message = Some("下载已取消，暂存文件已保留。".to_owned());
                })
                .ok_or_else(|| task_not_found());
        }
        if let Some(control) = control {
            control.request_cancel();
        }
        self.state
            .update_task(task_id, |task| {
                task.state = DownloadTaskState::Cancelling;
                task.error_code = None;
                task.error_message = None;
            })
            .ok_or_else(|| task_not_found())
    }

    fn schedule_queued(&self) -> Result<(), AppError> {
        self.state.schedule_queued()
    }

    pub(crate) fn cleanup_staging(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        let task = self.require_task(task_id)?;
        if matches!(
            task.state,
            DownloadTaskState::Queued
                | DownloadTaskState::Preparing
                | DownloadTaskState::Downloading
                | DownloadTaskState::Finalizing
                | DownloadTaskState::Cancelling
                | DownloadTaskState::Completed
        ) {
            return Err(AppError::new(
                "download_not_cleanable",
                "Only paused, failed, or cancelled staging can be cleaned.",
            ));
        }
        if let Some(staging_path) = task.staging_path.as_deref() {
            let staging_root = Path::new(staging_path);
            match fs::remove_dir_all(staging_root) {
                Ok(()) => {}
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
                Err(error) => {
                    return Err(AppError::new(
                        "staging_cleanup_failed",
                        format!(
                            "Cannot remove download staging {}: {error}",
                            staging_root.display()
                        ),
                    ));
                }
            }
        }
        self.cleanup_overlay_staging(task_id);
        self.state
            .update_task(task_id, |task| {
                task.staging_path = None;
            })
            .ok_or_else(|| task_not_found())
    }

    fn require_task(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        self.task(task_id).ok_or_else(task_not_found)
    }

    fn control(&self, task_id: &str) -> Option<Arc<DownloadControl>> {
        self.state
            .controls
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(task_id)
            .cloned()
    }

    fn cleanup_overlay_staging(&self, task_id: &str) {
        self.state.cleanup_overlay_staging(task_id);
    }
}

impl DownloadManagerState {
    fn cleanup_overlay_staging(&self, task_id: &str) {
        let request = self
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(task_id)
            .cloned();
        if let Some(request) = request {
            let _ = cleanup_overlay_staging(&request);
        }
    }

    fn schedule_queued(self: &Arc<Self>) -> Result<(), AppError> {
        if self.shutting_down.load(Ordering::SeqCst) {
            return Ok(());
        }
        let _scheduling = self
            .scheduling
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if self.shutting_down.load(Ordering::SeqCst) {
            return Ok(());
        }
        loop {
            let max_concurrent_works = self
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .max_concurrent_works
                .max(1) as usize;
            let active_count = self
                .active_tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .len();
            if active_count >= max_concurrent_works {
                break;
            }
            let next_task_id = {
                let tasks = self
                    .tasks
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner());
                let mut queued: Vec<_> = tasks
                    .values()
                    .filter(|task| task.state == DownloadTaskState::Queued)
                    .collect();
                queued.sort_by(|left, right| left.task_id.cmp(&right.task_id));
                queued.first().map(|task| task.task_id.clone())
            };
            let Some(task_id) = next_task_id else {
                break;
            };
            let request = self
                .requests
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .get(&task_id)
                .cloned();
            let Some(request) = request else {
                let _ = self.update_task(&task_id, |task| {
                    task.state = DownloadTaskState::Failed;
                    task.error_code = Some("download_task_metadata_missing".to_owned());
                    task.error_message = Some("下载任务元数据缺失，无法继续。".to_owned());
                });
                continue;
            };
            let _ = self.update_task(&task_id, |task| {
                task.state = DownloadTaskState::Preparing;
                task.active_files = 0;
            });
            self.active_tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .insert(task_id.clone());
            if let Err(error) = self.spawn_task(request) {
                self.active_tasks
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .remove(&task_id);
                return Err(error);
            }
        }
        Ok(())
    }

    fn spawn_task(self: &Arc<Self>, request: Arc<DownloadRequest>) -> Result<(), AppError> {
        let request_task_id = request.task_id.clone();
        let failure_task_id = request.task_id.clone();
        let control = Arc::new(DownloadControl::default());
        self.controls
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(request_task_id.clone(), control.clone());

        let state = self.clone();
        thread::Builder::new()
            .name(format!("asmr-download-{request_task_id}"))
            .spawn(move || {
                let outcome = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    run_download(&state, &request, &control)
                }))
                .unwrap_or_else(|_| {
                    Err(DownloadRunError::Failed(AppError::new(
                        "internal_download_error",
                        "The download worker stopped unexpectedly.",
                    )))
                });
                state.finish(&request_task_id, &control, outcome);
            })
            .map_err(|error| {
                self.cleanup_overlay_staging(&failure_task_id);
                let terminal = self.update_task(&failure_task_id, |task| {
                    task.state = DownloadTaskState::Failed;
                    task.active_files = 0;
                    task.error_code = Some("download_worker_unavailable".to_owned());
                    task.error_message = Some(
                        "下载工作线程启动失败，请重启应用后重试（错误码：download_worker_unavailable）。"
                            .to_owned(),
                    );
                });
                if terminal.is_some() {
                    self.clear_active(&failure_task_id);
                }
                self.controls
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .remove(&failure_task_id);
                AppError::new(
                    "download_worker_unavailable",
                    format!("Cannot start the download worker: {error}"),
                )
            })?;
        Ok(())
    }

    fn update_task(
        &self,
        task_id: &str,
        update: impl FnOnce(&mut DownloadTaskView),
    ) -> Option<DownloadTaskView> {
        let task = {
            let mut tasks = self
                .tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            let mut updated = tasks.get(task_id)?.clone();
            update(&mut updated);
            let request = self
                .requests
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .get(task_id)
                .cloned();
            let network_transferred_bytes = self
                .network_transferred
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .get(task_id)
                .copied()
                .unwrap_or_default();
            if let Some(request) = request {
                let record = PersistedDownloadTask {
                    request: (*request).clone(),
                    task: updated.clone(),
                    network_transferred_bytes,
                };
                let _ = save_download_task(&self.database_path, &record);
            }
            if let Some(entry) = tasks.get_mut(task_id) {
                *entry = updated.clone();
            }
            updated
        };
        if let Some(observer) = self.lifecycle_observer.as_deref() {
            observer.task_observed(&task);
            let queue_id = self
                .requests
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .get(task_id)
                .and_then(|request| request.automatic_candidate_queue_id);
            if let Some(queue_id) = queue_id {
                observer.observe(queue_id, &task);
            }
        }
        self.publish(&task);
        Some(task)
    }

    fn record_network_progress(
        &self,
        task_id: &str,
        network_transferred_bytes: u64,
    ) -> Result<(), AppError> {
        {
            let mut transferred = self
                .network_transferred
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            let current = transferred.entry(task_id.to_owned()).or_default();
            *current = (*current).max(network_transferred_bytes);
        }
        self.persist_task(task_id)
    }

    fn reserve_transfer(
        &self,
        request: &DownloadRequest,
        requested_bytes: u64,
    ) -> Result<TransferReservation, AppError> {
        match (
            request.automatic_candidate_queue_id,
            self.lifecycle_observer.as_deref(),
        ) {
            (Some(queue_id), Some(observer)) => {
                observer.reserve_transfer(queue_id, &request.task_id, requested_bytes)
            }
            _ => Ok(TransferReservation::Unlimited),
        }
    }

    fn settle_transfer(
        &self,
        request: &DownloadRequest,
        reservation: &TransferReservation,
        network_transferred_bytes: u64,
    ) -> Result<(), AppError> {
        let Some(reserved_bytes) = reservation.granted_bytes() else {
            self.record_network_progress(&request.task_id, network_transferred_bytes)?;
            return Ok(());
        };
        self.record_network_progress(&request.task_id, network_transferred_bytes)?;
        match (
            request.automatic_candidate_queue_id,
            self.lifecycle_observer.as_deref(),
        ) {
            (Some(queue_id), Some(observer)) => observer.settle_transfer(
                queue_id,
                &request.task_id,
                reserved_bytes,
                network_transferred_bytes,
            ),
            _ => Ok(()),
        }
    }

    fn persist_task(&self, task_id: &str) -> Result<(), AppError> {
        let tasks = self
            .tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let task = tasks.get(task_id).cloned();
        let request = self
            .requests
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(task_id)
            .cloned();
        let network_transferred_bytes = self
            .network_transferred
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(task_id)
            .copied()
            .unwrap_or_default();
        if let (Some(task), Some(request)) = (task, request) {
            let record = PersistedDownloadTask {
                request: (*request).clone(),
                task,
                network_transferred_bytes,
            };
            save_download_task(&self.database_path, &record)?;
        }
        Ok(())
    }

    fn finish(
        self: &Arc<Self>,
        task_id: &str,
        control: &Arc<DownloadControl>,
        outcome: Result<(), DownloadRunError>,
    ) {
        self.cleanup_overlay_staging(task_id);
        let mut controls = self
            .controls
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if controls
            .get(task_id)
            .is_some_and(|current| Arc::ptr_eq(current, control))
        {
            controls.remove(task_id);
        }
        drop(controls);

        let task = match outcome {
            Ok(()) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Completed;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.active_files = 0;
                task.transferred_bytes = task.total_bytes;
                task.completed_files = task.total_files;
                task.staging_path = None;
                task.error_code = None;
                task.error_message = None;
            }),
            Err(DownloadRunError::Paused) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Paused;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.active_files = 0;
                task.error_code = Some("download_paused".to_owned());
                task.error_message = Some("下载已暂停，可从暂存文件继续。".to_owned());
            }),
            Err(DownloadRunError::Cancelled) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Cancelled;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.active_files = 0;
                task.error_code = Some("download_cancelled".to_owned());
                task.error_message = Some("下载已取消，暂存文件已保留。".to_owned());
            }),
            Err(DownloadRunError::BudgetExceeded(message)) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Paused;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.active_files = 0;
                task.error_code = Some("automatic_download_budget_exhausted".to_owned());
                task.error_message = Some(message);
            }),
            Err(DownloadRunError::Retryable(error) | DownloadRunError::Failed(error)) => self
                .update_task(task_id, |task| {
                    task.state = DownloadTaskState::Failed;
                    task.current_file_path = None;
                    task.current_file_bytes = 0;
                    task.current_file_size_bytes = 0;
                    task.active_files = 0;
                    task.error_code = Some(error.code.clone());
                    task.error_message = Some(error.message.clone());
                }),
        };
        if task.is_none() {
            self.clear_active(task_id);
            return;
        }
        self.clear_active(task_id);
        let _ = self.schedule_queued();
    }

    fn clear_active(&self, task_id: &str) {
        self.active_tasks
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .remove(task_id);
    }

    fn publish(&self, task: &DownloadTaskView) {
        let mut subscribers = self
            .subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        subscribers.retain(|sink| sink.add(task.clone()).is_ok());
    }
}

fn load_download_tasks(database_path: &Path) -> Result<Vec<PersistedDownloadTask>, AppError> {
    let connection = Connection::open(database_path).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot open download task storage: {error}"),
        )
    })?;
    connection
        .busy_timeout(Duration::from_secs(5))
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot configure download task storage: {error}"),
            )
        })?;
    let mut statement = connection
        .prepare("SELECT payload FROM download_tasks ORDER BY task_id")
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot read download task storage: {error}"),
            )
        })?;
    let rows = statement
        .query_map([], |row| row.get::<_, String>(0))
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot query download task storage: {error}"),
            )
        })?;
    let mut tasks = Vec::new();
    for row in rows {
        let payload = row.map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot read stored download task: {error}"),
            )
        })?;
        tasks.push(serde_json::from_str(&payload).map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Stored download task metadata is invalid: {error}"),
            )
        })?);
    }
    Ok(tasks)
}

fn save_download_task(database_path: &Path, task: &PersistedDownloadTask) -> Result<(), AppError> {
    let connection = Connection::open(database_path).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot open download task storage: {error}"),
        )
    })?;
    connection
        .busy_timeout(Duration::from_secs(5))
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot configure download task storage: {error}"),
            )
        })?;
    let payload = serde_json::to_string(task).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot serialize download task metadata: {error}"),
        )
    })?;
    let updated_at = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis().to_string())
        .unwrap_or_else(|_| "0".to_owned());
    connection
        .execute(
            "INSERT INTO download_tasks (task_id, payload, updated_at) VALUES (?1, ?2, ?3)
             ON CONFLICT(task_id) DO UPDATE SET payload = excluded.payload, updated_at = excluded.updated_at",
            params![task.task.task_id, payload, updated_at],
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot persist download task metadata: {error}"),
            )
        })?;
    Ok(())
}

fn current_max_retries(state: &DownloadManagerState) -> i32 {
    state
        .settings
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .max_retries
}

fn task_view_for_request(
    request: &DownloadRequest,
    settings: &DownloadSettingsView,
) -> Result<DownloadTaskView, AppError> {
    Ok(DownloadTaskView {
        task_id: request.task_id.clone(),
        work_id: request.work_id.clone(),
        overlay_download: request.overlay_download,
        state: DownloadTaskState::Queued,
        current_file_path: None,
        completed_files: 0,
        total_files: i32::try_from(request.files.len()).map_err(|_| {
            AppError::new("invalid_remote_tree", "The Remote File Tree is too large.")
        })?,
        transferred_bytes: 0,
        total_bytes: i64::try_from(request.total_bytes).map_err(|_| {
            AppError::new(
                "invalid_remote_tree",
                "The Remote File Tree size exceeds the supported range.",
            )
        })?,
        current_file_bytes: 0,
        current_file_size_bytes: 0,
        active_files: 0,
        retry_attempt: 0,
        max_retries: settings.max_retries,
        staging_path: Some(request.staging_work_root.to_string_lossy().into_owned()),
        error_code: None,
        error_message: None,
    })
}

fn task_not_found() -> AppError {
    AppError::new(
        "download_task_not_found",
        "The download task no longer exists.",
    )
}

fn overlay_staging_directory(library_root: &Path, task_id: &str) -> Result<PathBuf, AppError> {
    let mut task_components = Path::new(task_id).components();
    if !matches!(task_components.next(), Some(Component::Normal(_)))
        || task_components.next().is_some()
    {
        return Err(AppError::new(
            "overlay_staging_unavailable",
            "The download task ID is not a safe staging directory name.",
        ));
    }
    let library_parent = library_root.parent().ok_or_else(|| {
        AppError::new(
            "invalid_download_settings",
            "The Library Root must have a parent directory for Overlay Download staging.",
        )
    })?;
    Ok(library_parent.join(OVERLAY_STAGING_ROOT_NAME).join(task_id))
}

fn cleanup_overlay_staging(request: &DownloadRequest) -> Result<(), AppError> {
    let Some(staging_directory) = request.overlay_staging_directory.as_deref() else {
        return Ok(());
    };
    let expected = overlay_staging_directory(&request.library_root, &request.task_id)?;
    if staging_directory != expected {
        return Err(AppError::new(
            "overlay_staging_cleanup_failed",
            "Overlay staging does not match the application-managed location.",
        ));
    }
    remove_overlay_path(staging_directory).map_err(|error| {
        AppError::new(
            "overlay_staging_cleanup_failed",
            format!(
                "Cannot remove Overlay Download staging {}: {error}",
                staging_directory.display()
            ),
        )
    })?;
    if let Some(staging_root) = staging_directory.parent() {
        match fs::remove_dir(staging_root) {
            Ok(()) => {}
            Err(error)
                if matches!(
                    error.kind(),
                    std::io::ErrorKind::NotFound | std::io::ErrorKind::DirectoryNotEmpty
                ) => {}
            Err(error) => {
                return Err(AppError::new(
                    "overlay_staging_cleanup_failed",
                    format!(
                        "Cannot remove Overlay Download staging root {}: {error}",
                        staging_root.display()
                    ),
                ));
            }
        }
    }
    Ok(())
}

fn remove_overlay_path(path: &Path) -> std::io::Result<()> {
    match fs::symlink_metadata(path) {
        Ok(metadata) if metadata.file_type().is_dir() && !metadata.file_type().is_symlink() => {
            fs::remove_dir_all(path)
        }
        Ok(_) => fs::remove_file(path),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(error),
    }
}

const CONTROL_RUNNING: u8 = 0;
const CONTROL_PAUSE: u8 = 1;
const CONTROL_CANCEL: u8 = 2;

#[derive(Default)]
struct DownloadControl {
    request: AtomicU8,
}

impl DownloadControl {
    fn request_pause(&self) {
        let _ = self.request.compare_exchange(
            CONTROL_RUNNING,
            CONTROL_PAUSE,
            Ordering::SeqCst,
            Ordering::SeqCst,
        );
    }

    fn request_cancel(&self) {
        self.request.store(CONTROL_CANCEL, Ordering::SeqCst);
    }

    fn requested(&self) -> u8 {
        self.request.load(Ordering::SeqCst)
    }
}

fn prepare_request(
    work: WorkDetail,
    temp_directory: &Path,
    library_root: &Path,
    allow_overlay_download: bool,
    automatic_candidate_queue_id: Option<i64>,
    state: &DownloadManagerState,
) -> Result<DownloadRequest, AppError> {
    let work_id = normalize_work_id(&work.work_id)?;
    let files = validate_remote_tree(&work.tree)?;
    let total_bytes = files.iter().try_fold(0_u64, |total, file| {
        total.checked_add(file.size_bytes).ok_or_else(|| {
            AppError::new(
                "invalid_remote_tree",
                "The Remote File Tree size exceeds the supported range.",
            )
        })
    })?;
    ensure_sufficient_space(temp_directory, total_bytes, "download staging")?;

    let target_work_root = library_root.join(&work_id);
    let overlay_download = match fs::symlink_metadata(&target_work_root) {
        Ok(metadata) if allow_overlay_download && is_plain_directory(&metadata) => true,
        Ok(_) if allow_overlay_download => {
            return Err(AppError::new(
                "work_root_not_directory",
                format!(
                    "The exact Work Root path {} exists but is not a directory.",
                    target_work_root.display()
                ),
            ));
        }
        Ok(_) => {
            return Err(AppError::new(
                "work_root_exists",
                format!(
                    "The exact Work Root {} already exists.",
                    target_work_root.display()
                ),
            ));
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => false,
        Err(error) => {
            return Err(AppError::new(
                "library_unavailable",
                format!(
                    "Cannot inspect the target Work Root {}: {error}",
                    target_work_root.display()
                ),
            ));
        }
    };

    if !overlay_download {
        ensure_sufficient_space(library_root, total_bytes, "Library Root")?;
    }

    let sequence = state.sequence.fetch_add(1, Ordering::Relaxed);
    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or_default();
    let task_id = format!("download-{}-{nonce}-{sequence}", std::process::id());
    let staging_root = temp_directory.join(&work_id);
    let overlay_staging_directory = overlay_download
        .then(|| overlay_staging_directory(library_root, &task_id))
        .transpose()?;
    let existing_staging_task = state
        .tasks
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .values()
        .find(|task| task.work_id == work_id && task.staging_path.is_some())
        .map(|task| task.task_id.clone());
    if let Some(existing_task_id) = existing_staging_task {
        return Err(AppError::new(
            "staging_work_exists",
            format!(
                "Staging for {} is still owned by task {}. Resume or clean that task before starting another download for this Work.",
                work_id, existing_task_id
            ),
        ));
    }
    if staging_root.exists() {
        return Err(AppError::new(
            "staging_work_exists",
            format!(
                "Staging for {} already exists at {}. Resume or clean the existing task before starting another download for this Work.",
                work_id,
                staging_root.display()
            ),
        ));
    }
    Ok(DownloadRequest {
        task_id,
        work_id,
        automatic_candidate_queue_id,
        overlay_download,
        files,
        total_bytes,
        library_root: library_root.to_owned(),
        staging_work_root: staging_root,
        overlay_staging_directory,
    })
}

fn ensure_sufficient_space(
    path: &Path,
    required_bytes: u64,
    purpose: &str,
) -> Result<(), AppError> {
    let available = available_space(path).map_err(|error| {
        AppError::new(
            "disk_space_unavailable",
            format!(
                "Cannot determine free space for the {purpose} at {}: {error}",
                path.display()
            ),
        )
    })?;
    if available < required_bytes {
        return Err(AppError::new(
            "insufficient_disk_space",
            format!(
                "Insufficient disk space for the {purpose}: {} required, {} available.",
                format_byte_count(required_bytes),
                format_byte_count(available)
            ),
        ));
    }
    Ok(())
}

fn format_byte_count(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KiB", "MiB", "GiB", "TiB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1024.0 && unit + 1 < UNITS.len() {
        value /= 1024.0;
        unit += 1;
    }
    if unit == 0 {
        format!("{} {}", bytes, UNITS[unit])
    } else {
        format!("{value:.1} {}", UNITS[unit])
    }
}

#[cfg(windows)]
fn available_space(path: &Path) -> Result<u64, std::io::Error> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW;

    let wide_path: Vec<u16> = path
        .as_os_str()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();
    let mut available = 0_u64;
    let succeeded = unsafe {
        GetDiskFreeSpaceExW(
            wide_path.as_ptr(),
            &mut available,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    };
    if succeeded == 0 {
        Err(std::io::Error::last_os_error())
    } else {
        Ok(available)
    }
}

#[cfg(unix)]
fn available_space(path: &Path) -> Result<u64, std::io::Error> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    let path = CString::new(path.as_os_str().as_bytes())?;
    let mut stats = std::mem::MaybeUninit::<libc::statvfs>::uninit();
    let result = unsafe { libc::statvfs(path.as_ptr(), stats.as_mut_ptr()) };
    if result != 0 {
        return Err(std::io::Error::last_os_error());
    }
    let stats = unsafe { stats.assume_init() };
    Ok(stats.f_bavail.saturating_mul(stats.f_frsize))
}

fn normalize_work_id(work_id: &str) -> Result<String, AppError> {
    let work_id = work_id.trim();
    let prefix = work_id
        .get(..2)
        .map(str::to_ascii_uppercase)
        .unwrap_or_default();
    let digits = work_id.get(2..).unwrap_or_default();
    if !matches!(prefix.as_str(), "RJ" | "VJ" | "BJ")
        || digits.is_empty()
        || !digits.bytes().all(|byte| byte.is_ascii_digit())
    {
        return Err(AppError::new(
            "invalid_work_id",
            "The Work ID must be an RJ, VJ, or BJ identifier with numeric digits.",
        ));
    }
    Ok(format!("{prefix}{digits}"))
}

pub(crate) fn work_detail_for_selection(
    work: &WorkDetail,
    selected_paths: &[String],
) -> Result<WorkDetail, AppError> {
    let selected_keys: HashSet<_> = selected_paths
        .iter()
        .map(|path| {
            normalize_remote_path(path)
                .map(|normalized| display_relative_path(&normalized).to_lowercase())
        })
        .collect::<Result<_, _>>()?;
    if selected_keys.is_empty() {
        return Err(AppError::new(
            "empty_download_selection",
            "Select at least one file to download.",
        ));
    }

    let mut selected_directory_keys = HashSet::new();
    for key in &selected_keys {
        let mut parts = key.split('/').collect::<Vec<_>>();
        parts.pop();
        let mut prefix = String::new();
        for part in parts {
            if !prefix.is_empty() {
                prefix.push('/');
            }
            prefix.push_str(part);
            selected_directory_keys.insert(prefix.clone());
        }
    }

    let mut tree = Vec::new();
    let mut file_count = 0_i32;
    let mut total_size_bytes = 0_i64;
    for entry in &work.tree {
        let normalized = normalize_remote_path(&entry.path)?;
        let key = display_relative_path(&normalized).to_lowercase();
        let include = if entry.is_directory {
            selected_directory_keys.contains(&key)
        } else {
            selected_keys.contains(&key)
        };
        if !include {
            continue;
        }
        if !entry.is_directory {
            file_count = file_count.checked_add(1).ok_or_else(|| {
                AppError::new("invalid_remote_tree", "The Remote File Tree is too large.")
            })?;
            total_size_bytes = total_size_bytes
                .checked_add(entry.size_bytes)
                .ok_or_else(|| {
                    AppError::new(
                        "invalid_remote_tree",
                        "The Remote File Tree size exceeds the supported range.",
                    )
                })?;
        }
        tree.push(entry.clone());
    }

    if file_count == 0 {
        return Err(AppError::new(
            "empty_download_selection",
            "Select at least one file to download.",
        ));
    }

    Ok(WorkDetail {
        work_id: work.work_id.clone(),
        title: work.title.clone(),
        circle: work.circle.clone(),
        cover_url: work.cover_url.clone(),
        has_subtitle: work.has_subtitle,
        file_count,
        total_size_bytes,
        tree,
    })
}

pub(crate) fn plan_download_selection(
    work: &WorkDetail,
    selected_paths: &[String],
) -> Result<crate::api::DownloadSelectionPlan, AppError> {
    let files = validate_remote_tree(&work.tree)?;
    let available_keys: HashSet<_> = files
        .iter()
        .map(|file| file.display_path.to_lowercase())
        .collect();
    let mut selected_keys = HashSet::new();
    for raw_path in selected_paths {
        let normalized = normalize_remote_path(raw_path)?;
        let canonical = display_relative_path(&normalized);
        let key = canonical.to_lowercase();
        if !available_keys.contains(&key) {
            return Err(AppError::new(
                "invalid_download_selection",
                format!("{canonical:?} is not a file in this Work's Remote File Tree."),
            ));
        }
        selected_keys.insert(key);
    }

    let mut planned_paths = Vec::new();
    let mut selected_size_bytes = 0_i64;
    for file in &files {
        let key = file.display_path.to_lowercase();
        if !selected_keys.contains(&key) {
            continue;
        }
        planned_paths.push(file.display_path.clone());
        selected_size_bytes = selected_size_bytes
            .checked_add(i64::try_from(file.size_bytes).map_err(|_| {
                AppError::new(
                    "invalid_remote_tree",
                    "The Remote File Tree size exceeds the supported range.",
                )
            })?)
            .ok_or_else(|| {
                AppError::new(
                    "invalid_remote_tree",
                    "The Remote File Tree size exceeds the supported range.",
                )
            })?;
    }

    if planned_paths.is_empty() {
        return Err(AppError::new(
            "empty_download_selection",
            "Select at least one file to download.",
        ));
    }

    let selected_count = i32::try_from(planned_paths.len())
        .map_err(|_| AppError::new("invalid_remote_tree", "The Remote File Tree is too large."))?;
    Ok(crate::api::DownloadSelectionPlan {
        selected_paths: planned_paths,
        selected_count,
        selected_size_bytes,
    })
}

pub(crate) fn plan_manual_selection_with_exclusions(
    work: &WorkDetail,
    rules: &[crate::exclusion::NormalizedExclusionRule],
) -> Result<crate::api::ManualSelectionPlanView, AppError> {
    let files = validate_remote_tree(&work.tree)?;
    let mut selected_paths = Vec::new();
    let mut excluded_files = Vec::new();
    let mut selected_size_bytes = 0_i64;

    for file in &files {
        let matched_rules = crate::exclusion::matching_rules(&file.display_path, rules);
        if matched_rules.is_empty() {
            selected_paths.push(file.display_path.clone());
            selected_size_bytes = selected_size_bytes
                .checked_add(i64::try_from(file.size_bytes).map_err(|_| {
                    AppError::new(
                        "invalid_remote_tree",
                        "The Remote File Tree size exceeds the supported range.",
                    )
                })?)
                .ok_or_else(|| {
                    AppError::new(
                        "invalid_remote_tree",
                        "The Remote File Tree size exceeds the supported range.",
                    )
                })?;
        } else {
            excluded_files.push(crate::api::ExcludedFileView {
                path: file.display_path.clone(),
                matched_rules,
            });
        }
    }

    let selected_count = i32::try_from(selected_paths.len())
        .map_err(|_| AppError::new("invalid_remote_tree", "The Remote File Tree is too large."))?;
    Ok(crate::api::ManualSelectionPlanView {
        selected_paths,
        selected_count,
        selected_size_bytes,
        excluded_files,
    })
}

pub(crate) fn plan_audio_priority_selection_with_exclusions(
    work: &WorkDetail,
    rules: &[crate::exclusion::NormalizedExclusionRule],
) -> Result<crate::api::DownloadSelectionPlan, AppError> {
    const AUDIO_FORMATS: [&str; 3] = ["mp3", "wav", "flac"];

    let files = validate_remote_tree(&work.tree)?;
    let allowed_files = files
        .iter()
        .filter(|file| crate::exclusion::matching_rules(&file.display_path, rules).is_empty())
        .collect::<Vec<_>>();
    let selected_format = AUDIO_FORMATS
        .into_iter()
        .find(|format| {
            allowed_files.iter().any(|file| {
                Path::new(&file.display_path)
                    .extension()
                    .is_some_and(|extension| extension.eq_ignore_ascii_case(format))
            })
        })
        .ok_or_else(|| {
            AppError::new(
                "no_audio_format_available",
                "The Work contains no MP3, WAV, or FLAC audio files.",
            )
        })?;

    let selected_paths = allowed_files
        .iter()
        .filter(|file| {
            let extension = Path::new(&file.display_path).extension();
            if extension.is_some_and(|extension| {
                AUDIO_FORMATS
                    .iter()
                    .any(|format| extension.eq_ignore_ascii_case(format))
            }) {
                return extension
                    .is_some_and(|extension| extension.eq_ignore_ascii_case(selected_format));
            }

            let lower_name = file
                .relative_path
                .file_name()
                .map(|name| name.to_string_lossy().to_ascii_lowercase())
                .unwrap_or_default();
            !AUDIO_FORMATS
                .iter()
                .filter(|format| !format.eq_ignore_ascii_case(selected_format))
                .any(|format| lower_name.contains(&format!(".{format}.")))
        })
        .map(|file| file.display_path.clone())
        .collect::<Vec<_>>();

    plan_download_selection(work, &selected_paths)
}

fn validate_remote_tree(entries: &[RemoteFileEntry]) -> Result<Vec<DownloadFile>, AppError> {
    let mut files = Vec::new();
    let mut path_kinds: HashMap<String, ValidatedPathKindValue> = HashMap::new();

    for entry in entries {
        let relative_path = normalize_remote_path(&entry.path)?;
        register_normalized_path(&relative_path, entry.is_directory, &mut path_kinds)?;
        if entry.is_directory {
            continue;
        }
        if entry.size_bytes < 0 {
            return Err(AppError::new(
                "invalid_remote_tree",
                format!("{} has a negative expected size.", entry.path),
            ));
        }
        let download_url = entry.download_url.as_deref().ok_or_else(|| {
            AppError::new(
                "invalid_remote_path",
                format!("{} has no direct download URL.", entry.path),
            )
        })?;
        let url = Url::parse(download_url).map_err(|error| {
            AppError::new(
                "invalid_remote_path",
                format!("{} has an invalid download URL: {error}", entry.path),
            )
        })?;
        if !matches!(url.scheme(), "http" | "https") {
            return Err(AppError::new(
                "invalid_remote_path",
                format!("{} must use an HTTP or HTTPS download URL.", entry.path),
            ));
        }
        files.push(DownloadFile {
            display_path: display_relative_path(&relative_path),
            relative_path,
            size_bytes: u64::try_from(entry.size_bytes).map_err(|_| {
                AppError::new(
                    "invalid_remote_tree",
                    format!("{} has an invalid expected size.", entry.path),
                )
            })?,
            url: url.to_string(),
        });
    }

    if files.is_empty() {
        return Err(AppError::new(
            "empty_download_selection",
            "The Remote File Tree contains no files to download.",
        ));
    }
    Ok(files)
}

fn normalize_remote_path(raw: &str) -> Result<PathBuf, AppError> {
    if raw.trim().is_empty() {
        return Err(invalid_remote_path(raw, "the path is empty"));
    }
    if raw.starts_with('/') || raw.starts_with('\\') || raw.starts_with("//") {
        return Err(invalid_remote_path(raw, "absolute paths are not allowed"));
    }
    if raw
        .split(['/', '\\'])
        .next()
        .is_some_and(|first| first.len() >= 2 && first.as_bytes()[1] == b':')
    {
        return Err(invalid_remote_path(
            raw,
            "drive-qualified paths are not allowed",
        ));
    }

    let mut normalized = PathBuf::new();
    let mut saw_component = false;
    for component in raw.split(['/', '\\']) {
        if component.is_empty() || component == "." || component == ".." {
            return Err(invalid_remote_path(
                raw,
                "empty, current, and parent components are not allowed",
            ));
        }
        validate_windows_component(raw, component)?;
        normalized.push(component);
        saw_component = true;
    }
    if !saw_component || normalized.as_os_str().is_empty() {
        return Err(invalid_remote_path(raw, "the path is empty"));
    }

    if normalized
        .components()
        .any(|component| !matches!(component, Component::Normal(_)))
    {
        return Err(invalid_remote_path(
            raw,
            "the path must be relative and remain inside the Work Root",
        ));
    }
    Ok(normalized)
}

fn validate_windows_component(raw_path: &str, component: &str) -> Result<(), AppError> {
    if component.chars().any(|character| {
        character <= '\u{1f}' || matches!(character, '<' | '>' | ':' | '"' | '|' | '?' | '*')
    }) {
        return Err(invalid_remote_path(
            raw_path,
            "Windows forbidden characters are not allowed",
        ));
    }
    if component.ends_with('.') || component.ends_with(' ') {
        return Err(invalid_remote_path(
            raw_path,
            "names cannot end with a dot or space",
        ));
    }
    let base = component
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end_matches([' ', '.'])
        .to_ascii_uppercase();
    let reserved = matches!(base.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || (base.len() == 4
            && (base.starts_with("COM") || base.starts_with("LPT"))
            && base.as_bytes()[3].is_ascii_digit()
            && base.as_bytes()[3] != b'0');
    if reserved {
        return Err(invalid_remote_path(
            raw_path,
            "Windows reserved device names are not allowed",
        ));
    }
    Ok(())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum ValidatedPathKind {
    Directory,
    File,
}

#[derive(Clone, Debug)]
struct ValidatedPathKindValue {
    canonical: String,
    kind: ValidatedPathKind,
}

fn register_normalized_path(
    path: &Path,
    is_directory: bool,
    paths: &mut HashMap<String, ValidatedPathKindValue>,
) -> Result<(), AppError> {
    let mut prefix = PathBuf::new();
    let components: Vec<_> = path
        .components()
        .map(|component| match component {
            Component::Normal(value) => value.to_string_lossy().into_owned(),
            _ => String::new(),
        })
        .collect();
    for (index, component) in components.iter().enumerate() {
        if component.is_empty() {
            return Err(invalid_remote_path(
                &path.to_string_lossy(),
                "the path must remain inside the Work Root",
            ));
        }
        prefix.push(component);
        let canonical = display_relative_path(&prefix);
        let key = canonical.to_lowercase();
        let final_component = index + 1 == components.len();
        let expected_kind = if final_component && !is_directory {
            ValidatedPathKind::File
        } else {
            ValidatedPathKind::Directory
        };
        match paths.get_mut(&key) {
            Some(existing) if existing.canonical != canonical => {
                return Err(invalid_remote_path(
                    &path.to_string_lossy(),
                    "paths differing only by case are not allowed",
                ));
            }
            Some(existing) if final_component => {
                return Err(invalid_remote_path(
                    &path.to_string_lossy(),
                    if existing.kind == expected_kind {
                        "the same path appears more than once"
                    } else {
                        "a file and folder cannot share the same path"
                    },
                ));
            }
            Some(existing) if existing.kind == ValidatedPathKind::File => {
                return Err(invalid_remote_path(
                    &path.to_string_lossy(),
                    "a file cannot also be a parent folder",
                ));
            }
            Some(_) => {}
            None => {
                paths.insert(
                    key,
                    ValidatedPathKindValue {
                        canonical,
                        kind: expected_kind,
                    },
                );
            }
        }
    }
    Ok(())
}

fn display_relative_path(path: &Path) -> String {
    path.components()
        .filter_map(|component| match component {
            Component::Normal(value) => Some(value.to_string_lossy().into_owned()),
            _ => None,
        })
        .collect::<Vec<_>>()
        .join("/")
}

fn invalid_remote_path(path: &str, reason: &str) -> AppError {
    AppError::new(
        "invalid_remote_path",
        format!("Unsafe Remote File Tree path {path:?}: {reason}."),
    )
}

#[derive(Debug)]
enum DownloadRunError {
    Paused,
    Cancelled,
    BudgetExceeded(String),
    Retryable(AppError),
    Failed(AppError),
}

type DownloadRunResult<T> = Result<T, DownloadRunError>;

fn run_download(
    state: &DownloadManagerState,
    request: &DownloadRequest,
    control: &DownloadControl,
) -> DownloadRunResult<()> {
    check_control(control)?;
    update_state(
        state,
        &request.task_id,
        DownloadTaskState::Preparing,
        |task| {
            task.error_code = None;
            task.error_message = None;
        },
    );
    let staging_space_path = request
        .staging_work_root
        .ancestors()
        .find(|path| path.exists())
        .unwrap_or_else(|| Path::new("."));
    ensure_sufficient_space(staging_space_path, request.total_bytes, "download staging")
        .map_err(DownloadRunError::Failed)?;
    if !request.overlay_download {
        ensure_sufficient_space(&request.library_root, request.total_bytes, "Library Root")
            .map_err(DownloadRunError::Failed)?;
    }
    create_staging_directory(&request.staging_work_root)?;
    let settings = state
        .settings
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone();

    let client = Client::builder()
        .timeout(Duration::from_secs(
            u64::try_from(settings.timeout_seconds).unwrap_or(300),
        ))
        .build()
        .map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "download_client_unavailable",
                format!("Cannot create the download HTTP client: {error}"),
            ))
        })?;
    let active_files = AtomicI32::new(0);
    let next_file = AtomicUsize::new(0);
    let abort = AtomicBool::new(false);
    let network_transferred_bytes = Arc::new(AtomicU64::new(
        state
            .network_transferred
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(&request.task_id)
            .copied()
            .unwrap_or_default(),
    ));
    let first_failure: Mutex<Option<DownloadRunError>> = Mutex::new(None);
    let worker_count = usize::try_from(settings.files_per_work.max(1))
        .unwrap_or(1)
        .min(request.files.len());

    update_state(
        state,
        &request.task_id,
        DownloadTaskState::Downloading,
        |task| {
            task.active_files = 0;
            task.current_file_path = None;
            task.current_file_bytes = 0;
            task.current_file_size_bytes = 0;
        },
    );
    refresh_task_progress(state, request, 0, None, None);

    thread::scope(|scope| {
        for _ in 0..worker_count {
            scope.spawn(|| {
                loop {
                    if abort.load(Ordering::SeqCst) || check_control(control).is_err() {
                        break;
                    }
                    let index = next_file.fetch_add(1, Ordering::SeqCst);
                    let Some(file) = request.files.get(index) else {
                        break;
                    };
                    if staged_file_is_complete(request, file) {
                        refresh_task_progress(
                            state,
                            request,
                            active_files.load(Ordering::SeqCst),
                            None,
                            None,
                        );
                        continue;
                    }

                    let active = active_files.fetch_add(1, Ordering::SeqCst) + 1;
                    refresh_task_progress(state, request, active, Some(&file.display_path), None);
                    let result = download_file(
                        state,
                        request,
                        &client,
                        file,
                        control,
                        &abort,
                        &network_transferred_bytes,
                        settings.max_retries,
                        settings.speed_limit_bytes_per_second,
                    );
                    let active = active_files.fetch_sub(1, Ordering::SeqCst) - 1;
                    refresh_task_progress(state, request, active, None, None);
                    if let Err(error) = result {
                        {
                            let mut failure = first_failure
                                .lock()
                                .unwrap_or_else(|poisoned| poisoned.into_inner());
                            if failure.is_none() {
                                *failure = Some(error);
                            }
                        }
                        abort.store(true, Ordering::SeqCst);
                        break;
                    }
                }
            });
        }
    });

    check_control(control)?;
    if !request
        .files
        .iter()
        .all(|file| staged_file_is_complete(request, file))
    {
        let failure = first_failure
            .into_inner()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        return Err(failure.unwrap_or_else(|| {
            DownloadRunError::Failed(AppError::new(
                "download_incomplete",
                "Not every selected file reached staging.",
            ))
        }));
    }
    refresh_task_progress(state, request, 0, None, None);

    check_control(control)?;
    update_state(
        state,
        &request.task_id,
        DownloadTaskState::Finalizing,
        |task| {
            task.completed_files = task.total_files;
            task.transferred_bytes = task.total_bytes;
            task.current_file_path = None;
            task.current_file_bytes = 0;
            task.current_file_size_bytes = 0;
            task.active_files = 0;
        },
    );
    if request.overlay_download {
        commit_overlay_download(request, control)?;
    } else {
        commit_new_work_to_library(request, control)?;
    }

    let _ = fs::remove_dir_all(&request.staging_work_root);
    Ok(())
}

fn staged_file_is_complete(request: &DownloadRequest, file: &DownloadFile) -> bool {
    fs::metadata(request.staging_work_root.join(&file.relative_path))
        .ok()
        .is_some_and(|metadata| metadata.is_file() && metadata.len() == file.size_bytes)
}

fn refresh_task_progress(
    state: &DownloadManagerState,
    request: &DownloadRequest,
    active_files: i32,
    current_path: Option<&str>,
    current_file_bytes_override: Option<u64>,
) {
    let mut completed_files = 0_i32;
    let mut transferred_bytes = 0_u64;
    let mut current_file_bytes = 0_u64;
    let mut current_file_size_bytes = 0_u64;
    for file in &request.files {
        let destination = request.staging_work_root.join(&file.relative_path);
        if let Ok(metadata) = fs::metadata(&destination)
            && metadata.is_file()
            && metadata.len() == file.size_bytes
        {
            completed_files += 1;
            transferred_bytes = transferred_bytes.saturating_add(file.size_bytes);
            continue;
        }
        let partial_bytes = partial_path(&destination, &file.display_path)
            .ok()
            .and_then(|partial| fs::metadata(partial).ok())
            .filter(|metadata| metadata.is_file())
            .map(|metadata| metadata.len().min(file.size_bytes))
            .unwrap_or(0);
        transferred_bytes = transferred_bytes.saturating_add(partial_bytes);
        if current_path == Some(file.display_path.as_str()) {
            current_file_bytes = current_file_bytes_override.unwrap_or(partial_bytes);
            current_file_size_bytes = file.size_bytes;
        }
    }
    let _ = state.update_task(&request.task_id, |task| {
        task.completed_files = completed_files;
        task.transferred_bytes = i64::try_from(transferred_bytes).unwrap_or(i64::MAX);
        task.active_files = active_files;
        if let Some(path) = current_path {
            task.current_file_path = Some(path.to_owned());
            task.current_file_bytes = i64::try_from(current_file_bytes).unwrap_or(i64::MAX);
            task.current_file_size_bytes =
                i64::try_from(current_file_size_bytes).unwrap_or(i64::MAX);
        } else if active_files == 0 {
            task.current_file_path = None;
            task.current_file_bytes = 0;
            task.current_file_size_bytes = 0;
        }
    });
}

fn update_state(
    state: &DownloadManagerState,
    task_id: &str,
    new_state: DownloadTaskState,
    update: impl FnOnce(&mut DownloadTaskView),
) {
    let _ = state.update_task(task_id, |task| {
        task.state = new_state;
        update(task);
    });
}

fn create_staging_directory(staging_work_root: &Path) -> DownloadRunResult<()> {
    fs::create_dir_all(staging_work_root).map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "staging_unavailable",
            format!(
                "Cannot create download staging at {}: {error}",
                staging_work_root.display()
            ),
        ))
    })
}

fn download_file(
    state: &DownloadManagerState,
    request: &DownloadRequest,
    client: &Client,
    file: &DownloadFile,
    control: &DownloadControl,
    abort: &AtomicBool,
    network_transferred_bytes: &Arc<AtomicU64>,
    max_retries: i32,
    speed_limit_bytes_per_second: i32,
) -> DownloadRunResult<()> {
    let mut retry_attempt = 0_i32;
    loop {
        match download_file_once(
            state,
            request,
            client,
            file,
            control,
            abort,
            network_transferred_bytes,
            speed_limit_bytes_per_second,
        ) {
            Ok(()) => return Ok(()),
            Err(DownloadRunError::Paused) => return Err(DownloadRunError::Paused),
            Err(DownloadRunError::Cancelled) => return Err(DownloadRunError::Cancelled),
            Err(DownloadRunError::BudgetExceeded(message)) => {
                return Err(DownloadRunError::BudgetExceeded(message));
            }
            Err(DownloadRunError::Failed(error)) => {
                return Err(DownloadRunError::Failed(error));
            }
            Err(DownloadRunError::Retryable(error)) => {
                if retry_attempt >= max_retries {
                    let message = if max_retries > 0 {
                        format!(
                            "{} Retried {max_retries} times with exponential backoff before giving up.",
                            error.message
                        )
                    } else {
                        error.message
                    };
                    return Err(DownloadRunError::Failed(AppError::new(
                        &error.code,
                        message,
                    )));
                }
                retry_attempt += 1;
                let delay = Duration::from_millis(
                    100_u64.saturating_mul(1_u64 << (retry_attempt.saturating_sub(1).min(5))),
                );
                let _ = state.update_task(&request.task_id, |task| {
                    task.state = DownloadTaskState::Downloading;
                    task.retry_attempt = retry_attempt;
                    task.max_retries = max_retries;
                    task.error_code = Some("download_retrying".to_owned());
                    task.error_message = Some(format!(
                        "下载暂时失败，将在 {} 毫秒后进行第 {} 次重试。",
                        delay.as_millis(),
                        retry_attempt
                    ));
                });
                sleep_with_control(control, abort, delay)?;
            }
        }
    }
}

fn download_file_once(
    state: &DownloadManagerState,
    request: &DownloadRequest,
    client: &Client,
    file: &DownloadFile,
    control: &DownloadControl,
    abort: &AtomicBool,
    network_transferred_bytes: &Arc<AtomicU64>,
    speed_limit_bytes_per_second: i32,
) -> DownloadRunResult<()> {
    check_transfer(control, abort)?;
    let destination = request.staging_work_root.join(&file.relative_path);
    if !destination.starts_with(&request.staging_work_root) {
        return Err(DownloadRunError::Failed(AppError::new(
            "invalid_remote_path",
            format!("{} escapes the Work Root.", file.display_path),
        )));
    }
    let parent = destination.parent().ok_or_else(|| {
        DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!("Cannot determine the parent of {}.", destination.display()),
        ))
    })?;
    fs::create_dir_all(parent).map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!("Cannot create {}: {error}", parent.display()),
        ))
    })?;
    let partial = partial_path(&destination, &file.display_path)?;

    let mut resume_from = fs::metadata(&partial)
        .ok()
        .filter(|metadata| metadata.is_file())
        .map(|metadata| metadata.len())
        .unwrap_or(0);
    if resume_from > file.size_bytes {
        OpenOptions::new()
            .write(true)
            .truncate(true)
            .open(&partial)
            .map_err(|error| {
                DownloadRunError::Failed(AppError::new(
                    "staging_write_failed",
                    format!("Cannot reset {}: {error}", partial.display()),
                ))
            })?;
        resume_from = 0;
    }
    if resume_from == file.size_bytes {
        rename_file_with_retry(&partial, &destination).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "staging_write_failed",
                format!(
                    "Cannot finalize staged file {}: {error}",
                    destination.display()
                ),
            ))
        })?;
        return Ok(());
    }

    let mut request_builder = client.get(file.url.clone());
    if resume_from > 0 {
        request_builder = request_builder.header("range", format!("bytes={resume_from}-"));
    }
    let response = request_builder.send().map_err(|error| {
        DownloadRunError::Retryable(AppError::new(
            "download_network_error",
            format!("Cannot download {}: {error}", file.display_path),
        ))
    })?;
    let status = response.status();
    let append = if status == reqwest::StatusCode::PARTIAL_CONTENT {
        if resume_from == 0 {
            return Err(DownloadRunError::Failed(AppError::new(
                "download_range_error",
                format!(
                    "{} returned partial content without a resumable range.",
                    file.display_path
                ),
            )));
        }
        validate_content_range(&response, &file.display_path, resume_from, file.size_bytes)?;
        if let Some(content_length) = response.content_length()
            && content_length != file.size_bytes.saturating_sub(resume_from)
        {
            return Err(DownloadRunError::Failed(AppError::new(
                "size_mismatch",
                format!(
                    "{} reported {} remaining bytes but {} were expected.",
                    file.display_path,
                    content_length,
                    file.size_bytes.saturating_sub(resume_from)
                ),
            )));
        }
        true
    } else if status == reqwest::StatusCode::RANGE_NOT_SATISFIABLE {
        return Err(DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!(
                "{} could not satisfy range starting at byte {}.",
                file.display_path, resume_from
            ),
        )));
    } else if status.is_success() {
        if resume_from > 0 {
            resume_from = 0;
        }
        if let Some(content_length) = response.content_length()
            && content_length != file.size_bytes
        {
            return Err(DownloadRunError::Failed(AppError::new(
                "size_mismatch",
                format!(
                    "{} reported {} bytes but the Remote File Tree expected {} bytes.",
                    file.display_path, content_length, file.size_bytes
                ),
            )));
        }
        false
    } else {
        let error = AppError::new(
            "download_http_error",
            format!(
                "Cannot download {}: ASMR.one returned HTTP {}.",
                file.display_path, status
            ),
        );
        return if status == reqwest::StatusCode::REQUEST_TIMEOUT
            || status == reqwest::StatusCode::TOO_MANY_REQUESTS
            || status.is_server_error()
        {
            Err(DownloadRunError::Retryable(error))
        } else {
            Err(DownloadRunError::Failed(error))
        };
    };

    let mut output = OpenOptions::new()
        .create(true)
        .write(true)
        .append(append)
        .truncate(!append)
        .open(&partial)
        .map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "staging_write_failed",
                format!("Cannot open temporary file {}: {error}", partial.display()),
            ))
        })?;

    let remaining = file.size_bytes.saturating_sub(resume_from);
    let requested_transfer_bytes = remaining;
    let reservation = match state.reserve_transfer(request, requested_transfer_bytes) {
        Ok(reservation) => reservation,
        Err(error) => return Err(DownloadRunError::Failed(error)),
    };
    let (read_limit, budget_exhausted_message) = match &reservation {
        TransferReservation::Unlimited => (requested_transfer_bytes, None),
        TransferReservation::Limited {
            bytes,
            exhausted_message,
        } => (
            (*bytes).min(requested_transfer_bytes),
            Some(exhausted_message.clone()),
        ),
        TransferReservation::Exhausted(message) => {
            return Err(DownloadRunError::BudgetExceeded(message.clone()));
        }
    };
    let budget_limited = read_limit < requested_transfer_bytes;
    let mut response = response.take(read_limit);
    let mut buffer = vec![0_u8; READ_CHUNK_BYTES];
    let mut written = resume_from;
    let mut attempt_read_bytes = 0_u64;
    let mut latest_network_total = network_transferred_bytes.load(Ordering::SeqCst);
    let mut last_progress = Instant::now();
    let result = loop {
        if written == file.size_bytes {
            break Ok(());
        }
        if let Err(error) = check_transfer(control, abort) {
            break Err(error);
        }
        let allowed = read_limit
            .saturating_sub(attempt_read_bytes)
            .min(u64::try_from(buffer.len()).unwrap_or(u64::MAX));
        if allowed == 0 {
            break if budget_limited {
                Err(DownloadRunError::BudgetExceeded(
                    budget_exhausted_message
                        .clone()
                        .unwrap_or_else(|| "自动下载预算已耗尽。".to_owned()),
                ))
            } else {
                Err(DownloadRunError::Retryable(AppError::new(
                    "size_mismatch",
                    format!(
                        "{} ended before the expected {} bytes were received.",
                        file.display_path, file.size_bytes
                    ),
                )))
            };
        }
        let allowed = usize::try_from(allowed)
            .unwrap_or(buffer.len())
            .min(buffer.len());
        let read = match response.read(&mut buffer[..allowed]) {
            Ok(read) => read,
            Err(error) => {
                break Err(DownloadRunError::Retryable(AppError::new(
                    "download_read_error",
                    format!("Cannot read {}: {error}", file.display_path),
                )));
            }
        };
        if read == 0 {
            break Ok(());
        }
        let read = u64::try_from(read).unwrap_or(u64::MAX);
        attempt_read_bytes = attempt_read_bytes.saturating_add(read);
        latest_network_total = network_transferred_bytes
            .fetch_add(read, Ordering::SeqCst)
            .saturating_add(read);
        written = match written.checked_add(read) {
            Some(written) => written,
            None => {
                break Err(DownloadRunError::Failed(AppError::new(
                    "download_size_overflow",
                    "The downloaded byte count exceeds the supported range.",
                )));
            }
        };
        if written > file.size_bytes {
            break Err(DownloadRunError::Failed(AppError::new(
                "size_mismatch",
                format!(
                    "{} returned more than the expected {} bytes.",
                    file.display_path, file.size_bytes
                ),
            )));
        }
        if let Err(error) = output.write_all(&buffer[..usize::try_from(read).unwrap_or(0)]) {
            break Err(DownloadRunError::Failed(AppError::new(
                "staging_write_failed",
                format!("Cannot write {}: {error}", partial.display()),
            )));
        }
        if let Err(error) = throttle_bytes(
            &state.rate_limiter,
            read,
            speed_limit_bytes_per_second,
            control,
            abort,
        ) {
            break Err(error);
        }
        if budget_limited && attempt_read_bytes >= read_limit && written < file.size_bytes {
            break Err(DownloadRunError::BudgetExceeded(
                budget_exhausted_message
                    .clone()
                    .unwrap_or_else(|| "自动下载预算已耗尽。".to_owned()),
            ));
        }
        if last_progress.elapsed() >= PROGRESS_INTERVAL {
            if let Err(error) =
                state.record_network_progress(&request.task_id, latest_network_total)
            {
                break Err(DownloadRunError::Failed(error));
            }
            let active_files = state
                .tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .get(&request.task_id)
                .map(|task| task.active_files)
                .unwrap_or(1);
            refresh_task_progress(
                state,
                request,
                active_files,
                Some(&file.display_path),
                Some(written),
            );
            last_progress = Instant::now();
        }
    };

    let flush_error = output.flush().err();
    drop(output);
    if let Err(error) = state.settle_transfer(request, &reservation, latest_network_total) {
        return Err(DownloadRunError::Failed(error));
    }
    if let Some(error) = flush_error {
        return Err(DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!("Cannot flush {}: {error}", partial.display()),
        )));
    }
    if let Err(error) = result {
        return Err(error);
    }
    if written != file.size_bytes {
        if budget_limited && attempt_read_bytes >= read_limit {
            let message =
                budget_exhausted_message.unwrap_or_else(|| "自动下载预算已耗尽。".to_owned());
            return Err(DownloadRunError::BudgetExceeded(message));
        }
        return Err(DownloadRunError::Retryable(AppError::new(
            "size_mismatch",
            format!(
                "{} downloaded {} bytes but the Remote File Tree expected {} bytes.",
                file.display_path, written, file.size_bytes
            ),
        )));
    }
    let metadata = fs::metadata(&partial).map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!("Cannot verify {}: {error}", partial.display()),
        ))
    })?;
    if metadata.len() != file.size_bytes {
        return Err(DownloadRunError::Failed(AppError::new(
            "size_mismatch",
            format!(
                "{} was written as {} bytes but {} bytes were expected.",
                file.display_path,
                metadata.len(),
                file.size_bytes
            ),
        )));
    }
    rename_file_with_retry(&partial, &destination).map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!(
                "Cannot finalize staged file {}: {error}",
                destination.display()
            ),
        ))
    })?;
    Ok(())
}

fn partial_path(destination: &Path, display_path: &str) -> DownloadRunResult<PathBuf> {
    let parent = destination.parent().ok_or_else(|| {
        DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!("Cannot determine the parent of {display_path}."),
        ))
    })?;
    let file_name = destination
        .file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file".to_owned());
    Ok(parent.join(format!(".{file_name}.asmr-sync.part")))
}

fn validate_content_range(
    response: &reqwest::blocking::Response,
    display_path: &str,
    expected_start: u64,
    expected_total: u64,
) -> DownloadRunResult<()> {
    let value = response
        .headers()
        .get(reqwest::header::CONTENT_RANGE)
        .and_then(|value| value.to_str().ok())
        .ok_or_else(|| {
            DownloadRunError::Failed(AppError::new(
                "download_range_error",
                format!("{display_path} did not include a Content-Range header."),
            ))
        })?;
    let (range, total) = value.split_once('/').ok_or_else(|| {
        DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!("{display_path} returned an invalid Content-Range header."),
        ))
    })?;
    let (_, start) = range.split_once(' ').ok_or_else(|| {
        DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!("{display_path} returned an invalid Content-Range range."),
        ))
    })?;
    let (start, _) = start.split_once('-').ok_or_else(|| {
        DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!("{display_path} returned an invalid Content-Range range."),
        ))
    })?;
    let start = start.parse::<u64>().map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!("{display_path} returned an invalid range start: {error}"),
        ))
    })?;
    let total = total.parse::<u64>().map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!("{display_path} returned an invalid total size: {error}"),
        ))
    })?;
    if start != expected_start || total != expected_total {
        return Err(DownloadRunError::Failed(AppError::new(
            "download_range_error",
            format!(
                "{display_path} resumed at byte {start} of {total}, but byte {expected_start} of {expected_total} was expected."
            ),
        )));
    }
    Ok(())
}

fn commit_overlay_download(
    request: &DownloadRequest,
    control: &DownloadControl,
) -> DownloadRunResult<()> {
    let result = commit_overlay_download_inner(request, control);
    let cleanup_result = cleanup_overlay_staging(request).map_err(DownloadRunError::Failed);
    match (result, cleanup_result) {
        (Err(error), _) => Err(error),
        (Ok(()), Err(error)) => Err(error),
        (Ok(()), Ok(())) => Ok(()),
    }
}

fn commit_overlay_download_inner(
    request: &DownloadRequest,
    control: &DownloadControl,
) -> DownloadRunResult<()> {
    check_control(control)?;
    let work_root = request.library_root.join(&request.work_id);
    match fs::symlink_metadata(&work_root) {
        Ok(metadata) if is_plain_directory(&metadata) => {}
        Ok(_) => {
            return Err(DownloadRunError::Failed(AppError::new(
                "work_root_not_directory",
                format!(
                    "The exact Work Root path {} is no longer a directory.",
                    work_root.display()
                ),
            )));
        }
        Err(error) => {
            return Err(DownloadRunError::Failed(AppError::new(
                "work_root_missing",
                format!(
                    "The exact Work Root {} is no longer available: {error}",
                    work_root.display()
                ),
            )));
        }
    }

    let overlay_staging = prepare_overlay_staging_directory(request)?;
    for file in &request.files {
        check_control(control)?;
        let source = request.staging_work_root.join(&file.relative_path);
        check_control(control)?;
        let destination = work_root.join(&file.relative_path);
        if !destination.starts_with(&work_root) {
            return Err(DownloadRunError::Failed(AppError::new(
                "invalid_remote_path",
                format!("{} escapes the Work Root.", file.display_path),
            )));
        }
        let destination_parent = destination.parent().ok_or_else(|| {
            DownloadRunError::Failed(AppError::new(
                "overlay_replace_failed",
                format!("Cannot determine the parent of {}.", destination.display()),
            ))
        })?;
        ensure_overlay_directories(&work_root, destination_parent)?;
        match fs::symlink_metadata(&destination) {
            Ok(metadata) if metadata.file_type().is_file() => {}
            Ok(_) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "overlay_target_not_file",
                    format!(
                        "The selected destination {} exists but is not a regular file.",
                        destination.display()
                    ),
                )));
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "overlay_replace_failed",
                    format!(
                        "Cannot inspect selected destination {}: {error}",
                        destination.display()
                    ),
                )));
            }
        }
        let temporary = overlay_staging.join(&file.relative_path);
        let temporary_parent = temporary.parent().ok_or_else(|| {
            DownloadRunError::Failed(AppError::new(
                "overlay_temporary_failed",
                format!(
                    "Cannot determine the staging parent of {}.",
                    file.display_path
                ),
            ))
        })?;
        if !temporary_parent.starts_with(&overlay_staging) {
            return Err(DownloadRunError::Failed(AppError::new(
                "invalid_remote_path",
                format!("{} escapes Overlay Download staging.", file.display_path),
            )));
        }
        fs::create_dir_all(temporary_parent).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_temporary_failed",
                format!(
                    "Cannot create the external Overlay Download staging folder {}: {error}",
                    temporary_parent.display()
                ),
            ))
        })?;
        fs::copy(&source, &temporary).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_temporary_failed",
                format!(
                    "Cannot copy {} to the same-volume replacement area: {error}",
                    file.display_path
                ),
            ))
        })?;
        let temporary_metadata = fs::metadata(&temporary).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_temporary_failed",
                format!(
                    "Cannot verify temporary replacement {}: {error}",
                    temporary.display()
                ),
            ))
        })?;
        if !temporary_metadata.is_file() || temporary_metadata.len() != file.size_bytes {
            return Err(DownloadRunError::Failed(AppError::new(
                "size_mismatch",
                format!(
                    "{} changed size while entering the same-volume replacement area.",
                    file.display_path
                ),
            )));
        }
        check_control(control)?;
        replace_file_atomically(&temporary, &destination).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_replace_failed",
                format!(
                    "Cannot atomically replace {}: {error}",
                    destination.display()
                ),
            ))
        })?;
    }
    Ok(())
}

fn prepare_overlay_staging_directory(request: &DownloadRequest) -> DownloadRunResult<PathBuf> {
    let result = (|| -> DownloadRunResult<PathBuf> {
        let configured_staging = request
            .overlay_staging_directory
            .as_deref()
            .ok_or_else(|| {
                DownloadRunError::Failed(AppError::new(
                    "invalid_download_settings",
                    "Overlay Download staging is not configured for this task.",
                ))
            })?;
        let expected = overlay_staging_directory(&request.library_root, &request.task_id)
            .map_err(DownloadRunError::Failed)?;
        if configured_staging != expected {
            return Err(DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                "Overlay Download staging does not match the application-managed location.",
            )));
        }

        let canonical_library = fs::canonicalize(&request.library_root).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "library_unavailable",
                format!("Cannot resolve the Library Root for Overlay Download: {error}"),
            ))
        })?;
        let library_parent = canonical_library.parent().ok_or_else(|| {
            DownloadRunError::Failed(AppError::new(
                "invalid_download_settings",
                "The Library Root must have a parent directory for Overlay Download staging.",
            ))
        })?;
        let staging_root = library_parent.join(OVERLAY_STAGING_ROOT_NAME);
        match fs::symlink_metadata(&staging_root) {
            Ok(metadata) if is_plain_directory(&metadata) => {}
            Ok(_) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "overlay_staging_unavailable",
                    format!(
                        "The Overlay Download staging path {} is not a directory.",
                        staging_root.display()
                    ),
                )));
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                match fs::create_dir(&staging_root) {
                    Ok(()) => {}
                    Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {
                        let metadata = fs::symlink_metadata(&staging_root).map_err(|error| {
                            DownloadRunError::Failed(AppError::new(
                                "overlay_staging_unavailable",
                                format!(
                                    "Cannot inspect the concurrently created Overlay Download staging root {}: {error}",
                                    staging_root.display()
                                ),
                            ))
                        })?;
                        if !is_plain_directory(&metadata) {
                            return Err(DownloadRunError::Failed(AppError::new(
                                "overlay_staging_unavailable",
                                format!(
                                    "The Overlay Download staging path {} is not a directory.",
                                    staging_root.display()
                                ),
                            )));
                        }
                    }
                    Err(error) => {
                        return Err(DownloadRunError::Failed(AppError::new(
                            "overlay_staging_unavailable",
                            format!(
                                "Cannot create the Overlay Download staging root {}: {error}",
                                staging_root.display()
                            ),
                        )));
                    }
                }
            }
            Err(error) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "overlay_staging_unavailable",
                    format!(
                        "Cannot inspect the Overlay Download staging root {}: {error}",
                        staging_root.display()
                    ),
                )));
            }
        }
        let canonical_staging_root = fs::canonicalize(&staging_root).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                format!(
                    "Cannot resolve the Overlay Download staging root {}: {error}",
                    staging_root.display()
                ),
            ))
        })?;
        if !canonical_staging_root.starts_with(library_parent)
            || canonical_staging_root.starts_with(&canonical_library)
        {
            return Err(DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                "Overlay Download staging must stay outside the Library Root.",
            )));
        }

        let task_staging = canonical_staging_root.join(&request.task_id);
        remove_overlay_path(&task_staging).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                format!(
                    "Cannot reset Overlay Download staging {}: {error}",
                    task_staging.display()
                ),
            ))
        })?;
        fs::create_dir(&task_staging).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                format!(
                    "Cannot create Overlay Download staging {}: {error}",
                    task_staging.display()
                ),
            ))
        })?;
        let canonical_task_staging = fs::canonicalize(&task_staging).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                format!(
                    "Cannot resolve Overlay Download staging {}: {error}",
                    task_staging.display()
                ),
            ))
        })?;
        if !canonical_task_staging.starts_with(&canonical_staging_root)
            || canonical_task_staging.starts_with(&canonical_library)
        {
            return Err(DownloadRunError::Failed(AppError::new(
                "overlay_staging_unavailable",
                "Overlay Download staging escaped the application-managed area.",
            )));
        }

        let library_volume = crate::application::platform_volume_key(&canonical_library)
            .map_err(DownloadRunError::Failed)?;
        let staging_volume = crate::application::platform_volume_key(&canonical_task_staging)
            .map_err(DownloadRunError::Failed)?;
        if !library_volume.eq_ignore_ascii_case(&staging_volume) {
            return Err(DownloadRunError::Failed(AppError::new(
                "different_volumes",
                "Overlay Download staging must be on the same volume as the Library Root.",
            )));
        }
        Ok(canonical_task_staging)
    })();
    if result.is_err() {
        let _ = cleanup_overlay_staging(request);
    }
    result
}

fn ensure_overlay_directories(
    work_root: &Path,
    destination_parent: &Path,
) -> DownloadRunResult<()> {
    let relative_parent = destination_parent.strip_prefix(work_root).map_err(|_| {
        DownloadRunError::Failed(AppError::new(
            "invalid_remote_path",
            format!("{} escapes the Work Root.", destination_parent.display()),
        ))
    })?;
    let mut current = work_root.to_owned();
    for component in relative_parent.components() {
        let Component::Normal(component) = component else {
            return Err(DownloadRunError::Failed(AppError::new(
                "invalid_remote_path",
                "The selected destination contains an unsafe parent path.",
            )));
        };
        current.push(component);
        match fs::symlink_metadata(&current) {
            Ok(metadata) if is_plain_directory(&metadata) => {}
            Ok(_) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "overlay_parent_not_directory",
                    format!(
                        "The selected destination parent {} exists but is not a directory.",
                        current.display()
                    ),
                )));
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                fs::create_dir(&current).map_err(|error| {
                    DownloadRunError::Failed(AppError::new(
                        "overlay_replace_failed",
                        format!(
                            "Cannot create selected destination folder {}: {error}",
                            current.display()
                        ),
                    ))
                })?;
            }
            Err(error) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "overlay_replace_failed",
                    format!(
                        "Cannot inspect selected destination folder {}: {error}",
                        current.display()
                    ),
                )));
            }
        }
    }
    Ok(())
}

fn is_plain_directory(metadata: &fs::Metadata) -> bool {
    metadata.file_type().is_dir() && !metadata.file_type().is_symlink()
}

#[cfg(windows)]
fn retry_transient_windows_io<F, T>(mut op: F) -> std::io::Result<T>
where
    F: FnMut() -> std::io::Result<T>,
{
    const MAX_ATTEMPTS: usize = 10;
    const RETRY_DELAY: Duration = Duration::from_millis(20);
    for attempt in 1..=MAX_ATTEMPTS {
        match op() {
            Ok(value) => return Ok(value),
            Err(error)
                if attempt < MAX_ATTEMPTS && matches!(error.raw_os_error(), Some(5 | 32 | 33)) =>
            {
                thread::sleep(RETRY_DELAY);
            }
            Err(error) => return Err(error),
        }
    }
    unreachable!("retry loop always returns on the final attempt")
}

#[cfg(windows)]
fn rename_file_with_retry(source: &Path, destination: &Path) -> std::io::Result<()> {
    retry_transient_windows_io(|| fs::rename(source, destination))
}

#[cfg(not(windows))]
fn rename_file_with_retry(source: &Path, destination: &Path) -> std::io::Result<()> {
    fs::rename(source, destination)
}

#[cfg(windows)]
fn replace_file_atomically(source: &Path, destination: &Path) -> std::io::Result<()> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::{
        MOVEFILE_REPLACE_EXISTING, MOVEFILE_WRITE_THROUGH, MoveFileExW,
    };

    let source: Vec<u16> = source
        .as_os_str()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();
    let destination: Vec<u16> = destination
        .as_os_str()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();
    retry_transient_windows_io(|| {
        let succeeded = unsafe {
            MoveFileExW(
                source.as_ptr(),
                destination.as_ptr(),
                MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH,
            )
        };
        if succeeded == 0 {
            Err(std::io::Error::last_os_error())
        } else {
            Ok(())
        }
    })
}

#[cfg(not(windows))]
fn replace_file_atomically(source: &Path, destination: &Path) -> std::io::Result<()> {
    fs::rename(source, destination)
}

fn commit_new_work_to_library(
    request: &DownloadRequest,
    control: &DownloadControl,
) -> DownloadRunResult<()> {
    check_control(control)?;
    let target = request.library_root.join(&request.work_id);
    match fs::symlink_metadata(&target) {
        Ok(_) => {
            return Err(DownloadRunError::Failed(AppError::new(
                "work_root_exists",
                format!("The exact Work Root {} already exists.", target.display()),
            )));
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(error) => {
            return Err(DownloadRunError::Failed(AppError::new(
                "library_unavailable",
                format!("Cannot inspect {}: {error}", target.display()),
            )));
        }
    }
    check_control(control)?;
    fs::create_dir(&target).map_err(|error| {
        if error.kind() == std::io::ErrorKind::AlreadyExists {
            DownloadRunError::Failed(AppError::new(
                "work_root_exists",
                format!("The exact Work Root {} already exists.", target.display()),
            ))
        } else {
            DownloadRunError::Failed(AppError::new(
                "library_unavailable",
                format!("Cannot create {}: {error}", target.display()),
            ))
        }
    })?;
    let copy_result = (|| -> DownloadRunResult<()> {
        for file in &request.files {
            check_control(control)?;
            let source = request.staging_work_root.join(&file.relative_path);
            let destination = target.join(&file.relative_path);
            let parent = destination.parent().ok_or_else(|| {
                DownloadRunError::Failed(AppError::new(
                    "finalize_failed",
                    format!("Cannot determine the parent of {}.", destination.display()),
                ))
            })?;
            fs::create_dir_all(parent).map_err(|error| {
                DownloadRunError::Failed(AppError::new(
                    "finalize_failed",
                    format!(
                        "Cannot create {} in the Library Root: {error}",
                        parent.display()
                    ),
                ))
            })?;
            fs::copy(&source, &destination).map_err(|error| {
                DownloadRunError::Failed(AppError::new(
                    "finalize_failed",
                    format!(
                        "Cannot copy {} to the Library Root: {error}",
                        file.display_path
                    ),
                ))
            })?;
            let metadata = fs::metadata(&destination).map_err(|error| {
                DownloadRunError::Failed(AppError::new(
                    "finalize_failed",
                    format!(
                        "Cannot verify copied file {}: {error}",
                        destination.display()
                    ),
                ))
            })?;
            if metadata.len() != file.size_bytes {
                return Err(DownloadRunError::Failed(AppError::new(
                    "size_mismatch",
                    format!(
                        "{} changed size while copying to the Library Root.",
                        file.display_path
                    ),
                )));
            }
        }
        Ok(())
    })();

    if copy_result.is_err() {
        let _ = fs::remove_dir_all(&target);
    }
    copy_result
}

fn check_transfer(control: &DownloadControl, abort: &AtomicBool) -> DownloadRunResult<()> {
    check_control(control)?;
    if abort.load(Ordering::SeqCst) {
        Err(DownloadRunError::Failed(AppError::new(
            "download_aborted",
            "Another file in this Work stopped downloading.",
        )))
    } else {
        Ok(())
    }
}

struct RateLimiter {
    next_available: Mutex<Instant>,
}

impl Default for RateLimiter {
    fn default() -> Self {
        Self {
            next_available: Mutex::new(Instant::now()),
        }
    }
}

fn throttle_bytes(
    limiter: &RateLimiter,
    bytes: u64,
    speed_limit_bytes_per_second: i32,
    control: &DownloadControl,
    abort: &AtomicBool,
) -> DownloadRunResult<()> {
    let rate = u64::try_from(speed_limit_bytes_per_second).unwrap_or(0);
    if rate == 0 || bytes == 0 {
        return Ok(());
    }
    let now = Instant::now();
    let sleep_for = {
        let mut next = limiter
            .next_available
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let start = (*next).max(now);
        let reservation = Duration::from_secs_f64(bytes as f64 / rate as f64);
        let ready_at = start + reservation;
        *next = ready_at;
        ready_at.saturating_duration_since(now)
    };
    sleep_with_control(control, abort, sleep_for)
}

fn sleep_with_control(
    control: &DownloadControl,
    abort: &AtomicBool,
    duration: Duration,
) -> DownloadRunResult<()> {
    let deadline = Instant::now() + duration;
    while Instant::now() < deadline {
        check_transfer(control, abort)?;
        let remaining = deadline.saturating_duration_since(Instant::now());
        thread::sleep(remaining.min(Duration::from_millis(50)));
    }
    check_transfer(control, abort)
}

fn check_control(control: &DownloadControl) -> DownloadRunResult<()> {
    match control.requested() {
        CONTROL_PAUSE => Err(DownloadRunError::Paused),
        CONTROL_CANCEL => Err(DownloadRunError::Cancelled),
        _ => Ok(()),
    }
}

fn is_terminal(state: DownloadTaskState) -> bool {
    matches!(
        state,
        DownloadTaskState::Completed | DownloadTaskState::Failed | DownloadTaskState::Cancelled
    )
}
