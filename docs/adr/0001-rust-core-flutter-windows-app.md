# Use a Rust core inside a Flutter Windows app

- **Status**: accepted

The product initially targeted a browser UI, but the user chose a Flutter Windows desktop application. Flutter will own the desktop UI while Rust, linked through `flutter_rust_bridge`, owns ASMR.one access, SQLite state, scheduling, staging, and downloads. This keeps the app in one process and avoids a local HTTP sidecar with its own port and lifecycle, at the cost of distributing a Windows application directory rather than a browser app or a single executable.
