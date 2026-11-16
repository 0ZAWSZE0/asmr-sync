use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use regex::Regex;
use rusqlite::{Connection, params};

use crate::api::{AppError, LogEntryView, LogLevelView, LogPageView, LogQueryView};
use crate::schedule::Clock;

const LOG_DATABASE_FILE_NAME: &str = "app_logs.sqlite3";
const DEFAULT_QUERY_LIMIT: i32 = 200;
const MAX_QUERY_LIMIT: i32 = 500;

pub(crate) struct LogService {
    directory: PathBuf,
    database_path: PathBuf,
    clock: Arc<dyn Clock>,
    initialization_error: Option<String>,
}

impl LogService {
    pub(crate) fn open(data_directory: &Path, clock: Arc<dyn Clock>) -> Self {
        let directory = data_directory.join("logs");
        let database_path = directory.join(LOG_DATABASE_FILE_NAME);
        let initialization_error = fs::create_dir_all(&directory)
            .map_err(|error| format!("Cannot create log directory: {error}"))
            .and_then(|()| {
                let connection = open_log_database(&database_path)?;
                initialize_log_schema(&connection)
            })
            .err();
        Self {
            directory,
            database_path,
            clock,
            initialization_error,
        }
    }

    pub(crate) fn directory(&self) -> &Path {
        &self.directory
    }

    pub(crate) fn database_path(&self) -> &Path {
        &self.database_path
    }

    pub(crate) fn record_best_effort(
        &self,
        level: LogLevelView,
        event_code: &str,
        message: &str,
        task_id: Option<&str>,
        work_id: Option<&str>,
    ) -> bool {
        self.record_at(
            level,
            event_code,
            message,
            task_id,
            work_id,
            self.clock.now_epoch_seconds(),
        )
        .is_ok()
    }

    pub(crate) fn record_at(
        &self,
        level: LogLevelView,
        event_code: &str,
        message: &str,
        task_id: Option<&str>,
        work_id: Option<&str>,
        occurred_at_epoch_seconds: i64,
    ) -> Result<i64, AppError> {
        let connection = self.connection()?;
        let event_code = redact_sensitive_text(event_code);
        let message = redact_sensitive_text(message);
        let task_id = task_id.map(redact_sensitive_text);
        let work_id = work_id.map(redact_sensitive_text);
        connection
            .execute(
                "INSERT INTO app_logs
                 (occurred_at_epoch_seconds, level, event_code, message, task_id, work_id)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    occurred_at_epoch_seconds,
                    level_storage(level),
                    event_code,
                    message,
                    task_id,
                    work_id,
                ],
            )
            .map_err(|error| {
                AppError::new(
                    "log_write_failed",
                    format!("Cannot append the application log: {error}"),
                )
            })?;
        Ok(connection.last_insert_rowid())
    }

    pub(crate) fn query(&self, query: LogQueryView) -> Result<LogPageView, AppError> {
        let limit = if query.limit <= 0 {
            DEFAULT_QUERY_LIMIT
        } else {
            query.limit.min(MAX_QUERY_LIMIT)
        };
        let connection = self.connection()?;
        let minimum_level = query.minimum_level.map(level_storage);
        let event_code = query
            .event_code
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty());
        let keyword = query
            .keyword
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .map(|value| format!("%{value}%"));
        let cursor = query.cursor;
        let fetch_limit = i64::from(limit) + 1;
        let mut statement = connection
            .prepare(
                "SELECT id, occurred_at_epoch_seconds, level, event_code, message, task_id, work_id
                 FROM app_logs
                 WHERE (?1 IS NULL OR level >= ?1)
                   AND (?2 IS NULL OR event_code = ?2)
                   AND (
                     ?3 IS NULL
                     OR message LIKE ?3 ESCAPE '\\'
                     OR event_code LIKE ?3 ESCAPE '\\'
                     OR COALESCE(task_id, '') LIKE ?3 ESCAPE '\\'
                     OR COALESCE(work_id, '') LIKE ?3 ESCAPE '\\'
                   )
                   AND (?4 IS NULL OR id < ?4)
                 ORDER BY id DESC
                 LIMIT ?5",
            )
            .map_err(log_query_error)?;
        let rows = statement
            .query_map(
                params![minimum_level, event_code, keyword, cursor, fetch_limit],
                |row| {
                    Ok(LogEntryView {
                        id: row.get(0)?,
                        occurred_at_epoch_seconds: row.get(1)?,
                        level: level_from_storage(row.get::<_, i64>(2)?),
                        event_code: row.get(3)?,
                        message: row.get(4)?,
                        task_id: row.get(5)?,
                        work_id: row.get(6)?,
                    })
                },
            )
            .map_err(log_query_error)?;
        let mut entries = rows
            .collect::<Result<Vec<_>, _>>()
            .map_err(log_query_error)?;
        let next_cursor = if entries.len() > usize::try_from(limit).unwrap_or(usize::MAX) {
            entries.truncate(usize::try_from(limit).unwrap_or(usize::MAX));
            entries.last().map(|entry| entry.id)
        } else {
            None
        };
        Ok(LogPageView {
            entries,
            next_cursor,
        })
    }

    pub(crate) fn apply_retention(&self, days: i32) -> Result<i64, AppError> {
        validate_retention_days(days)?;
        let threshold = self
            .clock
            .now_epoch_seconds()
            .saturating_sub(i64::from(days).saturating_mul(86_400));
        let connection = self.connection()?;
        let deleted = connection
            .execute(
                "DELETE FROM app_logs WHERE occurred_at_epoch_seconds < ?1",
                [threshold],
            )
            .map_err(log_query_error)?;
        checkpoint(&connection)?;
        Ok(i64::try_from(deleted).unwrap_or(i64::MAX))
    }

    pub(crate) fn flush(&self) -> Result<(), AppError> {
        let connection = self.connection()?;
        checkpoint(&connection)
    }

    fn connection(&self) -> Result<Connection, AppError> {
        if let Some(error) = &self.initialization_error {
            return Err(AppError::new(
                "log_storage_unavailable",
                format!("Application log storage is unavailable: {error}"),
            ));
        }
        open_log_database(&self.database_path).map_err(|error| {
            AppError::new(
                "log_storage_unavailable",
                format!("Cannot open application logs: {error}"),
            )
        })
    }
}

