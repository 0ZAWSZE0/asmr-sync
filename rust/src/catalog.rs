use std::sync::Arc;

use async_trait::async_trait;
use reqwest::Url;
use serde::Deserialize;
use serde::de::DeserializeOwned;

use crate::api::{AppError, RemoteFileEntry, WorkDetail, WorkSummary};

const DEFAULT_CATALOG_BASE_URL: &str = "https://api.asmr.one/";

#[async_trait]
pub(crate) trait CatalogService: Send + Sync {
    async fn resolve_work(&self, input: &str) -> Result<WorkDetail, AppError>;
    async fn search_works(&self, query: &str) -> Result<Vec<WorkSummary>, AppError>;

    async fn search_works_page(
        &self,
        query: &str,
        _page: i32,
    ) -> Result<Vec<WorkSummary>, AppError> {
        self.search_works(query).await
    }

    async fn browse_all_works(
        &self,
        _page: i32,
        _subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        Err(AppError::new(
            "catalog_unavailable",
            "The catalog does not support browsing all works.",
        ))
    }

    async fn candidate_remote_tree(
        &self,
        _internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        Err(AppError::new(
            "candidate_remote_tree_unavailable",
            "The catalog adapter does not provide candidate Remote File Trees.",
        ))
    }
}

pub(crate) struct CatalogClient {
    base_url: Url,
    transport: Arc<dyn CatalogTransport>,
}

impl CatalogClient {
    pub(crate) fn new() -> Result<Self, AppError> {
        let base_url = Url::parse(DEFAULT_CATALOG_BASE_URL).map_err(|error| {
            AppError::new(
                "catalog_unavailable",
                format!("Cannot configure the ASMR.one catalog endpoint: {error}"),
            )
        })?;
        let transport = ReqwestCatalogTransport::new()?;
        Ok(Self {
            base_url,
            transport: Arc::new(transport),
        })
    }

    #[cfg(test)]
    pub(crate) fn with_base_url(base_url: &str) -> Result<Self, AppError> {
        let base_url = Url::parse(base_url).map_err(|error| {
            AppError::new(
                "catalog_unavailable",
                format!("Cannot configure the fixture catalog endpoint: {error}"),
            )
        })?;
        let transport = ReqwestCatalogTransport::new()?;
        Ok(Self {
            base_url,
            transport: Arc::new(transport),
        })
    }

    #[cfg(test)]
    pub(crate) fn with_transport(base_url: &str, transport: Arc<dyn CatalogTransport>) -> Self {
        Self {
            base_url: Url::parse(base_url).expect("test catalog URL"),
            transport,
        }
    }
}

#[async_trait]
impl CatalogService for CatalogClient {
    async fn resolve_work(&self, input: &str) -> Result<WorkDetail, AppError> {
        let reference = WorkReference::parse(input)?;
        let search_url = self.search_url(&reference.canonical_id, 1)?;
        let search: ApiSearchResponse = self.get_json(search_url).await?;
        let summary = search
            .works
            .into_iter()
            .find(|work| work.source_id.eq_ignore_ascii_case(&reference.canonical_id))
            .ok_or_else(|| {
                AppError::new(
                    "work_not_found",
                    format!("ASMR.one does not contain {}.", reference.canonical_id),
                )
            })?;

        let work_url = self.endpoint_url(&format!("api/work/{}", summary.id))?;
        let work: ApiWork = self.get_json(work_url).await?;
        if !work.source_id.eq_ignore_ascii_case(&reference.canonical_id) {
            return Err(AppError::new(
                "catalog_malformed",
                "ASMR.one returned metadata for a different Work.",
            ));
        }

        let tracks_url = self.endpoint_url(&format!("api/tracks/{}?v=2", summary.id))?;
        let tracks: Vec<ApiTrack> = self.get_json(tracks_url).await?;
        let mut tree = Vec::new();
        let mut file_count = 0_i64;
        let mut total_size = 0_i64;
        collect_tracks(&tracks, "", 0, &mut tree, &mut file_count, &mut total_size)?;
        if tree.is_empty() {
            return Err(AppError::new(
                "empty_remote_tree",
                "ASMR.one returned an empty Remote File Tree.",
            ));
        }

        let circle = work.circle_name()?;
        Ok(WorkDetail {
            work_id: work.source_id.to_ascii_uppercase(),
            title: work.title,
            circle,
            cover_url: work.main_cover_url,
            has_subtitle: work.has_subtitle,
            file_count: i32::try_from(file_count).map_err(|_| {
                AppError::new("catalog_malformed", "The Remote File Tree is too large.")
            })?,
            total_size_bytes: total_size,
            tree,
        })
    }

