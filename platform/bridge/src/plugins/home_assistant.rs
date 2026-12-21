//! Optional Home Assistant REST adapter. Only the trusted pairing form provides
//! a URL. Every later request uses the endpoint stored with its credential.
//! No scans, automatic commands, redirects, scripts or generic service routes.
use crate::jobs::Context;
use serde_json::{Value, json};
use std::{collections::HashSet, net::IpAddr, path::Path, sync::Mutex, time::Duration};
use ureq::{
    Agent,
    tls::{RootCerts, TlsConfig, TlsProvider},
    unversioned::{
        resolver::{DefaultResolver, ResolvedSocketAddrs, Resolver},
        transport::{DefaultConnector, NextTimeout},
    },
};
use url::{Host, Url};
#[cfg(windows)]
use windows::{
    Win32::{
        Foundation::ERROR_NOT_FOUND,
        Security::Credentials::{
            CRED_MAX_CREDENTIAL_BLOB_SIZE, CRED_PERSIST_LOCAL_MACHINE, CRED_PERSIST_SESSION,
            CRED_TYPE_GENERIC, CREDENTIALW, CredDeleteW, CredFree, CredReadW, CredWriteW,
        },
    },
    core::{HSTRING, PWSTR},
};
#[cfg(windows)]
use zeroize::Zeroize;
use zeroize::Zeroizing;

const INVALID_ADDRESS: &str =
    "Enter a Home Assistant base URL, such as https://ha.example.org or http://192.168.1.12:8123.";
const PRIVATE_ONLY: &str =
    "HTTP needs a private LAN address or a .local hostname. Use HTTPS for remote access.";
const BAD_SECRET: &str = "Paste a long-lived access token from your Home Assistant profile.";
#[cfg(windows)]
const STORAGE: &str =
    "Windows Credential Manager is unavailable. Check your Windows sign-in and try again.";
#[cfg(target_os = "linux")]
const STORAGE: &str = "The local Home Assistant credential store is unavailable. Check your user configuration directory.";
#[cfg(windows)]
const MAX_CREDENTIAL_BYTES: usize = CRED_MAX_CREDENTIAL_BLOB_SIZE as usize;
#[cfg(target_os = "linux")]
const MAX_CREDENTIAL_BYTES: usize = 2560;
const NOT_PAIRED: &str = "Connect Home Assistant first.";
const STALE: &str = "This connection has changed. Reopen Home Assistant.";
const UNREADABLE: &str =
    "Home Assistant returned an unexpected response. Check the server address.";
const UNKNOWN: &str = "Choose a single Home Assistant light or fan.";
const OFFLINE: &str =
    "Home Assistant is offline or unreachable. Check the address, network and certificate.";
const LOST: &str = "The change could not be verified. Refresh before trying again.";
const INVALID_STORED: &str = "The saved connection is unreadable. Disconnect it and pair again.";
const AUTH: &str =
    "Home Assistant rejected this token. Check its permissions or reconnect with a new token.";
const NOT_FOUND: &str = "This Home Assistant address or device was not found.";
const NO_DEVICE: &str = "This device is unavailable. Refresh to check it again.";
const CANCELLED: &str = "The Home Assistant request was cancelled.";
const READ_LIMIT: u64 = 16 * 1024 * 1024;
static REQUEST: Mutex<()> = Mutex::new(());

fn lan(ip: IpAddr) -> bool {
    match ip.to_canonical() {
        IpAddr::V4(v) => v.is_private() || v.is_loopback(),
        IpAddr::V6(v) => v.is_unique_local() || v.is_loopback(),
    }
}

fn endpoint(input: &str) -> Result<Url, String> {
    let raw = input.trim();
    let suffix = raw.split_once("://").ok_or(INVALID_ADDRESS)?.1;
    if raw.len() > 512
        || raw.chars().any(|c| c.is_control() || c.is_whitespace())
        || suffix.is_empty()
        || suffix.contains(['@', '\\', '?', '#', '%'])
        || suffix.strip_suffix('/').unwrap_or(suffix).contains('/')
    {
        return Err(INVALID_ADDRESS.into());
    }
    let url = Url::parse(raw).map_err(|_| INVALID_ADDRESS)?;
    if !matches!(url.scheme(), "http" | "https")
        || url.port() == Some(0)
        || !url.username().is_empty()
        || url.password().is_some()
        || url.query().is_some()
        || url.fragment().is_some()
        || url.path() != "/"
    {
        return Err(INVALID_ADDRESS.into());
    }
    let host = url.host().ok_or(INVALID_ADDRESS)?;
    if url.scheme() == "http"
        && !match host {
            Host::Ipv4(ip) => lan(ip.into()),
            Host::Ipv6(ip) => lan(ip.into()),
            Host::Domain(domain) => domain == "localhost" || domain.ends_with(".local"),
        }
    {
        return Err(PRIVATE_ONLY.into());
    }
    Ok(url)
}