pub(crate) fn validate_retention_days(days: i32) -> Result<(), AppError> {
    if (1..=365).contains(&days) {
        Ok(())
    } else {
        Err(AppError::new(
            "invalid_log_retention",
            "Log retention must be between 1 and 365 days.",
        ))
    }
}

pub(crate) fn redact_sensitive_text(input: &str) -> String {
    let mut redacted = input.to_owned();
    for pattern in redaction_patterns() {
        redacted = pattern
            .replace_all(&redacted, |captures: &regex::Captures<'_>| {
                if let Some(prefix) = captures.name("prefix") {
                    format!("{}[REDACTED]", prefix.as_str())
                } else {
                    "[REDACTED]".to_owned()
                }
            })
            .into_owned();
    }
    redacted
}

fn redaction_patterns() -> &'static [Regex] {
    static PATTERNS: OnceLock<Vec<Regex>> = OnceLock::new();
    PATTERNS.get_or_init(|| {
        vec![
            Regex::new(
                r"(?i)(?P<prefix>authorization\s*[:=]\s*(?:bearer\s+)?)[^\s,;]+",
            )
            .expect("authorization redaction regex"),
            Regex::new(
                r"(?i)(?P<prefix>(?:password|passwd|pwd|token|jwt|signature|sig|api[_-]?key)\s*[:=]\s*)[^\s&,;]+",
            )
            .expect("credential redaction regex"),
            Regex::new(r"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]+")
                .expect("bearer redaction regex"),
            Regex::new(r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b")
                .expect("JWT redaction regex"),
            Regex::new(r"(?P<prefix>https?://[^\s?#]+)\?[^\s]*")
                .expect("signed URL redaction regex"),
        ]
    })
}

fn open_log_database(path: &Path) -> Result<Connection, String> {
    let connection = Connection::open(path)
        .map_err(|error| format!("Cannot open log SQLite database: {error}"))?;
    connection
        .busy_timeout(Duration::from_secs(5))
        .map_err(|error| format!("Cannot configure log SQLite database: {error}"))?;
    connection
        .execute_batch("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;")
        .map_err(|error| format!("Cannot configure log SQLite journal: {error}"))?;
    Ok(connection)
}

