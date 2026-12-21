use std::{
    ffi::{CStr, CString},
    fs,
    os::unix::fs::MetadataExt,
};

use pam_client2::{Context, ConversationHandler, ErrorCode, Flag};
use zeroize::Zeroizing;

pub fn policy() -> Option<&'static str> {
    ["puffin-bay-lock", "omarchy-lock-password"]
        .into_iter()
        .find(|name| {
            fs::metadata(format!("/etc/pam.d/{name}"))
                .is_ok_and(|file| file.is_file() && file.uid() == 0 && file.mode() & 0o022 == 0)
        })
}

pub fn user() -> Option<String> {
    let uid = uzers::get_current_uid();
    if uid == 0 || uid != uzers::get_effective_uid() {
        return None;
    }
    uzers::get_user_by_uid(uid)?
        .name()
        .to_str()
        .map(str::to_owned)
}

// This is a single-password conversation. A policy that prompts for another
// credential fails closed instead of reusing the password for a second prompt.
struct Password(Option<Zeroizing<Vec<u8>>>);

impl ConversationHandler for Password {
    fn prompt_echo_on(&mut self, _: &CStr) -> Result<CString, ErrorCode> {
        Err(ErrorCode::CONV_ERR)
    }

    fn prompt_echo_off(&mut self, _: &CStr) -> Result<CString, ErrorCode> {
        let password = self.0.take().ok_or(ErrorCode::CONV_ERR)?;
        CString::new(password.as_slice()).map_err(|_| ErrorCode::CONV_ERR)
    }

    fn text_info(&mut self, _: &CStr) {}

    fn error_msg(&mut self, _: &CStr) {}
}

pub fn authenticate(policy: &str, user: &str, password: Zeroizing<Vec<u8>>) -> bool {
    let Ok(mut session) = Context::new(policy, Some(user), Password(Some(password))) else {
        return false;
    };
    let flags = Flag::DISALLOW_NULL_AUTHTOK;
    session.authenticate(flags).is_ok()
        && session.conversation().0.is_none()
        && session.acct_mgmt(flags).is_ok()
        && session.user().is_ok_and(|name| name == user)
}
