use std::path::Path;
use std::sync::Arc;

use tempfile::TempDir;

use super::{AppError, ApplicationApi, DownloadSettingsView};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::credential_vault::CredentialVault;

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("offline tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("offline tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("offline tests do not write credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("offline tests have no credentials to delete")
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

#[test]
fn initializing_portable_app_creates_local_storage_and_database() {
    let program_dir = TempDir::new().expect("program directory");

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let snapshot = api.snapshot();

    assert!(program_dir.path().join("data").is_dir());
    assert!(program_dir.path().join("temp").is_dir());
    assert!(Path::new(&snapshot.database_path).starts_with(program_dir.path().join("data")));
    assert!(Path::new(&snapshot.database_path).is_file());
    assert_eq!(snapshot.settings.library_root, None);
    assert_eq!(snapshot.settings.finalize_directory, None);
}

#[test]
fn download_resource_defaults_are_observable_and_persist_across_restart() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let defaults = api.snapshot().settings.download;

    assert_eq!(defaults.max_concurrent_works, 1);
    assert_eq!(defaults.files_per_work, 2);
    assert_eq!(defaults.timeout_seconds, 300);
    assert_eq!(defaults.speed_limit_bytes_per_second, 0);
    assert_eq!(defaults.max_retries, 3);

    let saved = api
        .save_download_settings(DownloadSettingsView {
            max_concurrent_works: 2,
            files_per_work: 3,
            timeout_seconds: 45,
            speed_limit_bytes_per_second: 1_500_000,
            max_retries: 4,
        })
        .expect("valid download settings should be accepted");

    assert_eq!(
        saved.settings.download,
        DownloadSettingsView {
            max_concurrent_works: 2,
            files_per_work: 3,
            timeout_seconds: 45,
            speed_limit_bytes_per_second: 1_500_000,
            max_retries: 4,
        }
    );
    assert!(
        std::fs::read_dir(program_dir.path().join("data"))
            .expect("data directory")
            .any(|entry| entry.expect("data entry").file_name() == "asmr_sync.sqlite3"),
        "download settings must be stored in the application database"
    );

    let restarted = initialize_test_api(program_dir.path()).expect("application should restart");
    assert_eq!(
        restarted.snapshot().settings.download,
        saved.settings.download
    );
}

#[test]
fn saving_valid_settings_persists_and_leaves_library_root_clean() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let saved = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect("valid settings should be accepted");

    assert_eq!(
        saved.settings.library_root.as_deref(),
        Some(library_root.to_string_lossy().as_ref())
    );
    assert_eq!(
        saved.settings.finalize_directory.as_deref(),
        Some(finalize_directory.to_string_lossy().as_ref())
    );
    assert_eq!(
        std::fs::read_dir(&library_root)
            .expect("library root")
            .count(),
        0,
        "saving settings must not create files inside the Library Root"
    );
    assert!(!Path::new(&saved.database_path).starts_with(&library_root));

    let restarted = initialize_test_api(program_dir.path()).expect("application should restart");
    assert_eq!(restarted.snapshot().settings, saved.settings);
}

#[test]
fn saving_settings_allows_an_empty_finalize_directory_for_overlay_only_use() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let saved = api
        .save_settings(library_root.to_string_lossy().into_owned(), String::new())
        .expect("Library Root only settings should be accepted");

    assert_eq!(
        saved.settings.library_root.as_deref(),
        Some(library_root.to_string_lossy().as_ref())
    );
    assert_eq!(saved.settings.finalize_directory, None);
    assert_eq!(
        std::fs::read_dir(&library_root)
            .expect("library root")
            .count(),
        0,
        "saving settings without finalize must not write inside the Library Root"
    );

    let restarted = initialize_test_api(program_dir.path()).expect("application should restart");
    assert_eq!(restarted.snapshot().settings, saved.settings);
}

#[test]
fn saving_settings_rejects_finalize_directory_inside_library_root() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = library_root.join("_finalize/stage");

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let error = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("finalize directory inside the Library Root must be rejected");

    assert_eq!(error.code, "invalid_finalize_directory");
    assert!(
        !library_root.exists(),
        "lexical finalize validation must happen before any directory is created"
    );

    std::fs::create_dir(&library_root).expect("library root");
    std::fs::write(library_root.join("RJ01700554"), b"sentinel").expect("library sentinel");
    let error = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("finalize directory inside the Library Root must remain rejected");
    assert_eq!(error.code, "invalid_finalize_directory");
    let library_entries = std::fs::read_dir(&library_root)
        .expect("library root")
        .map(|entry| entry.expect("library entry").file_name())
        .collect::<Vec<_>>();
    assert_eq!(
        library_entries,
        vec![std::ffi::OsString::from("RJ01700554")],
        "a rejected nested finalize path must leave the Library Root unchanged"
    );
    assert!(!library_root.join("_finalize").exists());
}

#[test]
fn saving_settings_rejects_dotdot_paths_that_resolve_inside_library_root() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir
        .path()
        .join("library/../library/_finalize/stage");

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let error = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("a lexically normalized finalize path inside the Library Root must fail");

    assert_eq!(error.code, "invalid_finalize_directory");
    assert!(!library_root.exists());
}

#[test]
fn saving_settings_rejects_same_volume_finalize_outside_library_parent() {
    let program_dir = TempDir::new().expect("program directory");
    let other_parent = TempDir::new().expect("other parent");
    let library_root = program_dir.path().join("library");
    let finalize_directory = other_parent.path().join("finalize");

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let error = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("finalize outside the Library Root parent must be rejected");

    assert_eq!(error.code, "invalid_finalize_directory");
}

#[test]
fn saving_settings_rejects_finalize_equal_to_library_parent() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = library_root.parent().expect("library parent").to_owned();

    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let error = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("the finalize directory must be a distinct directory below the parent");

    assert_eq!(error.code, "invalid_finalize_directory");
}

#[test]
fn initialization_refuses_when_data_storage_is_not_a_directory() {
    let program_dir = TempDir::new().expect("program directory");
    std::fs::write(program_dir.path().join("data"), b"not a directory").expect("blocking file");

    let error = initialize_test_api(program_dir.path())
        .err()
        .expect("startup must fail when data storage is unavailable");

    assert_eq!(error.code, "storage_unavailable");
}

#[test]
fn initialization_refuses_when_temp_storage_is_not_a_directory() {
    let program_dir = TempDir::new().expect("program directory");
    std::fs::create_dir(program_dir.path().join("data")).expect("data directory");
    std::fs::write(program_dir.path().join("temp"), b"not a directory").expect("blocking file");

    let error = initialize_test_api(program_dir.path())
        .err()
        .expect("startup must fail when temp storage is unavailable");

    assert_eq!(error.code, "storage_unavailable");
}

#[test]
fn saving_settings_rejects_library_root_that_contains_app_data() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    let finalize_directory = program_dir.path().join("finalize");

    let error = api
        .save_settings(
            program_dir.path().to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("Library Root containing app data must be rejected");

    assert_eq!(error.code, "invalid_library_root");
}

#[test]
fn saving_settings_rejects_a_file_as_finalize_directory() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    std::fs::write(&finalize_directory, b"not a directory").expect("blocking file");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");

    let error = api
        .save_settings(
            library_root.to_string_lossy().into_owned(),
            finalize_directory.to_string_lossy().into_owned(),
        )
        .expect_err("a file cannot be used as the finalize directory");

    assert_eq!(error.code, "storage_unavailable");
}
