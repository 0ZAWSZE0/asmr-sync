use async_trait::async_trait;
use percent_encoding::{NON_ALPHANUMERIC, utf8_percent_encode};
use reqwest::Url;
use serde::Deserialize;

use crate::api::{
    AutomaticSourceConfigView, AutomaticSourceFilterView, CandidateFilterKind,
    CandidateFilterReasonView,
};

pub(crate) const DEFAULT_AUTOMATIC_SOURCE_BASE_URL: &str = "https://api.asmr.one/api/";
pub(crate) const SYSTEM_PLAYLIST_MARKED: &str = "__SYS_PLAYLIST_MARKED";
pub(crate) const SYSTEM_PLAYLIST_LIKED: &str = "__SYS_PLAYLIST_LIKED";
const PLAYLIST_LIST_PAGE_SIZE: u32 = 20;
const PLAYLIST_WORKS_PAGE_SIZE: u32 = 100;

pub(crate) fn is_reserved_playlist_identifier(value: &str) -> bool {
    matches!(value, SYSTEM_PLAYLIST_MARKED | SYSTEM_PLAYLIST_LIKED)
        || value.starts_with("__SYS_PLAYLIST_")
}

pub(crate) fn is_valid_playlist_id(value: &str) -> bool {
    if is_reserved_playlist_identifier(value) {
        return false;
    }
    let bytes = value.as_bytes();
    bytes.len() == 36
        && bytes.iter().enumerate().all(|(index, byte)| {
            if matches!(index, 8 | 13 | 18 | 23) {
                *byte == b'-'
            } else {
                byte.is_ascii_hexdigit()
            }
        })
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) struct PlaylistOption {
    pub(crate) playlist_id: String,
    pub(crate) name: String,
    pub(crate) is_system: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) struct SourceCandidate {
    pub(crate) internal_work_id: i64,
    pub(crate) work_id: String,
    pub(crate) title: String,
    pub(crate) circle: String,
    pub(crate) cover_url: String,
    pub(crate) has_subtitle: bool,
    pub(crate) release_date: Option<String>,
    pub(crate) create_date: Option<String>,
    pub(crate) age_category: Option<String>,
    pub(crate) duration_seconds: Option<i64>,
    pub(crate) price: Option<i64>,
    pub(crate) download_count: Option<i64>,
    pub(crate) rating: Option<f64>,
    pub(crate) review_count: Option<i64>,
    pub(crate) tags: Vec<String>,
    pub(crate) voice_actors: Vec<String>,
    pub(crate) circle_match_keys: Vec<String>,
    pub(crate) tag_match_keys: Vec<String>,
    pub(crate) voice_actor_match_keys: Vec<String>,
    pub(crate) source_rank: i32,
    pub(crate) included: bool,
    pub(crate) filter_reasons: Vec<CandidateFilterReasonView>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum AutomaticSourceErrorKind {
    LoginRequired,
    AccessDenied,
    QueryInvalid,
    NotFound,
    Unavailable,
    InvalidResponse,
}

#[derive(Debug)]
pub(crate) struct AutomaticSourceError {
    pub(crate) kind: AutomaticSourceErrorKind,
    pub(crate) detail: String,
}

impl AutomaticSourceError {
    fn unavailable(detail: impl Into<String>) -> Self {
        Self {
            kind: AutomaticSourceErrorKind::Unavailable,
            detail: detail.into(),
        }
    }

    fn invalid_response(detail: impl Into<String>) -> Self {
        Self {
            kind: AutomaticSourceErrorKind::InvalidResponse,
            detail: detail.into(),
        }
    }
}

#[async_trait]
pub(crate) trait AutomaticSourceService: Send + Sync {
    async fn scan_popular(
        &self,
        config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError>;

    async fn scan_all_works(
        &self,
        _config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Err(AutomaticSourceError::unavailable(
            "All Works scanning is not available from this source service.",
        ))
    }

    async fn scan_recommended(
        &self,
        config: &AutomaticSourceConfigView,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError>;

    async fn list_playlists(
        &self,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<PlaylistOption>, AutomaticSourceError> {
        Err(AutomaticSourceError::unavailable(
            "Playlist listing is not available from this source service.",
        ))
    }

    async fn scan_playlist(
        &self,
        _config: &crate::api::PlaylistSourceConfigView,
        _credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Err(AutomaticSourceError::unavailable(
            "Playlist scanning is not available from this source service.",
        ))
    }

    async fn scan_saved_search(
        &self,
        _rule: &crate::api::SavedSearchRuleView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        Err(AutomaticSourceError::unavailable(
            "Saved Search scanning is not available from this source service.",
        ))
    }
}

pub(crate) struct HttpAutomaticSourceService {
    client: reqwest::Client,
    base_url: Url,
}

impl HttpAutomaticSourceService {
    pub(crate) fn new(base_url: impl Into<String>) -> Self {
        let mut base_url = base_url.into();
        if !base_url.ends_with('/') {
            base_url.push('/');
        }
        let base_url = Url::parse(&base_url).expect("automatic source base URL should be valid");
        let client = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(25))
            .user_agent("ASMR-Sync/0.1")
            .build()
            .expect("automatic source HTTP client should initialize");
        Self { client, base_url }
    }

    fn endpoint_url(&self, path: &str) -> Result<Url, AutomaticSourceError> {
        self.base_url.join(path).map_err(|error| {
            AutomaticSourceError::unavailable(format!(
                "Cannot build an ASMR.one automatic-source URL: {error}"
            ))
        })
    }

    async fn get_json<T>(&self, url: Url, bearer: Option<&str>) -> Result<T, AutomaticSourceError>
    where
        T: serde::de::DeserializeOwned,
    {
        let mut request = self
            .client
            .get(url)
            .header(reqwest::header::ACCEPT, "application/json")
            .header(reqwest::header::REFERER, "https://asmr.one/")
            .header(reqwest::header::ORIGIN, "https://asmr.one");
        if let Some(token) = bearer {
            request = request.bearer_auth(token);
        }
        let response = request
            .send()
            .await
            .map_err(|error| AutomaticSourceError::unavailable(error.to_string()))?;
        let status = response.status();
        if !status.is_success() {
            return Err(match status.as_u16() {
                401 if bearer.is_some() => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::LoginRequired,
                    detail: format!("ASMR.one rejected the account session (HTTP {status})."),
                },
                403 if bearer.is_some() => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::AccessDenied,
                    detail: format!(
                        "ASMR.one denied access to this account source (HTTP {status})."
                    ),
                },
                404 => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::NotFound,
                    detail: "ASMR.one could not find the requested playlist.".to_owned(),
                },
                400 | 401 | 403 | 422 => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::QueryInvalid,
                    detail: format!("ASMR.one rejected the source request (HTTP {status})."),
                },
                _ => AutomaticSourceError::unavailable(format!(
                    "ASMR.one is unavailable (HTTP {status})."
                )),
            });
        }
        let body = response
            .text()
            .await
            .map_err(|error| AutomaticSourceError::unavailable(error.to_string()))?;
        if body.trim().is_empty() {
            return Err(AutomaticSourceError::invalid_response(
                "ASMR.one returned an empty automatic-source response.",
            ));
        }
        serde_json::from_str(&body).map_err(|error| {
            AutomaticSourceError::invalid_response(format!(
                "ASMR.one returned malformed automatic-source data: {error}"
            ))
        })
    }

    pub(crate) async fn list_playlists(
        &self,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<PlaylistOption>, AutomaticSourceError> {
        if credentials.token.trim().is_empty() {
            return Err(AutomaticSourceError {
                kind: AutomaticSourceErrorKind::LoginRequired,
                detail: "The ASMR.one account session is missing a JWT.".to_owned(),
            });
        }
        let mut options = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut page_number = 1u32;
        loop {
            let mut url = self.endpoint_url("playlist/get-playlists")?;
            url.query_pairs_mut()
                .append_pair("page", &page_number.to_string())
                .append_pair("pageSize", &PLAYLIST_LIST_PAGE_SIZE.to_string())
                .append_pair("filterBy", "all");
            let page: ApiPlaylistPage = self.get_json(url, Some(&credentials.token)).await?;
            validate_playlist_page(&page)?;
            let page_was_empty = page.playlists.is_empty();
            for playlist in page.playlists {
                let playlist_id = playlist.id.trim().to_owned();
                let name = playlist.name.trim().to_owned();
                if playlist_id.is_empty() || name.is_empty() || !is_valid_playlist_id(&playlist_id)
                {
                    return Err(AutomaticSourceError::invalid_response(
                        "ASMR.one returned a playlist without a valid UUID ID or name.",
                    ));
                }
                if !seen.insert(playlist_id.clone()) {
                    continue;
                }
                options.push(PlaylistOption {
                    playlist_id,
                    is_system: is_reserved_playlist_identifier(&name),
                    name,
                });
            }
            let total_count = usize::try_from(page.pagination.total_count).unwrap_or(usize::MAX);
            if page_was_empty || options.len() >= total_count || page_number >= 1_000 {
                break;
            }
            page_number += 1;
        }
        Ok(options)
    }

    pub(crate) async fn scan_playlist(
        &self,
        config: &crate::api::PlaylistSourceConfigView,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        if credentials.token.trim().is_empty() {
            return Err(AutomaticSourceError {
                kind: AutomaticSourceErrorKind::LoginRequired,
                detail: "The ASMR.one account session is missing a JWT.".to_owned(),
            });
        }
        if config.playlist_id.trim().is_empty() || config.playlist_id.starts_with("__SYS_PLAYLIST_")
        {
            return Err(AutomaticSourceError {
                kind: AutomaticSourceErrorKind::QueryInvalid,
                detail: "The selected playlist must use its account-visible UUID ID.".to_owned(),
            });
        }

        let max_pages = config.max_pages.clamp(1, 1_000);
        let mut candidates = Vec::new();
        for page_number in 1..=max_pages {
            let mut url = self.endpoint_url("playlist/get-playlist-works")?;
            url.query_pairs_mut()
                .append_pair("id", config.playlist_id.trim())
                .append_pair("page", &page_number.to_string())
                .append_pair("pageSize", &PLAYLIST_WORKS_PAGE_SIZE.to_string());
            let page: ApiWorkPage = self.get_json(url, Some(&credentials.token)).await?;
            validate_page(&page)?;
            let page_was_empty = page.works.is_empty();
            let total_count = usize::try_from(page.pagination.total_count).unwrap_or(usize::MAX);
            let rank_offset = candidates.len();
            for (index, work) in page.works.into_iter().enumerate() {
                candidates.push(work.into_candidate(rank_offset + index)?);
            }
            if page_was_empty || candidates.len() >= total_count {
                break;
            }
        }
        apply_metadata_filters(&config.filters, &mut candidates);
        Ok(candidates)
    }

    pub(crate) async fn scan_saved_search(
        &self,
        rule: &crate::api::SavedSearchRuleView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        let query = saved_search_query(rule)?;
        if query.chars().count() > 500 {
            return Err(AutomaticSourceError {
                kind: AutomaticSourceErrorKind::QueryInvalid,
                detail: "The Saved Search Rule query exceeds the 500-character GET limit."
                    .to_owned(),
            });
        }
        let encoded_query = utf8_percent_encode(&query, NON_ALPHANUMERIC).to_string();
        let url = self.endpoint_url(&format!("search/{encoded_query}"))?;
        let page_size = 100u32;
        let top_n = usize::try_from(rule.top_n.max(0)).unwrap_or(usize::MAX);
        let filter_config = &rule.filters;
        let mut candidates = Vec::new();
        let mut seen_work_ids = std::collections::HashSet::new();
        let mut fetched_count = 0usize;
        for page_number in rule.page_start..=rule.page_end {
            let mut page_url = url.clone();
            page_url
                .query_pairs_mut()
                .append_pair("order", "create_date")
                .append_pair("sort", "desc")
                .append_pair("page", &page_number.to_string())
                .append_pair("pageSize", &page_size.to_string())
                .append_pair(
                    "subtitle",
                    &i32::from(rule.filters.subtitle_only).to_string(),
                )
                .append_pair("includeTranslationWorks", "true");
            let page: ApiWorkPage = self.get_json(page_url, None).await?;
            validate_page(&page)?;
            let page_was_empty = page.works.is_empty();
            let total_count = usize::try_from(page.pagination.total_count).unwrap_or(usize::MAX);
            let rank_offset = fetched_count;
            let mut page_candidates = Vec::new();
            for (index, work) in page.works.into_iter().enumerate() {
                fetched_count += 1;
                let candidate = work.into_candidate(rank_offset + index)?;
                if seen_work_ids.insert(candidate.work_id.clone()) {
                    page_candidates.push(candidate);
                }
            }
            apply_metadata_filters(filter_config, &mut page_candidates);
            candidates.extend(page_candidates);
            let included_count = candidates
                .iter()
                .filter(|candidate| candidate.included)
                .count();
            if page_was_empty
                || fetched_count >= total_count
                || (top_n > 0 && included_count >= top_n)
            {
                break;
            }
        }
        if top_n > 0 {
            let mut included = 0usize;
            candidates.retain(|candidate| {
                if candidate.included {
                    included += 1;
                    included <= top_n
                } else {
                    true
                }
            });
        }
        Ok(candidates)
    }

    async fn post_json<T, B>(
        &self,
        url: Url,
        body: &B,
        bearer: Option<&str>,
    ) -> Result<T, AutomaticSourceError>
    where
        T: serde::de::DeserializeOwned,
        B: serde::Serialize + ?Sized,
    {
        let mut request = self
            .client
            .post(url)
            .header(reqwest::header::ACCEPT, "application/json")
            .header(reqwest::header::REFERER, "https://asmr.one/")
            .header(reqwest::header::ORIGIN, "https://asmr.one");
        if let Some(token) = bearer {
            request = request.bearer_auth(token);
        }
        let response = request
            .json(body)
            .send()
            .await
            .map_err(|error| AutomaticSourceError::unavailable(error.to_string()))?;
        let status = response.status();
        if !status.is_success() {
            return Err(match status.as_u16() {
                401 if bearer.is_some() => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::LoginRequired,
                    detail: format!("ASMR.one rejected the account session (HTTP {status})."),
                },
                403 if bearer.is_some() => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::AccessDenied,
                    detail: format!(
                        "ASMR.one denied access to this account source (HTTP {status})."
                    ),
                },
                400 | 401 | 403 | 422 => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::QueryInvalid,
                    detail: format!("ASMR.one rejected the source request (HTTP {status})."),
                },
                _ => AutomaticSourceError::unavailable(format!(
                    "ASMR.one is unavailable (HTTP {status})."
                )),
            });
        }
        let body = response
            .text()
            .await
            .map_err(|error| AutomaticSourceError::unavailable(error.to_string()))?;
        if body.trim().is_empty() {
            return Err(AutomaticSourceError::invalid_response(
                "ASMR.one returned an empty automatic-source response.",
            ));
        }
        serde_json::from_str(&body).map_err(|error| {
            AutomaticSourceError::invalid_response(format!(
                "ASMR.one returned malformed automatic-source data: {error}"
            ))
        })
    }
}