    async fn search_works(&self, query: &str) -> Result<Vec<WorkSummary>, AppError> {
        self.search_works_page(query, 1).await
    }

    async fn search_works_page(
        &self,
        query: &str,
        page: i32,
    ) -> Result<Vec<WorkSummary>, AppError> {
        let query = query.trim();
        if query.is_empty() {
            return Err(AppError::new(
                "invalid_search_query",
                "Enter a Work ID, ASMR.one Work URL, or title.",
            ));
        }
        let search_url = self.search_url(query, page.max(1))?;
        let search: ApiSearchResponse = self.get_json(search_url).await?;
        search
            .works
            .into_iter()
            .map(WorkSummary::try_from)
            .collect()
    }

    async fn browse_all_works(
        &self,
        page: i32,
        subtitle_only: bool,
    ) -> Result<Vec<WorkSummary>, AppError> {
        let works_url = self.works_url(page, subtitle_only)?;
        let works: ApiSearchResponse = self.get_json(works_url).await?;
        works.works.into_iter().map(WorkSummary::try_from).collect()
    }

    async fn candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        self.load_candidate_remote_tree(internal_work_id).await
    }
}

impl CatalogClient {
    async fn load_candidate_remote_tree(
        &self,
        internal_work_id: i64,
    ) -> Result<Vec<RemoteFileEntry>, AppError> {
        let tracks_url = self.endpoint_url(&format!("api/tracks/{internal_work_id}?v=2"))?;
        let tracks: Vec<ApiTrack> = self.get_json(tracks_url).await?;
        let mut tree = Vec::new();
        let mut file_count = 0_i64;
        let mut total_size = 0_i64;
        collect_tracks(&tracks, "", 0, &mut tree, &mut file_count, &mut total_size)?;
        if tree.is_empty() {
            return Err(AppError::new(
                "empty_remote_tree",
                "ASMR.one returned an empty Remote File Tree.",
            ));
        }
        Ok(tree)
    }

    fn endpoint_url(&self, path: &str) -> Result<Url, AppError> {
        self.base_url.join(path).map_err(|error| {
            AppError::new(
                "catalog_unavailable",
                format!("Cannot build an ASMR.one request URL: {error}"),
            )
        })
    }

    fn works_url(&self, page: i32, subtitle_only: bool) -> Result<Url, AppError> {
        let mut url = self.endpoint_url("api/works")?;
        url.query_pairs_mut()
            .append_pair("order", "release")
            .append_pair("sort", "desc")
            .append_pair("page", &page.max(1).to_string())
            .append_pair("pageSize", "20")
            .append_pair("subtitle", if subtitle_only { "1" } else { "0" });
        Ok(url)
    }

    fn search_url(&self, query: &str, page: i32) -> Result<Url, AppError> {
        let mut url = self.endpoint_url("api/search/")?;
        url.path_segments_mut()
            .map_err(|_| {
                AppError::new(
                    "catalog_unavailable",
                    "Cannot build the ASMR.one search URL.",
                )
            })?
            .pop_if_empty()
            .push(query);
        url.query_pairs_mut()
            .append_pair("order", "release")
            .append_pair("sort", "desc")
            .append_pair("page", &page.max(1).to_string())
            .append_pair("pageSize", "20")
            .append_pair("subtitle", "0")
            .append_pair("includeTranslationWorks", "true");
        Ok(url)
    }

