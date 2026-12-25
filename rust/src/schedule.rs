use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::api::{AppError, AutomaticScheduleConfigView, AutomaticScheduleStatusView};

pub(crate) trait Clock: Send + Sync {
    fn now_epoch_seconds(&self) -> i64;
}

pub(crate) struct SystemClock;

impl Clock for SystemClock {
    fn now_epoch_seconds(&self) -> i64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| i64::try_from(duration.as_secs()).unwrap_or(i64::MAX))
            .unwrap_or(0)
    }
}

pub(crate) struct AutomaticScheduleRuntime {
    pub(crate) next_scheduled_run_epoch_seconds: Mutex<Option<i64>>,
    sync_running: AtomicBool,
}

pub(crate) struct SyncRunLease<'a> {
    running: &'a AtomicBool,
}

impl Drop for SyncRunLease<'_> {
    fn drop(&mut self) {
        self.running.store(false, Ordering::SeqCst);
    }
}

impl AutomaticScheduleRuntime {
    pub(crate) fn new(config: &AutomaticScheduleConfigView, now_epoch_seconds: i64) -> Self {
        Self {
            next_scheduled_run_epoch_seconds: Mutex::new(next_run_epoch_seconds(
                config,
                now_epoch_seconds,
            )),
            sync_running: AtomicBool::new(false),
        }
    }

    pub(crate) fn try_begin_exclusive_operation(&self) -> Option<SyncRunLease<'_>> {
        self.sync_running
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .ok()
            .map(|_| SyncRunLease {
                running: &self.sync_running,
            })
    }

    pub(crate) fn try_begin_sync(&self) -> Option<SyncRunLease<'_>> {
        self.try_begin_exclusive_operation()
    }
}

pub(crate) fn validate_schedule_config(
    config: &AutomaticScheduleConfigView,
) -> Result<(), AppError> {
    parse_time_of_day(&config.time_of_day)?;
    timezone_offset_seconds(&config.timezone).ok_or_else(|| {
        AppError::new(
            "invalid_automatic_schedule",
            format!(
                "Unsupported schedule timezone {}; supported values are Asia/Shanghai and UTC.",
                config.timezone
            ),
        )
    })?;
    if !(0..=100).contains(&config.max_new_works_per_day) {
        return Err(AppError::new(
            "invalid_automatic_schedule",
            "The daily new-Work limit must be between 0 and 100.",
        ));
    }
    if config.max_download_bytes_per_day < 0 {
        return Err(AppError::new(
            "invalid_automatic_schedule",
            "The daily download-byte limit cannot be negative.",
        ));
    }
    Ok(())
}

pub(crate) fn timezone_offset_seconds(timezone: &str) -> Option<i64> {
    match timezone {
        "Asia/Shanghai" => Some(8 * 60 * 60),
        "UTC" => Some(0),
        _ => None,
    }
}

pub(crate) fn parse_time_of_day(value: &str) -> Result<(i64, i64), AppError> {
    let (hour, minute) = value.split_once(':').ok_or_else(|| {
        AppError::new(
            "invalid_automatic_schedule",
            "The daily run time must use HH:mm format.",
        )
    })?;
    if hour.len() != 2 || minute.len() != 2 {
        return Err(AppError::new(
            "invalid_automatic_schedule",
            "The daily run time must use two-digit HH:mm format.",
        ));
    }
    let hour = hour.parse::<i64>().map_err(|_| {
        AppError::new(
            "invalid_automatic_schedule",
            "The daily run hour is invalid.",
        )
    })?;
    let minute = minute.parse::<i64>().map_err(|_| {
        AppError::new(
            "invalid_automatic_schedule",
            "The daily run minute is invalid.",
        )
    })?;
    if !(0..=23).contains(&hour) || !(0..=59).contains(&minute) {
        return Err(AppError::new(
            "invalid_automatic_schedule",
            "The daily run time must be between 00:00 and 23:59.",
        ));
    }
    Ok((hour, minute))
}

pub(crate) fn shanghai_day_key(now_epoch_seconds: i64) -> String {
    let offset = timezone_offset_seconds("Asia/Shanghai").expect("fixed Shanghai offset");
    day_key_for_offset(now_epoch_seconds, offset)
}

pub(crate) fn next_run_epoch_seconds(
    config: &AutomaticScheduleConfigView,
    now_epoch_seconds: i64,
) -> Option<i64> {
    if !config.enabled {
        return None;
    }
    let offset = timezone_offset_seconds(&config.timezone)?;
    let (hour, minute) = parse_time_of_day(&config.time_of_day).ok()?;
    let target_second_of_day = hour * 3600 + minute * 60;
    let local_now = now_epoch_seconds.saturating_add(offset);
    let local_day = local_now.div_euclid(86_400);
    let local_second = local_now.rem_euclid(86_400);
    let next_local_day = if local_second < target_second_of_day {
        local_day
    } else {
        local_day + 1
    };
    Some(
        next_local_day
            .saturating_mul(86_400)
            .saturating_add(target_second_of_day)
            .saturating_sub(offset),
    )
}

pub(crate) fn schedule_status(
    config: AutomaticScheduleConfigView,
    next_run_at_epoch_seconds: Option<i64>,
    last_run: Option<crate::api::AutomaticSyncRunSummaryView>,
    usage: crate::api::AutomaticBudgetUsageView,
) -> AutomaticScheduleStatusView {
    AutomaticScheduleStatusView {
        config,
        next_run_at_epoch_seconds,
        last_run,
        usage,
    }
}

fn day_key_for_offset(now_epoch_seconds: i64, offset: i64) -> String {
    let local_day = now_epoch_seconds.saturating_add(offset).div_euclid(86_400);
    let (year, month, day) = civil_from_days(local_day);
    format!("{year:04}-{month:02}-{day:02}")
}

fn civil_from_days(days_since_unix_epoch: i64) -> (i64, i64, i64) {
    let days = days_since_unix_epoch.saturating_add(719_468);
    let era = days.div_euclid(146_097);
    let day_of_era = days - era * 146_097;
    let year_of_era =
        (day_of_era - day_of_era / 1_460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let mut year = year_of_era + era * 400;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let month_prime = (5 * day_of_year + 2) / 153;
    let day = day_of_year - (153 * month_prime + 2) / 5 + 1;
    let month = month_prime + if month_prime < 10 { 3 } else { -9 };
    year += i64::from(month <= 2);
    (year, month, day)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn returns_the_next_local_0300_in_shanghai() {
        let config = AutomaticScheduleConfigView::default();
        assert_eq!(
            next_run_epoch_seconds(&config, 1_794_792_600),
            Some(1_794_855_600)
        );
        assert_eq!(shanghai_day_key(1_794_792_600), "2026-11-16");
    }
}
