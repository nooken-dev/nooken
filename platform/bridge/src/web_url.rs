//! Validation shared by saved links and native document views.
use url::Url;

/// Parses a hosted HTTP(S) address without embedded credentials.
pub(crate) fn parse_http(address: &str) -> Option<Url> {
    Url::parse(address)
        .ok()
        .filter(|url| matches!(url.scheme(), "http" | "https") && url.has_host() && url.username().is_empty() && url.password().is_none())
}

/// Whether the given URL can be opened in a browser tab.
pub fn is_http(address: &str) -> bool {
    parse_http(address).is_some()
}
