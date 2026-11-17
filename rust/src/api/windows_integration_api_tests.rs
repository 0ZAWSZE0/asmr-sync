use std::path::Path;
use std::sync::Arc;

use tempfile::TempDir;

use super::{AppError, ApplicationApi, LogLevelView, LogQueryView, PlatformVolumeResolver};
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::credential_vault::CredentialVault;

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("Windows integration tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("Windows integration tests have no stored credential")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("Windows integration tests do not write credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("Windows integration tests do not delete credentials")
    }
}

fn initialize(program_dir: &Path) -> ApplicationApi {
    ApplicationApi::initialize_with_dependencies(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
    .expect("application should initialize")
}

#[test]
fn desktop_preferences_default_to_enabled_auto_start_notifications_and_30_day_logs() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize(program_dir.path());

    let snapshot = api.snapshot();

    assert!(snapshot.settings.auto_start_enabled);
    assert!(snapshot.settings.notifications_enabled);
    assert_eq!(snapshot.settings.log_retention_days, 30);
    assert_eq!(
        Path::new(&snapshot.logs_directory),
        program_dir.path().join("data").join("logs")
    );
    api.shutdown().expect("shutdown should be idempotent");
}

#[test]
fn desktop_preferences_persist_and_retention_rejects_values_outside_1_to_365() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize(program_dir.path());

    let saved = api
        .save_desktop_preferences(false, false, 7)
        .expect("desktop preferences should save");
    assert!(!saved.settings.auto_start_enabled);
    assert!(!saved.settings.notifications_enabled);
    assert_eq!(saved.settings.log_retention_days, 7);

    let retained = api
        .apply_log_retention(7)
        .expect("a valid retention window should complete without deadlocking");
    assert_eq!(retained.settings.log_retention_days, 7);

    let zero = api
        .apply_log_retention(0)
        .expect_err("zero retention must be rejected");
    let too_long = api
        .apply_log_retention(366)
        .expect_err("retention above 365 must be rejected");
    assert_eq!(zero.code, "invalid_log_retention");
    assert_eq!(too_long.code, "invalid_log_retention");
    api.shutdown().expect("shutdown should succeed");
    drop(api);

    let reopened = initialize(program_dir.path());
    let snapshot = reopened.snapshot();
    assert!(!snapshot.settings.auto_start_enabled);
    assert!(!snapshot.settings.notifications_enabled);
    assert_eq!(snapshot.settings.log_retention_days, 7);
    reopened.shutdown().expect("shutdown should succeed");
}

#[test]
fn log_query_is_filterable_paginated_and_redacts_credentials_and_signed_urls() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize(program_dir.path());

    for index in 0..5 {
        api.append_log(
            if index == 4 {
                LogLevelView::Error
            } else {
                LogLevelView::Info
            },
            "download_event".to_owned(),
            format!(
                "event {index} Authorization: Bearer secret-jwt-token https://cdn.example/file?token=abc&sig=def"
            ),
            Some(format!("task-{index}")),
            Some("RJ01700554".to_owned()),
        )
        .expect("log append should be best effort-successful in writable data dir");
    }

    let first = api
        .query_logs(LogQueryView {
            minimum_level: Some(LogLevelView::Info),
            event_code: Some("download_event".to_owned()),
            keyword: Some("event".to_owned()),
            cursor: None,
            limit: 2,
        })
        .expect("log query should succeed");
    assert_eq!(first.entries.len(), 2);
    assert!(first.next_cursor.is_some());
    assert!(first.entries.iter().all(|entry| {
        !entry.message.contains("secret-jwt-token")
            && !entry.message.contains("token=abc")
            && !entry.message.contains("sig=def")
    }));

    let errors = api
        .query_logs(LogQueryView {
            minimum_level: Some(LogLevelView::Error),
            event_code: None,
            keyword: None,
            cursor: None,
            limit: 200,
        })
        .expect("error log query should succeed");
    assert_eq!(errors.entries.len(), 1);
    assert_eq!(errors.entries[0].event_code, "download_event");
    api.flush_logs().expect("log flush should succeed");
    api.shutdown().expect("shutdown should succeed");
}

#[tokio::test]
async fn automatic_sync_start_and_finish_events_are_written_to_the_log_database() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize(program_dir.path());

    api.sync_now()
        .await
        .expect("empty automatic sync should complete");

    let started = api
        .query_logs(LogQueryView {
            minimum_level: None,
            event_code: Some("automatic_sync_started".to_owned()),
            keyword: None,
            cursor: None,
            limit: 20,
        })
        .expect("started schedule log query");
    let finished = api
        .query_logs(LogQueryView {
            minimum_level: None,
            event_code: Some("automatic_sync_finished".to_owned()),
            keyword: None,
            cursor: None,
            limit: 20,
        })
        .expect("finished schedule log query");
    assert_eq!(started.entries.len(), 1);
    assert_eq!(finished.entries.len(), 1);
    api.shutdown().expect("shutdown should succeed");
}

#[test]
fn notification_delivery_dedupe_state_survives_reopen() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize(program_dir.path());
    let key = "summary:2026-11-16";
    assert!(!api.notification_delivery_contains(key.to_owned()));
    api.mark_notification_delivered(key.to_owned(), 1_763_251_200)
        .expect("delivery state should persist");
    assert!(api.notification_delivery_contains(key.to_owned()));
    api.shutdown().expect("shutdown should succeed");
    drop(api);

    let reopened = initialize(program_dir.path());
    assert!(reopened.notification_delivery_contains(key.to_owned()));
    assert!(!reopened.notification_delivery_contains("summary:2026-11-17".to_owned()));
    reopened.shutdown().expect("shutdown should succeed");
}