// Validate the socket addresses the connector actually receives. A .local
// hostname must never resolve to an external address over plaintext HTTP.
#[derive(Debug)]
struct LocalHttp;
impl Resolver for LocalHttp {
    fn resolve(
        &self,
        uri: &ureq::http::Uri,
        config: &ureq::config::Config,
        timeout: NextTimeout,
    ) -> Result<ResolvedSocketAddrs, ureq::Error> {
        let addrs = DefaultResolver::default().resolve(uri, config, timeout)?;
        if uri.scheme_str() == Some("http") && addrs.iter().any(|a| !lan(a.ip())) {
            return Err(ureq::Error::HostNotFound);
        }
        Ok(addrs)
    }
}

fn client() -> Agent {
    #[cfg(windows)]
    let provider = TlsProvider::NativeTls;
    #[cfg(target_os = "linux")]
    let provider = TlsProvider::Rustls;
    let config = Agent::config_builder()
        .timeout_global(Some(Duration::from_millis(4600)))
        .timeout_connect(Some(Duration::from_millis(2600)))
        .proxy(None)
        .max_redirects(0)
        .tls_config(
            TlsConfig::builder()
                .provider(provider)
                .root_certs(RootCerts::PlatformVerifier)
                .build(),
        )
        .build();
    Agent::with_parts(config, DefaultConnector::default(), LocalHttp)
}

struct Pair {
    base: Url,
    token: Zeroizing<String>,
}

impl Pair {
    fn new(base: &str, token: &str) -> Result<Self, String> {
        let base = endpoint(base)?;
        if !(16..=2048).contains(&token.len())
            || base.as_str().len() + 1 + token.len() > MAX_CREDENTIAL_BYTES
            || !token
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"-_.~+/=".contains(&c))
            || base.as_str().contains(token)
        {
            return Err(BAD_SECRET.into());
        }
        Ok(Self {
            base,
            token: Zeroizing::new(token.to_owned()),
        })
    }
    fn site(&self) -> String {
        blake3::hash(self.base.as_str().as_bytes())
            .to_hex()
            .to_string()
    }
    fn summary(&self) -> Value {
        json!({"paired":true,"url":self.base.as_str().trim_end_matches('/'),"site":self.site()})
    }

    // Store the endpoint with the token so save data cannot redirect it.
    fn encode(&self) -> Zeroizing<Vec<u8>> {
        Zeroizing::new(format!("{}\n{}", self.base, *self.token).into_bytes())
    }

    fn decode(bytes: &[u8]) -> Result<Self, String> {
        std::str::from_utf8(bytes)
            .ok()
            .and_then(|blob| blob.split_once('\n'))
            .and_then(|(url, token)| Pair::new(url, token).ok())
            .ok_or_else(|| INVALID_STORED.into())
    }
}

struct Account {
    #[cfg(windows)]
    target: HSTRING,
    #[cfg(target_os = "linux")]
    path: std::path::PathBuf,
    fixture: bool,
}
#[cfg(windows)]
struct Credential(*mut CREDENTIALW);
#[cfg(windows)]
impl Drop for Credential {
    fn drop(&mut self) {
        // SAFETY: CredReadW allocates exactly one buffer and requires CredFree.
        unsafe {
            CredFree(self.0.cast());
        }
    }
}

