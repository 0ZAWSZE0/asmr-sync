# ASMR Sync

Portable Windows desktop synchronizer for ASMR.one works, designed to write flat
`RJxxxx` Work Roots into an existing Kikoeru media library.

The current desktop foundation includes portable storage, account handling, manual
and automatic Work discovery, scheduling, downloads, Windows tray integration,
login auto-start, portable notifications, and SQLite diagnostics. Ticket 14
details are covered by the Windows smoke checklist in
[`docs/windows-smoke-checklist.md`](docs/windows-smoke-checklist.md).

The earlier accumulated feature set includes:

- launchable Flutter Windows shell
- typed Rust `ApplicationApi` over `flutter_rust_bridge` 2.13.0
- app-local `data/` and `temp/` initialization
- fail-fast startup when application storage is unavailable
- SQLite settings stored outside the Library Root
- Library Root and finalize-directory validation in Simplified Chinese UI
- ASMR.one login through `POST /api/auth/me`
- startup session validation through `GET /api/auth/me` with the stored JWT
- authenticated, logged-out, and login-expired account states
- Windows Credential Manager storage for the JWT, with an injectable fake for tests
- logout that removes the stored JWT
- manual Work lookup by RJ/VJ/BJ Work ID, ASMR.one Work URL, or title search
- Work metadata, subtitle state, file count, total size, and complete Remote File
  Tree preview in Simplified Chinese
- manual Download Selection from the complete Remote File Tree, defaulting to all files
- extension-level batch selection, folder cascade, individual file selection, and
  immediate selected file-count/byte previews
- fixed Audio Format Priority (`mp3 > wav > flac`) with Variant-Associated File
  cleanup and retention of independent non-audio assets
- selected-subset manual downloads that expose a new Work Root only after every
  selected file succeeds, without applying automatic subtitle/language filters
- application-local staging with content-length and expected-size verification
- same-volume finalize staging and atomic Work Root rename into the Library Root
- typed download task states plus streamed overall/file progress, current file,
  byte counts, pause/resume/restart/cancel controls, explicit staging cleanup,
  retry-attempt visibility, and recoverable failures in the discovery UI
- HTTP Range resume from retained partial files while preserving completed files
- three-attempt exponential-backoff retry behavior with permanent-failure stops
- configurable Work concurrency, per-Work file parallelism, timeout, speed limit,
  and retry count with conservative product defaults
- SQLite-persisted download task metadata and settings, including recovery after
  application restart
- pre-start free-space checks for application staging and the finalize volume

Passwords are only sent in the login request and are never written to SQLite,
settings, logs, or the Credential Manager. Diagnostic logs are redacted and stored
separately under `data/logs/`; notification dedupe state lives in the main SQLite
database. New downloads never write manifests or downloader state inside a Work
Root; task metadata lives in `data/` and resumable bytes live in `temp/`.

## Runtime layout

```text
asmr_sync.exe
asmr_sync_core.dll
cnativeapi.dll
flutter_local_notifications_windows.dll
data/
  flutter_assets/   # Flutter runtime bundle shipped with the app
  asmr_sync.sqlite3
  logs/
    app_logs.sqlite3
assets source: assets/tray_icon.png + assets/app_icon.ico
temp/
```

The Rust DLL is built by the Windows runner CMake project and copied beside the
executable. Application data never falls back to AppData or the Library Root.
Keep the `data/` directory with the executable because it also contains Flutter's
runtime assets.

## Prerequisites

- Flutter with Windows desktop support (`flutter doctor` must pass for Windows)
- Rust MSVC toolchain and Cargo
- Visual Studio 2022 Desktop development with C++
- `flutter_rust_bridge_codegen` 2.13.0
- `cargo-expand` for bridge generation
- Windows Developer Mode (or an elevated terminal) for Flutter plugin symlinks

## Commands

From PowerShell with Flutter and Cargo on `PATH`:

