# ASMR Sync

**Status:** ready-for-agent

## Problem Statement

The user maintains a Kikoeru media library on a mounted network drive and wants new ASMR.one works downloaded automatically without repeatedly checking the website, manually choosing files, or risking incomplete `RJxxxx` directories appearing in the library. The current library is flat and Kikoeru recognizes each Work Root by its exact Work ID. Existing automation and manual workflows make it difficult to combine discovery, subtitles, audio-format preference, exclusions, queueing, resumability, and safe media-library writes into one predictable Windows desktop tool.

## Solution

Build ASMR Sync as a portable Flutter Windows desktop application with a Rust core. The application will read ASMR.one catalog data, create Automatic Tasks from popular, recommended, playlist, and saved-search sources, and let the user create Manual Tasks by Work ID, Work URL, or title search. Automatic Tasks will download one whole-Work audio format using the fixed Audio Format Priority, honor Exclusions and budgets, and create a final Work Root only after every selected file has completed successfully. Manual Tasks will expose the full Remote File Tree with extension, folder, and file selection, support temporary exclusion overrides, and use Overlay Download when the target Work Root already exists.

## User Stories

1. As a Kikoeru user, I want to configure one Library Root, so that all downloads land in the media directory Kikoeru already scans.
2. As a Kikoeru user, I want ASMR Sync to require exact `RJxxxx` Work Root names, so that Kikoeru reliably recognizes every Work.
3. As a Kikoeru user, I want automatic matching to be non-recursive, so that only top-level Work Roots are treated as existing.
4. As a Kikoeru user, I want an existing exact Work Root to make an automatic candidate a Downloaded Work, so that completed works are not downloaded again automatically.
5. As a Kikoeru user, I want no manifest or downloader metadata inside Work Roots, so that the library remains Original-Only.
6. As a Kikoeru user, I want the application database and logs outside the Library Root, so that media-library contents stay clean.
7. As a user, I want to configure the network-drive finalize directory, so that new Work Roots can be moved into place without partial directories becoming visible.
8. As a user, I want the application to validate Library Root and finalize-directory writability before downloading, so that large downloads do not fail at the final step.
9. As a user, I want a portable application directory with `data/` and `temp/`, so that the program, settings, and staging files stay together.
10. As a user, I want the application to refuse startup when its data or temp directories are not writable, so that task state is not silently stored elsewhere.
11. As a user, I want to log in with my ASMR.one credentials, so that personalized recommendations and account sources are available.
12. As a user, I want my password never persisted, so that losing the application data does not expose my ASMR.one password.
13. As a user, I want my JWT stored in Windows Credential Manager, so that the token is protected outside plain text configuration.
14. As a user, I want to log out and clear the stored token, so that I can remove account access from the machine.
15. As a user, I want a clear login-expired state, so that automatic account-backed sources pause and I know what must be fixed.
16. As a user, I want popular works to continue syncing when a personalized source cannot authenticate, so that a login problem does not stop all automation.
17. As a user, I want to enable or disable popular works as an Automatic Source, so that I control that discovery channel.
18. As a user, I want to enable or disable personalized recommendations as an Automatic Source, so that recommendations are included only when wanted.
19. As a user, I want to select one or more playlists or favorite lists as Automatic Sources, so that works I intentionally save are synchronized.
20. As a user, I want to create Saved Search Rules for circles, voice actors, tags, or keywords, so that new matching works are discovered automatically.
21. As a user, I want saved searches to scan newest-first by default, so that incremental runs prioritize new works.
22. As a user, I want to configure Top N or page ranges for popular and recommended sources, so that each run has an explicit discovery boundary.
23. As a user, I want to configure maximum playlist pages, so that very large lists do not create an unbounded task.
24. As a user, I want automatic candidates from all enabled sources to be deduplicated by Work ID, so that one Work is not queued twice.
25. As a user, I want different language editions to remain separate Work IDs, so that automatic synchronization does not infer cross-edition equivalence.
26. As a user, I want the Subtitle Filter enabled by default, so that automatic downloads favor works with subtitles.
27. As a user, I want to disable the Subtitle Filter, so that automatic discovery can include works without subtitles.
28. As a user, I want automatic language filtering to be absent, so that the Subtitle Filter is the primary automatic language-related control.
29. As a user, I want to filter automatic candidates by age category, release date, circle, voice actor, tag, rating, and sales, so that discovery matches my preferences.
30. As a user, I want to preview automatic candidates before they are queued, so that I can understand what the rules matched and the estimated download size.
31. As a user, I want automatic tasks to run without per-Work confirmation, so that daily synchronization remains automatic.
32. As a user, I want a configurable daily run time, so that downloads occur when network and machine usage are convenient.
33. As a user, I want to trigger synchronization immediately, so that I do not have to wait for the scheduled time.
34. As a user, I want a configurable daily new-Work limit, so that one run cannot create an excessive queue.
35. As a user, I want a configurable daily downloaded-byte budget, so that automatic downloads do not exhaust bandwidth or storage.
36. As a user, I want resumed bytes to count toward the daily byte budget, so that the total network transfer limit remains accurate.
37. As a user, I want paused resumed works not to consume another new-Work slot, so that resuming does not look like a new discovery.
38. As a user, I want pending candidates to persist across days, so that changing recommendation lists do not discard work I already selected.
39. As a user, I want paused tasks resumed before pending candidates are started, so that complexity does not accumulate.
40. As a user, I want pending candidates processed before newly fetched candidates, so that older accepted work is completed first.
41. As a user, I want Automatic Tasks to keep only one audio format for the whole Work, so that MP3, WAV, and FLAC duplicates are not all downloaded.
42. As a user, I want the fixed Audio Format Priority `mp3 > wav > flac`, so that format selection is predictable.
43. As a user, I want excluded formats to be skipped during Audio Format Priority selection, so that my Exclusion Rules affect which format is chosen.
44. As a user, I want the application to fall back to the next available format, so that one excluded or unavailable format does not unnecessarily skip a Work.
45. As a user, I want Variant-Associated Files for unselected audio formats excluded, so that `wav.vtt`, `wav.txt`, and similar duplicates do not remain.
46. As a user, I want independent images, PDFs, scripts, subtitles, and other non-audio assets retained, so that the selected Work remains complete.
47. As a user, I want an automatic Work with no available MP3, WAV, or FLAC to be skipped and reported, so that no empty or partial Work Root is created.
48. As a user, I want to define global Exclusion Rules by file extension and relative-folder prefix, so that consistently unwanted content is never downloaded.
49. As a user, I want to add source-level exclusions, so that one Automatic Source can exclude content without changing every source.
50. As a user, I want Manual Tasks to temporarily override Exclusion Rules, so that I can download a specific excluded file without permanently changing configuration.
51. As a user, I want to manually add a Work by RJ number, so that a known Work can be downloaded immediately.
52. As a user, I want to manually add a Work by ASMR.one URL, so that copying a page link is sufficient.
53. As a user, I want to search ASMR.one by title, so that I can find a Work without knowing its RJ number or URL.
54. As a user, I want Manual Tasks to ignore automatic language restrictions, so that I can download any Work version deliberately.
55. As a user, I want Manual Tasks to be exempt from daily automatic budgets, so that explicit downloads are never held back by automation limits.
56. As a user, I want to view the Remote File Tree before downloading, so that I know exactly which files are available.
57. As a user, I want to select or deselect all files by extension, so that I can control a Work with many assets quickly.
58. As a user, I want selecting a folder to include all descendants, so that grouped content is easy to choose.
59. As a user, I want to select individual files, so that fine-grained exceptions are possible.
60. As a user, I want a live selected-file count and size total, so that I can estimate the download before starting.
61. As a user, I want Manual Tasks to default to all files selected, so that behavior matches the ASMR.one download dialog.
62. As a user, I want a “use audio format priority” shortcut in the manual file picker, so that I can apply MP3-first selection without manually deselecting duplicate formats.
63. As a user, I want the audio-priority shortcut to exclude WAV-associated files when WAV is not chosen, so that variant duplicates are removed together.
64. As a user, I want an existing Work Root to be updated through Overlay Download, so that manual redownloads can fill or replace selected files.
65. As a user, I want Overlay Download to preserve unselected existing files, so that a targeted download does not destroy unrelated content.
66. As a user, I want a Manual Task that creates a new Work Root to expose it only after all selected files finish, so that partial folders do not appear in Kikoeru.
67. As a user, I want new downloads staged in the program temp directory, so that the Library Root is never used for incomplete new Work Roots.
68. As a user, I want final Work Roots committed through a same-volume finalize directory, so that the final rename is atomic where the network filesystem supports it.
69. As a user, I want file sizes verified before finalization, so that an obviously incomplete HTTP response is not treated as success.
70. As a user, I want Range downloads to resume from partial staging files, so that large WAV files do not restart after interruption.
71. As a user, I want to pause and resume downloads, so that temporary network or machine usage changes are manageable.
72. As a user, I want cancellation to preserve staging, so that I can resume later or clean it explicitly.
73. As a user, I want a temporary-file cleanup control, so that abandoned staging can reclaim disk space.
74. As a user, I want automatic retries with exponential backoff, so that transient failures recover without intervention.
75. As a user, I want configurable concurrency and speed limits, so that the downloader does not saturate my connection or NAS.
76. As a user, I want defaults of one Work and two files at a time, so that the application behaves conservatively on first launch.
77. As a user, I want free-space checks before tasks start, so that downloads do not fill the temp, finalize, or library volume unexpectedly.
78. As a user, I want a download queue with state and progress, so that I can see what is pending, active, paused, finalizing, failed, or complete.
79. As a user, I want a daily summary notification, so that I know what automation did without watching the app.
80. As a user, I want notifications for failures, insufficient space, and login expiry, so that intervention-worthy problems are visible.
81. As a user, I want notifications to be configurable and disableable, so that they do not become noise.
82. As a user, I want closing the main window to hide the application to the system tray, so that scheduled downloads and active tasks continue.
83. As a user, I want explicit Quit behavior, so that I can intentionally stop the scheduler and download process.
84. As a user, I want Windows login auto-start enabled by default but switchable off, so that automation runs reliably without becoming mandatory.
85. As a user, I want a clean download-management UI with Home, Discover, Downloads, Rules, and Settings pages, so that configuration and operational state are easy to find.
86. As a user, I want the application UI in Simplified Chinese, so that terminology matches my workflow.
87. As a user, I want logs available from the application, so that failed tasks and API problems can be diagnosed.
88. As a user, I want configurable log retention with a 30-day default, so that diagnostics are available without unbounded growth.
89. As a user, I want the application never to modify ASMR.one playlists, progress, recommendations, or other server state, so that my account state remains under my control.
90. As a user, I want ASMR.one request retries and throttling to be reasonable, so that the application remains a polite API consumer.
91. As a user, I want unsupported or inaccessible content to fail with a clear reason, so that I am not asked to bypass entitlements or protections.
92. As a user, I want the app to remain usable when informational metadata cannot be fetched, so that a transient non-critical API issue does not corrupt library state.
93. As a user, I want no audio player in the first release, so that the product remains focused on reliable acquisition and file management.

