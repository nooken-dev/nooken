//! Parse the host's packed list of integer pixel pairs before decoding the envelope.

use crate::{Point, WalkingPath};

/// Number of samples the host can send for a walking path.
const MAX_POINTS: usize = 256;

/// Decode the canonical `data.points` array and substitute a small JSON value.
///
/// Parsing each pair through a general deserializer can exhaust the guest's
/// fuel before it can handle a complete path. Validate the integer pairs in
/// one pass and let serde validate the rest of the packet.
pub(super) fn extract(packet: &[u8]) -> Option<(Vec<u8>, WalkingPath)> {
    let object = data_object(packet)?;
    let value = skip_whitespace(token(token(object, b"\"points\"")?, b":")?);
    let (path, remaining) = walking_path(value)?;
    let mut compact = packet[..packet.len() - value.len()].to_vec();
    compact.extend_from_slice(b"true");
    compact.extend_from_slice(remaining);
    Some((compact, path))
}

/// Read a bounded array of two-integer pairs. Return the unconsumed suffix.
fn walking_path(input: &[u8]) -> Option<(WalkingPath, &[u8])> {
    let mut remaining = token(input, b"[")?;
    let mut points = Vec::with_capacity(MAX_POINTS);
    if let Some(rest) = token(remaining, b"]") {
        return Some((WalkingPath(points), rest));
    }
    for _ in 0..MAX_POINTS {
        let (horizontal, after_horizontal) = integer(token(remaining, b"[")?)?;
        let (vertical, after_vertical) = integer(token(after_horizontal, b",")?)?;
        remaining = token(after_vertical, b"]")?;
        points.push(Point {
            x: horizontal,
            y: vertical,
        });
        if let Some(rest) = token(remaining, b"]") {
            return Some((WalkingPath(points), rest));
        }
        remaining = token(remaining, b",")?;
    }
    None
}

/// Consume a signed 32-bit JSON integer and return the bytes after its digits.
fn integer(input: &[u8]) -> Option<(i32, &[u8])> {
    let input = skip_whitespace(input);
    let (negative, digits) = if let Some(digits) = input.strip_prefix(b"-") {
        (true, digits)
    } else {
        (false, input)
    };
    let first = *digits.first()?;
    if !first.is_ascii_digit() {
        return None;
    }
    let mut magnitude = 0_i64;
    let mut length = 0;
    for &digit in digits {
        if !digit.is_ascii_digit() {
            break;
        }
        if length == 10 || (length > 0 && first == b'0') {
            return None;
        }
        magnitude = magnitude * 10 + i64::from(digit - b'0');
        length += 1;
    }
    let signed = if negative { -magnitude } else { magnitude };
    Some((i32::try_from(signed).ok()?, &digits[length..]))
}

/// Locate the first field or closing brace in the host's data object.
fn data_object(packet: &[u8]) -> Option<&[u8]> {
    let key = b"\"data\"";
    let index = packet.windows(key.len()).position(|window| window == key)?;
    token(token(&packet[index + key.len()..], b":")?, b"{")
}

/// Consume an ASCII punctuation token after any JSON whitespace.
fn token<'input>(input: &'input [u8], expected: &[u8]) -> Option<&'input [u8]> {
    skip_whitespace(input).strip_prefix(expected)
}

/// Skip the four whitespace characters allowed by JSON.
fn skip_whitespace(mut input: &[u8]) -> &[u8] {
    while let [b' ' | b'\t' | b'\n' | b'\r', rest @ ..] = input {
        input = rest;
    }
    input
}
