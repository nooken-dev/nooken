//! Sample the sandbox browser on its private supervisor pipe.
use super::{Client, Desktop, files::Pipe};
use serde_json::{Value, json};
use std::time::{Duration, Instant};

const INTERVAL: Duration = Duration::from_millis(400);
const TIMEOUT: Duration = Duration::from_secs(1);

#[derive(Default)]
pub(super) struct Probe {
    title: String,
    generation: u64,
    requested_at: Option<Instant>,
    pending: Option<String>,
    youtube: Option<bool>,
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
            self.youtube = None;

        }

        if self.pending.is_none() && channel.ready_to_send() && age.is_none_or(|elapsed| elapsed >= INTERVAL) {

            self.requested_at = Some(Instant::now());

            let id = uuid::Uuid::new_v4().simple().to_string();

            if channel.queue(&json!({"browser_site": {"id": id, "title": title}})).is_ok() {
                self.pending = Some(id);
            }

        }

        if let Some(youtube) = self.youtube {
            json!({"youtube": youtube})
        } else if self.pending.is_some() {
            json!({"pending": true})
        } else {
            json!({})
        }
    }

    pub(super) fn resolve(&mut self, id: &str, youtube: Option<bool>) -> bool {
        if self.pending.as_deref() != Some(id) {
            return false;
        }

        self.pending = None;
        self.youtube = youtube;
        true
    }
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
