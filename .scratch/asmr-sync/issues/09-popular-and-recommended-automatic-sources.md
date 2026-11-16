# 09: Popular and Recommended Automatic Sources

**What to build:** A user can configure popular and personalized recommendation feeds as Automatic Sources, preview matching candidates, and control their ranges, filters, subtitles, and source-level exclusions without downloading them.

**Blocked by:** 02 (ASMR.one Account Session), 07 (Global Exclusion Rules and Manual Override)

**Status:** ready-for-human
**Resolution:** Implemented; adapter fixtures, Rust API tests, and Flutter widget tests passed. Live personalized recommendations remain a human-account smoke item.

- [x] Popular and personalized recommendation sources can be enabled independently.
- [x] Top N and page-range boundaries are configurable and persisted.
- [x] The Subtitle Filter defaults on and reflects the ASMR.one subtitle marker.
- [x] Age, release date, circle, voice actor, tag, rating, and sales filters are configurable.
- [x] Source-level Exclusion Rules supplement global rules without modifying them.
- [x] Personalized recommendations require a valid session; an invalid session does not stop popular-source evaluation.
- [x] Candidate preview shows matching Works, reasons for exclusion, cover, Work ID, and estimated size where available.
- [x] Source behavior and no-download previews are covered with adapter fixtures and the Rust Application API seam.

## Comments

- Implemented in `30ae73a` (`feat: add popular and recommended automatic sources`) on `ticket/09-popular-recommended`.
- Merged current `feature/asmr-sync` tip `1715103` before final verification in `568070a`.
- Popular uses the anonymous read-only `POST /api/recommender/popular` contract. Recommendations require both the in-memory JWT snapshot and the login user's `recommenderUuid`; no anonymous dummy UUID fallback exists.
- Source configuration is stored in SQLite and exposed through `AppSnapshot`; source-level `ExclusionRuleInput` values are normalized with the existing rule implementation and merged with global rules only for preview evaluation.
- Local preview filtering covers subtitle, age, release date, circle, voice actor, tag, rating, and sales. Filter and exclusion reasons are returned to the app; no download or persistent queue behavior was added.
- Candidate size is shown only when a read-only Remote File Tree fetch provides a reliable total; otherwise the UI explicitly reports unknown size.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (74 passed), `flutter test` (40 passed), `flutter analyze`, and `flutter build windows --debug`.
- Real-account personalized output remains unverified because no live account login was performed. The adapter tests cover the verified request contract and auth-failure isolation with local mocks only.
- Final integration merge: `5663078`, with test-only concurrency stabilization `9fedc7f`; Windows verification passed with Rust 74 tests, Flutter 40 tests, analyze, and debug build.