## Implementation Decisions

- Build a portable Flutter Windows desktop application with a Rust core linked through `flutter_rust_bridge` in the same process. Flutter owns presentation; Rust owns ASMR.one access, authentication, SQLite persistence, source evaluation, scheduling, queueing, file selection, download execution, staging, finalization, logging, and platform-service orchestration.
- Expose one typed Rust Application API to Flutter for commands, queries, progress events, and task state changes. Do not expose internal API Adapter, downloader, scheduler, or database types across the bridge.
- Define one Flutter presentation dependency, the App Controller, for all application commands and state. Production uses the Rust bridge adapter; widget tests use a fake controller.
- Treat ASMR.one as an unofficial Web API dependency. Isolate it behind an API Adapter contract that returns stable domain models and maps upstream changes into explicit errors.
- Authenticate through ASMR.one with username and password, receive a JWT, and persist only the JWT in Windows Credential Manager. Password values remain in memory only for the login request.
- Model Automatic Sources as popular, personalized recommendations, selected playlists/favorites, and Saved Search Rules. All enabled sources share candidate deduplication, filtering, exclusions, budgets, and queueing.
- Popular and personalized recommendation sources default to Top 100 but support configurable Top N and page ranges. Saved Search Rules default to newest-first scans and support Top N, date ranges, and page ranges. Playlist sources support configurable maximum pages.
- Use the Subtitle Filter as the automatic language-related control. It defaults on and relies on the ASMR.one subtitle marker. Language-edition filtering is not applied automatically.
- Automatic candidate filters include subtitle presence, age category, release-date range, circle, voice actor, tag, minimum rating, and minimum sales. Filter configuration is persisted per source.
- For each Automatic Task, choose one audio format for the entire Work using the fixed Audio Format Priority `mp3 > wav > flac`. Apply Exclusion Rules while determining which formats are available, and fall back through the priority order.
- Exclude Variant-Associated Files belonging to unselected audio formats. Retain independent non-audio files unless an Exclusion Rule matches them.
- Skip an Automatic Task when no allowed MP3, WAV, or FLAC audio remains.
- Model Exclusion Rules as global and source-level extension rules and relative-folder-prefix rules. Manual Tasks may override them temporarily without mutating saved configuration.
- Use a persistent queue with these task states: pending, active, paused, finalizing, completed, failed, and skipped. Candidate state persists independently of task state.
- Daily processing order is: resume paused tasks, process persisted pending candidates, then evaluate enabled automatic sources for new candidates.
- Default scheduling is once daily at 03:00 Asia/Shanghai, with manual synchronization available at any time. Scheduling configuration is local to the machine.
- Default automatic budgets are five newly started Works and 20 GB of actual downloaded bytes per day. Manual Tasks are exempt. Resumed bytes count toward the byte budget; resumed Works do not consume another new-Work slot.
- Persist configuration, Automatic Sources, Saved Search Rules, candidates, tasks, progress metadata, logs, and cached informational metadata in SQLite under the portable application data directory.
- Do not persist per-Work state or manifests inside the Library Root. Exact Work Root existence is the automatic skip signal.
- Require the Library Root to be flat. Detect Downloaded Work only by an exact direct child whose name equals the Work ID.
- For a new Work, download into program-directory staging, verify selected file sizes, copy or move into a same-volume finalize directory, then rename the staged Work Root into the Library Root as the final operation.
- For a Manual Task targeting an existing Work Root, use Overlay Download: download selected files to staging, replace each existing file only after its new version is complete, leave unselected files untouched, and do not create a backup copy.
- For a Manual Task creating a new Work Root, expose the Work Root only after every selected file succeeds, regardless of whether the user selected all files or a subset.
- Preserve staging after pause, cancellation, failure, or application exit. Provide an explicit cleanup action for temporary data.
- Manual Task inputs are Work ID, Work URL, and title search. They bypass automatic language restrictions and automatic budgets.
- The manual file picker presents the complete Remote File Tree with extension-level batch selection, folder selection including descendants, individual file selection, selected count, and selected size. It defaults to all files selected.
- Provide a manual “use audio format priority” shortcut that selects the first allowed audio format and excludes associated files of other audio formats.
- Apply size verification before considering a downloaded file complete. Use HTTP Range for resume and use per-file atomic replacement for Overlay Download.
- Use default download settings of one active Work, two files per Work, one connection per file, three exponential-backoff retries, no default speed cap, and configurable timeouts, concurrency, and speed limits.
- Provide a system tray presence with configurable Windows login auto-start, configurable notifications, and explicit Quit behavior.
- Notify on daily summaries, task failures, insufficient space, and authentication expiry. Do not notify for every completed Work.
- Keep the UI in Simplified Chinese and expose Home, Discover, Downloads, Rules, and Settings areas.
- Do not include an audio player, playback queue, lyric synchronization, or media-library browsing in this release.
- Do not mutate any remote ASMR.one state. All account operations are read-only unless the user logs in or out locally.
- Treat the subtitle marker as Chinese subtitles for this product, as confirmed by the user. Surface this assumption in diagnostics if subtitle availability is unexpected.
- Reject or isolate unsafe Remote File Tree entries, including path traversal, invalid Windows names, duplicate case-insensitive paths, and unsupported path depth, without writing them into the Library Root.
- Use a conservative default retention of 30 days for logs, configurable in Settings.