impl Account {
    fn for_root(root: &Path) -> Result<Self, String> {
        if !root.is_absolute() {
            return Err("Open an island before pairing.".into());
        }
        let root = root
            .canonicalize()
            .map_err(|_| "The island directory is unavailable.")?;
        let fingerprint = blake3::hash(root.as_os_str().as_encoded_bytes()).to_hex();
        let fixture = cfg!(test)
            || root
                .file_name()
                .and_then(|s| s.to_str())
                .is_some_and(|s| s.starts_with("PuffinBayHomeFixture-"));
        #[cfg(windows)]
        {
            let label = if fixture {
                "PuffinBay.Test.HomeAssistant"
            } else {
                "PuffinBay.HomeAssistant"
            };
            Ok(Self {
                target: HSTRING::from(format!("{label}/{fingerprint}")),
                fixture,
            })
        }
        #[cfg(target_os = "linux")]
        {
            let directory = if fixture {
                root.with_file_name(format!(".puffin-home-assistant-test-{fingerprint}"))
            } else {
                dirs::config_dir()
                    .ok_or(STORAGE)?
                    .join("puffin-bay-home-assistant")
            };
            Ok(Self {
                path: directory.join(fingerprint.as_str()),
                fixture,
            })
        }
    }
}

#[cfg(windows)]
impl Account {
    fn save(&self, pair: &Pair) -> Result<(), String> {
        let mut blob = pair.encode();
        let user = HSTRING::from(if self.fixture {
            "Puffin Bay fixture"
        } else {
            "Puffin Bay"
        });
        let entry = CREDENTIALW {
            Type: CRED_TYPE_GENERIC,
            TargetName: PWSTR(self.target.as_ptr().cast_mut()),
            CredentialBlob: blob.as_mut_ptr(),
            CredentialBlobSize: blob.len() as u32,
            Persist: if self.fixture {
                CRED_PERSIST_SESSION
            } else {
                CRED_PERSIST_LOCAL_MACHINE
            },
            UserName: PWSTR(user.as_ptr().cast_mut()),
            ..Default::default()
        };
        // SAFETY: all pointers remain valid for this synchronous call.
        unsafe { CredWriteW(&entry, 0) }.map_err(|_| STORAGE.to_owned())
    }

    fn read(&self) -> Result<Option<Pair>, String> {
        let mut ptr = std::ptr::null_mut();
        // SAFETY: a successful read returns a new allocation owned by this
        // method. We retain the guard until the blob has been copied and cleared.
        match unsafe { CredReadW(&self.target, CRED_TYPE_GENERIC, None, &mut ptr) } {
            Ok(()) if !ptr.is_null() => {}
            Err(e) if e.code() == ERROR_NOT_FOUND.to_hresult() => return Ok(None),
            _ => return Err(STORAGE.into()),
        }
        let allocation = Credential(ptr);
        // SAFETY: CredReadW provides the size and data in the owned allocation.
        let c = unsafe { &*allocation.0 };
        if c.CredentialBlob.is_null()
            || c.CredentialBlobSize == 0
            || c.CredentialBlobSize > CRED_MAX_CREDENTIAL_BLOB_SIZE
        {
            return Err(INVALID_STORED.into());
        }
        let bytes = unsafe {
            std::slice::from_raw_parts_mut(c.CredentialBlob, c.CredentialBlobSize as usize)
        };
        let pair = Pair::decode(bytes);
        bytes.zeroize();
        pair.map(Some)
    }
    fn forget(&self) -> Result<(), String> {
        // SAFETY: target names are derived only from this island's directory.
        match unsafe { CredDeleteW(&self.target, CRED_TYPE_GENERIC, None) } {
            Ok(()) => Ok(()),
            Err(e) if e.code() == ERROR_NOT_FOUND.to_hresult() => Ok(()),
            Err(_) => Err(STORAGE.into()),
        }
    }
}

#[cfg(target_os = "linux")]
#[path = "home_assistant/linux.rs"]
mod linux;

fn failure(err: ureq::Error) -> String {
    match err {
        ureq::Error::StatusCode(401 | 403) => AUTH,
        ureq::Error::StatusCode(404) => NOT_FOUND,
        ureq::Error::StatusCode(400 | 405 | 422) => "Home Assistant did not accept this action.",
        ureq::Error::StatusCode(429) => "Home Assistant is busy. Wait before refreshing.",
        _ => OFFLINE,
    }
    .into()
}

