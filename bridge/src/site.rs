//! Profile controls are anchored to the actual visible document. Return only
//! aggregate cookie counts, never names, values or other sites' permission data.
use crate::web::{Notice, is_http};
use serde::Deserialize;
use serde_json::{Value, json};
use std::sync::mpsc::Sender;
use url::Url;
use webview2_com::{
    GetCookiesCompletedHandler, GetNonDefaultPermissionSettingsCompletedHandler,
    Microsoft::Web::WebView2::Win32::*, SetPermissionStateCompletedHandler, take_pwstr,
};
use windows::core::{HSTRING, Interface, PWSTR};
use wry::{WebView, WebViewExtWindows};

const KINDS: [(&str, COREWEBVIEW2_PERMISSION_KIND); 6] = [
    ("microphone", COREWEBVIEW2_PERMISSION_KIND_MICROPHONE),
    ("camera", COREWEBVIEW2_PERMISSION_KIND_CAMERA),
    ("location", COREWEBVIEW2_PERMISSION_KIND_GEOLOCATION),
    ("notifications", COREWEBVIEW2_PERMISSION_KIND_NOTIFICATIONS),
    ("clipboard", COREWEBVIEW2_PERMISSION_KIND_CLIPBOARD_READ),
    (
        "downloads",
        COREWEBVIEW2_PERMISSION_KIND_MULTIPLE_AUTOMATIC_DOWNLOADS,
    ),
];

#[derive(Deserialize)]
struct Request {
    source: u32,
    url: String,
    ticket: u32,
    operation: String,
    #[serde(default)]
    kind: String,
    #[serde(default)]
    state: String,
    #[serde(default)]
    confirm: bool,
}
impl Request {
    fn validate(&self, id: u32, address: &str) -> Result<String, String> {
        if self.source != id || self.url != address || !is_http(address) || self.ticket == 0 {
            return Err("The page changed. Open site controls again.".into());
        }
        Ok(Url::parse(address)
            .map_err(|_| "Invalid site.")?
            .origin()
            .ascii_serialization())
    }
    fn permission(
        &self,
        site: &str,
    ) -> Result<(COREWEBVIEW2_PERMISSION_KIND, COREWEBVIEW2_PERMISSION_STATE), String> {
        let (_, kind) = KINDS
            .iter()
            .find(|(name, _)| self.kind == *name)
            .ok_or("Unknown permission.")?;
        let state = match self.state.as_str() {
            "default" => COREWEBVIEW2_PERMISSION_STATE_DEFAULT,
            "block" => COREWEBVIEW2_PERMISSION_STATE_DENY,
            "allow" if self.confirm && site.starts_with("https://") => {
                COREWEBVIEW2_PERMISSION_STATE_ALLOW
            }
            "allow" => return Err("Confirm this permission for an HTTPS site first.".into()),
            _ => return Err("Unknown permission setting.".into()),
        };
        Ok((*kind, state))
    }
}

fn read_states(
    list: &ICoreWebView2PermissionSettingCollectionView,
    site: &str,
) -> windows::core::Result<Value> {
    let mut out = json!({});
    // SAFETY: owned by the UI callback for the duration of this function.
    unsafe {
        let mut count = 0;
        list.Count(&mut count)?;
        for n in 0..count {
            let item = list.GetValueAtIndex(n)?;
            let mut address = PWSTR::null();
            item.PermissionOrigin(&mut address)?;
            if !Url::parse(&take_pwstr(address))
                .is_ok_and(|p| p.origin().ascii_serialization() == site)
            {
                continue;
            }
            let mut kind = Default::default();
            let mut state = Default::default();
            item.PermissionKind(&mut kind)?;
            item.PermissionState(&mut state)?;
            if let Some((label, _)) = KINDS.iter().find(|(_, k)| *k == kind) {
                out[*label] = json!(match state {
                    COREWEBVIEW2_PERMISSION_STATE_ALLOW => "allow",
                    COREWEBVIEW2_PERMISSION_STATE_DENY => "block",
                    _ => "default",
                });
            }
        }
    }
    Ok(out)
}

fn cookies(
    manager: &ICoreWebView2CookieManager,
    list: &ICoreWebView2CookieList,
    clear: bool,
) -> windows::core::Result<u32> {
    let mut count = 0;
    // SAFETY: only the list matched by WebView2 for this document is used.
    // Objects remain in COM, including HttpOnly cookies. Drop results promptly.
    unsafe {
        list.Count(&mut count)?;
        if clear {
            for n in 0..count {
                manager.DeleteCookie(&list.GetValueAtIndex(n)?)?;
            }
        }
    }
    Ok(count)
}

