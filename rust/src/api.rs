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
pub struct WorkSummary {
    pub work_id: String,
    pub title: String,
    pub circle: String,
    pub cover_url: String,
    pub has_subtitle: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RemoteFileEntry {
    pub path: String,
    pub name: String,
    pub depth: i32,
    pub is_directory: bool,
    pub size_bytes: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WorkDetail {
    pub work_id: String,
    pub title: String,
    pub circle: String,
    pub cover_url: String,
    pub has_subtitle: bool,
    pub file_count: i32,
    pub total_size_bytes: i64,
    pub tree: Vec<RemoteFileEntry>,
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

    pub async fn resolve_work(&self, input: String) -> Result<WorkDetail, AppError> {
        self.inner.resolve_work(input).await
    }

    pub async fn search_works(&self, query: String) -> Result<Vec<WorkSummary>, AppError> {
        self.inner.search_works(query).await
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;
    use std::path::Path;
    use std::sync::Mutex;

    use async_trait::async_trait;

    use crate::application::VolumeResolver;
    use crate::catalog::{CatalogClient, CatalogResponse, CatalogTransport};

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

    struct FixtureCatalogTransport {
        responses: HashMap<String, CatalogResponse>,
        requests: Mutex<Vec<String>>,
    }

    impl FixtureCatalogTransport {
        fn new(responses: impl IntoIterator<Item = (&'static str, u16, &'static str)>) -> Self {
            Self {
                responses: responses
                    .into_iter()
                    .map(|(url, status, body)| {
                        (
                            url.to_owned(),
                            CatalogResponse {
                                status,
                                body: body.to_owned(),
                            },
                        )
                    })
                    .collect(),
                requests: Mutex::new(Vec::new()),
            }
        }
    }

    #[async_trait]
    impl CatalogTransport for FixtureCatalogTransport {
        async fn get(&self, url: &str) -> Result<CatalogResponse, String> {
            self.requests
                .lock()
                .expect("request log")
                .push(url.to_owned());
            self.responses
                .get(url)
                .cloned()
                .ok_or_else(|| format!("No fixture registered for {url}"))
        }
    }

    fn api_with_catalog(program_dir: &tempfile::TempDir) -> ApplicationApi {
        let transport = FixtureCatalogTransport::new([
            (
                "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                200,
                include_str!("../tests/fixtures/catalog/search_rj.json"),
            ),
            (
                "https://fixture.asmr.test/api/search/%E8%80%B3%E8%88%90%E3%82%81?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                200,
                include_str!("../tests/fixtures/catalog/search_rj.json"),
            ),
            (
                "https://fixture.asmr.test/api/work/1700554",
                200,
                include_str!("../tests/fixtures/catalog/work_rj.json"),
            ),
            (
                "https://fixture.asmr.test/api/tracks/1700554?v=2",
                200,
                include_str!("../tests/fixtures/catalog/tracks_rj.json"),
            ),
        ]);
        let catalog = Arc::new(CatalogClient::with_transport(
            "https://fixture.asmr.test/",
            Arc::new(transport),
        ));
        ApplicationApi {
            inner: ApplicationCore::initialize_with_catalog(
                program_dir.path().to_string_lossy().into_owned(),
                Arc::new(FakeVolumeResolver),
                catalog,
            )
            .expect("application should initialize"),
        }
    }

    #[tokio::test]
    async fn application_api_resolves_work_and_searches_with_fixture_backed_catalog_networking() {
        let program_dir = tempfile::TempDir::new().expect("program directory");
        let api = api_with_catalog(&program_dir);

        let detail = api
            .resolve_work("RJ01700554".to_owned())
            .await
            .expect("Work ID should resolve through the Application API");
        assert_eq!(detail.work_id, "RJ01700554");
        assert_eq!(detail.file_count, 3);
        assert_eq!(detail.total_size_bytes, 175_237_780);

        let results = api
            .search_works("耳舐め".to_owned())
            .await
            .expect("title search should work through the Application API");
        assert_eq!(results.len(), 1);
        assert_eq!(results[0].work_id, "RJ01700554");
        assert_eq!(results[0].circle, "HONEY NOIR");
        assert_eq!(api.snapshot().settings.library_root, None);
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