impl Pair {
    fn request(&self, agent: &Agent, route: &str, payload: Option<Value>) -> Result<Value, String> {
        let url = self.base.join(route).map_err(|_| INVALID_ADDRESS)?;
        if url.origin() != self.base.origin() {
            return Err(INVALID_ADDRESS.into());
        }
        let bearer = Zeroizing::new(format!("Bearer {}", *self.token));
        let mut auth = ureq::http::HeaderValue::from_str(&bearer).map_err(|_| BAD_SECRET)?;
        auth.set_sensitive(true);
        let mut response = if let Some(body) = payload {
            agent
                .post(url.as_str())
                .header("Authorization", auth)
                .send_json(body)
        } else {
            agent.get(url.as_str()).header("Authorization", auth).call()
        }
        .map_err(failure)?;
        if response.status().is_redirection() {
            return Err("Redirects are disabled. Enter the final Home Assistant address.".into());
        }
        if !response.status().is_success() {
            return Err(UNREADABLE.into());
        }
        let bytes = response
            .body_mut()
            .with_config()
            .limit(READ_LIMIT)
            .read_to_vec()
            .map_err(|_| UNREADABLE)?;
        serde_json::from_slice(&bytes).map_err(|_| UNREADABLE.into())
    }

    fn device(&self, value: &Value) -> Option<Value> {
        let id = value["entity_id"].as_str()?;
        let domain = domain(id)?;
        if id.contains(self.token.as_str()) {
            return None;
        }
        let attrs = &value["attributes"];
        let name = attrs["friendly_name"]
            .as_str()
            .filter(|s| !s.contains(self.token.as_str()))
            .unwrap_or(id);
        let label: String = name
            .chars()
            .filter(|c| {
                !c.is_control() && !matches!(c,'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')
            })
            .take(96)
            .collect();
        let label = if label.trim().is_empty() {
            id
        } else {
            label.trim()
        };
        let state = match value["state"].as_str()? {
            "on" => "on",
            "off" => "off",
            _ => "unavailable",
        };
        let (adjustable, level, step) = if domain == "light" {
            let brightness = attrs["brightness"].as_f64();
            let dims = attrs["supported_color_modes"]
                .as_array()
                .is_some_and(|modes| {
                    modes.iter().any(|m| {
                        matches!(
                            m.as_str(),
                            Some(
                                "brightness"
                                    | "color_temp"
                                    | "hs"
                                    | "xy"
                                    | "rgb"
                                    | "rgbw"
                                    | "rgbww"
                                    | "white"
                            )
                        )
                    })
                });
            (
                dims || brightness.is_some(),
                brightness.map(|b| b * 100. / 255.),
                1.,
            )
        } else {
            let pct = attrs["percentage"].as_f64();
            let speed = attrs["supported_features"]
                .as_u64()
                .is_some_and(|v| v & 1 != 0);
            (
                pct.is_some() || speed,
                pct,
                attrs["percentage_step"]
                    .as_f64()
                    .unwrap_or(1.)
                    .clamp(1., 100.),
            )
        };
        let level = if state == "on" {
            level.unwrap_or(100.).round().clamp(1., 100.) as i32
        } else {
            0
        };
        Some(json!({"entity":id,"name":label,"kind":domain,"state":state,
            "level":level,"adjustable":adjustable,"step":step}))
    }

    fn list(&self, agent: &Agent) -> Result<Value, String> {
        let all = self.request(agent, "api/states", None)?;
        let entries = all.as_array().ok_or(UNREADABLE)?;
        let mut unique = HashSet::new();
        let mut devices: Vec<_> = entries
            .iter()
            .filter_map(|item| self.device(item))
            .filter(|device| {
                unique.insert(device["entity"].as_str().unwrap_or_default().to_owned())
            })
            .collect();
        devices.sort_by_cached_key(|item| item["name"].as_str().unwrap_or_default().to_lowercase());
        let mut answer = self.summary();
        answer["devices"] = Value::Array(devices);
        Ok(answer)
    }

    fn read_device(&self, agent: &Agent, id: &str) -> Result<Value, String> {
        let kind = domain(id).ok_or(UNKNOWN)?;
        if id.contains(self.token.as_str()) {
            return Err(UNKNOWN.into());
        }
        let state = match self.request(agent, &format!("api/states/{id}"), None) {
            // A removed or renamed entity should stay unlinkable without
            // preventing read-only checks of other paired devices.
            Err(e) if e == NOT_FOUND => {
                return Ok(json!({
                    "entity":id, "name":id, "kind":kind, "state":"unavailable",
                    "level":0, "step":1, "adjustable":false
                }));
            }
            other => other?,
        };
        self.device(&state)
            .filter(|item| item["entity"] == id)
            .ok_or_else(|| NO_DEVICE.into())
    }