#[async_trait]
impl AutomaticSourceService for HttpAutomaticSourceService {
    async fn scan_popular(
        &self,
        config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        let page_size = u32::try_from(config.top_n.clamp(1, 100)).unwrap_or(100);
        let top_n = usize::try_from(config.top_n.max(0)).unwrap_or(usize::MAX);
        let url = self.endpoint_url("recommender/popular")?;
        let mut candidates = Vec::new();
        for page_number in config.page_start..=config.page_end {
            if candidates.len() >= top_n {
                break;
            }
            let request = PopularRequest {
                keyword: " ",
                page: page_number,
                page_size,
                subtitle: i32::from(config.filters.subtitle_only),
                local_subtitled_works: Vec::<String>::new(),
                with_playlist_status: Vec::<String>::new(),
            };
            let page: ApiWorkPage = self.post_json(url.clone(), &request, None).await?;
            validate_page(&page)?;
            let rank_offset = candidates.len();
            for (index, work) in page.works.into_iter().enumerate() {
                if candidates.len() >= top_n {
                    break;
                }
                let candidate = work.into_candidate(rank_offset + index)?;
                candidates.push(candidate);
            }
        }
        apply_metadata_filters(&config.filters, &mut candidates);
        Ok(candidates)
    }

    async fn scan_all_works(
        &self,
        config: &AutomaticSourceConfigView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        let page_size = u32::try_from(config.top_n.clamp(1, 100)).unwrap_or(100);
        let top_n = usize::try_from(config.top_n.max(0)).unwrap_or(usize::MAX);
        let url = self.endpoint_url("works")?;
        let mut candidates = Vec::new();
        for page_number in config.page_start..=config.page_end {
            if candidates.len() >= top_n {
                break;
            }
            let mut page_url = url.clone();
            page_url
                .query_pairs_mut()
                .append_pair("order", "release")
                .append_pair("sort", "desc")
                .append_pair("page", &page_number.to_string())
                .append_pair("pageSize", &page_size.to_string())
                .append_pair(
                    "subtitle",
                    &i32::from(config.filters.subtitle_only).to_string(),
                );
            let page: ApiWorkPage = self.get_json(page_url, None).await?;
            validate_page(&page)?;
            let rank_offset = candidates.len();
            for (index, work) in page.works.into_iter().enumerate() {
                if candidates.len() >= top_n {
                    break;
                }
                candidates.push(work.into_candidate(rank_offset + index)?);
            }
        }
        apply_metadata_filters(&config.filters, &mut candidates);
        Ok(candidates)
    }