    async fn get_json<T>(&self, url: Url) -> Result<T, AppError>
    where
        T: DeserializeOwned,
    {
        let response = self.transport.get(url.as_str()).await.map_err(|error| {
            AppError::new(
                "catalog_unavailable",
                format!("Cannot reach ASMR.one: {error}"),
            )
        })?;
        if !(200..=299).contains(&response.status) {
            return Err(match response.status {
                404 => AppError::new("work_not_found", "ASMR.one could not find this Work."),
                400 => AppError::new(
                    "catalog_malformed",
                    "ASMR.one rejected the catalog request as invalid.",
                ),
                _ => AppError::new(
                    "catalog_unavailable",
                    format!("ASMR.one is unavailable (HTTP {}).", response.status),
                ),
            });
        }
        if response.body.trim().is_empty() {
            return Err(AppError::new(
                "catalog_malformed",
                "ASMR.one returned an empty response.",
            ));
        }
        serde_json::from_str(&response.body).map_err(|error| {
            AppError::new(
                "catalog_malformed",
                format!("ASMR.one returned malformed catalog data: {error}"),
            )
        })
    }
}

struct WorkReference {
    canonical_id: String,
}

impl WorkReference {
    fn parse(input: &str) -> Result<Self, AppError> {
        let input = input.trim();
        if input.is_empty() {
            return Err(invalid_work_input());
        }

        let candidate = if input.starts_with("http://") || input.starts_with("https://") {
            let url = Url::parse(input).map_err(|_| invalid_work_input())?;
            if !matches!(url.host_str(), Some("asmr.one") | Some("www.asmr.one")) {
                return Err(invalid_work_input());
            }
            let segments: Vec<String> = url
                .path_segments()
                .ok_or_else(invalid_work_input)?
                .map(str::to_owned)
                .collect();
            let works_index = segments
                .iter()
                .position(|segment| segment.eq_ignore_ascii_case("works"))
                .ok_or_else(invalid_work_input)?;
            segments
                .get(works_index + 1)
                .cloned()
                .ok_or_else(invalid_work_input)?
        } else {
            input.to_owned()
        };

        parse_work_id(&candidate)
            .map(|canonical_id| Self { canonical_id })
            .ok_or_else(invalid_work_input)
    }
}

fn parse_work_id(input: &str) -> Option<String> {
    let prefix = input.get(..2)?.to_ascii_uppercase();
    let digits = input.get(2..)?;
    if !matches!(prefix.as_str(), "RJ" | "VJ" | "BJ")
        || digits.is_empty()
        || !digits.bytes().all(|byte| byte.is_ascii_digit())
    {
        return None;
    }
    Some(format!("{prefix}{digits}"))
}

fn invalid_work_input() -> AppError {
    AppError::new(
        "invalid_work_input",
        "Enter an RJ/VJ/BJ Work ID or an ASMR.one Work URL.",
    )
}

#[derive(Debug, Deserialize)]
struct ApiSearchResponse {
    works: Vec<ApiSearchWork>,
}

#[derive(Debug, Deserialize)]
struct ApiSearchWork {
    id: u64,
    title: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    has_subtitle: bool,
    source_id: String,
    #[serde(default)]
    circle: Option<ApiCircle>,
    #[serde(default, rename = "mainCoverUrl")]
    main_cover_url: String,
}

#[derive(Debug, Deserialize)]
struct ApiWork {
    title: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    has_subtitle: bool,
    source_id: String,
    #[serde(default)]
    circle: Option<ApiCircle>,
    #[serde(default, rename = "mainCoverUrl")]
    main_cover_url: String,
}

impl ApiWork {
    fn circle_name(&self) -> Result<String, AppError> {
        circle_name(
            self.circle.as_ref().map(|circle| circle.name.as_str()),
            &self.name,
        )
    }
}

#[derive(Debug, Deserialize)]
struct ApiCircle {
    name: String,
}

impl TryFrom<ApiSearchWork> for WorkSummary {
    type Error = AppError;

