use std::fs::{self, OpenOptions};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{Connection, OptionalExtension};

use crate::account_session::AccountSession;
use crate::api::{
    AccountView, AppError, AppSnapshot, DownloadSettingsView, DownloadTaskView, ExclusionRuleInput,
    ExclusionRuleKind, ExclusionRuleView, SettingsView, WorkDetail, WorkSummary,
};
use crate::asmr_one::AsmrOneApi;
use crate::catalog::{CatalogClient, CatalogService};
use crate::credential_vault::CredentialVault;
use crate::download::DownloadManager;
use crate::exclusion::{
    append_supplemental_rules, normalize_exclusion_rule, normalized_rule_from_view,
};
use crate::frb_generated::StreamSink;

const DATABASE_FILE_NAME: &str = "asmr_sync.sqlite3";

pub(crate) trait VolumeResolver: Send + Sync {
    fn volume_key(&self, path: &Path) -> Result<String, AppError>;
}

pub(crate) struct PlatformVolumeResolver;

impl VolumeResolver for PlatformVolumeResolver {
    fn volume_key(&self, path: &Path) -> Result<String, AppError> {
        platform_volume_key(path)
    }
}

pub(crate) struct ApplicationCore {
    data_directory: PathBuf,
    temp_directory: PathBuf,
    database_path: PathBuf,
    settings: Mutex<SettingsView>,
    download_settings: Arc<Mutex<DownloadSettingsView>>,
    account: AccountSession,
    volume_resolver: Arc<dyn VolumeResolver>,
    catalog: Arc<dyn CatalogService>,
    downloads: DownloadManager,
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

        let database_path = data_directory.join(DATABASE_FILE_NAME);
        let connection = open_database(&database_path)?;
        initialize_schema(&connection)?;
        let settings = load_settings(&connection)?;
        let download_settings = Arc::new(Mutex::new(settings.download.clone()));
        let account = AccountSession::restore(asmr_one_api, credential_vault)?;

        Ok(Self {
            data_directory,
            temp_directory,
            database_path: database_path.clone(),
            settings: Mutex::new(settings),
            download_settings: download_settings.clone(),
            account,
            volume_resolver,
            catalog,
            downloads: DownloadManager::new(download_settings, database_path.clone())?,
        })
    }

    pub(crate) fn snapshot(&self) -> AppSnapshot {
        AppSnapshot {
            data_directory: self.data_directory.to_string_lossy().into_owned(),
            temp_directory: self.temp_directory.to_string_lossy().into_owned(),
            database_path: self.database_path.to_string_lossy().into_owned(),
            settings: self
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone(),
            account: self.account.view(),
        }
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
                "Save a valid Library Root and finalize directory before downloading.",
            )
        })?;
        let finalize_directory = settings.finalize_directory.as_deref().ok_or_else(|| {
            AppError::new(
                "invalid_download_settings",
                "Save a valid Library Root and finalize directory before downloading.",
            )
        })?;
        let library_path = validate_existing_writable_directory(library_root, "Library Root")
            .map_err(download_settings_error)?;
        let finalize_path =
            validate_existing_writable_directory(finalize_directory, "finalize directory")
                .map_err(download_settings_error)?;
        if finalize_path.starts_with(&library_path) {
            return Err(AppError::new(
                "invalid_finalize_directory",
                "The finalize directory must be outside the Library Root.",
            ));
        }
        let library_volume = self.volume_resolver.volume_key(&library_path)?;
        let finalize_volume = self.volume_resolver.volume_key(&finalize_path)?;
        if !library_volume.eq_ignore_ascii_case(&finalize_volume) {
            return Err(AppError::new(
                "different_volumes",
                "The Library Root and finalize directory must be on the same volume.",
            ));
        }
        self.downloads.start(
            work,
            &self.temp_directory,
            &library_path,
            &finalize_path,
            true,
        )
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

    pub(crate) fn save_settings(
        &self,
        library_root: String,
        finalize_directory: String,
    ) -> Result<AppSnapshot, AppError> {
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

        let absolute_finalize =
            absolute_configured_path(&finalize_directory, "finalize directory")?;
        if absolute_finalize.starts_with(&absolute_library) {
            return Err(AppError::new(
                "invalid_finalize_directory",
                "The finalize directory must be outside the Library Root.",
            ));
        }

        let library_path = validate_configured_directory(&library_root, "Library Root")?;
        let finalize_existed = Path::new(&finalize_directory).exists();
        let finalize_path =
            validate_configured_directory(&finalize_directory, "finalize directory")?;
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
        if finalize_path.starts_with(&library_path) {
            if !finalize_existed {
                let _ = fs::remove_dir(&finalize_path);
            }
            return Err(AppError::new(
                "invalid_finalize_directory",
                "The finalize directory must be outside the Library Root.",
            ));
        }

        let library_volume = self.volume_resolver.volume_key(&library_path)?;
        let finalize_volume = self.volume_resolver.volume_key(&finalize_path)?;
        if !library_volume.eq_ignore_ascii_case(&finalize_volume) {
            return Err(AppError::new(
                "different_volumes",
                "The Library Root and finalize directory must be on the same volume.",
            ));
        }

        let settings = SettingsView {
            library_root: Some(library_root),
            finalize_directory: Some(finalize_directory),
            download: self
                .settings
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .download
                .clone(),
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
                    [settings.finalize_directory.as_deref().unwrap_or_default()],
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
    Connection::open(path).map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot open the application database: {error}"),
        )
    })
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
                 rule_kind TEXT NOT NULL CHECK (rule_kind IN ('extension', 'folder_prefix')),
                 value TEXT NOT NULL,
                 UNIQUE(rule_kind, value)
             );",
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot initialize the application database: {error}"),
            )
        })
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
                kind: if kind == "extension" {
                    ExclusionRuleKind::FileExtension
                } else {
                    ExclusionRuleKind::FolderPrefix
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
    let finalize_directory = read_setting(connection, "finalize_directory")?;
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
    Ok(SettingsView {
        library_root,
        finalize_directory,
        download,
    })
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
fn platform_volume_key(path: &Path) -> Result<String, AppError> {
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
fn platform_volume_key(path: &Path) -> Result<String, AppError> {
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

fn validate_configured_directory(path: &str, label: &str) -> Result<PathBuf, AppError> {
    if path.trim().is_empty() {
        return Err(AppError::new(
            "invalid_settings",
            format!("{label} cannot be empty."),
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
