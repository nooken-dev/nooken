//! Wire compatibility tests use socket pairs without access to a user's desktop.

use std::io::{ErrorKind, Read, Write};
use std::net::Shutdown;
use std::os::unix::net::UnixStream;

use super::{Request, connector, receive};

#[test]
fn requests_use_utf8_byte_counts_and_little_endian_message_types() {
    for (request, kind, text) in [
        (Request::Command("title · 屏"), 0_u32, "title · 屏"),
        (Request::Outputs, 3, ""),
        (Request::Tree, 4, ""),
    ] {
        let (mut client, mut server) = UnixStream::pair().unwrap();
        assert_eq!(request.send(&mut client).unwrap(), kind.to_le_bytes());
        client.shutdown(Shutdown::Write).unwrap();
        let mut packet = Vec::new();
        server.read_to_end(&mut packet).unwrap();
        assert_eq!(&packet[..6], b"i3-ipc");
        assert_eq!(packet[6..10], u32::try_from(text.len()).unwrap().to_le_bytes());
        assert_eq!(packet[10..14], kind.to_le_bytes());
        assert_eq!(&packet[14..], text.as_bytes());
    }
}

/// Deliver a synthetic Sway header and a separately sized payload.
fn reply(magic: &[u8], kind: u32, size: u32, payload: &[u8]) -> std::io::Result<Vec<u32>> {
    let (mut client, mut server) = UnixStream::pair()?;
    server.write_all(magic)?;
    server.write_all(&size.to_le_bytes())?;
    server.write_all(&kind.to_le_bytes())?;
    server.write_all(payload)?;
    server.shutdown(Shutdown::Write)?;
    receive(&mut client, 3_u32.to_le_bytes())
}

#[test]
fn replies_reject_bad_headers_before_allocating_or_parsing_the_body() {
    for (magic, kind, size) in [(b"sway!!", 3, 0), (b"i3-ipc", 4, 0), (b"i3-ipc", 3, 8_388_609)] {
        assert_eq!(reply(magic, kind, size, &[]).unwrap_err().kind(), ErrorKind::InvalidData);
    }
}

#[test]
fn a_complete_frame_ends_at_its_declared_length_even_if_more_bytes_follow() {
    assert_eq!(reply(b"i3-ipc", 3, 3, b"[1]...").unwrap(), [1]);
    assert_eq!(reply(b"i3-ipc", 3, 4, b"[1]").unwrap_err().kind(), ErrorKind::UnexpectedEof);
    assert_eq!(reply(b"i3", 3, 0, &[]).unwrap_err().kind(), ErrorKind::UnexpectedEof);
    assert!(reply(b"i3-ipc", 3, 2, b"{}").is_err());
    assert!(reply(b"i3-ipc", 3, 2, b"[x").is_err());
}

#[test]
fn only_supported_literal_connector_names_can_enter_commands() {
    assert!(connector("eDP-1.2_A"));
    assert!(connector(&"A".repeat(80)));
    assert!(!connector(&"A".repeat(81)));
    for invalid in ["", "__i3", "DP 1", "DP-1\n", "*", "connector; exit", "HDMI→2", "DP-1\\x"] {
        assert!(!connector(invalid));
    }
}
