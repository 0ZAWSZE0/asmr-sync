use std::sync::Arc;

use flutter_rust_bridge::frb;

use crate::application::{ApplicationCore, PlatformVolumeResolver};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AppError {
    pub code: String,
    pub message: String,
}

impl AppError {
    pub(crate) fn new(code: &str, message: impl Into<String>) -> Self {
        Self {
            code: code.to_owned(),
            message: message.into(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SettingsView {
    pub library_root: Option<String>,
    pub finalize_directory: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AppSnapshot {
    pub data_directory: String,
    pub temp_directory: String,
    pub database_path: String,
    pub settings: SettingsView,
}

#[frb(opaque)]
pub struct ApplicationApi {
    inner: ApplicationCore,
}

impl ApplicationApi {
    pub fn initialize(program_directory: String) -> Result<Self, AppError> {
        Ok(Self {
            inner: ApplicationCore::initialize(
                program_directory,
                Arc::new(PlatformVolumeResolver),
            )?,
        })
    }

    pub fn snapshot(&self) -> AppSnapshot {
        self.inner.snapshot()
    }

    pub fn save_settings(
        &self,
        library_root: String,
        finalize_directory: String,
    ) -> Result<AppSnapshot, AppError> {
        self.inner.save_settings(library_root, finalize_directory)
    }
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use crate::application::VolumeResolver;

    use super::*;

    struct FakeVolumeResolver;

    impl VolumeResolver for FakeVolumeResolver {
        fn volume_key(&self, path: &Path) -> Result<String, AppError> {
            let value = path.to_string_lossy();
            if value.contains("library") {
                Ok("volume-a".to_owned())
            } else if value.contains("finalize") {
                Ok("volume-b".to_owned())
            } else {
                Ok("application-volume".to_owned())
            }
        }
    }

    #[test]
    fn saving_settings_rejects_paths_on_different_volumes() {
        let program_dir = tempfile::TempDir::new().expect("program directory");
        let library_root = program_dir.path().join("library");
        let finalize_directory = program_dir.path().join("finalize");
        let api = ApplicationApi {
            inner: ApplicationCore::initialize(
                program_dir.path().to_string_lossy().into_owned(),
                Arc::new(FakeVolumeResolver),
            )
            .expect("application should initialize"),
        };

        let error = api
            .save_settings(
                library_root.to_string_lossy().into_owned(),
                finalize_directory.to_string_lossy().into_owned(),
            )
            .expect_err("different volumes must be rejected");

        assert_eq!(error.code, "different_volumes");
    }
}
