# 13: Daily Scheduling, Budgets, and Queue Ordering

**What to build:** The application can run automatic synchronization on a configurable daily schedule, enforce daily new-Work and downloaded-byte budgets, and process work in the required queue order.

**Blocked by:** 12 (Automatic Download Execution)

**Status:** ready-for-agent

- [ ] Automatic synchronization defaults to 03:00 Asia/Shanghai and remains configurable.
- [ ] “Synchronize now” runs the same processing path without waiting for the schedule.
- [ ] Daily defaults are five newly started automatic Works and 20 GB of actual downloaded bytes.
- [ ] Resumed bytes count toward the byte budget, while resumed Works do not consume another new-Work slot.
- [ ] Manual Tasks remain exempt from automatic budgets.
- [ ] Processing order is paused tasks, persisted pending candidates, then newly fetched candidates.
- [ ] Budgets and ordering are covered with a controllable clock and the Rust Application API seam.
