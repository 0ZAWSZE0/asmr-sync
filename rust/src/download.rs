use std::collections::HashMap;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use reqwest::Url;
use reqwest::blocking::Client;

use crate::api::{AppError, DownloadTaskState, DownloadTaskView, RemoteFileEntry, WorkDetail};
use crate::frb_generated::StreamSink;

const READ_CHUNK_BYTES: usize = 64 * 1024;
const PROGRESS_INTERVAL: Duration = Duration::from_millis(120);
const HTTP_TIMEOUT: Duration = Duration::from_secs(300);

#[derive(Clone, Debug)]
struct DownloadFile {
    relative_path: PathBuf,
    display_path: String,
    size_bytes: u64,
    url: Url,
}

#[derive(Debug)]
struct DownloadRequest {
    task_id: String,
    work_id: String,
    files: Vec<DownloadFile>,
    total_bytes: u64,
    library_root: PathBuf,
    finalize_directory: PathBuf,
    staging_work_root: PathBuf,
}

pub(crate) struct DownloadManager {
    state: Arc<DownloadManagerState>,
}

struct DownloadManagerState {
    tasks: Mutex<HashMap<String, DownloadTaskView>>,
    cancellations: Mutex<HashMap<String, Arc<AtomicBool>>>,
    active_task_id: Mutex<Option<String>>,
    subscribers: Mutex<Vec<StreamSink<DownloadTaskView>>>,
    sequence: AtomicU64,
}

impl DownloadManager {
    pub(crate) fn new() -> Self {
        Self {
            state: Arc::new(DownloadManagerState {
                tasks: Mutex::new(HashMap::new()),
                cancellations: Mutex::new(HashMap::new()),
                active_task_id: Mutex::new(None),
                subscribers: Mutex::new(Vec::new()),
                sequence: AtomicU64::new(1),
            }),
        }
    }

    pub(crate) fn subscribe(&self, sink: StreamSink<DownloadTaskView>) -> Result<(), AppError> {
        let active = self
            .state
            .active_task_id
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone();
        if let Some(task_id) = active
            && let Some(task) = self.task(&task_id)
        {
            let _ = sink.add(task);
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

    pub(crate) fn start(
        &self,
        work: WorkDetail,
        temp_directory: &Path,
        library_root: &Path,
        finalize_directory: &Path,
    ) -> Result<DownloadTaskView, AppError> {
        let request = prepare_request(
            work,
            temp_directory,
            library_root,
            finalize_directory,
            &self.state,
        )?;
        let task = DownloadTaskView {
            task_id: request.task_id.clone(),
            work_id: request.work_id.clone(),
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
            staging_path: Some(request.staging_work_root.to_string_lossy().into_owned()),
            error_code: None,
            error_message: None,
        };

        {
            let mut active = self
                .state
                .active_task_id
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            if let Some(active_task_id) = active.as_ref()
                && let Some(active_task) = self.task(active_task_id)
                && !is_terminal(active_task.state)
            {
                return Err(AppError::new(
                    "download_in_progress",
                    "Another download is already running.",
                ));
            }
            self.state
                .tasks
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .insert(request.task_id.clone(), task.clone());
            self.state
                .cancellations
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .insert(request.task_id.clone(), Arc::new(AtomicBool::new(false)));
            *active = Some(request.task_id.clone());
        }
        self.state.publish(&task);

        let state = self.state.clone();
        let request_task_id = request.task_id.clone();
        let failure_task_id = request.task_id.clone();
        thread::Builder::new()
            .name(format!("asmr-download-{request_task_id}"))
            .spawn(move || {
                let cancellation = state
                    .cancellations
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
                    .get(&request_task_id)
                    .cloned()
                    .expect("download cancellation control");
                let outcome = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    run_download(&state, &request, &cancellation)
                }))
                .unwrap_or_else(|_| {
                    Err(DownloadRunError::Failed(AppError::new(
                        "internal_download_error",
                        "The download worker stopped unexpectedly.",
                    )))
                });
                state.finish(&request_task_id, outcome);
            })
            .map_err(|error| {
                let terminal = self.state.update_task(&failure_task_id, |task| {
                    task.state = DownloadTaskState::Failed;
                    task.error_code = Some("download_worker_unavailable".to_owned());
                    task.error_message = Some(format!("Cannot start the download worker: {error}"));
                });
                if terminal.is_some() {
                    self.state.clear_active(&failure_task_id);
                }
                AppError::new(
                    "download_worker_unavailable",
                    format!("Cannot start the download worker: {error}"),
                )
            })?;