fn send(
    tx: &Sender<Notice>,
    ticket: u32,
    id: u32,
    origin: &str,
    kind: &str,
    result: Option<Value>,
) {
    let _=tx.send(Notice::Site(json!({"cmd":"site_state","ticket":ticket,"source":id,"site":origin,"part":kind,"result":result})));
}

pub(crate) fn run(view: &WebView, id: u32, raw: &str, tx: Sender<Notice>) -> Result<(), String> {
    let request: Request = serde_json::from_str(raw).map_err(|_| "Invalid site control.")?;
    let address = view.url().map_err(|e| e.to_string())?;
    let site = request.validate(id, &address)?;
    let ticket = request.ticket;
    let core = view.webview();
    let show = |e: windows::core::Error| format!("Site controls are unavailable. {e}");
    // SAFETY: only called for the foreground WebView on its owner thread.
    // The handlers send ordinary values back through the browser event queue.
    unsafe {
        match request.operation.as_str() {
            "cookies" | "remove" => {
                let clear = request.operation == "remove";
                if clear && !request.confirm {
                    return Err("Confirm cookie removal for this address.".into());
                }
                let manager = core
                    .cast::<ICoreWebView2_2>()
                    .map_err(show)?
                    .CookieManager()
                    .map_err(show)?;
                let retain = manager.clone();
                let done = GetCookiesCompletedHandler::create(Box::new(move |status, list| {
                    let result = if status.is_ok() {
                        list.and_then(|v| cookies(&retain, &v, clear).ok())
                            .map(|n| json!(n))
                    } else {
                        None
                    };
                    send(
                        &tx,
                        ticket,
                        id,
                        &site,
                        if clear { "removed" } else { "cookies" },
                        result,
                    );
                    Ok(())
                }));
                manager
                    .GetCookies(&HSTRING::from(address), &done)
                    .map_err(show)
            }
            "permissions" | "set" => {
                let profile: ICoreWebView2Profile4 = core
                    .cast::<ICoreWebView2_13>()
                    .map_err(show)?
                    .Profile()
                    .map_err(show)?
                    .cast()
                    .map_err(show)?;
                if request.operation == "set" {
                    let (kind, state) = request.permission(&site)?;
                    let origin = HSTRING::from(&site);
                    let done =
                        SetPermissionStateCompletedHandler::create(Box::new(move |status| {
                            send(
                                &tx,
                                ticket,
                                id,
                                &site,
                                "set",
                                status.is_ok().then_some(json!(true)),
                            );
                            Ok(())
                        }));
                    profile
                        .SetPermissionState(kind, &origin, state, &done)
                        .map_err(show)
                } else {
                    let done = GetNonDefaultPermissionSettingsCompletedHandler::create(Box::new(
                        move |status, list| {
                            let result = if status.is_ok() {
                                list.and_then(|v| read_states(&v, &site).ok())
                            } else {
                                None
                            };
                            send(&tx, ticket, id, &site, "permissions", result);
                            Ok(())
                        },
                    ));
                    profile.GetNonDefaultPermissionSettings(&done).map_err(show)
                }
            }
            _ => Err("Invalid site operation.".into()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn req(url: &str) -> Request {
        Request {
            source: 7,
            url: url.into(),
            ticket: 13,
            operation: "set".into(),
            kind: "microphone".into(),
            state: "allow".into(),
            confirm: false,
        }
    }
    #[test]
    fn authoritative_site_matches_tab_and_live_document() {
        let r = req("https://example.org:4173/test?draft");
        assert_eq!(r.validate(7, &r.url).unwrap(), "https://example.org:4173");
        assert!(r.validate(8, &r.url).is_err());
        assert!(r.validate(7, "https://example.org:4173/another").is_err());
        for url in [
            "file:///C:/a",
            "data:text/plain,q",
            "about:blank",
            "https://user@example.org/",
            "http://x:y@host/",
        ] {
            assert!(req(url).validate(7, url).is_err())
        }
    }
    #[test]
    fn granting_requires_explicit_confirmation_and_https() {
        let mut r = req("https://example.org/");
        let site = r.validate(7, &r.url).unwrap();
        assert!(r.permission(&site).is_err());
        r.confirm = true;
        assert_eq!(
            r.permission(&site).unwrap().1,
            COREWEBVIEW2_PERMISSION_STATE_ALLOW
        );
        assert!(r.permission("http://example.org").is_err());
        r.state = "block".into();
        assert_eq!(
            r.permission("http://example.org").unwrap().1,
            COREWEBVIEW2_PERMISSION_STATE_DENY
        );
        r.state = "default".into();
        assert_eq!(
            r.permission(&site).unwrap().1,
            COREWEBVIEW2_PERMISSION_STATE_DEFAULT
        );
        r.kind = "not-a-kind".into();
        assert!(r.permission(&site).is_err());
    }
}
