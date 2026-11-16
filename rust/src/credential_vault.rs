use crate::api::AppError;

pub(crate) const CREDENTIAL_TARGET: &str = "ASMR Sync/ASMR.one JWT";

pub(crate) trait CredentialVault: Send + Sync {
    fn read_token(&self) -> Result<Option<String>, AppError>;
    fn write_token(&self, token: &str) -> Result<(), AppError>;
    fn delete_token(&self) -> Result<(), AppError>;
}

pub(crate) struct PlatformCredentialVault;

impl CredentialVault for PlatformCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        platform_read_token()
    }

    fn write_token(&self, token: &str) -> Result<(), AppError> {
        platform_write_token(token)
    }

    fn delete_token(&self) -> Result<(), AppError> {
        platform_delete_token()
    }
}

#[cfg(windows)]
fn platform_read_token() -> Result<Option<String>, AppError> {
    use std::ptr::null_mut;

    use windows_sys::Win32::Foundation::{ERROR_NOT_FOUND, GetLastError};
    use windows_sys::Win32::Security::Credentials::{
        CRED_TYPE_GENERIC, CREDENTIALW, CredFree, CredReadW,
    };

    let target = wide_string(CREDENTIAL_TARGET);
    let mut credential: *mut CREDENTIALW = null_mut();
    let succeeded = unsafe {
        CredReadW(
            target.as_ptr(),
            CRED_TYPE_GENERIC,
            0,
            &mut credential as *mut *mut CREDENTIALW,
        )
    };
    if succeeded == 0 {
        let error = unsafe { GetLastError() };
        if error == ERROR_NOT_FOUND {
            return Ok(None);
        }
        return Err(credential_error("read", error));
    }

    if credential.is_null() {
        return Err(AppError::new(
            "credential_storage_unavailable",
            "Windows Credential Manager returned an empty credential.",
        ));
    }

    let result = unsafe {
        let entry = &*credential;
        if entry.CredentialBlobSize == 0 || entry.CredentialBlob.is_null() {
            Err(AppError::new(
                "credential_storage_unavailable",
                "The stored ASMR.one token is empty.",
            ))
        } else {
            let bytes =
                std::slice::from_raw_parts(entry.CredentialBlob, entry.CredentialBlobSize as usize);
            String::from_utf8(bytes.to_vec()).map(Some).map_err(|_| {
                AppError::new(
                    "credential_storage_unavailable",
                    "The stored ASMR.one token is not valid UTF-8.",
                )
            })
        }
    };
    unsafe { CredFree(credential.cast()) };
    result
}

#[cfg(windows)]
fn platform_write_token(token: &str) -> Result<(), AppError> {
    use std::ptr::null_mut;

    use windows_sys::Win32::Foundation::GetLastError;
    use windows_sys::Win32::Security::Credentials::{
        CRED_MAX_CREDENTIAL_BLOB_SIZE, CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC, CREDENTIALW,
        CredWriteW,
    };

    if token.is_empty() {
        return Err(AppError::new(
            "credential_storage_unavailable",
            "Cannot store an empty ASMR.one token.",
        ));
    }
    if token.len() > CRED_MAX_CREDENTIAL_BLOB_SIZE as usize {
        return Err(AppError::new(
            "credential_storage_unavailable",
            "The ASMR.one token is too large for Windows Credential Manager.",
        ));
    }

    let mut target = wide_string(CREDENTIAL_TARGET);
    let mut username = wide_string("ASMR.one");
    let mut blob = token.as_bytes().to_vec();
    let credential = CREDENTIALW {
        Flags: 0,
        Type: CRED_TYPE_GENERIC,
        TargetName: target.as_mut_ptr(),
        Comment: null_mut(),
        LastWritten: Default::default(),
        CredentialBlobSize: blob.len() as u32,
        CredentialBlob: blob.as_mut_ptr(),
        Persist: CRED_PERSIST_LOCAL_MACHINE,
        AttributeCount: 0,
        Attributes: null_mut(),
        TargetAlias: null_mut(),
        UserName: username.as_mut_ptr(),
    };
    let succeeded = unsafe { CredWriteW(&credential, 0) };
    if succeeded == 0 {
        return Err(credential_error("write", unsafe { GetLastError() }));
    }
    Ok(())
}

#[cfg(windows)]
fn platform_delete_token() -> Result<(), AppError> {
    use windows_sys::Win32::Foundation::{ERROR_NOT_FOUND, GetLastError};
    use windows_sys::Win32::Security::Credentials::{CRED_TYPE_GENERIC, CredDeleteW};

    let target = wide_string(CREDENTIAL_TARGET);
    let succeeded = unsafe { CredDeleteW(target.as_ptr(), CRED_TYPE_GENERIC, 0) };
    if succeeded != 0 {
        return Ok(());
    }
    let error = unsafe { GetLastError() };
    if error == ERROR_NOT_FOUND {
        Ok(())
    } else {
        Err(credential_error("delete", error))
    }
}

#[cfg(windows)]
fn wide_string(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

#[cfg(windows)]
fn credential_error(operation: &str, error: u32) -> AppError {
    AppError::new(
        "credential_storage_unavailable",
        format!("Windows Credential Manager {operation} failed with error {error}."),
    )
}

#[cfg(not(windows))]
fn platform_read_token() -> Result<Option<String>, AppError> {
    Err(unsupported_platform())
}

#[cfg(not(windows))]
fn platform_write_token(_token: &str) -> Result<(), AppError> {
    Err(unsupported_platform())
}

#[cfg(not(windows))]
fn platform_delete_token() -> Result<(), AppError> {
    Err(unsupported_platform())
}

#[cfg(not(windows))]
fn unsupported_platform() -> AppError {
    AppError::new(
        "credential_storage_unavailable",
        "Windows Credential Manager is only available on Windows.",
    )
}