        Ok(task)
    }

    pub(crate) fn cancel(&self, task_id: &str) -> Result<DownloadTaskView, AppError> {
        let task = self.task(task_id).ok_or_else(|| {
            AppError::new(
                "download_task_not_found",
                "The download task no longer exists.",
            )
        })?;
        if is_terminal(task.state) {
            return Ok(task);
        }
        if let Some(cancellation) = self
            .state
            .cancellations
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .get(task_id)
            .cloned()
        {
            cancellation.store(true, Ordering::SeqCst);
        }
        self.state
            .update_task(task_id, |task| {
                if !is_terminal(task.state) {
                    task.state = DownloadTaskState::Cancelling;
                }
            })
            .ok_or_else(|| {
                AppError::new(
                    "download_task_not_found",
                    "The download task no longer exists.",
                )
            })
    }
}

impl DownloadManagerState {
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
            let task = tasks.get_mut(task_id)?;
            update(task);
            task.clone()
        };
        self.publish(&task);
        Some(task)
    }

    fn finish(&self, task_id: &str, outcome: Result<(), DownloadRunError>) {
        let task = match outcome {
            Ok(()) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Completed;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.transferred_bytes = task.total_bytes;
                task.completed_files = task.total_files;
                task.staging_path = None;
                task.error_code = None;
                task.error_message = None;
            }),
            Err(DownloadRunError::Cancelled) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Cancelled;
                task.error_code = Some("download_cancelled".to_owned());
                task.error_message = Some("下载已取消。".to_owned());
            }),
            Err(DownloadRunError::Failed(error)) => self.update_task(task_id, |task| {
                task.state = DownloadTaskState::Failed;
                task.error_code = Some(error.code.clone());
                task.error_message = Some(error.message.clone());
            }),
        };
        if task.is_some() {
            self.clear_active(task_id);
        }
    }

    fn clear_active(&self, task_id: &str) {
        let mut active = self
            .active_task_id
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if active.as_deref() == Some(task_id) {
            *active = None;
        }
    }

    fn publish(&self, task: &DownloadTaskView) {
        let mut subscribers = self
            .subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        subscribers.retain(|sink| sink.add(task.clone()).is_ok());
    }
}

