use rusqlite::{Connection, OptionalExtension, TransactionBehavior};

use crate::api::AppError;

pub(crate) fn consume_automatic_start_budget(
    connection: &mut Connection,
    queue_id: i64,
    day: &str,
    config: &crate::api::AutomaticScheduleConfigView,
    estimated_bytes: i64,
) -> Result<(), AppError> {
    let transaction = connection
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin automatic budget accounting: {error}"),
            )
        })?;
    let usage = load_budget_usage(&transaction, day)?;
    if estimated_bytes
        > config
            .max_download_bytes_per_day
            .saturating_sub(usage.downloaded_bytes)
    {
        return Err(AppError::new(
            "automatic_download_budget_exhausted",
            format!(
                "候选预计需要 {estimated_bytes} 字节，但 {day} 仅剩余 {} 字节自动下载预算；候选保持待处理。",
                config
                    .max_download_bytes_per_day
                    .saturating_sub(usage.downloaded_bytes)
            ),
        ));
    }

    let already_consumed = transaction
        .query_row(
            "SELECT 1 FROM automatic_new_work_slots WHERE queue_id = ?1",
            [queue_id],
            |_| Ok(()),
        )
        .optional()
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot inspect automatic new-Work slots: {error}"),
            )
        })?
        .is_some();
    if already_consumed {
        transaction.commit().map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot finish automatic budget accounting: {error}"),
            )
        })?;
        return Ok(());
    }

    let started_today: i64 = transaction
        .query_row(
            "SELECT COUNT(*) FROM automatic_new_work_slots WHERE day = ?1",
            [day],
            |row| row.get(0),
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot count automatic new-Work slots: {error}"),
            )
        })?;
    if started_today >= i64::from(config.max_new_works_per_day) {
        return Err(AppError::new(
            "automatic_new_work_budget_exhausted",
            format!(
                "The automatic new-Work limit of {} has been reached for {day}.",
                config.max_new_works_per_day
            ),
        ));
    }
    transaction
        .execute(
            "INSERT INTO automatic_new_work_slots (queue_id, day) VALUES (?1, ?2)",
            rusqlite::params![queue_id, day],
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot consume an automatic new-Work slot: {error}"),
            )
        })?;
    transaction
        .execute(
            "INSERT INTO automatic_daily_usage (day, new_works_started, downloaded_bytes)
             VALUES (?1, 1, 0)
             ON CONFLICT(day) DO UPDATE SET
                 new_works_started = new_works_started + 1",
            [day],
        )
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot update automatic new-Work usage: {error}"),
            )
        })?;
    transaction.commit().map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot commit automatic budget accounting: {error}"),
        )
    })
}

pub(crate) fn record_automatic_network_usage(
    connection: &mut Connection,
    day: &str,
    queue_id: i64,
    task_id: &str,
    network_transferred_bytes: u64,
) -> Result<(), AppError> {
    let transaction = connection
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot begin automatic transfer accounting: {error}"),
            )
        })?;
    let previous = transaction
        .query_row(
            "SELECT transferred_bytes FROM automatic_task_network_usage WHERE task_id = ?1",
            [task_id],
            |row| row.get::<_, i64>(0),
        )
        .optional()
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot load automatic transfer accounting: {error}"),
            )
        })?
        .unwrap_or_default()
        .max(0);
    let current = i64::try_from(network_transferred_bytes).unwrap_or(i64::MAX);
    let delta = current.saturating_sub(previous);
    if delta > 0 {
        transaction
            .execute(
                "INSERT INTO automatic_task_network_usage
                    (task_id, queue_id, transferred_bytes)
                 VALUES (?1, ?2, ?3)
                 ON CONFLICT(task_id) DO UPDATE SET
                    queue_id = excluded.queue_id,
                    transferred_bytes = MAX(transferred_bytes, excluded.transferred_bytes)",
                rusqlite::params![task_id, queue_id, current],
            )
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot update automatic transfer accounting: {error}"),
                )
            })?;
        transaction
            .execute(
                "INSERT INTO automatic_daily_usage (day, new_works_started, downloaded_bytes)
                 VALUES (?1, 0, ?2)
                 ON CONFLICT(day) DO UPDATE SET
                    downloaded_bytes = downloaded_bytes + excluded.downloaded_bytes",
                rusqlite::params![day, delta],
            )
            .map_err(|error| {
                AppError::new(
                    "database_unavailable",
                    format!("Cannot update automatic download usage: {error}"),
                )
            })?;
    }
    transaction.commit().map_err(|error| {
        AppError::new(
            "database_unavailable",
            format!("Cannot commit automatic transfer accounting: {error}"),
        )
    })
}

pub(crate) fn load_budget_usage(
    connection: &Connection,
    day: &str,
) -> Result<crate::api::AutomaticBudgetUsageView, AppError> {
    connection
        .query_row(
            "SELECT new_works_started, downloaded_bytes
             FROM automatic_daily_usage
             WHERE day = ?1",
            [day],
            |row| {
                Ok(crate::api::AutomaticBudgetUsageView {
                    day: day.to_owned(),
                    new_works_started: row.get(0)?,
                    downloaded_bytes: row.get(1)?,
                })
            },
        )
        .optional()
        .map(|usage| {
            usage.unwrap_or(crate::api::AutomaticBudgetUsageView {
                day: day.to_owned(),
                new_works_started: 0,
                downloaded_bytes: 0,
            })
        })
        .map_err(|error| {
            AppError::new(
                "database_unavailable",
                format!("Cannot load automatic daily budget usage: {error}"),
            )
        })
}
