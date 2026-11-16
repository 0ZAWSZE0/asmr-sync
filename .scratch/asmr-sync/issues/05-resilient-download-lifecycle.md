# 05: Resilient Download Lifecycle

**What to build:** Downloads can pause, resume, cancel, retry, survive application restart, and obey configurable resource limits without corrupting staging or final library state.

**Blocked by:** 04 (First Manual Download to a New Work Root)

**Status:** resolved

- [ ] Interrupted files resume with HTTP Range and preserve already completed files.
- [ ] Pause, resume, cancel, and restart produce the documented task states and never create a partial final Work Root.
- [ ] Cancellation preserves staging and offers an explicit cleanup operation.
- [ ] Retryable failures use exponential backoff; permanent failures stop with a clear reason.
- [ ] Concurrency, per-file parallelism, timeout, and speed-limit settings are persisted and observable.
- [ ] A task checks free space before starting and fails clearly when space is insufficient.
- [ ] Progress and lifecycle behavior are covered at the Rust Application API seam and reflected through the App Controller seam.

## Comments

- Merged `ticket/05-resilient-lifecycle` in `0bae2cf` (implementation `27d0b12`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (41 passed), `flutter test` (21 passed), `flutter analyze`, and `flutter build windows --debug`.
- Range/resume and lifecycle tests use local fake HTTP and temporary directories; live ASMR.one and real SMB/UNC behavior remain acceptance-test work.
