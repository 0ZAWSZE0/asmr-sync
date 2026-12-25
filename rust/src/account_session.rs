use std::sync::{Arc, Mutex};

use crate::api::{AccountView, AppError};
use crate::asmr_one::{AsmrOneApi, AsmrOneError, AsmrOneErrorKind};
use crate::credential_vault::CredentialVault;

#[derive(Clone)]
pub(crate) struct AccountCredentials {
    pub(crate) token: String,
    pub(crate) recommender_uuid: Option<String>,
}

pub(crate) struct AccountSession {
    api: Arc<dyn AsmrOneApi>,
    credential_vault: Arc<dyn CredentialVault>,
    view: Mutex<AccountView>,
    credentials: Mutex<Option<AccountCredentials>>,
}

impl AccountSession {
    pub(crate) fn restore(
        api: Arc<dyn AsmrOneApi>,
        credential_vault: Arc<dyn CredentialVault>,
    ) -> Result<(Self, Option<AppError>), AppError> {
        let mut validation_warning = None;
        let (view, credentials) = match credential_vault.read_token()? {
            None => (AccountView::logged_out(), None),
            Some(token) => match api.current_user(&token) {
                Ok(Some(user)) => {
                    let credentials = AccountCredentials {
                        token,
                        recommender_uuid: user.recommender_uuid.clone(),
                    };
                    (AccountView::authenticated(user.name), Some(credentials))
                }
                Ok(None)
                | Err(AsmrOneError {
                    kind: AsmrOneErrorKind::Rejected,
                    ..
                }) => {
                    credential_vault.delete_token()?;
                    (AccountView::login_expired(), None)
                }
                Err(error) => {
                    // A temporary network or upstream failure must not prevent the
                    // portable app from opening. Keep the stored token in the vault
                    // so a later restart can restore the session after connectivity
                    // returns, but require a fresh login for this process.
                    validation_warning = Some(map_api_error(error));
                    (AccountView::logged_out(), None)
                }
            },
        };
        Ok((
            Self {
                api,
                credential_vault,
                view: Mutex::new(view),
                credentials: Mutex::new(credentials),
            },
            validation_warning,
        ))
    }

    pub(crate) fn view(&self) -> AccountView {
        self.view
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone()
    }

    pub(crate) fn login(&self, name: String, password: String) -> Result<AccountView, AppError> {
        if name.trim().is_empty() || password.is_empty() {
            return Err(AppError::new(
                "invalid_credentials",
                "ASMR.one username and password are required.",
            ));
        }

        let session = self
            .api
            .login(name.trim(), &password)
            .map_err(|error| match error.kind {
                AsmrOneErrorKind::Rejected => AppError::new(
                    "invalid_credentials",
                    "The ASMR.one username or password is incorrect.",
                ),
                _ => map_api_error(error),
            })?;
        self.credential_vault.write_token(&session.token)?;
        let view = AccountView::authenticated(session.user.name);
        *self
            .view
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = view.clone();
        *self
            .credentials
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(AccountCredentials {
            token: session.token,
            recommender_uuid: session.user.recommender_uuid,
        });
        Ok(view)
    }

    pub(crate) fn logout(&self) -> Result<AccountView, AppError> {
        self.credential_vault.delete_token()?;
        let view = AccountView::logged_out();
        *self
            .view
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = view.clone();
        *self
            .credentials
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
        Ok(view)
    }

    pub(crate) fn credentials(&self) -> Option<AccountCredentials> {
        self.credentials
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone()
    }

    pub(crate) fn mark_login_expired(&self) -> Result<(), AppError> {
        *self
            .credentials
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
        *self
            .view
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = AccountView::login_expired();
        self.credential_vault.delete_token()
    }
}

fn map_api_error(error: AsmrOneError) -> AppError {
    match error.kind {
        AsmrOneErrorKind::Rejected => {
            AppError::new("login_required", "The ASMR.one session is no longer valid.")
        }
        AsmrOneErrorKind::Unavailable => AppError::new(
            "asmr_one_unavailable",
            format!("Cannot reach ASMR.one: {}", error.detail),
        ),
        AsmrOneErrorKind::InvalidResponse => AppError::new(
            "asmr_one_invalid_response",
            format!("ASMR.one returned an unexpected response: {}", error.detail),
        ),
    }
}
