# 13: Daily Scheduling, Budgets, and Queue Ordering

**What to build:** The application can run automatic synchronization on a configurable daily schedule, enforce daily new-Work and downloaded-byte budgets, and process work in the required queue order.

**Blocked by:** 12 (Automatic Download Execution)

**Status:** ready-for-human
**Resolution:** Implemented; controllable-clock schedule, ordering, new-Work slots, resumed-byte accounting, and chunk-level byte-budget automation passed.

- [x] Automatic synchronization defaults to 03:00 Asia/Shanghai and remains configurable.
- [x] “Synchronize now” runs the same processing path without waiting for the schedule.
- [x] Daily defaults are five newly started automatic Works and 20 GB of actual downloaded bytes.
- [x] Resumed bytes count toward the byte budget, while resumed Works do not consume another new-Work slot.
- [x] Manual Tasks remain exempt from automatic budgets.
- [x] Processing order is paused tasks, persisted pending candidates, then newly fetched candidates.
- [x] Budgets and ordering are covered with a controllable clock and the Rust Application API seam.

## Comments

- Merged `ticket/13-schedule-budgets` in `2bc7db7` (implementation `40a57e4`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (107 passed), `flutter test` (56 passed), `flutter analyze`, and `flutter build windows --debug`.
- Scheduled and immediate synchronization share one path; paused automatic tasks, persisted pending candidates, then newly discovered candidates are processed in that order with daily work/byte accounting.
