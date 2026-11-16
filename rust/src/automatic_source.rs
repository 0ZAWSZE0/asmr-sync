use async_trait::async_trait;
use reqwest::Url;
use serde::Deserialize;

use crate::api::{AutomaticSourceConfigView, CandidateFilterKind, CandidateFilterReasonView};

pub(crate) const DEFAULT_AUTOMATIC_SOURCE_BASE_URL: &str = "https://api.asmr.one/api/";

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
    QueryInvalid,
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

    async fn scan_recommended(
        &self,
        config: &AutomaticSourceConfigView,
        credentials: &crate::account_session::AccountCredentials,
    ) -> Result<Vec<SourceCandidate>, AutomaticSourceError>;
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
                401 | 403 if bearer.is_some() => AutomaticSourceError {
                    kind: AutomaticSourceErrorKind::LoginRequired,
                    detail: format!("ASMR.one rejected the account session (HTTP {status})."),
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
                subtitle: i32::from(config.subtitle_only),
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
        apply_metadata_filters(config, &mut candidates);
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
                subtitle: i32::from(config.subtitle_only),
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
        apply_metadata_filters(config, &mut candidates);
        Ok(candidates)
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

#[derive(Debug, Deserialize)]
struct ApiWorkPage {
    works: Vec<ApiSourceWork>,
    pagination: ApiPagination,
}

#[derive(Debug, Deserialize)]
struct ApiPagination {
    #[serde(rename = "currentPage")]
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

fn apply_metadata_filters(config: &AutomaticSourceConfigView, candidates: &mut [SourceCandidate]) {
    let age_categories = normalized_tokens(&config.age_categories);
    let circles = normalized_tokens(&config.circles);
    let voice_actors = normalized_tokens(&config.voice_actors);
    let tags = normalized_tokens(&config.tags);
    for candidate in candidates {
        let mut reasons = Vec::new();
        if config.subtitle_only && !candidate.has_subtitle {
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
        if config.release_from.is_some() || config.release_to.is_some() {
            let release = candidate.release_date.as_deref();
            let outside_from = config
                .release_from
                .as_deref()
                .is_some_and(|from| release.is_none_or(|value| value < from));
            let outside_to = config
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
        if let Some(min_rating) = config.min_rating {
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
        if let Some(min_sales) = config.min_sales {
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
}