    fn control(&self, ctx: &Context, agent: &Agent, args: &Value) -> Result<Value, String> {
        let id = args["entity"].as_str().ok_or(UNKNOWN)?;
        let kind = domain(id).ok_or(UNKNOWN)?;
        let (action, body) = match args["action"].as_str() {
            Some("on") => ("turn_on", json!({"entity_id":id})),
            Some("off") => ("turn_off", json!({"entity_id":id})),
            Some("level") => {
                let level = args["level"]
                    .as_f64()
                    .filter(|n| n.fract() == 0. && (1.0..=100.0).contains(n))
                    .ok_or("Choose a level between 1 and 100.")? as i32;
                if kind == "light" {
                    (
                        "turn_on",
                        json!({"entity_id":id,"brightness":(level*255+50)/100}),
                    )
                } else {
                    ("set_percentage", json!({"entity_id":id,"percentage":level}))
                }
            }
            _ => return Err("Choose on, off, or a supported level.".into()),
        };
        let before = self.read_device(agent, id)?;
        if before["state"] == "unavailable" {
            return Err(NO_DEVICE.into());
        }
        if args["action"] == "level" && (before["state"] != "on" || before["adjustable"] != true) {
            return Err("This device must be on and support level changes.".into());
        }
        if ctx.cancelled() {
            return Err(CANCELLED.into());
        }
        // Use HA's service API for one exact entity. Never set its state
        // directly, never run an arbitrary action, and never retry a POST.
        let changes = self
            .request(agent, &format!("api/services/{kind}/{action}"), Some(body))
            .map_err(|e| {
                if e == OFFLINE || e == UNREADABLE {
                    LOST.to_owned()
                } else {
                    e
                }
            })?;
        let changed = changes
            .as_array()
            .ok_or(LOST)?
            .iter()
            .find(|s| s["entity_id"] == id)
            .and_then(|s| self.device(s));
        // Some integrations publish state later. A missing confirmation is
        // reported separately so the UI can schedule one read-only refresh.
        let pending = changed.is_none();
        Ok(
            json!({"paired":true,"site":self.site(),"device":changed.unwrap_or(before),"pending":pending}),
        )
    }
}

fn domain(id: &str) -> Option<&'static str> {
    let (domain, name) = id.split_once('.')?;
    if name.is_empty()
        || matches!(name, "all" | "none")
        || id.len() > 255
        || !name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
    {
        return None;
    }
    match domain {
        "fan" => Some("fan"),
        "light" => Some("light"),
        _ => None,
    }
}