    fn try_from(work: ApiSearchWork) -> Result<Self, Self::Error> {
        if work.title.trim().is_empty() || work.source_id.trim().is_empty() {
            return Err(AppError::new(
                "catalog_malformed",
                "ASMR.one returned a search result without a title or Work ID.",
            ));
        }
        let circle = circle_name(
            work.circle.as_ref().map(|circle| circle.name.as_str()),
            &work.name,
        )?;
        Ok(Self {
            work_id: work.source_id.to_ascii_uppercase(),
            title: work.title,
            circle,
            cover_url: work.main_cover_url,
            has_subtitle: work.has_subtitle,
        })
    }
}

fn circle_name(circle: Option<&str>, fallback: &str) -> Result<String, AppError> {
    let name = circle
        .filter(|name| !name.trim().is_empty())
        .unwrap_or(fallback)
        .trim();
    if name.is_empty() {
        return Err(AppError::new(
            "catalog_malformed",
            "ASMR.one returned Work metadata without a circle name.",
        ));
    }
    Ok(name.to_owned())
}

#[derive(Debug, Deserialize)]
struct ApiTrack {
    #[serde(rename = "type")]
    kind: String,
    title: String,
    #[serde(default)]
    children: Vec<ApiTrack>,
    size: Option<u64>,
    #[serde(default, rename = "mediaDownloadUrl")]
    media_download_url: Option<String>,
}

fn collect_tracks(
    tracks: &[ApiTrack],
    parent_path: &str,
    depth: i32,
    output: &mut Vec<RemoteFileEntry>,
    file_count: &mut i64,
    total_size: &mut i64,
) -> Result<(), AppError> {
    for track in tracks {
        if track.title.trim().is_empty() {
            return Err(AppError::new(
                "catalog_malformed",
                "ASMR.one returned a Remote File Tree entry without a name.",
            ));
        }
        let path = if parent_path.is_empty() {
            track.title.clone()
        } else {
            format!("{parent_path}/{}", track.title)
        };
        let is_directory = track.kind == "folder";
        let size = if is_directory {
            0
        } else {
            let size = track.size.ok_or_else(|| {
                AppError::new(
                    "catalog_malformed",
                    format!("ASMR.one returned no size for {path}."),
                )
            })?;
            i64::try_from(size).map_err(|_| {
                AppError::new(
                    "catalog_malformed",
                    format!("ASMR.one returned an invalid size for {path}."),
                )
            })?
        };
        output.push(RemoteFileEntry {
            path: path.clone(),
            name: track.title.clone(),
            depth,
            is_directory,
            size_bytes: size,
            download_url: if is_directory {
                None
            } else {
                track.media_download_url.clone()
            },
        });
        if is_directory {
            collect_tracks(
                &track.children,
                &path,
                depth + 1,
                output,
                file_count,
                total_size,
            )?;
        } else {
            *file_count += 1;
            *total_size = total_size.checked_add(size).ok_or_else(|| {
                AppError::new(
                    "catalog_malformed",
                    "The Remote File Tree size exceeds the supported range.",
                )
            })?;
        }
    }
    Ok(())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct CatalogResponse {
    pub(crate) status: u16,
    pub(crate) body: String,
}

#[async_trait]
pub(crate) trait CatalogTransport: Send + Sync {
    async fn get(&self, url: &str) -> Result<CatalogResponse, String>;
}

struct ReqwestCatalogTransport {
    client: reqwest::Client,
}

impl ReqwestCatalogTransport {
    fn new() -> Result<Self, AppError> {
        let client = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(25))
            .user_agent("ASMR-Sync/0.1")
            .build()
            .map_err(|error| {
                AppError::new(
                    "catalog_unavailable",
                    format!("Cannot initialize ASMR.one networking: {error}"),
                )
            })?;
        Ok(Self { client })
    }
}