    async fn scan_recommended(
        &self,
        config: &AutomaticSourceConfigView,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        let recommender_uuid = credentials
            .recommender_uuid
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .ok_or_else(|| AutomaticSourceError {
                kind: AutomaticSourceErrorKind::LoginRequired,
                detail: "The ASMR.one account did not provide a recommender UUID.".to_owned(),
            })?;
        if credentials.token.trim().is_empty() {
            return Err(AutomaticSourceError {
                kind: AutomaticSourceErrorKind::LoginRequired,
                detail: "The ASMR.one account session is missing a JWT.".to_owned(),
            });
        }
        let page_size = u32::try_from(config.top_n.clamp(1, 100)).unwrap_or(100);
        let top_n = usize::try_from(config.top_n.max(0)).unwrap_or(usize::MAX);
        let url = self.endpoint_url("recommender/recommend-for-user")?;
        let mut candidates = Vec::new();
        for page_number in config.page_start..=config.page_end {
            if candidates.len() >= top_n {
                break;
            }
            let request = RecommendationRequest {
                keyword: " ",
                recommender_uuid,
                page: page_number,
                page_size,
                subtitle: i32::from(config.filters.subtitle_only),
                local_subtitled_works: Vec::<String>::new(),
                with_playlist_status: Vec::<String>::new(),
            };
            let page: ApiWorkPage = self
                .post_json(url.clone(), &request, Some(&credentials.token))
                .await?;
            validate_page(&page)?;
            let rank_offset = candidates.len();
            for (index, work) in page.works.into_iter().enumerate() {
                if candidates.len() >= top_n {
                    break;
                }
                candidates.push(work.into_candidate(rank_offset + index)?);
            }
        }
        apply_metadata_filters(&config.filters, &mut candidates);
        Ok(candidates)
    }

    async fn list_playlists(
        &self,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<PlaylistOption>, AutomaticSourceError> {
        HttpAutomaticSourceService::list_playlists(self, credentials).await
    }

    async fn scan_playlist(
        &self,
        config: &crate::api::PlaylistSourceConfigView,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        HttpAutomaticSourceService::scan_playlist(self, config, credentials).await
    }

    async fn scan_saved_search(
        &self,
        rule: &crate::api::SavedSearchRuleView,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError> {
        HttpAutomaticSourceService::scan_saved_search(self, rule).await
    }
}

#[derive(serde::Serialize)]
struct RecommendationRequest<'a> {
    keyword: &'a str,
    #[serde(rename = "recommenderUuid")]
    recommender_uuid: &'a str,
    page: i32,
    #[serde(rename = "pageSize")]
    page_size: u32,
    subtitle: i32,
    #[serde(rename = "localSubtitledWorks")]
    local_subtitled_works: Vec<String>,
    #[serde(rename = "withPlaylistStatus")]
    with_playlist_status: Vec<String>,
}

#[derive(serde::Serialize)]
struct PopularRequest<'a> {
    keyword: &'a str,
    page: i32,
    #[serde(rename = "pageSize")]
    page_size: u32,
    subtitle: i32,
    #[serde(rename = "localSubtitledWorks")]
    local_subtitled_works: Vec<String>,
    #[serde(rename = "withPlaylistStatus")]
    with_playlist_status: Vec<String>,
}

fn saved_search_query(
    rule: &crate::api::SavedSearchRuleView,
) -> Result<String, AutomaticSourceError> {
    let mut parts = rule
        .keywords
        .iter()
        .map(|value| value.trim())
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
        .collect::<Vec<_>>();
    let contains_operator = parts
        .iter()
        .chain(rule.filters.tags.iter())
        .chain(rule.filters.circles.iter())
        .chain(rule.filters.voice_actors.iter())
        .any(|value| value.contains('$'));
    if contains_operator {
        return Err(AutomaticSourceError {
            kind: AutomaticSourceErrorKind::QueryInvalid,
            detail: "Search terms cannot contain '$' because operator escaping is not verified."
                .to_owned(),
        });
    }
    for tag in rule
        .filters
        .tags
        .iter()
        .map(|value| value.trim())
        .filter(|value| !value.is_empty())
    {
        parts.push(format!("$tag:{tag}$"));
    }
    for circle in rule
        .filters
        .circles
        .iter()
        .map(|value| value.trim())
        .filter(|value| !value.is_empty())
    {
        parts.push(format!("$circle:{circle}$"));
    }
    for voice_actor in rule
        .filters
        .voice_actors
        .iter()
        .map(|value| value.trim())
        .filter(|value| !value.is_empty())
    {
        parts.push(format!("$va:{voice_actor}$"));
    }
    if parts.is_empty() {
        return Err(AutomaticSourceError {
            kind: AutomaticSourceErrorKind::QueryInvalid,
            detail: "A Saved Search Rule needs a keyword, circle, voice actor, or tag.".to_owned(),
        });
    }
    Ok(parts.join(" "))
}

#[derive(Debug, Deserialize)]
struct ApiPlaylistPage {
    playlists: Vec<ApiPlaylist>,
    pagination: ApiPagination,
}

#[derive(Debug, Deserialize)]
struct ApiPlaylist {
    id: String,
    name: String,
}

fn validate_playlist_page(page: &ApiPlaylistPage) -> Result<(), AutomaticSourceError> {
    if page.pagination.current_page == 0 || page.pagination.page_size == 0 {
        return Err(AutomaticSourceError::invalid_response(
            "ASMR.one returned invalid playlist pagination.",
        ));
    }
    Ok(())
}

#[derive(Debug, Deserialize)]
struct ApiWorkPage {
    works: Vec<ApiSourceWork>,
    pagination: ApiPagination,
}

#[derive(Debug, Deserialize)]
struct ApiPagination {
    #[serde(rename = "currentPage", alias = "page")]
    current_page: u32,
    #[serde(rename = "pageSize")]
    page_size: u32,
    #[serde(rename = "totalCount")]
    total_count: u64,
}

fn validate_page(page: &ApiWorkPage) -> Result<(), AutomaticSourceError> {
    if page.pagination.current_page == 0 || page.pagination.page_size == 0 {
        return Err(AutomaticSourceError::invalid_response(
            "ASMR.one returned invalid automatic-source pagination.",
        ));
    }
    let _ = page.pagination.total_count;
    Ok(())
}

