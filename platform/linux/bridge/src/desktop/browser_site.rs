//! Sample the sandbox browser on its private supervisor pipe.
use super::{Client, Desktop, files::Pipe};
use serde_json::{Value, json};
use std::time::{Duration, Instant};

const INTERVAL: Duration = Duration::from_millis(400);
const BAND_INTERVAL: Duration = Duration::from_millis(350);
const TIMEOUT: Duration = Duration::from_secs(1);

struct Request {
    id: String,
    accept_rect: bool,
}

#[derive(Default)]
pub(super) struct Probe {
    title: String,
    generation: u64,
    size: (i32, i32),
    requested_at: Option<Instant>,
    pending: Option<Request>,
    site: Option<&'static str>,
    playback: Option<Value>,
    video_rect: Option<(Instant, [f64; 4])>,
}

impl Probe {
    fn poll(&mut self, channel: &mut Pipe, title: &str, generation: u64, size: (i32, i32)) -> Value {
        if self.title != title || self.generation != generation {
            *self = Self {
                title: title.into(),
                generation,
                size,
                ..Self::default()
            };
        }
        if self.size != size {
            self.size = size;
            self.video_rect = None;
            if let Some(request) = &mut self.pending {
                request.accept_rect = false;
            }
        }

        let age = self.requested_at.map(|requested| requested.elapsed());
        if age.is_some_and(|elapsed| elapsed >= TIMEOUT) {
            self.pending = None;
            self.site = None;
            self.playback = None;
            self.video_rect = None;
        }

        let interval = if self.playback.is_some() { BAND_INTERVAL } else { INTERVAL };
        if self.pending.is_none()
            && channel.ready_to_send()
            && age.is_none_or(|elapsed| elapsed >= interval)
        {
            self.requested_at = Some(Instant::now());
            let id = uuid::Uuid::new_v4().simple().to_string();
            let request = json!({"browser_site": {"id": id, "title": title, "size": size}});
            if channel.queue(&request).is_ok() {
                self.pending = Some(Request { id, accept_rect: true });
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
        if let Some((requested, rect)) = self.video_rect
            && requested.elapsed() < TIMEOUT
        {
            response["video_rect"] = json!(rect);
        }
        response
    }

    pub(super) fn resolve(&mut self, id: &str, response: &Value) -> bool {
        let Some(request) = self.pending.as_ref().filter(|request| request.id == id) else {
            return false;
        };
        let same_size = request.accept_rect;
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
        self.video_rect = self.requested_at
            .filter(|requested| {
                same_size && self.site == Some("youtube") && requested.elapsed() < TIMEOUT
            })
            .zip(video_rect(&response["video_rect"]));

        true
    }
}

fn video_rect(sample: &Value) -> Option<[f64; 4]> {
    let [x, y, width, height] = sample.as_array()?.as_slice() else {
        return None;
    };
    let rect = [x.as_f64()?, y.as_f64()?, width.as_f64()?, height.as_f64()?];
    let [x, y, width, height] = rect;
    (x >= 0.0 && y >= 0.0 && width > 0.0 && height > 0.0 && x + width <= 1.0 && y + height <= 1.0)
        .then_some(rect)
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

        client.browser_site.borrow_mut().poll(channel, title, generation, client.size)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request(probe: &mut Probe, id: &str) {
        probe.requested_at = Some(Instant::now());
        probe.pending = Some(Request { id: id.into(), accept_rect: true });
    }

    #[test]
    fn report_only_the_current_youtube_cue() {
        let mut probe = Probe::default();
        request(&mut probe, "current");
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
            request(&mut probe, "other");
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

        request(&mut probe, "done");
        assert!(probe.resolve("done", &json!({"site": "gmail"})));
        assert!(probe.playback.is_none());
    }

    #[test]
    fn geometry_requires_a_current_youtube_reply_and_stays_in_the_window() {
        let mut probe = Probe::default();
        let rect = json!([0.05, 0.125, 0.9, 0.875]);
        let sample = json!({"site": "youtube", "video_rect": rect, "playback": {"state": "paused"}});
        request(&mut probe, "current");
        assert!(!probe.resolve("old-window", &sample));
        assert!(probe.video_rect.is_none());

        assert!(probe.resolve("current", &sample));
        assert_eq!(probe.video_rect.unwrap().1, [0.05, 0.125, 0.9, 0.875]);

        request(&mut probe, "expired");
        probe.requested_at = Some(Instant::now() - TIMEOUT);
        assert!(probe.resolve("expired", &sample));
        assert!(probe.video_rect.is_none());

        for (site, geometry) in [
            ("gmail", rect),
            ("youtube", Value::Null),
            ("youtube", json!([-0.1, 0.1, 0.9, 0.75])),
            ("youtube", json!([0.0, 0.2, 0.9, 0.85])),
            ("youtube", json!([0.0, 0.1, 0.0, 0.75])),
            ("youtube", json!([0.0, "0.1", 0.9, 0.75])),
            ("youtube", json!([0.0, 0.1, 0.9, 0.75, 0.0])),
        ] {
            request(&mut probe, "update");
            assert!(probe.resolve("update", &json!({
                "site": site, "video_rect": geometry, "playback": {"state": "playing"}
            })));
            assert!(probe.video_rect.is_none());
            assert_eq!(probe.playback, Some(json!({"state": "playing"})));
        }
    }

    #[test]
    fn resize_clears_geometry_from_the_old_native_pixel_size() {
        let mut command = std::process::Command::new("/usr/bin/true");
        let mut pipe = Pipe::attach(&mut command).unwrap();
        let mut probe = Probe::default();
        let size = (900, 650);
        let response = json!({"site": "youtube", "video_rect": [0.1, 0.2, 0.8, 0.7],
                              "playback": {"state": "playing"}});
        probe.poll(&mut pipe, "Firefox", 1, size);
        let id = probe.pending.as_ref().unwrap().id.clone();
        assert!(probe.resolve(&id, &response));
        assert_eq!(
            probe.poll(&mut pipe, "Firefox", 1, size)["video_rect"],
            response["video_rect"]
        );

        request(&mut probe, "before-resize");
        let resized = (901, 650);
        assert!(probe.poll(&mut pipe, "Firefox", 1, resized)["video_rect"].is_null());
        assert!(probe.resolve("before-resize", &response));
        assert_eq!(probe.site, Some("youtube"));
        assert_eq!(probe.playback, Some(json!({"state": "playing"})));
        assert!(probe.video_rect.is_none());
    }
}
