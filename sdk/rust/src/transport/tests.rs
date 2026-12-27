//! Check the packet contract and the limits enforced by the SDK.

use super::{MESSAGE_BYTES, dispatch, encode};
use crate::{Area, Event, Input, Plugin, Preview, Reply, SoundEffect, contribution_ids};
use serde_json::{Value, json};

contribution_ids! {
    /// The fixture's command IDs.
    enum Command {
        /// The one known command.
        Ping = "ping",
    }
}

contribution_ids! {
    /// The fixture's viewer IDs.
    enum Viewer {
        /// A file note preview.
        Note = "note",
    }
}

/// Echo enough information from each variant to check typed dispatch.
struct Example;

impl Plugin for Example {
    type Command = Command;
    type Viewer = Viewer;

    fn on_event(input: Input<'_, Command, Viewer>) -> Option<Reply> {
        let reply = Reply::new();
        Some(match input.event {
            Event::Enabled => reply.notice("ready"),
            Event::Command(Command::Ping) => reply.notice("ping").clear_status().sound(SoundEffect::StarChime),
            Event::AreaEntered(Area::Indoor) => reply.notice("indoor"),
            Event::AreaEntered(Area::Outdoor) => reply.notice("outdoor"),
            Event::ItemUsed { kind } => reply.notice(kind.into_owned()),
            Event::LocalResponse { body } => reply.notice(body.as_deref().unwrap_or("unavailable")),
            Event::Interval => {
                let locale = input.locale.as_deref().unwrap_or("none");
                let cpu = input.metrics?.cpu_percent?;
                reply.status(format!("{locale} {cpu}"))
            }
            Event::FileOpen(file) => match file.sample_prefix(2) {
                Ok(sample) => reply.preview(Preview::Text {
                    title: Some(file.filename.into_owned()),
                    text: format!("{}:{}", String::from_utf8_lossy(&sample.bytes), sample.truncated),
                }),
                Err(error) => reply.preview(Preview::Error { error: error.to_string() }),
            },
            Event::WalkingPathDrawn(path) => {
                let points = path.points();
                let point = points.get(points.len() / 2)?;
                reply.notice(format!("{}:{}:{}", points.len(), point.x, point.y))
            }
        })
    }
}

/// Exercise native dispatch and bounded serialization with one packet.
fn send(packet: &Value) -> Option<Value> {
    let message = packet.to_string();
    let reply = dispatch::<Example>(message.as_bytes())?;
    let mut output = [0; MESSAGE_BYTES];
    let length = encode(&reply, &mut output)?;
    serde_json::from_slice(&output[..length]).ok()
}

/// Translate all seven host event names and preserve the combined reply.
#[test]
fn dispatches_the_host_events() {
    let cases = [
        (json!({"api": 1, "event": "enabled", "data": {}}), json!({"notice": "ready"})),
        (
            json!({"api": 1, "event": "command", "data": {"command": "ping"}}),
            json!({"notice": "ping", "status": "", "sound": "star_chime"}),
        ),
        (
            json!({"api": 1, "event": "area_entered", "data": {"indoors": true}}),
            json!({"notice": "indoor"}),
        ),
        (
            json!({"api": 1, "event": "item_used", "data": {"kind": "puffin.chair"}}),
            json!({"notice": "puffin.chair"}),
        ),
        (
            json!({"api": 1, "event": "interval", "data": {}, "locale": "pt_BR", "metrics": {"cpu_percent": 12.5, "disk_total_bytes": null}}),
            json!({"status": "pt_BR 12.5"}),
        ),
        (
            json!({"api": 1, "event": "file_open", "data": {"viewer": "note", "filename": "a\"b.nooknote", "extension": "nooknote",
                "size": 3, "base64": "YWJj", "truncated": false}}),
            json!({"preview": {"title": "a\"b.nooknote", "text": "ab:true"}}),
        ),
        (
            json!({"api": 1, "event": "walking_path_drawn", "data": {"points": [[0, 0], [1, 2], [3, -4]]}}),
            json!({"notice": "3:1:2"}),
        ),
    ];
    for (packet, expected) in cases {
        assert_eq!(send(&packet), Some(expected));
    }
}

/// Preserve interior points in a full path rather than sampling only endpoints.
#[test]
fn retains_every_walking_point() {
    let points: Vec<_> = (0..256).map(|index| [index * 15, -index * 22]).collect();
    let packet = json!({"api": 1, "event": "walking_path_drawn", "data": {"points": points}});
    assert_eq!(send(&packet), Some(json!({"notice": "256:1920:-2816"})));
}

/// Reject malformed, unsupported, or incomplete packets at the boundary.
#[test]
fn rejects_invalid_events() {
    let packets = [
        r#"{"api":99,"event":"enabled","data":{}}"#,
        r#"{"api":1,"event":"unknown","data":{}}"#,
        r#"{"api":1,"event":"command","data":{"command":"note"}}"#,
        r#"{"api":1,"event":"area_entered","data":{}}"#,
        r#"{"api":1,"event":"walking_path_drawn","data":{"points":true}}"#,
        r#"{"api":1,"event":"walking_path_drawn","data":{"points":[[0,0],[1,2,3]]}}"#,
        r#"{"api":1,"event":"walking_path_drawn","data":{"points":[[2147483648,0]]}}"#,
        r#"{"api":1,"event":"walking_path_drawn","data":{"points":[[01,0]]}}"#,
        r#"{"api":1,"event":"walking_path_drawn","data":{"points":[[0,0],]}}"#,
    ];
    for packet in packets {
        assert!(dispatch::<Example>(packet.as_bytes()).is_none(), "{packet}");
    }
    let oversized = json!({"api": 1, "event": "walking_path_drawn", "data": {"points": vec![[0, 0]; 257]}});
    assert_eq!(send(&oversized), None);
}

/// Detect invalid file sample bytes without discarding the viewer response.
#[test]
fn encodes_a_preview_error() {
    let packet = json!({
        "api": 1, "event": "file_open", "data": {
            "viewer": "note", "filename": "bad.nooknote", "extension": "nooknote", "size": 1, "base64": "!"
        }
    });
    assert_eq!(send(&packet), Some(json!({"preview": {"error": "invalid base64 file sample"}})));
}

/// Bound the serialized UTF-8 response, including JSON punctuation.
#[test]
fn rejects_oversized_replies() {
    let mut output = [0; MESSAGE_BYTES];
    assert!(encode(&Reply::new().notice("a".repeat(MESSAGE_BYTES)), &mut output).is_none());
}