#[derive(Debug, Deserialize)]
struct ApiSourceWork {
    id: u64,
    source_id: String,
    title: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    circle_id: Option<u64>,
    #[serde(default)]
    circle: Option<ApiNamedEntity>,
    #[serde(default)]
    release: Option<String>,
    #[serde(default)]
    create_date: Option<String>,
    #[serde(default)]
    age_category_string: Option<String>,
    #[serde(default)]
    has_subtitle: bool,
    #[serde(default)]
    duration: Option<i64>,
    #[serde(default)]
    price: Option<i64>,
    #[serde(default)]
    dl_count: Option<i64>,
    #[serde(default)]
    rate_average_2dp: Option<f64>,
    #[serde(default)]
    review_count: Option<i64>,
    #[serde(default, rename = "mainCoverUrl")]
    main_cover_url: String,
    #[serde(default)]
    tags: Vec<ApiNamedEntity>,
    #[serde(default)]
    vas: Vec<ApiNamedEntity>,
}

impl ApiSourceWork {
    fn into_candidate(self, index: usize) -> Result<SourceCandidate, AutomaticSourceError> {
        if self.id == 0 || self.source_id.trim().is_empty() || self.title.trim().is_empty() {
            return Err(AutomaticSourceError::invalid_response(
                "ASMR.one returned an automatic-source Work without an ID or title.",
            ));
        }
        let internal_work_id = i64::try_from(self.id).map_err(|_| {
            AutomaticSourceError::invalid_response(
                "ASMR.one returned an automatic-source Work ID outside the supported range.",
            )
        })?;
        let circle = self
            .circle
            .as_ref()
            .map(|circle| circle.name.trim())
            .filter(|name| !name.is_empty())
            .unwrap_or(self.name.trim())
            .to_owned();
        let mut circle_match_keys = entity_match_keys(self.circle.as_ref(), self.circle_id);
        if !self.name.trim().is_empty() {
            circle_match_keys.push(self.name.trim().to_owned());
        }
        if circle.is_empty() {
            return Err(AutomaticSourceError::invalid_response(
                "ASMR.one returned an automatic-source Work without a circle name.",
            ));
        }
        let tag_match_keys = entities_match_keys(&self.tags);
        let voice_actor_match_keys = entities_match_keys(&self.vas);
        Ok(SourceCandidate {
            internal_work_id,
            work_id: self.source_id.to_ascii_uppercase(),
            title: self.title,
            circle,
            cover_url: self.main_cover_url,
            has_subtitle: self.has_subtitle,
            release_date: self.release,
            create_date: self.create_date,
            age_category: self.age_category_string,
            duration_seconds: self.duration,
            price: self.price,
            download_count: self.dl_count,
            rating: self.rate_average_2dp,
            review_count: self.review_count,
            tags: entity_names(&self.tags),
            voice_actors: entity_names(&self.vas),
            circle_match_keys,
            tag_match_keys,
            voice_actor_match_keys,
            source_rank: i32::try_from(index + 1).unwrap_or(i32::MAX),
            included: false,
            filter_reasons: Vec::new(),
        })
    }
}

#[derive(Debug, Deserialize)]
struct ApiNamedEntity {
    #[serde(default)]
    id: Option<ApiEntityId>,
    #[serde(default)]
    name: String,
}

#[derive(Debug, Deserialize)]
#[serde(untagged)]
enum ApiEntityId {
    Number(u64),
    Text(String),
}

impl ApiEntityId {
    fn as_key(&self) -> String {
        match self {
            Self::Number(value) => value.to_string(),
            Self::Text(value) => value.clone(),
        }
    }
}

fn entity_names(entities: &[ApiNamedEntity]) -> Vec<String> {
    entities
        .iter()
        .map(|entity| entity.name.trim().to_owned())
        .filter(|name| !name.is_empty())
        .collect()
}

fn entity_match_keys(entity: Option<&ApiNamedEntity>, fallback_id: Option<u64>) -> Vec<String> {
    let mut keys = Vec::new();
    if let Some(id) = fallback_id {
        keys.push(id.to_string());
    }
    if let Some(entity) = entity {
        if let Some(id) = &entity.id {
            keys.push(id.as_key());
        }
        if !entity.name.trim().is_empty() {
            keys.push(entity.name.trim().to_owned());
        }
    }
    keys.sort();
    keys.dedup();
    keys
}

fn entities_match_keys(entities: &[ApiNamedEntity]) -> Vec<String> {
    let mut keys = entities
        .iter()
        .flat_map(|entity| {
            let mut values = Vec::new();
            if let Some(id) = &entity.id {
                values.push(id.as_key());
            }
            if !entity.name.trim().is_empty() {
                values.push(entity.name.trim().to_owned());
            }
            values
        })
        .collect::<Vec<_>>();
    keys.sort();
    keys.dedup();
    keys
}

fn apply_metadata_filters(filters: &AutomaticSourceFilterView, candidates: &mut [SourceCandidate]) {
    let age_categories = normalized_tokens(&filters.age_categories);
    let circles = normalized_tokens(&filters.circles);
    let voice_actors = normalized_tokens(&filters.voice_actors);
    let tags = normalized_tokens(&filters.tags);
    for candidate in candidates {
        let mut reasons = Vec::new();
        if filters.subtitle_only && !candidate.has_subtitle {
            reasons.push(filter_reason(
                CandidateFilterKind::Subtitle,
                "站点未标记该作品带字幕。",
            ));
        }
        if !age_categories.is_empty()
            && !candidate
                .age_category
                .as_deref()
                .map(normalize_token)
                .is_some_and(|age| age_categories.contains(&age))
        {
            reasons.push(filter_reason(
                CandidateFilterKind::Age,
                "年龄分级不符合来源筛选。",
            ));
        }
        if filters.release_from.is_some() || filters.release_to.is_some() {
            let release = candidate.release_date.as_deref();
            let outside_from = filters
                .release_from
                .as_deref()
                .is_some_and(|from| release.is_none_or(|value| value < from));
            let outside_to = filters
                .release_to
                .as_deref()
                .is_some_and(|to| release.is_none_or(|value| value > to));
            if outside_from || outside_to {
                reasons.push(filter_reason(
                    CandidateFilterKind::ReleaseDate,
                    "发布日期不在来源配置范围内，或站点未提供发布日期。",
                ));
            }
        }
        if !circles.is_empty() && !matches_any_key(&candidate.circle_match_keys, &circles) {
            reasons.push(filter_reason(
                CandidateFilterKind::Circle,
                "社团不符合来源筛选。",
            ));
        }
        if !voice_actors.is_empty()
            && !matches_any_key(&candidate.voice_actor_match_keys, &voice_actors)
        {
            reasons.push(filter_reason(
                CandidateFilterKind::VoiceActor,
                "声优不符合来源筛选。",
            ));
        }
        if !tags.is_empty() && !matches_any_key(&candidate.tag_match_keys, &tags) {
            reasons.push(filter_reason(
                CandidateFilterKind::Tag,
                "标签不符合来源筛选。",
            ));
        }
        if let Some(min_rating) = filters.min_rating {
            if candidate
                .rating
                .is_none_or(|rating| rating + f64::EPSILON < min_rating)
            {
                reasons.push(filter_reason(
                    CandidateFilterKind::Rating,
                    "评分低于来源门槛，或站点未提供评分。",
                ));
            }
        }
        if let Some(min_sales) = filters.min_sales {
            if candidate
                .download_count
                .is_none_or(|sales| sales < min_sales)
            {
                reasons.push(filter_reason(
                    CandidateFilterKind::Sales,
                    "销量低于来源门槛，或站点未提供销量。",
                ));
            }
        }
        candidate.included = reasons.is_empty();
        candidate.filter_reasons = reasons;
    }
}

fn filter_reason(kind: CandidateFilterKind, message: &str) -> CandidateFilterReasonView {
    CandidateFilterReasonView {
        kind,
        message: message.to_owned(),
    }
}

fn normalized_tokens(values: &[String]) -> Vec<String> {
    let mut tokens = values
        .iter()
        .map(|value| normalize_token(value))
        .filter(|value| !value.is_empty())
        .collect::<Vec<_>>();
    tokens.sort();
    tokens.dedup();
    tokens
}

fn normalize_token(value: &str) -> String {
    value.trim().to_lowercase()
}