fn prepare_request(
    work: WorkDetail,
    temp_directory: &Path,
    library_root: &Path,
    finalize_directory: &Path,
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
    let target_work_root = library_root.join(&work_id);
    match fs::symlink_metadata(&target_work_root) {
        Ok(_) => {
            return Err(AppError::new(
                "work_root_exists",
                format!(
                    "The exact Work Root {} already exists.",
                    target_work_root.display()
                ),
            ));
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(error) => {
            return Err(AppError::new(
                "library_unavailable",
                format!(
                    "Cannot inspect the target Work Root {}: {error}",
                    target_work_root.display()
                ),
            ));
        }
    }

    let sequence = state.sequence.fetch_add(1, Ordering::Relaxed);
    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or_default();
    let task_id = format!("download-{}-{nonce}-{sequence}", std::process::id());
    let staging_root = temp_directory
        .join("downloads")
        .join(&task_id)
        .join(&work_id);
    Ok(DownloadRequest {
        task_id,
        work_id,
        files,
        total_bytes,
        library_root: library_root.to_owned(),
        finalize_directory: finalize_directory.to_owned(),
        staging_work_root: staging_root,
    })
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
            url,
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
    Cancelled,
    Failed(AppError),
}

type DownloadRunResult<T> = Result<T, DownloadRunError>;

fn run_download(
    state: &DownloadManagerState,
    request: &DownloadRequest,
    cancellation: &AtomicBool,
) -> DownloadRunResult<()> {
    update_state(
        state,
        &request.task_id,
        DownloadTaskState::Preparing,
        |task| {
            task.error_code = None;
            task.error_message = None;
        },
    );
    create_staging_directory(&request.staging_work_root)?;

    let client = Client::builder()
        .timeout(HTTP_TIMEOUT)
        .build()
        .map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "download_client_unavailable",
                format!("Cannot create the download HTTP client: {error}"),
            ))
        })?;
    let mut completed_files = 0_i32;
    let mut completed_bytes = 0_u64;

    for file in &request.files {
        check_cancelled(cancellation)?;
        update_state(
            state,
            &request.task_id,
            DownloadTaskState::Downloading,
            |task| {
                task.current_file_path = Some(file.display_path.clone());
                task.current_file_bytes = 0;
                task.current_file_size_bytes = i64::try_from(file.size_bytes).unwrap_or(i64::MAX);
                task.completed_files = completed_files;
                task.transferred_bytes = i64::try_from(completed_bytes).unwrap_or(i64::MAX);
            },
        );

        download_file(
            state,
            request,
            &client,
            file,
            completed_files,
            completed_bytes,
            cancellation,
        )?;
        completed_files += 1;
        completed_bytes = completed_bytes
            .checked_add(file.size_bytes)
            .ok_or_else(|| {
                DownloadRunError::Failed(AppError::new(
                    "download_size_overflow",
                    "The downloaded byte count exceeds the supported range.",
                ))
            })?;
        update_state(
            state,
            &request.task_id,
            DownloadTaskState::Downloading,
            |task| {
                task.completed_files = completed_files;
                task.current_file_path = None;
                task.current_file_bytes = 0;
                task.current_file_size_bytes = 0;
                task.transferred_bytes = i64::try_from(completed_bytes).unwrap_or(i64::MAX);
            },
        );
    }

    check_cancelled(cancellation)?;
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
        },
    );
    commit_to_finalize_directory(request, cancellation)?;

    let task_parent = request
        .staging_work_root
        .parent()
        .and_then(Path::parent)
        .map(Path::to_owned);
    if let Some(task_parent) = task_parent {
        let _ = fs::remove_dir_all(task_parent);
    }
    Ok(())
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
    completed_files: i32,
    completed_bytes: u64,
    cancellation: &AtomicBool,
) -> DownloadRunResult<()> {
    check_cancelled(cancellation)?;
    let response = client.get(file.url.clone()).send().map_err(|error| {
        DownloadRunError::Failed(AppError::new(
            "download_network_error",
            format!("Cannot download {}: {error}", file.display_path),
        ))
    })?;
    if !response.status().is_success() {
        return Err(DownloadRunError::Failed(AppError::new(
            "download_http_error",
            format!(
                "Cannot download {}: ASMR.one returned HTTP {}.",
                file.display_path,
                response.status()
            ),
        )));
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

    let file_name = destination
        .file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file".to_owned());
    let partial = parent.join(format!(".{file_name}.{}.part", request.task_id));
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&partial)
        .map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "staging_write_failed",
                format!(
                    "Cannot create temporary file {}: {error}",
                    partial.display()
                ),
            ))
        })?;

    let mut response = response.take(file.size_bytes.saturating_add(1));
    let mut buffer = vec![0_u8; READ_CHUNK_BYTES];
    let mut written = 0_u64;
    let mut last_progress = Instant::now();
    let result = loop {
        check_cancelled(cancellation)?;
        let read = match response.read(&mut buffer) {
            Ok(read) => read,
            Err(error) => {
                break Err(DownloadRunError::Failed(AppError::new(
                    "download_read_error",
                    format!("Cannot read {}: {error}", file.display_path),
                )));
            }
        };
        if read == 0 {
            break Ok(());
        }
        written = match written.checked_add(u64::try_from(read).unwrap_or(u64::MAX)) {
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
        if let Err(error) = output.write_all(&buffer[..read]) {
            break Err(DownloadRunError::Failed(AppError::new(
                "staging_write_failed",
                format!("Cannot write {}: {error}", partial.display()),
            )));
        }
        if last_progress.elapsed() >= PROGRESS_INTERVAL {
            let _ = state.update_task(&request.task_id, |task| {
                task.current_file_path = Some(file.display_path.clone());
                task.current_file_bytes = i64::try_from(written).unwrap_or(i64::MAX);
                task.current_file_size_bytes = i64::try_from(file.size_bytes).unwrap_or(i64::MAX);
                task.completed_files = completed_files;
                task.transferred_bytes =
                    i64::try_from(completed_bytes.saturating_add(written)).unwrap_or(i64::MAX);
            });
            last_progress = Instant::now();
        }
    };

    if let Err(error) = output.flush() {
        let _ = fs::remove_file(&partial);
        return Err(DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!("Cannot flush {}: {error}", partial.display()),
        )));
    }
    drop(output);
    if let Err(error) = result {
        let _ = fs::remove_file(&partial);
        return Err(error);
    }
    if written != file.size_bytes {
        let _ = fs::remove_file(&partial);
        return Err(DownloadRunError::Failed(AppError::new(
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
        let _ = fs::remove_file(&partial);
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
    if let Err(error) = fs::rename(&partial, &destination) {
        let _ = fs::remove_file(&partial);
        return Err(DownloadRunError::Failed(AppError::new(
            "staging_write_failed",
            format!(
                "Cannot finalize staged file {}: {error}",
                destination.display()
            ),
        )));
    }
    Ok(())
}

fn commit_to_finalize_directory(
    request: &DownloadRequest,
    cancellation: &AtomicBool,
) -> DownloadRunResult<()> {
    check_cancelled(cancellation)?;
    let finalize_stage =
        create_unique_finalize_stage(&request.finalize_directory, &request.task_id)?;
    let copy_result = (|| -> DownloadRunResult<()> {
        for file in &request.files {
            check_cancelled(cancellation)?;
            let source = request.staging_work_root.join(&file.relative_path);
            let destination = finalize_stage.join(&file.relative_path);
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
                        "Cannot create {} in the finalize directory: {error}",
                        parent.display()
                    ),
                ))
            })?;
            fs::copy(&source, &destination).map_err(|error| {
                DownloadRunError::Failed(AppError::new(
                    "finalize_failed",
                    format!(
                        "Cannot copy {} to the finalize directory: {error}",
                        file.display_path
                    ),
                ))
            })?;
            let metadata = fs::metadata(&destination).map_err(|error| {
                DownloadRunError::Failed(AppError::new(
                    "finalize_failed",
                    format!(
                        "Cannot verify finalized file {}: {error}",
                        destination.display()
                    ),
                ))
            })?;
            if metadata.len() != file.size_bytes {
                return Err(DownloadRunError::Failed(AppError::new(
                    "size_mismatch",
                    format!(
                        "{} changed size while entering the finalize directory.",
                        file.display_path
                    ),
                )));
            }
        }
        check_cancelled(cancellation)?;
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
        check_cancelled(cancellation)?;
        fs::rename(&finalize_stage, &target).map_err(|error| {
            DownloadRunError::Failed(AppError::new(
                "work_root_commit_failed",
                format!(
                    "Cannot atomically move the completed Work Root into {}: {error}",
                    target.display()
                ),
            ))
        })?;
        Ok(())
    })();

    if copy_result.is_err() {
        let _ = fs::remove_dir_all(&finalize_stage);
    }
    copy_result
}