## Testing Decisions

- Tests should assert externally observable behavior at the agreed seams. Avoid asserting private function calls, internal data structures, SQL query shape, or UI widget implementation details.
- The primary behavior seam is the Rust Application API. Acceptance tests drive the same commands and events consumed by Flutter while substituting the environment: fake ASMR.one API, temporary program and library volumes, controllable clock, fake credential vault, and fake notifier.
- The secondary seam is the Flutter App Controller. Widget tests exercise routes, forms, file-selection behavior, progress presentation, and error states through a fake controller.
- API Adapter contract tests use recorded or fixture-based ASMR.one responses for work information, Remote File Tree, popular, recommendations, playlists, saved-search results, authentication, and track direct URLs. The default test suite does not depend on the live ASMR.one service.
- Behavior tests at the Rust seam must cover exact Work Root detection, non-recursive matching, Downloaded Work skipping, Recent Candidate persistence, queue ordering, daily limits, byte counting, and subtitle filtering.
- Behavior tests must cover the fixed Audio Format Priority, exclusion-aware fallback, Variant-Associated File removal, independent asset retention, and skipping Works with no allowed audio.
- Behavior tests must cover staging success and failure, partial-download resume, cancellation, temporary-file cleanup, size mismatch, finalize rename, final Work Root visibility, and same-volume validation failures.
- Behavior tests must cover Overlay Download replacing only selected files, preserving unselected files, and not exposing a new Work Root before all selected files complete.
- Flutter widget tests must cover library and finalize path validation, login states, source and filter editing, manual Work ID/URL/search entry, extension and tree selection, selected count and size, audio-priority shortcut, exclusion overrides, queue controls, and notification/auto-start switches.
- Windows platform integrations for Credential Manager, notifications, tray behavior, and login auto-start use thin adapters and a manual smoke-test checklist in addition to faked behavior tests.
- There is no existing codebase test prior art. This spec establishes the initial test architecture and conventions.