fn matches_any_key(keys: &[String], expected: &[String]) -> bool {
    keys.iter().any(|key| {
        let key = normalize_token(key);
        expected.contains(&key)
    })
}

#[cfg(test)]
mod tests {
    use httpmock::prelude::*;

    use super::{AutomaticSourceService, HttpAutomaticSourceService};
    use crate::api::AutomaticSourceConfigView;
    use crate::api::AutomaticSourceKind;
    use crate::api::CandidateFilterKind;

    #[tokio::test]
    async fn playlist_errors_map_to_distinct_login_access_not_found_query_and_response_states() {
        let server = MockServer::start_async().await;
        for (playlist_id, status, body) in [
            (
                "00000000-0000-0000-0000-000000000010",
                403,
                serde_json::json!({ "error": "permission denied" }),
            ),
            (
                "00000000-0000-0000-0000-000000000011",
                404,
                serde_json::json!({ "error": "playlist.playlistNotFound" }),
            ),
            (
                "00000000-0000-0000-0000-000000000012",
                400,
                serde_json::json!({ "error": "invalid page" }),
            ),
            (
                "00000000-0000-0000-0000-000000000013",
                503,
                serde_json::json!({ "error": "unavailable" }),
            ),
        ] {
            server
                .mock_async(|when, then| {
                    when.method(GET)
                        .path("/api/playlist/get-playlist-works")
                        .query_param("id", playlist_id);
                    then.status(status).json_body(body);
                })
                .await;
        }
        server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/playlist/get-playlist-works")
                    .query_param("id", "00000000-0000-0000-0000-000000000014");
                then.status(200).body("{not-json");
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let credentials = crate::account_session::AccountCredentials {
            token: "jwt-playlist".to_owned(),
            recommender_uuid: None,
        };
        let config = |playlist_id: &str| crate::api::PlaylistSourceConfigView {
            playlist_id: playlist_id.to_owned(),
            name_snapshot: "fixture".to_owned(),
            max_pages: 1,
            filters: crate::api::AutomaticSourceFilterView {
                subtitle_only: false,
                ..Default::default()
            },
        };
        for (playlist_id, expected) in [
            (
                "00000000-0000-0000-0000-000000000010",
                super::AutomaticSourceErrorKind::AccessDenied,
            ),
            (
                "00000000-0000-0000-0000-000000000011",
                super::AutomaticSourceErrorKind::NotFound,
            ),
            (
                "00000000-0000-0000-0000-000000000012",
                super::AutomaticSourceErrorKind::QueryInvalid,
            ),
            (
                "00000000-0000-0000-0000-000000000013",
                super::AutomaticSourceErrorKind::Unavailable,
            ),
            (
                "00000000-0000-0000-0000-000000000014",
                super::AutomaticSourceErrorKind::InvalidResponse,
            ),
        ] {
            let error = service
                .scan_playlist(&config(playlist_id), &credentials)
                .await
                .expect_err("playlist failures must be typed");
            assert_eq!(error.kind, expected, "playlist {playlist_id}");
        }

        let missing_credentials = service
            .scan_playlist(
                &config("00000000-0000-0000-0000-000000000015"),
                &crate::account_session::AccountCredentials {
                    token: String::new(),
                    recommender_uuid: None,
                },
            )
            .await
            .expect_err("missing credentials must not send an anonymous playlist request");
        assert_eq!(
            missing_credentials.kind,
            super::AutomaticSourceErrorKind::LoginRequired
        );
    }

