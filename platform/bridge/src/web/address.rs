//! Address bar parsing and search provider selection.

use std::net::Ipv4Addr;
use url::{Url, form_urlencoded};

/// Search provider selected by the browser settings.
#[derive(Clone, Copy, Default)]
pub(super) enum SearchProvider {
    /// Also used for unrecognized or older saved provider names.
    #[default]
    DuckDuckGo,
    /// Google Search.
    Google,
    /// Microsoft Bing.
    Bing,
    /// Brave Search.
    Brave,
}

impl SearchProvider {
    /// Reads the settings label, including the default used for older settings.
    pub(super) fn from_label(label: &str) -> Self {
        match label {
            "Google" => Self::Google,
            "Bing" => Self::Bing,
            "Brave" => Self::Brave,
            _ => Self::DuckDuckGo,
        }
    }

    /// Encodes the search terms as the provider's `q` query parameter.
    fn search(self, terms: &str) -> String {
        let endpoint = match self {
            Self::DuckDuckGo => "https://duckduckgo.com/",
            Self::Google => "https://www.google.com/search",
            Self::Bing => "https://www.bing.com/search",
            Self::Brave => "https://search.brave.com/search",
        };

        let query = form_urlencoded::Serializer::new(String::new()).append_pair("q", terms).finish();

        format!("{endpoint}?{query}")
    }
}

/// Parses a hosted HTTP(S) address without embedded credentials.
fn parse_http(address: &str) -> Option<Url> {
    Url::parse(address)
        .ok()
        .filter(|url| matches!(url.scheme(), "http" | "https") && url.has_host() && url.username().is_empty() && url.password().is_none())
}

/// Whether the given URL can be opened in a browser tab.
pub fn is_http(address: &str) -> bool {
    parse_http(address).is_some()
}

/// Resolves a typed address or searches for the input with the selected provider.
///
/// # Errors
///
/// The input must contain search terms or a valid HTTP(S) address.
pub(super) fn destination(input: &str, provider: SearchProvider) -> Result<String, String> {
    let input = input.trim();

    if input.is_empty() {
        return Err("Type an address or something to look up.".into());
    }

    if let Some(url) = parse_http(input) {
        return Ok(url.into());
    }

    let host = input.split(['/', '?', '#']).next().unwrap_or_default().to_lowercase();
    let first_label = host.split(':').next().unwrap_or_default();
    let local = first_label == "localhost" || first_label.parse::<Ipv4Addr>().is_ok() || host.starts_with("[::1]");

    let intranet = host.split_once(':').is_some_and(|(label, port)| {
        !label.is_empty()
            && label.chars().all(|character| character.is_ascii_alphanumeric() || character == '-')
            && !matches!(label, "javascript" | "file" | "data" | "mailto" | "about" | "blob")
            && port.parse::<u16>().is_ok()
    });

    let search_operator = matches!(
        first_label,
        "site" | "filetype" | "intitle" | "inurl" | "before" | "after" | "related"
    );

    if input.contains("://")
        || input.contains('\\')
        || (!search_operator && !intranet && !local && host.contains(':') && !first_label.contains('.'))
    {
        return Err("Only HTTP and HTTPS sites can be opened.".into());
    }

    let address = if (local || intranet) && !host.contains(char::is_whitespace) {
        format!("http://{input}")
    } else if !search_operator && host.contains('.') && !host.contains(char::is_whitespace) && !host.contains('@') {
        format!("https://{input}")
    } else {
        return Ok(provider.search(input));
    };

    parse_http(&address)
        .map(String::from)
        .ok_or_else(|| "Check the address and try again.".into())
}

/// Returns the normalized site key used for per-origin zoom preferences.
pub(super) fn origin(address: &str) -> String {
    Url::parse(address)
        .ok()
        .filter(|url| matches!(url.scheme(), "http" | "https") && url.has_host())
        .map(|url| url.origin().ascii_serialization())
        .unwrap_or_default()
}
