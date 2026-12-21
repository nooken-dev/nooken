//! Test-only glyph counts in disposable app sessions. No screen capture,
//! GPU readback, client-provided pointers, or exported pixel data.
use super::Client;

fn with_frame<T>(client: &Client, read: impl FnOnce(&[u8], usize, usize) -> T) -> Option<T> {
    if !client.has_window() {
        return None;
    }

    let (mut w, mut h, mut serial) = (0, 0, 0);
    // SAFETY: pb_frame lends the private compositor's packed output until
    // the next dispatch. This function never dispatches or retains it.
    let ptr = unsafe { (client.api.frame)(client.server, &mut w, &mut h, &mut serial) };

    if ptr.is_null() || !(1..=8192).contains(&w) || !(1..=8192).contains(&h) {
        return None;
    }

    let (w, h) = (w as usize, h as usize);
    // SAFETY: dimensions checked above, and each output pixel is 4 bytes.
    let pixels = unsafe { std::slice::from_raw_parts(ptr, w * h * 4) };

    Some(read(pixels, w, h))
}

#[cfg(feature = "opencode-qa")]
pub(super) fn count(client: &Client) -> Option<usize> {
    if client.launch.kind != "opencode" {
        return None;
    }

    with_frame(client, draft)
}

#[cfg(feature = "opencode-qa")]
fn draft(pixels: &[u8], w: usize, h: usize) -> usize {
    let mut best = 0;

    for y in h / 2..h.min(h / 2 + 180) {

        let row = &pixels[(y * w + (w / 2).saturating_sub(660)) * 4..(y * w + w.min(w / 2 + 660)) * 4];
        let mut last = None;
        let mut step = 0;
        let mut run = 0;
        let mut lit = false;

        // Green occupies byte 1 in both RGB and BGR layouts.
        for (x, &v) in row[1..].iter().step_by(4).enumerate() {

            let ink = v > 165;

            if ink && !lit {

                if let Some((prev_x, prev_v)) = last {

                    let gap = x - prev_x;

                    run = if (6..=36).contains(&gap) && prev_v == v {
                        if gap == step { run + 1 } else { 2 }
                    } else {
                        1
                    };

                    step = gap;

                } else {
                    run = 1;
                }

                last = Some((x, v));
                best = best.max(run);

            }

            lit = ink;

        }

    }

    best
}

#[cfg(feature = "typing-qa")]
pub(super) fn letters(client: &Client) -> Option<usize> {
    if !matches!(client.launch.kind.as_str(), "chrome" | "firefox") {
        return None;
    }

    with_frame(client, browser)
}

// typing.html centers spaced green x's in a real input. Project the ink
// onto columns so crossing strokes count once. Ignore the colored caret,
// the rest of the browser, glyph hinting and BGRA versus RGBA layout.
#[cfg(feature = "typing-qa")]
fn browser(pixels: &[u8], w: usize, h: usize) -> usize {
    let mut ink = [false; 1024];
    let start = (w / 2).saturating_sub(ink.len() / 2);
    let end = w.min(start + ink.len());

    for y in (h / 2).saturating_sub(20)..h.min(h / 2 + 140) {

        let row = &pixels[(y * w + start) * 4..(y * w + end) * 4];
        let (colors, _) = row.as_chunks::<4>();

        for (column, p) in ink.iter_mut().zip(colors) {
            *column |= p[1] > 140 && p[0] < 80 && p[2] < 80;
        }

    }

    usize::from(ink[0]) + ink.windows(2).filter(|p| !p[0] && p[1]).count()
}

#[cfg(all(test, feature = "typing-qa"))]
#[test]
fn count_real_ink_once_per_letter_without_caret_or_browser_chrome() {
    let (w, h) = (1200, 640);
    let mut pixels = vec![0; w * h * 4];

    for (x, y, color) in [
        (600, 16, [0, 255, 0]), // toolbar
        (550, 350, [12, 255, 28]),
        (551, 351, [12, 204, 28]),
        (552, 352, [12, 255, 28]),
        (590, 352, [28, 255, 12]), // swapped red and blue
        (610, 351, [255, 255, 0]), // caret
    ] {

        let at = (y * w + x) * 4;

        pixels[at..at + 3].copy_from_slice(&color);

    }

    assert_eq!(browser(&pixels, w, h), 2);
    assert_eq!(browser(&[0; 4], 1, 1), 0);
}