pub fn execute(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let _guard = REQUEST
        .lock()
        .map_err(|_| "Restart the game to reconnect Home Assistant.")?;
    if ctx.cancelled() {
        return Err(CANCELLED.into());
    }
    let account = Account::for_root(root)?;
    let op = args["op"]
        .as_str()
        .ok_or("Choose a Home Assistant action.")?;
    if op == "forget" {
        if let Ok(Some(pair)) = account.read()
            && args["site"] != pair.site()
        {
            return Err(STALE.into());
        }
        account.forget()?;
        return Ok(json!({"paired":false}));
    }
    if op == "pair" {
        let url = args["url"].as_str().ok_or(INVALID_ADDRESS)?;
        let token = args["token"].as_str().ok_or(BAD_SECRET)?.trim();
        let pair = Pair::new(url, token)?;
        if pair.base.scheme() == "http" && args["allow_http"] != true {
            return Err("HTTP sends your token unencrypted. Use HTTPS or confirm that you trust this private network.".into());
        }
        if account.fixture && !matches!(pair.base.host(),Some(Host::Ipv4(ip)) if ip.is_loopback()) {
            return Err("The Home Assistant fixture only accepts loopback.".into());
        }
        if let Some(saved) = account.read()?
            && saved.base != pair.base
        {
            return Err("Disconnect the current server before switching homes.".into());
        }
        let response = pair.list(&client())?;
        if ctx.cancelled() {
            return Err(CANCELLED.into());
        }
        account.save(&pair)?;
        return Ok(response);
    }
    let saved = account.read()?;
    if op == "status" {
        return Ok(saved
            .as_ref()
            .map_or_else(|| json!({"paired":false}), Pair::summary));
    }
    let pair = saved.ok_or(NOT_PAIRED)?;
    if args["site"] != pair.site() {
        return Err(STALE.into());
    }
    match op {
        "refresh" => pair.list(&client()),
        "read" => {
            let id = args["entity"].as_str().ok_or(UNKNOWN)?;
            let device = pair.read_device(&client(), id)?;
            Ok(json!({"paired":true,"site":pair.site(),"device":device}))
        }
        "control" => pair.control(ctx, &client(), args),
        _ => Err("Unknown Home Assistant action.".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io::{BufRead, BufReader, Read, Write},
        net::{TcpListener, TcpStream},
        sync::{
            Arc,
            atomic::{AtomicBool, Ordering},
        },
        thread::{self, JoinHandle},
    };
    use tempfile::TempDir;

    fn execute(root: &Path, args: &Value) -> Result<Value, String> {
        super::execute(&Context::isolated(), root, args)
    }

    struct Fixture {
        dir: TempDir,
        url: String,
        dummy: String,
        requests: Arc<Mutex<Vec<(String, Value)>>>,
        stop: Arc<AtomicBool>,
        worker: Option<JoinHandle<()>>,
    }

    fn device(id: &str, on: bool, level: u32) -> Value {
        let attributes = if id.starts_with("fan.") {
            json!({"friendly_name":"Sea breeze","percentage":level,"percentage_step":25.0,"supported_features":1})
        } else {
            json!({"friendly_name":"Tide lamp","brightness":level,"supported_color_modes":["brightness"],"omitted": "private data"})
        };
        json!({"entity_id":id,"attributes":attributes,"state":if on{"on"}else{"off"}})
    }

    fn receive(stream: &mut TcpStream, dummy: &str) -> (String, Value, bool) {
        stream
            .set_read_timeout(Some(Duration::from_secs(2)))
            .unwrap();
        let mut input = BufReader::new(stream);
        let mut first = String::new();
        input.read_line(&mut first).unwrap();
        let mut allowed = false;
        let mut length = 0;
        loop {
            let mut s = String::new();
            if input.read_line(&mut s).unwrap() == 0 || s == "\r\n" {
                break;
            }
            if let Some((name, value)) = s.trim().split_once(':') {
                if name.eq_ignore_ascii_case("Authorization") {
                    allowed = value.trim() == format!("Bearer {dummy}");
                }
                if name.eq_ignore_ascii_case("Content-Length") {
                    length = value.trim().parse::<usize>().unwrap();
                }
            }
        }
        let mut buf = vec![0; length];
        input.read_exact(&mut buf).unwrap();
        (
            first
                .split_whitespace()
                .take(2)
                .collect::<Vec<_>>()
                .join(" "),
            serde_json::from_slice(&buf).unwrap_or(Value::Null),
            allowed,
        )
    }

    impl Fixture {
        fn start() -> Self {
            let dir = tempfile::Builder::new()
                .prefix("PuffinBayHomeFixture-")
                .tempdir()
                .unwrap();
            let account = Account::for_root(dir.path()).unwrap();
            assert!(account.fixture && account.read().unwrap().is_none());
            let server = TcpListener::bind("127.0.0.1:0").unwrap();
            let url = format!("http://{}", server.local_addr().unwrap());
            let requests = Arc::new(Mutex::new(vec![]));
            let received = requests.clone();
            let stop = Arc::new(AtomicBool::new(false));
            let finish = stop.clone();
            let dummy = format!("puffin-fixture-{}", uuid::Uuid::new_v4().simple());
            let valid = dummy.clone();
            let worker = thread::spawn(move || {
                let mut light = device("light.desk", false, 0);
                let mut fan = device("fan.bay", true, 50);
                while let Ok((mut stream, peer)) = server.accept() {
                    if finish.load(Ordering::Acquire) {
                        break;
                    }
                    assert!(peer.ip().is_loopback());
                    let (route, body, allowed) = receive(&mut stream, &valid);
                    received.lock().unwrap().push((route.clone(), body.clone()));
                    let (code, response) = if !allowed {
                        ("401 Unauthorized", json!({"message":valid}))
                    } else {
                        match route.as_str() {
                            "GET /api/states" => (
                                "200 OK",
                                json!([light,fan,{"entity_id":"lock.door","state":"locked","attributes":{"friendly_name":"Secret door"}},{"entity_id":"camera.private","state":"on"}, {"entity_id":"light.all","state":"on"}]),
                            ),
                            "GET /api/states/light.desk" => ("200 OK", light.clone()),
                            "GET /api/states/light.pending" => {
                                ("200 OK", device("light.pending", true, 130))
                            }
                            "GET /api/states/fan.bay" => ("200 OK", fan.clone()),
                            "POST /api/services/light/turn_on" => {
                                light = device(
                                    "light.desk",
                                    true,
                                    body["brightness"].as_u64().unwrap_or(255) as u32,
                                );
                                ("200 OK", json!([light]))
                            }
                            "POST /api/services/light/turn_off"
                                if body["entity_id"] == "light.pending" =>
                            {
                                ("200 OK", json!([]))
                            }
                            "POST /api/services/light/turn_off" => {
                                light = device("light.desk", false, 0);
                                ("200 OK", json!([light]))
                            }
                            "POST /api/services/fan/set_percentage" => {
                                fan = device(
                                    "fan.bay",
                                    true,
                                    body["percentage"].as_u64().unwrap_or_default() as u32,
                                );
                                ("200 OK", json!([fan]))
                            }
                            "POST /api/services/fan/turn_on" => {
                                fan = device("fan.bay", true, 75);
                                ("200 OK", json!([fan]))
                            }
                            "POST /api/services/fan/turn_off" => {
                                fan = device("fan.bay", false, 0);
                                ("200 OK", json!([fan]))
                            }
                            "GET /api/states/light.redirect" => {
                                ("302 Found\r\nLocation: /must-not-follow", json!([]))
                            }
                            _ => ("404 Not Found", json!({})),
                        }
                    };
                    let data = response.to_string();
                    let _ = write!(
                        stream,
                        "HTTP/1.1 {code}\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{data}",
                        data.len()
                    );
                }
            });
            Self {
                dir,
                url,
                dummy,
                requests,
                stop,
                worker: Some(worker),
            }
        }
        fn call(&self, args: Value) -> Result<Value, String> {
            execute(self.dir.path(), &args)
        }
        fn pair(&self) -> Value {
            self.call(json!({"op":"pair","url":self.url,"token":self.dummy,"allow_http":true}))
                .unwrap()
        }
        fn halt(&mut self) {
            if let Some(worker) = self.worker.take() {
                self.stop.store(true, Ordering::Release);
                let _ = TcpStream::connect(self.url.strip_prefix("http://").unwrap());
                worker.join().unwrap();
            }
        }
    }
    impl Drop for Fixture {
        fn drop(&mut self) {
            if let Ok(account) = Account::for_root(self.dir.path())
                && account.fixture
            {
                let _ = account.forget();
            }
            self.halt();
        }
    }

    #[test]
    fn accepts_only_secure_remote_or_explicit_lan_origins() {
        for good in [
            "https://home.example.org",
            "http://10.0.0.2:8123/",
            "http://192.168.1.2",
            "http://homeassistant.local:8123",
            "http://[::1]:8123",
        ] {
            assert!(endpoint(good).is_ok(), "{good}");
        }
        for bad in [
            "",
            "file:///x",
            "https://a.invalid/@me",
            "http://not.local.example",
            "http://203.0.113.50",
            "http://0.0.0.0",
            "https://host:0",
            "https://host/?code=data",
            "http://host.invalid:8123",
            "http://user:pass@localhost",
            "https://host/#id",
            "https://host/../",
            "https://a.invalid\nlocalhost",
            "http://[2001:db8::1]",
        ] {
            assert!(endpoint(bad).is_err(), "{bad}");
        }
        for id in [
            "light.all",
            "scene.day",
            "switch.heater",
            "fan.a,b",
            "fan.a.b",
            "light./x",
            "light.",
            "light.none",
            "fan.bay?service",
            "fan.Bay",
        ] {
            assert!(domain(id).is_none());
        }
    }

    #[test]
    fn pairs_filters_and_controls_one_fixture_device_at_a_time() {
        let demo = Fixture::start();
        let saved = demo.pair();
        let site = &saved["site"];
        assert_eq!(saved["devices"].as_array().unwrap().len(), 2);
        for secret in [&demo.dummy, "Secret door", "camera.private", "private data"] {
            assert!(!saved.to_string().contains(secret));
        }
        let state = demo.call(json!({"op":"status"})).unwrap();
        assert_eq!(state["site"], *site);
        assert_eq!(state["url"], demo.url);
        assert!(!state.to_string().contains(&demo.dummy));
        assert!(std::fs::read_dir(demo.dir.path()).unwrap().next().is_none());
        #[cfg(target_os = "linux")]
        {
            use std::os::unix::fs::MetadataExt;
            let file = Account::for_root(demo.dir.path()).unwrap().path;
            assert_eq!(file.metadata().unwrap().mode() & 0o777, 0o600);
            assert_eq!(
                file.parent().unwrap().metadata().unwrap().mode() & 0o777,
                0o700
            );
        }
        let control = |id: &str, action: &str, n: i32| {
            demo.call(json!({"op":"control","site":site,"entity":id,"action":action,"level":n,"url":"https://untrusted.invalid/","service":"other"})).unwrap()
        };
        assert_eq!(control("light.desk", "on", 0)["device"]["state"], "on");
        assert_eq!(control("light.desk", "level", 60)["device"]["level"], 60);
        assert_eq!(control("fan.bay", "level", 25)["device"]["level"], 25);
        assert_eq!(control("fan.bay", "off", 0)["device"]["state"], "off");
        assert_eq!(control("fan.bay", "on", 0)["device"]["state"], "on");
        assert_eq!(control("light.desk", "off", 0)["device"]["state"], "off");
        assert_eq!(control("light.pending", "off", 0)["pending"], true);
        let requests = demo.requests.lock().unwrap();
        let posts: Vec<_> = requests
            .iter()
            .filter(|(route, _)| route.starts_with("POST"))
            .collect();
        assert_eq!(posts.len(), 7);
        assert_eq!(
            posts[1].1,
            json!({"entity_id":"light.desk","brightness":153})
        );
        assert_eq!(posts[2].1, json!({"entity_id":"fan.bay","percentage":25}));
        drop(requests);
        demo.call(json!({"op":"forget","site":site})).unwrap();
        assert_eq!(
            demo.call(json!({"op":"status"})).unwrap(),
            json!({"paired":false})
        );
        assert!(
            Account::for_root(demo.dir.path())
                .unwrap()
                .read()
                .unwrap()
                .is_none()
        );
    }

    #[test]
    fn rejects_insecure_pairing_stale_targets_redirects_and_unavailable_hosts() {
        let mut demo = Fixture::start();
        assert!(
            demo.call(json!({"op":"pair","url":demo.url,"token":demo.dummy}))
                .is_err()
        );
        assert!(demo.requests.lock().unwrap().is_empty());
        let denied=demo.call(json!({"op":"pair","url":demo.url,"token":"fake-unauthorized-test","allow_http":true})).unwrap_err();
        assert!(!denied.contains(&demo.dummy));
        assert_eq!(denied, AUTH);
        assert_eq!(demo.call(json!({"op":"status"})).unwrap()["paired"], false);
        let state = demo.pair();
        let site = &state["site"];
        let before = demo.requests.lock().unwrap().len();
        for args in [
            json!({"op":"refresh","site":"changed"}),
            json!({"op":"forget","site":"other"}),
            json!({"op":"control","site":site,"entity":"climate.house","action":"on"}),
            json!({"op":"control","site":site,"entity":"light.desk","action":"toggle"}),
            json!({"op":"control","site":site,"entity":"fan.bay","action":"level","level":0}),
            json!({"op":"control","site":site,"entity":"fan.bay","action":"level","level":101}),
            json!({"op":"control","site":site,"entity":"fan.bay","action":"level","level":3.7}),
        ] {
            assert!(demo.call(args).is_err());
        }
        assert_eq!(demo.requests.lock().unwrap().len(), before);
        assert!(
            demo.call(json!({"op":"read","site":site,"entity":"light.redirect"}))
                .is_err()
        );
        assert_eq!(demo.requests.lock().unwrap().len(), before + 1);
        assert_eq!(
            demo.call(json!({"op":"read","site":site,"entity":"fan.gone"}))
                .unwrap()["device"]["state"],
            "unavailable"
        );
        assert_eq!(
            demo.call(json!({"op":"control","site":site,"entity":"fan.gone","action":"on"}))
                .unwrap_err(),
            NO_DEVICE
        );
        assert!(
            demo.call(
                json!({"op":"control","site":site,"entity":"light.desk","action":"level","level":1})
            )
            .is_err()
        );
        assert!(
            demo.requests
                .lock()
                .unwrap()
                .iter()
                .all(|(route, _)| route.starts_with("GET"))
        );
        demo.halt();
        assert!(demo.call(json!({"op":"refresh","site":site})).is_err());
        assert_eq!(demo.call(json!({"op":"status"})).unwrap()["paired"], true);
        demo.call(json!({"op":"forget","site":site})).unwrap();
    }
}