    #[tokio::test]
    async fn saved_search_422_and_malformed_responses_are_not_login_failures() {
        let server = MockServer::start_async().await;
        server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/search/invalid")
                    .header_missing("authorization");
                then.status(422)
                    .json_body(serde_json::json!({ "error": "subtitle: Invalid value" }));
            })
            .await;
        server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/search/malformed")
                    .header_missing("authorization");
                then.status(200).body("{not-json");
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let rule = |keyword: &str| crate::api::SavedSearchRuleView {
            id: 10,
            name: "fixture".to_owned(),
            enabled: true,
            keywords: vec![keyword.to_owned()],
            top_n: 20,
            page_start: 1,
            page_end: 1,
            filters: crate::api::AutomaticSourceFilterView {
                subtitle_only: false,
                ..Default::default()
            },
        };
        let invalid = service
            .scan_saved_search(&rule("invalid"))
            .await
            .expect_err("422 should be a query error");
        assert_eq!(invalid.kind, super::AutomaticSourceErrorKind::QueryInvalid);
        let malformed = service
            .scan_saved_search(&rule("malformed"))
            .await
            .expect_err("malformed JSON should be an invalid response");
        assert_eq!(
            malformed.kind,
            super::AutomaticSourceErrorKind::InvalidResponse
        );
    }

    #[tokio::test]
    async fn saved_search_builds_a_percent_encoded_newest_first_query_and_honors_top_n_pages() {
        let encoded_path = "/api/search/%E8%80%B3%E8%88%90%E3%82%81%20keyword%20with%20slash%2Fcomma%20%24tag%3Atag%2Fone%24%20%24circle%3AHONEY%20NOIR%24%20%24va%3AFixture%20VA%24";
        let server = MockServer::start_async().await;
        let first = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path(encoded_path)
                    .query_param("order", "create_date")
                    .query_param("sort", "desc")
                    .query_param("page", "2")
                    .query_param("pageSize", "100")
                    .query_param("subtitle", "0")
                    .query_param("includeTranslationWorks", "true")
                    .header_missing("authorization");
                then.status(200).body(include_str!(
                    "../tests/fixtures/automatic_sources/search_page.json"
                ));
            })
            .await;
        let second = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path(encoded_path)
                    .query_param("order", "create_date")
                    .query_param("sort", "desc")
                    .query_param("page", "3")
                    .query_param("pageSize", "100")
                    .query_param("subtitle", "0")
                    .query_param("includeTranslationWorks", "true");
                then.status(200).json_body(serde_json::json!({
                    "works": [search_work(1700556, "RJ01700556", "Search fixture third", true, "2026-08-31")],
                    "pagination": { "currentPage": 3, "pageSize": 100, "totalCount": 5 }
                }));
            })
            .await;
        let later_page = server
            .mock_async(|when, then| {
                when.method(GET).path(encoded_path).query_param("page", "4");
                then.status(500);
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_saved_search(&crate::api::SavedSearchRuleView {
                id: 7,
                name: "fixture search".to_owned(),
                enabled: true,
                keywords: vec!["耳舐め".to_owned(), "keyword with slash/comma".to_owned()],
                top_n: 3,
                page_start: 2,
                page_end: 3,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: false,
                    circles: vec!["HONEY NOIR".to_owned()],
                    voice_actors: vec!["Fixture VA".to_owned()],
                    tags: vec!["tag/one".to_owned()],
                    ..Default::default()
                },
            })
            .await
            .expect("saved search should use the encoded search endpoint");

        first.assert_async().await;
        second.assert_async().await;
        later_page.assert_calls_async(0).await;
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.work_id.as_str())
                .collect::<Vec<_>>(),
            vec!["RJ01700554", "RJ01700555", "RJ01700556"]
        );
    }

    #[tokio::test]
    async fn saved_search_applies_date_range_before_top_n_and_dedupes_work_ids() {
        let encoded_path = "/api/search/fixture";
        let server = MockServer::start_async().await;
        let search = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path(encoded_path)
                    .query_param("order", "create_date")
                    .query_param("sort", "desc")
                    .query_param("page", "1")
                    .query_param("pageSize", "100")
                    .query_param("subtitle", "0");
                then.status(200).json_body(serde_json::json!({
                    "works": [
                        search_work(1700554, "RJ01700554", "First included", true, "2026-08-29"),
                        search_work(1700554, "RJ01700554", "Duplicate", true, "2026-08-29"),
                        search_work(1700555, "RJ01700555", "Outside date", true, "2025-01-01"),
                        search_work(1700556, "RJ01700556", "Second included", true, "2026-08-30"),
                        search_work(1700557, "RJ01700557", "Beyond Top N", true, "2026-08-31")
                    ],
                    "pagination": { "currentPage": 1, "pageSize": 100, "totalCount": 5 }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_saved_search(&crate::api::SavedSearchRuleView {
                id: 8,
                name: "date fixture".to_owned(),
                enabled: true,
                keywords: vec!["fixture".to_owned()],
                top_n: 2,
                page_start: 1,
                page_end: 1,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: false,
                    release_from: Some("2026-08-01".to_owned()),
                    release_to: Some("2026-08-31".to_owned()),
                    ..Default::default()
                },
            })
            .await
            .expect("date filtering should precede Top N");

        search.assert_async().await;
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.work_id.as_str())
                .collect::<Vec<_>>(),
            vec!["RJ01700554", "RJ01700555", "RJ01700556"]
        );
        assert!(candidates[0].included);
        assert!(!candidates[1].included);
        assert_eq!(
            candidates[1].filter_reasons[0].kind,
            CandidateFilterKind::ReleaseDate
        );
        assert!(candidates[2].included);
    }

    #[tokio::test]
    async fn playlist_scan_preserves_site_order_and_stops_at_the_page_limit() {
        let server = MockServer::start_async().await;
        let first = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/playlist/get-playlist-works")
                    .query_param("id", "00000000-0000-0000-0000-000000000002")
                    .query_param("page", "1")
                    .query_param("pageSize", "100")
                    .header("authorization", "Bearer jwt-playlist");
                then.status(200).body(include_str!(
                    "../tests/fixtures/automatic_sources/playlist_works_page.json"
                ));
            })
            .await;
        let second = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/playlist/get-playlist-works")
                    .query_param("id", "00000000-0000-0000-0000-000000000002")
                    .query_param("page", "2")
                    .query_param("pageSize", "100")
                    .header("authorization", "Bearer jwt-playlist");
                then.status(200).json_body(serde_json::json!({
                    "works": [playlist_work(1700556, "RJ01700556", "Playlist fixture third")],
                    "pagination": { "currentPage": 2, "pageSize": 100, "totalCount": 3 }
                }));
            })
            .await;
        let third_page = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/playlist/get-playlist-works")
                    .query_param("id", "00000000-0000-0000-0000-000000000002")
                    .query_param("page", "3");
                then.status(500);
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_playlist(
                &crate::api::PlaylistSourceConfigView {
                    playlist_id: "00000000-0000-0000-0000-000000000002".to_owned(),
                    name_snapshot: "fixture playlist".to_owned(),
                    max_pages: 2,
                    filters: crate::api::AutomaticSourceFilterView {
                        subtitle_only: false,
                        ..Default::default()
                    },
                },
                &crate::account_session::AccountCredentials {
                    token: "jwt-playlist".to_owned(),
                    recommender_uuid: None,
                },
            )
            .await
            .expect("playlist works should paginate");

        first.assert_async().await;
        second.assert_async().await;
        third_page.assert_calls_async(0).await;
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.work_id.as_str())
                .collect::<Vec<_>>(),
            vec!["RJ01700554", "RJ01700555", "RJ01700556"]
        );
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.source_rank)
                .collect::<Vec<_>>(),
            vec![1, 2, 3]
        );
    }

    #[tokio::test]
    async fn playlist_options_keep_uuid_ids_and_identify_system_lists() {
        let server = MockServer::start_async().await;
        let playlists = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/playlist/get-playlists")
                    .query_param("page", "1")
                    .query_param("pageSize", "20")
                    .query_param("filterBy", "all")
                    .header("authorization", "Bearer jwt-playlist");
                then.status(200).body(include_str!(
                    "../tests/fixtures/automatic_sources/playlists_page.json"
                ));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let options = service
            .list_playlists(&crate::account_session::AccountCredentials {
                token: "jwt-playlist".to_owned(),
                recommender_uuid: None,
            })
            .await
            .expect("playlist options should load from the account endpoint");

        playlists.assert_async().await;
        assert_eq!(options.len(), 3);
        assert_eq!(
            options[0].playlist_id,
            "00000000-0000-0000-0000-000000000001"
        );
        assert_eq!(options[0].name, super::SYSTEM_PLAYLIST_MARKED);
        assert!(options[0].is_system);
        assert!(!options[1].is_system);
        assert_eq!(
            options[1].playlist_id,
            "00000000-0000-0000-0000-000000000002"
        );
        assert_eq!(options[2].name, super::SYSTEM_PLAYLIST_LIKED);
        assert!(options[2].is_system);
        assert_ne!(options[0].playlist_id, options[0].name);
    }

    #[tokio::test]
    async fn rejected_recommendation_session_maps_to_login_required_without_leaking_credentials() {
        let server = MockServer::start_async().await;
        server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/recommend-for-user")
                    .header("authorization", "Bearer jwt-must-not-leak")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "recommenderUuid": "uuid-must-not-leak",
                        "page": 1,
                        "pageSize": 20,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(401)
                    .json_body(serde_json::json!({ "error": "jwt expired" }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let error = service
            .scan_recommended(
                &AutomaticSourceConfigView {
                    kind: AutomaticSourceKind::Recommended,
                    enabled: true,
                    top_n: 20,
                    page_start: 1,
                    page_end: 1,
                    filters: crate::api::AutomaticSourceFilterView {
                        subtitle_only: false,
                        age_categories: vec![],
                        release_from: None,
                        release_to: None,
                        circles: vec![],
                        voice_actors: vec![],
                        tags: vec![],
                        min_rating: None,
                        min_sales: None,
                        exclusion_rules: vec![],
                    },
                },
                &crate::account_session::AccountCredentials {
                    token: "jwt-must-not-leak".to_owned(),
                    recommender_uuid: Some("uuid-must-not-leak".to_owned()),
                },
            )
            .await
            .expect_err("rejected session must be surfaced as login-required");

        assert_eq!(error.kind, super::AutomaticSourceErrorKind::LoginRequired);
        assert!(!error.detail.contains("jwt-must-not-leak"));
        assert!(!error.detail.contains("uuid-must-not-leak"));
    }

    #[tokio::test]
    async fn missing_recommender_uuid_never_falls_back_to_an_anonymous_dummy_request() {
        let service = HttpAutomaticSourceService::new("http://127.0.0.1:9/api");
        let error = service
            .scan_recommended(
                &AutomaticSourceConfigView {
                    kind: AutomaticSourceKind::Recommended,
                    enabled: true,
                    top_n: 20,
                    page_start: 1,
                    page_end: 1,
                    filters: crate::api::AutomaticSourceFilterView {
                        subtitle_only: false,
                        age_categories: vec![],
                        release_from: None,
                        release_to: None,
                        circles: vec![],
                        voice_actors: vec![],
                        tags: vec![],
                        min_rating: None,
                        min_sales: None,
                        exclusion_rules: vec![],
                    },
                },
                &crate::account_session::AccountCredentials {
                    token: "jwt-user-secret".to_owned(),
                    recommender_uuid: None,
                },
            )
            .await
            .expect_err("recommendations require the login user's recommender UUID");

        assert_eq!(error.kind, super::AutomaticSourceErrorKind::LoginRequired);
    }

    #[tokio::test]
    async fn invalid_candidate_metadata_is_reported_as_an_invalid_response() {
        let server = MockServer::start_async().await;
        server
            .mock_async(|when, then| {
                when.method(POST).path("/api/recommender/popular");
                then.status(200).json_body(serde_json::json!({
                    "works": [{
                        "id": 1700001,
                        "source_id": "",
                        "title": "Missing Work ID",
                        "name": "Fixture circle",
                        "circle": { "name": "Fixture circle" },
                        "has_subtitle": true
                    }],
                    "pagination": { "currentPage": 1, "pageSize": 20, "totalCount": 1 }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let error = service
            .scan_popular(&AutomaticSourceConfigView {
                kind: AutomaticSourceKind::Popular,
                enabled: true,
                top_n: 20,
                page_start: 1,
                page_end: 1,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: false,
                    age_categories: vec![],
                    release_from: None,
                    release_to: None,
                    circles: vec![],
                    voice_actors: vec![],
                    tags: vec![],
                    min_rating: None,
                    min_sales: None,
                    exclusion_rules: vec![],
                },
            })
            .await
            .expect_err("empty Work IDs must not be accepted");

        assert_eq!(error.kind, super::AutomaticSourceErrorKind::InvalidResponse);
    }

    #[tokio::test]
    async fn recommendation_scan_honors_the_same_configured_page_range() {
        let server = MockServer::start_async().await;
        let first = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/recommend-for-user")
                    .header("authorization", "Bearer jwt-user-secret")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "recommenderUuid": "recommender-user-uuid",
                        "page": 1,
                        "pageSize": 5,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [source_work(1800001, "RJ01800001", "Recommendation first")],
                    "pagination": { "currentPage": 1, "pageSize": 5, "totalCount": 2 }
                }));
            })
            .await;
        let second = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/recommend-for-user")
                    .header("authorization", "Bearer jwt-user-secret")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "recommenderUuid": "recommender-user-uuid",
                        "page": 2,
                        "pageSize": 5,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [source_work(1800002, "RJ01800002", "Recommendation second")],
                    "pagination": { "currentPage": 2, "pageSize": 5, "totalCount": 2 }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_recommended(
                &AutomaticSourceConfigView {
                    kind: AutomaticSourceKind::Recommended,
                    enabled: true,
                    top_n: 5,
                    page_start: 1,
                    page_end: 2,
                    filters: crate::api::AutomaticSourceFilterView {
                        subtitle_only: false,
                        age_categories: vec![],
                        release_from: None,
                        release_to: None,
                        circles: vec![],
                        voice_actors: vec![],
                        tags: vec![],
                        min_rating: None,
                        min_sales: None,
                        exclusion_rules: vec![],
                    },
                },
                &crate::account_session::AccountCredentials {
                    token: "jwt-user-secret".to_owned(),
                    recommender_uuid: Some("recommender-user-uuid".to_owned()),
                },
            )
            .await
            .expect("recommendation page range should be scanned");

        first.assert_async().await;
        second.assert_async().await;
        assert_eq!(candidates.len(), 2);
    }

    #[tokio::test]
    async fn top_n_stops_page_requests_at_the_explicit_boundary() {
        let server = MockServer::start_async().await;
        server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/popular")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "page": 1,
                        "pageSize": 3,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [
                        source_work(1700001, "RJ01700001", "First"),
                        source_work(1700002, "RJ01700002", "Second"),
                        source_work(1700003, "RJ01700003", "Third")
                    ],
                    "pagination": { "currentPage": 1, "pageSize": 3, "totalCount": 100 }
                }));
            })
            .await;
        let second_page = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/popular")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "page": 2,
                        "pageSize": 3,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [],
                    "pagination": { "currentPage": 2, "pageSize": 3, "totalCount": 100 }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_popular(&AutomaticSourceConfigView {
                kind: AutomaticSourceKind::Popular,
                enabled: true,
                top_n: 3,
                page_start: 1,
                page_end: 3,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: false,
                    age_categories: vec![],
                    release_from: None,
                    release_to: None,
                    circles: vec![],
                    voice_actors: vec![],
                    tags: vec![],
                    min_rating: None,
                    min_sales: None,
                    exclusion_rules: vec![],
                },
            })
            .await
            .expect("Top N should cap the scan");

        assert_eq!(candidates.len(), 3);
        second_page.assert_calls_async(0).await;
    }

    #[tokio::test]
    async fn source_scan_applies_subtitle_and_every_configured_metadata_filter_locally() {
        let server = MockServer::start_async().await;
        let popular = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/popular")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "page": 1,
                        "pageSize": 20,
                        "subtitle": 1,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [
                        filtered_work(1, "RJ00000001", "pass", true, "r15", "2026-06-01", "Target circle", "Target VA", "Target tag", 4.8, 2000),
                        filtered_work(2, "RJ00000002", "no subtitle", false, "r15", "2026-06-01", "Target circle", "Target VA", "Target tag", 4.8, 2000),
                        filtered_work(3, "RJ00000003", "wrong age", true, "adult", "2026-06-01", "Target circle", "Target VA", "Target tag", 4.8, 2000),
                        filtered_work(4, "RJ00000004", "wrong release", true, "r15", "2025-12-31", "Target circle", "Target VA", "Target tag", 4.8, 2000),
                        filtered_work(5, "RJ00000005", "wrong circle", true, "r15", "2026-06-01", "Other circle", "Target VA", "Target tag", 4.8, 2000),
                        filtered_work(6, "RJ00000006", "wrong va", true, "r15", "2026-06-01", "Target circle", "Other VA", "Target tag", 4.8, 2000),
                        filtered_work(7, "RJ00000007", "wrong tag", true, "r15", "2026-06-01", "Target circle", "Target VA", "Other tag", 4.8, 2000),
                        filtered_work(8, "RJ00000008", "low rating", true, "r15", "2026-06-01", "Target circle", "Target VA", "Target tag", 4.4, 2000),
                        filtered_work(9, "RJ00000009", "low sales", true, "r15", "2026-06-01", "Target circle", "Target VA", "Target tag", 4.8, 999)
                    ],
                    "pagination": { "currentPage": 1, "pageSize": 20, "totalCount": 9 }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_popular(&AutomaticSourceConfigView {
                kind: AutomaticSourceKind::Popular,
                enabled: true,
                top_n: 20,
                page_start: 1,
                page_end: 1,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: true,
                    age_categories: vec!["r15".to_owned()],
                    release_from: Some("2026-01-01".to_owned()),
                    release_to: Some("2026-12-31".to_owned()),
                    circles: vec!["Target circle".to_owned()],
                    voice_actors: vec!["Target VA".to_owned()],
                    tags: vec!["Target tag".to_owned()],
                    min_rating: Some(4.5),
                    min_sales: Some(1000),
                    exclusion_rules: vec![],
                },
            })
            .await
            .expect("popular scan should return both included and filtered candidates");

        popular.assert_async().await;
        assert!(candidates[0].included);
        assert!(candidates[0].filter_reasons.is_empty());
        let expected = [
            CandidateFilterKind::Subtitle,
            CandidateFilterKind::Age,
            CandidateFilterKind::ReleaseDate,
            CandidateFilterKind::Circle,
            CandidateFilterKind::VoiceActor,
            CandidateFilterKind::Tag,
            CandidateFilterKind::Rating,
            CandidateFilterKind::Sales,
        ];
        for (candidate, kind) in candidates[1..].iter().zip(expected) {
            assert!(
                !candidate.included,
                "{} should be filtered",
                candidate.title
            );
            assert_eq!(candidate.filter_reasons.len(), 1);
            assert_eq!(candidate.filter_reasons[0].kind, kind);
        }
    }

    fn filtered_work(
        id: u64,
        source_id: &str,
        title: &str,
        has_subtitle: bool,
        age: &str,
        release: &str,
        circle: &str,
        va: &str,
        tag: &str,
        rating: f64,
        sales: u64,
    ) -> serde_json::Value {
        serde_json::json!({
            "id": id,
            "source_id": source_id,
            "title": title,
            "name": circle,
            "circle": { "id": id + 100, "name": circle },
            "release": release,
            "create_date": "2026-10-11",
            "age_category_string": age,
            "has_subtitle": has_subtitle,
            "duration": 603,
            "price": 1320,
            "dl_count": sales,
            "rate_average_2dp": rating,
            "review_count": 6,
            "mainCoverUrl": "https://fixture.invalid/cover.jpg",
            "tags": [{ "id": id + 200, "name": tag }],
            "vas": [{ "id": format!("va-{id}"), "name": va }]
        })
    }

    #[tokio::test]
    async fn popular_scan_fetches_every_configured_page_until_top_n_is_reached() {
        let server = MockServer::start_async().await;
        let first = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/popular")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "page": 1,
                        "pageSize": 5,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [
                        source_work(1700001, "RJ01700001", "First"),
                        source_work(1700002, "RJ01700002", "Second")
                    ],
                    "pagination": { "currentPage": 1, "pageSize": 5, "totalCount": 7 }
                }));
            })
            .await;
        let second = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/popular")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "page": 2,
                        "pageSize": 5,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [
                        source_work(1700003, "RJ01700003", "Third")
                    ],
                    "pagination": { "currentPage": 2, "pageSize": 5, "totalCount": 7 }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_popular(&AutomaticSourceConfigView {
                kind: AutomaticSourceKind::Popular,
                enabled: true,
                top_n: 5,
                page_start: 1,
                page_end: 2,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: false,
                    age_categories: vec![],
                    release_from: None,
                    release_to: None,
                    circles: vec![],
                    voice_actors: vec![],
                    tags: vec![],
                    min_rating: None,
                    min_sales: None,
                    exclusion_rules: vec![],
                },
            })
            .await
            .expect("both configured pages should be read");

        first.assert_async().await;
        second.assert_async().await;
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.work_id.as_str())
                .collect::<Vec<_>>(),
            vec!["RJ01700001", "RJ01700002", "RJ01700003"]
        );
    }

    fn search_work(
        id: u64,
        source_id: &str,
        title: &str,
        has_subtitle: bool,
        release: &str,
    ) -> serde_json::Value {
        serde_json::json!({
            "id": id,
            "source_id": source_id,
            "title": title,
            "name": "HONEY NOIR",
            "circle": { "id": 1004347, "name": "HONEY NOIR" },
            "release": release,
            "create_date": "2026-10-11",
            "age_category_string": "adult",
            "has_subtitle": has_subtitle,
            "duration": 3600,
            "price": 1000,
            "dl_count": 1000,
            "rate_average_2dp": 4.8,
            "review_count": 2,
            "mainCoverUrl": "https://fixture.invalid/cover.jpg",
            "tags": [{ "id": 222, "name": "tag/one" }],
            "vas": [{ "id": "va-fixture", "name": "Fixture VA" }]
        })
    }

    fn playlist_work(id: u64, source_id: &str, title: &str) -> serde_json::Value {
        serde_json::json!({
            "id": id,
            "source_id": source_id,
            "title": title,
            "name": "Fixture circle",
            "circle": { "id": 1004347, "name": "Fixture circle" },
            "release": "2026-08-29",
            "create_date": "2026-10-11",
            "age_category_string": "r15",
            "has_subtitle": true,
            "duration": 603,
            "price": 1320,
            "dl_count": 7960,
            "rate_average_2dp": 4.87,
            "review_count": 6,
            "mainCoverUrl": "https://fixture.invalid/cover.jpg",
            "tags": [],
            "vas": []
        })
    }

    fn source_work(id: u64, source_id: &str, title: &str) -> serde_json::Value {
        serde_json::json!({
            "id": id,
            "source_id": source_id,
            "title": title,
            "name": "Fixture circle",
            "circle": { "id": 1004347, "name": "Fixture circle" },
            "release": "2026-08-29",
            "create_date": "2026-10-11",
            "age_category_string": "r15",
            "has_subtitle": true,
            "duration": 603,
            "price": 1320,
            "dl_count": 7960,
            "rate_average_2dp": 4.87,
            "review_count": 6,
            "mainCoverUrl": "https://fixture.invalid/cover.jpg",
            "tags": [],
            "vas": []
        })
    }

    #[tokio::test]
    async fn recommendation_scan_uses_the_logged_in_jwt_and_recommender_uuid() {
        let server = MockServer::start_async().await;
        let recommendation = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/recommend-for-user")
                    .header("authorization", "Bearer jwt-user-secret")
                    .header("referer", "https://asmr.one/")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "recommenderUuid": "recommender-user-uuid",
                        "page": 2,
                        "pageSize": 100,
                        "subtitle": 1,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).json_body(serde_json::json!({
                    "works": [],
                    "pagination": {
                        "currentPage": 2,
                        "pageSize": 100,
                        "totalCount": 100
                    }
                }));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_recommended(
                &AutomaticSourceConfigView {
                    kind: AutomaticSourceKind::Recommended,
                    enabled: true,
                    top_n: 100,
                    page_start: 2,
                    page_end: 2,
                    filters: crate::api::AutomaticSourceFilterView {
                        subtitle_only: true,
                        age_categories: vec![],
                        release_from: None,
                        release_to: None,
                        circles: vec![],
                        voice_actors: vec![],
                        tags: vec![],
                        min_rating: None,
                        min_sales: None,
                        exclusion_rules: vec![],
                    },
                },
                &crate::account_session::AccountCredentials {
                    token: "jwt-user-secret".to_owned(),
                    recommender_uuid: Some("recommender-user-uuid".to_owned()),
                },
            )
            .await
            .expect("authenticated recommendation scan should succeed");

        recommendation.assert_async().await;
        assert!(candidates.is_empty());
    }

    #[tokio::test]
    async fn popular_scan_posts_the_read_only_contract_without_authorization() {
        let server = MockServer::start_async().await;
        let popular = server
            .mock_async(|when, then| {
                when.method(POST)
                    .path("/api/recommender/popular")
                    .header("accept", "application/json")
                    .header("referer", "https://asmr.one/")
                    .header_missing("authorization")
                    .json_body(serde_json::json!({
                        "keyword": " ",
                        "page": 1,
                        "pageSize": 20,
                        "subtitle": 0,
                        "localSubtitledWorks": [],
                        "withPlaylistStatus": []
                    }));
                then.status(200).body(include_str!(
                    "../tests/fixtures/automatic_sources/popular_page.json"
                ));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_popular(&AutomaticSourceConfigView {
                kind: AutomaticSourceKind::Popular,
                enabled: true,
                top_n: 20,
                page_start: 1,
                page_end: 1,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: false,
                    age_categories: vec![],
                    release_from: None,
                    release_to: None,
                    circles: vec![],
                    voice_actors: vec![],
                    tags: vec![],
                    min_rating: None,
                    min_sales: None,
                    exclusion_rules: vec![],
                },
            })
            .await
            .expect("popular scan should succeed");

        popular.assert_async().await;
        assert_eq!(candidates.len(), 1);
        let candidate = &candidates[0];
        assert_eq!(candidate.work_id, "RJ01700554");
        assert_eq!(candidate.title, "Fixture popular work");
        assert_eq!(candidate.circle, "Fixture circle");
        assert_eq!(
            candidate.cover_url,
            "https://fixture.invalid/api/cover/1700554.jpg?type=main"
        );
        assert!(candidate.has_subtitle);
        assert_eq!(candidate.release_date.as_deref(), Some("2026-08-29"));
        assert_eq!(candidate.age_category.as_deref(), Some("r15"));
        assert_eq!(candidate.rating, Some(4.87));
        assert_eq!(candidate.download_count, Some(7960));
        assert_eq!(candidate.tags, vec!["耳舐め"]);
        assert_eq!(candidate.voice_actors, vec!["Fixture VA"]);
        assert!(candidate.included);
        assert!(candidate.filter_reasons.is_empty());
    }

    #[tokio::test]
    async fn all_works_scan_reads_the_newest_first_public_works_page() {
        let server = MockServer::start_async().await;
        let all_works = server
            .mock_async(|when, then| {
                when.method(GET)
                    .path("/api/works")
                    .query_param("order", "release")
                    .query_param("sort", "desc")
                    .query_param("page", "2")
                    .query_param("pageSize", "20")
                    .query_param("subtitle", "1")
                    .header("accept", "application/json")
                    .header("referer", "https://asmr.one/")
                    .header_missing("authorization");
                then.status(200).body(include_str!(
                    "../tests/fixtures/automatic_sources/popular_page.json"
                ));
            })
            .await;

        let service = HttpAutomaticSourceService::new(format!("{}/api", server.base_url()));
        let candidates = service
            .scan_all_works(&AutomaticSourceConfigView {
                kind: AutomaticSourceKind::AllWorks,
                enabled: true,
                top_n: 20,
                page_start: 2,
                page_end: 2,
                filters: crate::api::AutomaticSourceFilterView {
                    subtitle_only: true,
                    ..crate::api::AutomaticSourceFilterView::default()
                },
            })
            .await
            .expect("all works scan should succeed");

        all_works.assert_async().await;
        assert_eq!(candidates.len(), 1);
        assert_eq!(candidates[0].work_id, "RJ01700554");
        assert!(candidates[0].included);
    }
}
