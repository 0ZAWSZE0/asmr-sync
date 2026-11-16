use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use async_trait::async_trait;
use tempfile::TempDir;

use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::catalog::{CatalogClient, CatalogResponse, CatalogTransport};
use crate::credential_vault::CredentialVault;

use super::{AppError, ApplicationApi};

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("catalog tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("catalog tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("catalog tests do not write credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("catalog tests have no credentials to delete")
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

#[tokio::test]
async fn application_api_resolves_work_and_searches_with_fixture_backed_catalog_networking() {
    let program_dir = TempDir::new().expect("program directory");
    let transport = FixtureCatalogTransport::new([
        (
            "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            200,
            include_str!("../../tests/fixtures/catalog/search_rj.json"),
        ),
        (
            "https://fixture.asmr.test/api/search/%E8%80%B3%E8%88%90%E3%82%81?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            200,
            include_str!("../../tests/fixtures/catalog/search_rj.json"),
        ),
        (
            "https://fixture.asmr.test/api/work/1700554",
            200,
            include_str!("../../tests/fixtures/catalog/work_rj.json"),
        ),
        (
            "https://fixture.asmr.test/api/tracks/1700554?v=2",
            200,
            include_str!("../../tests/fixtures/catalog/tracks_rj.json"),
        ),
    ]);
    let catalog = Arc::new(CatalogClient::with_transport(
        "https://fixture.asmr.test/",
        Arc::new(transport),
    ));
    let api = ApplicationApi::initialize_with_dependencies_and_catalog(
        program_dir.path().to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
        catalog,
    )
    .expect("application should initialize");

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
