# ASMR Sync

Local library synchronizer for ASMR.one works, designed to feed an existing Kikoeru library without reorganizing it.

## Language

**Work**:
One catalog item on ASMR.one, with its own metadata and remote file tree.
_Avoid_: ASMR, track, album, item

**Work ID**:
The stable source identifier for a Work, currently values such as `RJ01700554`.
_Avoid_: RJ number, content ID, folder name

**Remote File Tree**:
The folders and files that ASMR.one reports for a Work, including original relative paths and file sizes.
_Avoid_: playlist, track list, archive

**Work Root**:
The direct child directory of the Library Root whose name is exactly the Work ID. Its descendants mirror the Remote File Tree, and Kikoeru uses the Work ID in its name for recognition.
_Avoid_: download folder, album folder, target folder

**Library Root**:
The configured media-library directory that contains Work Roots and is scanned by Kikoeru.
_Avoid_: destination, save path, output directory

**Browser Download Task**:
The payload ASMR.one passes to an external downloader when a user starts a browser download; it contains a Work's ID plus relative path, URL, and size for each selected file.
_Avoid_: job, queue item, sync task

**Downloaded Work**:
A Work whose exact Work Root already exists directly under the Library Root. Automatic matching always skips it, but a manual redownload may replace it; file contents are not otherwise verified.
_Avoid_: complete work, valid download, finished work

**Original-Only Work Root**:
A Work Root whose contents mirror only the selected portion of the Remote File Tree. Downloader state and catalog metadata live outside the Library Root.
_Avoid_: clean folder, manifest-backed work, enriched folder

**Download Selection**:
The subset of a Work's Remote File Tree chosen for one download task, ranging from all files to selected file types, folders, or individual files.
_Avoid_: filter, partial download, format list

**Overlay Download**:
A manual download into an existing Work Root where selected files replace matching paths while all unselected existing files remain untouched.
_Avoid_: folder replacement, full overwrite, merge

**Subtitle Filter**:
An automatic-source condition that accepts only Works marked as having subtitles; in this Chinese ASMR.one library, that marker is treated as Chinese subtitles.
_Avoid_: language filter, translation filter

**Automatic Task**:
A download task produced by an Automatic Source rule. It applies the Subtitle Filter, Audio Format Priority, Exclusion Rules, and daily budget without requiring per-Work confirmation.
_Avoid_: auto job, cron download

**Manual Task**:
A download task initiated by the user from a Work ID, Work URL, or search result. It is exempt from language and budget restrictions and may temporarily override Exclusion Rules.
_Avoid_: one-off, manual job

**Audio Format Priority**:
The fixed whole-Work order `mp3 > wav > flac` used when choosing one audio format and excluding the associated files of the formats not chosen.
_Avoid_: per-track fallback, size-based selection

**Exclusion Rule**:
A configured file-extension or relative-folder condition that removes matching files from a Download Selection unless a Manual Task explicitly overrides it.
_Avoid_: skip rule, blacklist

**Variant-Associated File**:
A file whose name is tied to one audio-format variant, such as `track.wav.vtt`; it follows the selection of that variant and is excluded when the variant is not selected.
_Avoid_: generic subtitle, independent asset

**Automatic Source**:
A configured origin for Automatic Tasks: a popular feed, personalized recommendations, a selected ASMR.one playlist/favorite list, or a saved search rule.
_Avoid_: subscription, scraper, feed

**Saved Search Rule**:
A persistent Automatic Source defined by ASMR.one search criteria such as circle, voice actor, tag, or keyword; new results are discovered by newest-first incremental scans.
_Avoid_: filter, query, watch list
