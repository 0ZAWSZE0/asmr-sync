use std::time::Duration;

use reqwest::StatusCode;
use reqwest::blocking::Client;
use serde::Deserialize;

pub(crate) const DEFAULT_ASMR_ONE_API_BASE_URL: &str = "https://api.asmr-200.com/api";
const REQUEST_TIMEOUT: Duration = Duration::from_secs(20);

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct UserState {
    pub(crate) name: String,
    pub(crate) recommender_uuid: Option<String>,
}

pub(crate) struct LoginSession {
    pub(crate) token: String,
    pub(crate) user: UserState,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum AsmrOneErrorKind {
    Rejected,
    Unavailable,
    InvalidResponse,
}

#[derive(Debug)]
pub(crate) struct AsmrOneError {
    pub(crate) kind: AsmrOneErrorKind,
    pub(crate) detail: String,
}

impl AsmrOneError {
    fn rejected() -> Self {
        Self {
            kind: AsmrOneErrorKind::Rejected,
            detail: "ASMR.one rejected the credentials or session.".to_owned(),
        }
    }

    fn unavailable(detail: impl Into<String>) -> Self {
        Self {
            kind: AsmrOneErrorKind::Unavailable,
            detail: detail.into(),
        }
    }

    fn invalid_response(detail: impl Into<String>) -> Self {
        Self {
            kind: AsmrOneErrorKind::InvalidResponse,
            detail: detail.into(),
        }
    }
}

pub(crate) trait AsmrOneApi: Send + Sync {
    fn login(&self, name: &str, password: &str) -> Result<LoginSession, AsmrOneError>;
    fn current_user(&self, token: &str) -> Result<Option<UserState>, AsmrOneError>;
}

pub(crate) struct HttpAsmrOneApi {
    client: Client,
    base_url: String,
}

impl HttpAsmrOneApi {
    pub(crate) fn new(base_url: impl Into<String>) -> Self {
        Self {
            client: Client::new(),
            base_url: base_url.into().trim_end_matches('/').to_owned(),
        }
    }

    fn auth_me_url(&self) -> String {
        format!("{}/auth/me", self.base_url)
    }
}

impl AsmrOneApi for HttpAsmrOneApi {
    fn login(&self, name: &str, password: &str) -> Result<LoginSession, AsmrOneError> {
        let response = self
            .client
            .post(self.auth_me_url())
            .timeout(REQUEST_TIMEOUT)
            .json(&LoginRequest { name, password })
            .send()
            .map_err(|error| AsmrOneError::unavailable(error.to_string()))?;

        if !response.status().is_success() {
            return Err(error_for_status(response.status()));
        }

        let payload = response
            .json::<LoginResponse>()
            .map_err(|error| AsmrOneError::invalid_response(error.to_string()))?;
        if payload.token.trim().is_empty() || !payload.user.logged_in {
            return Err(AsmrOneError::invalid_response(
                "The login response did not contain a valid JWT and user.",
            ));
        }
        let user = payload.user.into_user_state()?;
        Ok(LoginSession {
            token: payload.token,
            user,
        })
    }

    fn current_user(&self, token: &str) -> Result<Option<UserState>, AsmrOneError> {
        let response = self
            .client
            .get(self.auth_me_url())
            .timeout(REQUEST_TIMEOUT)
            .bearer_auth(token)
            .send()
            .map_err(|error| AsmrOneError::unavailable(error.to_string()))?;

        if !response.status().is_success() {
            return Err(error_for_status(response.status()));
        }

        let payload = response
            .json::<AuthMeResponse>()
            .map_err(|error| AsmrOneError::invalid_response(error.to_string()))?;
        if !payload.user.logged_in {
            return Ok(None);
        }
        payload.user.into_user_state().map(Some)
    }
}

#[derive(serde::Serialize)]
struct LoginRequest<'a> {
    name: &'a str,
    password: &'a str,
}

#[derive(Deserialize)]
struct LoginResponse {
    token: String,
    user: UserPayload,
}

#[derive(Deserialize)]
struct AuthMeResponse {
    user: UserPayload,
}

#[derive(Deserialize)]
struct UserPayload {
    #[serde(rename = "loggedIn", default)]
    logged_in: bool,
    #[serde(default)]
    name: String,
    #[serde(rename = "recommenderUuid", default)]
    recommender_uuid: Option<String>,
}

impl UserPayload {
    fn into_user_state(self) -> Result<UserState, AsmrOneError> {
        if self.name.trim().is_empty() {
            return Err(AsmrOneError::invalid_response(
                "The ASMR.one user response did not contain a name.",
            ));
        }
        Ok(UserState {
            name: self.name,
            recommender_uuid: self.recommender_uuid,
        })
    }
}

fn error_for_status(status: StatusCode) -> AsmrOneError {
    match status {
        StatusCode::BAD_REQUEST
        | StatusCode::UNAUTHORIZED
        | StatusCode::FORBIDDEN
        | StatusCode::UNPROCESSABLE_ENTITY => AsmrOneError::rejected(),
        _ => AsmrOneError::unavailable(format!("ASMR.one returned HTTP {status}.")),
    }
}