#[async_trait]
impl CatalogTransport for ReqwestCatalogTransport {
    async fn get(&self, url: &str) -> Result<CatalogResponse, String> {
        let response = self
            .client
            .get(url)
            .header(reqwest::header::REFERER, "https://www.asmr.one/")
            .send()
            .await
            .map_err(|error| error.to_string())?;
        let status = response.status().as_u16();
        let body = response.text().await.map_err(|error| error.to_string())?;
        Ok(CatalogResponse { status, body })
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;
    use std::sync::Mutex;

    use super::*;

    struct FixtureTransport {
        responses: HashMap<String, CatalogResponse>,
        requests: Mutex<Vec<String>>,
    }

    impl FixtureTransport {
        fn new(responses: impl IntoIterator<Item = (&'static str, &'static str)>) -> Self {
            Self {
                responses: responses
                    .into_iter()
                    .map(|(path, body)| {
                        (
                            path.to_owned(),
                            CatalogResponse {
                                status: 200,
                                body: body.to_owned(),
                            },
                        )
                    })
                    .collect(),
                requests: Mutex::new(Vec::new()),
            }
        }

        fn requests(&self) -> Vec<String> {
            self.requests.lock().expect("request log").clone()
        }

        fn with_status(
            responses: impl IntoIterator<Item = (&'static str, u16, &'static str)>,
        ) -> Self {
            Self {
                responses: responses
                    .into_iter()
                    .map(|(path, status, body)| {
                        (
                            path.to_owned(),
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
    impl CatalogTransport for FixtureTransport {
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

    fn client_with_responses(
        responses: impl IntoIterator<Item = (&'static str, &'static str)>,
    ) -> (CatalogClient, Arc<FixtureTransport>) {
        let transport = Arc::new(FixtureTransport::new(responses));
        let client = CatalogClient::with_transport("https://fixture.asmr.test/", transport.clone());
        (client, transport)
    }

    #[tokio::test]
    async fn resolving_an_rj_work_id_returns_metadata_and_the_complete_remote_file_tree() {
        let (client, _) = client_with_responses([
            (
                "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                include_str!("../tests/fixtures/catalog/search_rj.json"),
            ),
            (
                "https://fixture.asmr.test/api/work/1700554",
                include_str!("../tests/fixtures/catalog/work_rj.json"),
            ),
            (
                "https://fixture.asmr.test/api/tracks/1700554?v=2",
                include_str!("../tests/fixtures/catalog/tracks_rj.json"),
            ),
        ]);

        let detail = client
            .resolve_work("RJ01700554")
            .await
            .expect("RJ Work ID should resolve");

        assert_eq!(detail.work_id, "RJ01700554");
        assert_eq!(
            detail.title,
            "【KU100完全録り下ろし】こだわりが強すぎる耳舐め"
        );
        assert_eq!(detail.circle, "HONEY NOIR");
        assert!(detail.has_subtitle);
        assert_eq!(detail.file_count, 3);
        assert_eq!(detail.total_size_bytes, 175_237_780);
        assert_eq!(
            detail.tree,
            vec![
                RemoteFileEntry {
                    path: "01_本編".to_owned(),
                    name: "01_本編".to_owned(),
                    depth: 0,
                    is_directory: true,
                    size_bytes: 0,
                    download_url: None,
                },
                RemoteFileEntry {
                    path: "01_本編/01_体温まで感じる耳はむ_右.wav".to_owned(),
                    name: "01_体温まで感じる耳はむ_右.wav".to_owned(),
                    depth: 1,
                    is_directory: false,
                    size_bytes: 174_990_996,
                    download_url: Some("https://raw.example.invalid/01.wav".to_owned()),
                },
                RemoteFileEntry {
                    path: "02_購入特典".to_owned(),
                    name: "02_購入特典".to_owned(),
                    depth: 0,
                    is_directory: true,
                    size_bytes: 0,
                    download_url: None,
                },
                RemoteFileEntry {
                    path: "02_購入特典/ジャケット.jpg".to_owned(),
                    name: "ジャケット.jpg".to_owned(),
                    depth: 1,
                    is_directory: false,
                    size_bytes: 245_760,
                    download_url: Some("https://raw.example.invalid/jacket.jpg".to_owned()),
                },
                RemoteFileEntry {
                    path: "02_購入特典/台本".to_owned(),
                    name: "台本".to_owned(),
                    depth: 1,
                    is_directory: true,
                    size_bytes: 0,
                    download_url: None,
                },
                RemoteFileEntry {
                    path: "02_購入特典/台本/台本.txt".to_owned(),
                    name: "台本.txt".to_owned(),
                    depth: 2,
                    is_directory: false,
                    size_bytes: 1024,
                    download_url: Some("https://raw.example.invalid/script.txt".to_owned()),
                },
            ]
        );
    }

    #[tokio::test]
    async fn resolving_vj_and_bj_url_or_id_forms_uses_the_internal_work_id() {
        for (
            input,
            search_path,
            work_path,
            track_path,
            search_fixture,
            work_fixture,
            expected_id,
        ) in [
            (
                "https://asmr.one/works/VJ01002074?from=search",
                "https://fixture.asmr.test/api/search/VJ01002074?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                "https://fixture.asmr.test/api/work/100000039",
                "https://fixture.asmr.test/api/tracks/100000039?v=2",
                include_str!("../tests/fixtures/catalog/search_vj.json"),
                include_str!("../tests/fixtures/catalog/work_vj.json"),
                "VJ01002074",
            ),
            (
                "https://www.asmr.one/works/BJ01002074/",
                "https://fixture.asmr.test/api/search/BJ01002074?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                "https://fixture.asmr.test/api/work/200000001",
                "https://fixture.asmr.test/api/tracks/200000001?v=2",
                include_str!("../tests/fixtures/catalog/search_bj.json"),
                include_str!("../tests/fixtures/catalog/work_bj.json"),
                "BJ01002074",
            ),
            (
                "vj01002074",
                "https://fixture.asmr.test/api/search/VJ01002074?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                "https://fixture.asmr.test/api/work/100000039",
                "https://fixture.asmr.test/api/tracks/100000039?v=2",
                include_str!("../tests/fixtures/catalog/search_vj.json"),
                include_str!("../tests/fixtures/catalog/work_vj.json"),
                "VJ01002074",
            ),
            (
                "BJ01002074",
                "https://fixture.asmr.test/api/search/BJ01002074?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                "https://fixture.asmr.test/api/work/200000001",
                "https://fixture.asmr.test/api/tracks/200000001?v=2",
                include_str!("../tests/fixtures/catalog/search_bj.json"),
                include_str!("../tests/fixtures/catalog/work_bj.json"),
                "BJ01002074",
            ),
        ] {
            let (client, _) = client_with_responses([
                (search_path, search_fixture),
                (work_path, work_fixture),
                (
                    track_path,
                    include_str!("../tests/fixtures/catalog/tracks_rj.json"),
                ),
            ]);

            let detail = client
                .resolve_work(input)
                .await
                .expect("Work should resolve");

            assert_eq!(detail.work_id, expected_id);
            assert_eq!(detail.file_count, 3);
        }
    }

    #[tokio::test]
    async fn title_search_returns_stable_summary_fields_and_an_empty_result_is_not_an_error() {
        let (client, transport) = client_with_responses([(
            "https://fixture.asmr.test/api/search/%E8%80%B3%E8%88%90%E3%82%81?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            include_str!("../tests/fixtures/catalog/search_rj.json"),
        )]);

        let results = client
            .search_works("耳舐め")
            .await
            .expect("search should work");

        assert_eq!(
            results,
            vec![WorkSummary {
                work_id: "RJ01700554".to_owned(),
                title: "【KU100完全録り下ろし】こだわりが強すぎる耳舐め".to_owned(),
                circle: "HONEY NOIR".to_owned(),
                cover_url: "https://api.asmr.one/api/cover/1700554.jpg?type=main".to_owned(),
                has_subtitle: true,
            }]
        );
        assert_eq!(transport.requests().len(), 1);

        let (empty_client, _) = client_with_responses([(
            "https://fixture.asmr.test/api/search/no-results?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            r#"{"works":[],"pagination":{"currentPage":1,"pageSize":20,"totalCount":0}}"#,
        )]);
        assert!(
            empty_client
                .search_works("no-results")
                .await
                .expect("an empty search is a valid result")
                .is_empty()
        );
    }

    #[tokio::test]
    async fn browse_all_works_requests_the_selected_page_and_subtitle_filter() {
        let url = "https://fixture.asmr.test/api/works?order=release&sort=desc&page=2&pageSize=20&subtitle=1";
        let (client, transport) = client_with_responses([(
            url,
            include_str!("../tests/fixtures/catalog/search_rj.json"),
        )]);

        let results = client
            .browse_all_works(2, true)
            .await
            .expect("all works should load");

        assert_eq!(results.len(), 1);
        assert_eq!(results[0].work_id, "RJ01700554");
        assert_eq!(transport.requests(), vec![url.to_owned()]);
    }

    #[test]
    fn malformed_work_input_is_rejected_without_a_network_request() {
        let transport = Arc::new(FixtureTransport::new([]));
        let client = CatalogClient::with_transport("https://fixture.asmr.test/", transport.clone());

        let error = tokio::runtime::Runtime::new()
            .expect("runtime")
            .block_on(client.resolve_work("RJ-not-a-number"))
            .expect_err("malformed Work input must fail");

        assert_eq!(error.code, "invalid_work_input");
        assert!(transport.requests().is_empty());
    }

    #[tokio::test]
    async fn not_found_malformed_unavailable_and_empty_tree_failures_are_distinct() {
        let (not_found, _) = client_with_responses([(
            "https://fixture.asmr.test/api/search/RJ00000001?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            r#"{"works":[],"pagination":{"currentPage":1,"pageSize":20,"totalCount":0}}"#,
        )]);
        assert_eq!(
            not_found
                .resolve_work("RJ00000001")
                .await
                .expect_err("missing Work")
                .code,
            "work_not_found"
        );

        let (malformed, _) = client_with_responses([(
            "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            r#"{"works":"#,
        )]);
        assert_eq!(
            malformed
                .resolve_work("RJ01700554")
                .await
                .expect_err("malformed JSON")
                .code,
            "catalog_malformed"
        );

        let (empty_response, _) = client_with_responses([(
            "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            "",
        )]);
        assert_eq!(
            empty_response
                .resolve_work("RJ01700554")
                .await
                .expect_err("empty response body")
                .code,
            "catalog_malformed"
        );

        let transport = Arc::new(FixtureTransport::with_status([(
            "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
            503,
            r#"{"error":"upstream unavailable"}"#,
        )]));
        let unavailable = CatalogClient::with_transport("https://fixture.asmr.test/", transport);
        assert_eq!(
            unavailable
                .resolve_work("RJ01700554")
                .await
                .expect_err("unavailable catalog")
                .code,
            "catalog_unavailable"
        );

        let (empty_tree, _) = client_with_responses([
            (
                "https://fixture.asmr.test/api/search/RJ01700554?order=release&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true",
                include_str!("../tests/fixtures/catalog/search_rj.json"),
            ),
            (
                "https://fixture.asmr.test/api/work/1700554",
                include_str!("../tests/fixtures/catalog/work_rj.json"),
            ),
            ("https://fixture.asmr.test/api/tracks/1700554?v=2", "[]"),
        ]);
        assert_eq!(
            empty_tree
                .resolve_work("RJ01700554")
                .await
                .expect_err("empty Remote File Tree")
                .code,
            "empty_remote_tree"
        );
    }

    #[tokio::test]
    async fn search_works_page_passes_requested_page_and_page_size() {
        let (client, transport) = client_with_responses([(
            "https://fixture.asmr.test/api/search/asmr?order=release&sort=desc&page=2&pageSize=20&subtitle=0&includeTranslationWorks=true",
            r#"{"works":[],"pagination":{"currentPage":2,"pageSize":20,"totalCount":0}}"#,
        )]);

        let results = client
            .search_works_page("asmr", 2)
            .await
            .expect("page 2 search should succeed");

        assert!(results.is_empty());
        assert_eq!(
            transport.requests(),
            vec![
                "https://fixture.asmr.test/api/search/asmr?order=release&sort=desc&page=2&pageSize=20&subtitle=0&includeTranslationWorks=true"
                    .to_owned()
            ]
        );
    }
}
