//! Sample the sandbox browser on its private supervisor pipe.
use super::{Client, Desktop, files::Pipe};
use serde_json::{Value, json};
use std::time::{Duration, Instant};

const INTERVAL: Duration = Duration::from_millis(400);
const BAND_INTERVAL: Duration = Duration::from_millis(350);
const TIMEOUT: Duration = Duration::from_secs(1);

#[derive(Default)]
pub(super) struct Probe {
    title: String,
    generation: u64,
    requested_at: Option<Instant>,
    pending: Option<String>,
    site: Option<&'static str>,
    playback: Option<Value>,
}

impl Probe {
    fn poll(&mut self, channel: &mut Pipe, title: &str, generation: u64) -> Value {
        if self.title != title || self.generation != generation {
            *self = Self {
                title: title.into(),
                generation,
                ..Self::default()
            };
        }

        let age = self.requested_at.map(|requested| requested.elapsed());

        if age.is_some_and(|elapsed| elapsed >= TIMEOUT) {

            self.pending = None;
            self.site = None;
            self.playback = None;

        }

        let interval = if self.playback.is_some() { BAND_INTERVAL } else { INTERVAL };
        if self.pending.is_none() && channel.ready_to_send() && age.is_none_or(|elapsed| elapsed >= interval) {

            self.requested_at = Some(Instant::now());

            let id = uuid::Uuid::new_v4().simple().to_string();

            if channel.queue(&json!({"browser_site": {"id": id, "title": title}})).is_ok() {
                self.pending = Some(id);
            }

        }

        let mut response = json!({});
        if let Some(site) = self.site {
            response["site"] = json!(site);
        } else if self.pending.is_some() {
            response["pending"] = json!(true);
        }
        if let Some(playback) = &self.playback {
            response["playback"] = playback.clone();
        }
        response
    }

    pub(super) fn resolve(&mut self, id: &str, response: &Value) -> bool {
        if self.pending.as_deref() != Some(id) {
            return false;
        }

        self.pending = None;

        self.site = match response["site"].as_str() {
            Some("youtube") => Some("youtube"),
            Some("gmail") => Some("gmail"),
            Some("") => Some(""),
            _ => None,
        };

        // Firefox's media session belongs to the whole browser, whereas
        // the selected document controls only this window's surface.
        self.playback = playback(&response["playback"]);

        true
    }
}

fn playback(sample: &Value) -> Option<Value> {
    let state = sample["state"].as_str()?;
    if !matches!(state, "playing" | "paused" | "stopped") {
        return None;
    }
    let mut response = json!({"state": state});
    if let Some(position) = sample["position"]
        .as_f64()
        .filter(|position| (0.0..=86_400.0).contains(position))
    {
        response["position"] = json!(position);
    }
    Some(response)
}

impl Desktop {
    pub(super) fn browser_site(&self, slot: i64) -> Value {
        let Some(client) = self.slots.get(&slot).and_then(|token| self.clients.get(token)) else {
            return json!({});
        };

        if !client.launch.probes_browser_site()
            || !client.has_window()
            || !client
                .api
                .app_id
                .is_some_and(|label| Client::label(&client.server, label) == b"firefox")
        {
            return json!({});
        }

        let raw_title = Client::label(&client.server, client.api.title);

        let (Some(generation), Ok(title)) = (client.api.generation, std::str::from_utf8(raw_title)) else {
            return json!({});
        };

        if title.is_empty() || title.len() > 4096 {
            return json!({});
        }

        let mut portal = client.app().portal.borrow_mut();

        let Some(channel) = portal.as_mut() else {
            return json!({});
        };

        // SAFETY: This mapped view belongs to the caller's thread. The
        // generation changes if a different toplevel reuses the view.
        let generation = unsafe { generation(client.server) };

        client.browser_site.borrow_mut().poll(channel, title, generation)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn report_only_the_current_youtube_cue() {
        let mut probe = Probe {
            pending: Some("current".into()),
            ..Probe::default()
        };
        let response = json!({
            "site": "youtube",
            "playback": {"state": "playing", "position": 12.5, "title": "Private"}
        });
        assert!(!probe.resolve("stale", &response));
        assert!(probe.playback.is_none());

        assert!(probe.resolve("current", &response));
        assert_eq!(
            probe.playback,
            Some(json!({"state": "playing", "position": 12.5}))
        );

        for site in [json!("gmail"), json!(""), Value::Null] {
            probe.pending = Some("other".into());
            assert!(probe.resolve(
                "other",
                &json!({"site": site, "playback": response["playback"]})
            ));
            assert_eq!(probe.site, site.as_str());
            assert_eq!(
                probe.playback,
                Some(json!({"state": "playing", "position": 12.5}))
            );
        }

        probe.pending = Some("done".into());
        assert!(probe.resolve("done", &json!({"site": "gmail"})));
        assert!(probe.playback.is_none());
    }
}
