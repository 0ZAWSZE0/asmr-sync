# ASMR Sync

Portable Windows desktop synchronizer for ASMR.one works, designed to write flat
`RJxxxx` Work Roots into an existing Kikoeru media library.

This branch implements tickets 01, 02, and 03:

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

Passwords are only sent in the login request and are never written to SQLite,
settings, logs, or the Credential Manager. Download selection, queueing, and
downloading remain outside this branch.

## Runtime layout

```text
asmr_sync.exe
asmr_sync_core.dll
data/
  flutter_assets/   # Flutter runtime bundle shipped with the app
  asmr_sync.sqlite3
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
- Flutter widget tests exercise settings, account states, discovery input and
  results, empty and error states, and Remote File Tree presentation through
  `AppController`.