fn initialize_log_schema(connection: &Connection) -> Result<(), String> {
    connection
        .execute_batch(
            "PRAGMA auto_vacuum = INCREMENTAL;
             CREATE TABLE IF NOT EXISTS app_logs (
                 id INTEGER PRIMARY KEY AUTOINCREMENT,
                 occurred_at_epoch_seconds INTEGER NOT NULL,
                 level INTEGER NOT NULL CHECK (level BETWEEN 0 AND 3),
                 event_code TEXT NOT NULL,
                 message TEXT NOT NULL,
                 task_id TEXT,
                 work_id TEXT
             );
             CREATE INDEX IF NOT EXISTS idx_app_logs_time
                 ON app_logs(occurred_at_epoch_seconds DESC);
             CREATE INDEX IF NOT EXISTS idx_app_logs_level_time
                 ON app_logs(level, occurred_at_epoch_seconds DESC);
             CREATE INDEX IF NOT EXISTS idx_app_logs_event_time
                 ON app_logs(event_code, occurred_at_epoch_seconds DESC);",
        )
        .map_err(|error| format!("Cannot initialize log SQLite schema: {error}"))
}

fn checkpoint(connection: &Connection) -> Result<(), AppError> {
    connection
        .execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")
        .map_err(log_query_error)
}

fn level_storage(level: LogLevelView) -> i64 {
    match level {
        LogLevelView::Debug => 0,
        LogLevelView::Info => 1,
        LogLevelView::Warning => 2,
        LogLevelView::Error => 3,
    }
}

fn level_from_storage(level: i64) -> LogLevelView {
    match level {
        0 => LogLevelView::Debug,
        1 => LogLevelView::Info,
        2 => LogLevelView::Warning,
        _ => LogLevelView::Error,
    }
}

fn log_query_error(error: rusqlite::Error) -> AppError {
    AppError::new(
        "log_storage_unavailable",
        format!("Cannot access application logs: {error}"),
    )
}

pub(crate) fn system_time_epoch_seconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| i64::try_from(duration.as_secs()).unwrap_or(i64::MAX))
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use tempfile::TempDir;

    use super::*;

    struct FixedClock(i64);

    impl Clock for FixedClock {
        fn now_epoch_seconds(&self) -> i64 {
            self.0
        }
    }

    fn service(directory: &TempDir, now: i64) -> LogService {
        LogService::open(directory.path(), Arc::new(FixedClock(now)))
    }

    #[test]
    fn retention_deletes_only_entries_older_than_the_configured_window() {
        let directory = TempDir::new().expect("log directory");
        let now = 2_000_000_000;
        let service = service(&directory, now);
        service
            .record_at(
                LogLevelView::Info,
                "old",
                "old event",
                None,
                None,
                now - 31 * 86_400,
            )
            .expect("old log");
        service
            .record_at(
                LogLevelView::Info,
                "boundary",
                "boundary event",
                None,
                None,
                now - 30 * 86_400,
            )
            .expect("boundary log");
        service
            .record_at(LogLevelView::Info, "new", "new event", None, None, now)
            .expect("new log");

        let deleted = service.apply_retention(30).expect("retention");

        assert_eq!(deleted, 1);
        let page = service
            .query(LogQueryView {
                minimum_level: None,
                event_code: None,
                keyword: None,
                cursor: None,
                limit: 200,
            })
            .expect("query");
        assert_eq!(page.entries.len(), 2);
        assert!(page.entries.iter().all(|entry| entry.event_code != "old"));
    }

    #[test]
    fn redaction_removes_passwords_jwts_authorization_and_all_url_queries() {
        let text = "password=hunter2 JWT eyJabcdefgh.abcdefgh.abcdefgh Authorization: Bearer secret https://cdn.example/a?token=abc&sig=def";
        let redacted = redact_sensitive_text(text);

        for forbidden in [
            "hunter2",
            "eyJabcdefgh.abcdefgh.abcdefgh",
            "secret",
            "token=abc",
            "sig=def",
        ] {
            assert!(
                !redacted.contains(forbidden),
                "leaked {forbidden}: {redacted}"
            );
        }
        assert!(redacted.contains("[REDACTED]"));
    }

    #[test]
    fn unavailable_log_storage_drops_writes_without_panicking() {
        let root = TempDir::new().expect("root");
        let data = root.path().join("data");
        std::fs::create_dir_all(&data).expect("data directory");
        std::fs::write(data.join("logs"), b"not a directory").expect("blocking file");
        let service = LogService::open(&data, Arc::new(FixedClock(1)));

        assert!(!service.record_best_effort(
            LogLevelView::Error,
            "download_failed",
            "must not crash the download path",
            None,
            None,
        ));
        assert!(service.flush().is_err());
    }
}