fn create_unique_finalize_stage(
    finalize_directory: &Path,
    task_id: &str,
) -> DownloadRunResult<PathBuf> {
    for attempt in 0..32_u32 {
        let suffix = if attempt == 0 {
            String::new()
        } else {
            format!("-{attempt}")
        };
        let path = finalize_directory.join(format!(".asmr-sync-{task_id}{suffix}"));
        match fs::create_dir(&path) {
            Ok(()) => return Ok(path),
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(error) => {
                return Err(DownloadRunError::Failed(AppError::new(
                    "finalize_unavailable",
                    format!(
                        "Cannot create a staging directory in {}: {error}",
                        finalize_directory.display()
                    ),
                )));
            }
        }
    }
    Err(DownloadRunError::Failed(AppError::new(
        "finalize_unavailable",
        "Cannot allocate a unique directory in the finalize directory.",
    )))
}

fn check_cancelled(cancellation: &AtomicBool) -> DownloadRunResult<()> {
    if cancellation.load(Ordering::SeqCst) {
        Err(DownloadRunError::Cancelled)
    } else {
        Ok(())
    }
}

fn is_terminal(state: DownloadTaskState) -> bool {
    matches!(
        state,
        DownloadTaskState::Completed | DownloadTaskState::Failed | DownloadTaskState::Cancelled
    )
}