```powershell
flutter pub get
flutter_rust_bridge_codegen generate
cargo test --manifest-path rust/Cargo.toml --locked
flutter test
flutter analyze
flutter build windows --debug
```

The generated DLL and executable are placed under:

```text
build/windows/x64/runner/Debug/
```

From this WSL workspace, invoke the Windows tools explicitly:

```bash
cmd.exe /d /c "D:\tools\flutter\bin\flutter.bat pub get"
cmd.exe /d /c "set PATH=D:\tools\flutter\bin;C:\Users\ZAWSZE\.cargo\bin;%PATH% && D:\tools\cargo-frb\bin\flutter_rust_bridge_codegen.exe generate"
cmd.exe /d /c "C:\Users\ZAWSZE\.cargo\bin\cargo.exe test --manifest-path rust\Cargo.toml --locked"
cmd.exe /d /c "D:\tools\flutter\bin\flutter.bat test"
cmd.exe /d /c "D:\tools\flutter\bin\flutter.bat analyze"
cmd.exe /d /c "D:\tools\flutter\bin\flutter.bat build windows --debug"
```

Alternatively, run `tool/verify.ps1` from a Windows shell with explicit tool
paths:

```powershell
.\tool\verify.ps1 `
  -Flutter 'D:\tools\flutter\bin\flutter.bat' `
  -Cargo 'C:\Users\ZAWSZE\.cargo\bin\cargo.exe' `
  -BuildWindows
```

Regenerate Dart/Rust bindings after changing the public API in `rust/src/api.rs`:

```powershell
.\tool\generate-bridge.ps1 `
  -Codegen 'D:\tools\cargo-frb\bin\flutter_rust_bridge_codegen.exe' `
  -Flutter 'D:\tools\flutter\bin\flutter.bat'
```

## Validation rules

Saving settings rejects:

- an empty or non-directory configured path
- a path that cannot be created or written
- a Library Root containing the app data directory
- a finalize directory inside the Library Root
- Library Root and finalize paths on different Windows volumes

Validation write probes are removed immediately, so saving settings leaves the
Library Root free of application files.

Every first-download starts by revalidating saved directories, the same-volume
requirement, and the absence of the exact Work ID directory. Remote file paths
are normalized and rejected when they are absolute, traverse outside the Work
Root, use Windows-forbidden or reserved names, duplicate another path
case-insensitively, or conflict as both a file and a directory.

Downloads write temporary per-file names under the application `temp/`
directory. A completed Work is copied into a unique staging directory on the
Library Root volume, then atomically renamed to `LibraryRoot/<WorkID>`. Any
failure, pause, or cancellation leaves the recoverable application staging
directory in place and does not expose the final Work Root. Cancelled or failed
staging can be removed explicitly from the download panel.

Download resources default to one simultaneous Work, two parallel files per
Work, one HTTP connection per file, 300-second requests, unlimited bandwidth,
and three retries. Settings are stored in SQLite. Before a task starts, the app
checks free space on both the application temp volume and the finalize volume.

## Tests

- Rust behavior tests exercise `ApplicationApi` initialization, settings
  restart persistence, startup refusal, clean Library Root behavior, same-volume
  rejection, and invalid configured paths.
- ASMR.one account tests use local HTTP fixtures rather than the live service.
  They cover login request shape, absence of an Authorization header on login,
  JWT persistence through a fake Credential Vault, password non-persistence,
  invalid credentials, startup session restoration, login expiry, and logout.
- Catalog contract tests cover real ASMR.one response shapes, RJ/VJ/BJ lookup,
  title search, recursive Remote File Tree flattening, and failure states.
- Download API tests use a local HTTP server and temporary program, staging,
  finalize, and library directories. They cover complete commit, no partial Work
  Root, expected-size failures, unsafe and case-colliding paths, existing Work
  Roots, invalid settings, cancellation, and only-file Work Root contents.
- Flutter controller and widget tests exercise the whole-Work action, streamed
  task progress, current file and byte counts, cancellation, actionable
  failures, and recoverable staging paths through `AppController`.
