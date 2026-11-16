# 09: Popular and Recommended Automatic Sources

**What to build:** A user can configure popular and personalized recommendation feeds as Automatic Sources, preview matching candidates, and control their ranges, filters, subtitles, and source-level exclusions without downloading them.

**Blocked by:** 02 (ASMR.one Account Session), 07 (Global Exclusion Rules and Manual Override)

**Status:** ready-for-agent

- [ ] Popular and personalized recommendation sources can be enabled independently.
- [ ] Top N and page-range boundaries are configurable and persisted.
- [ ] The Subtitle Filter defaults on and reflects the ASMR.one subtitle marker.
- [ ] Age, release date, circle, voice actor, tag, rating, and sales filters are configurable.
- [ ] Source-level Exclusion Rules supplement global rules without modifying them.
- [ ] Personalized recommendations require a valid session; an invalid session does not stop popular-source evaluation.
- [ ] Candidate preview shows matching Works, reasons for exclusion, cover, Work ID, and estimated size where available.
- [ ] Source behavior and no-download previews are covered with adapter fixtures and the Rust Application API seam.