## Out of Scope

- Audio playback or media-library browsing
- Complete ASMR.one site replication
- Remote playlist, recommendation, or progress mutations
- Per-Work manifests or downloader metadata inside the Library Root
- Recursive Work Root discovery
- Integrity scanning or automatic repair of previously existing Work Roots
- Cross-language edition deduplication
- Themes, mobile clients, macOS, Linux, or browser clients
- Docker deployment in the first release
- Single-executable packaging
- Automatic application updates
- Circumventing access controls, DRM, captchas, or site restrictions

## Further Notes

- This specification turns the confirmed product decisions into the first agent-ready build plan. The existing domain glossary and ADRs remain authoritative for terminology and architectural context.
- The ASMR.one Web API is unofficial and may change. Upstream breakage should surface as an adapter error, not corrupt queue or library state.
- A successful automatic skip means only that the exact Work Root exists. File integrity and repair are intentionally not checked.
- Manual Overlay Download intentionally leaves historical unselected files in place.
- The network filesystem must support a finalize directory and rename on the same volume. If it does not, the task must fail before downloading rather than exposing a partial Work Root.
- The product assumes the ASMR.one subtitle marker is suitable as the automatic Chinese-subtitle filter. If upstream behavior changes, the user must be informed rather than silently reinterpreting the filter.
