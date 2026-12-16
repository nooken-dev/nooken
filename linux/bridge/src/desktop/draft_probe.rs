//! Compiled into the offline OpenCode pacing test only. Count consecutive
//! copies of the same bright stroke in the center of the draft. No screen
//! capture, GPU readback, client-provided pointers, or exported pixel data.
use super::Client;

pub(super) fn count(client: &Client) -> Option<usize> {
    if !client.has_window() || client.launch.kind != "opencode" {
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
    let mut best = 0;
    for y in h / 2..h.min(h / 2 + 180) {
        let row =
            &pixels[(y * w + (w / 2).saturating_sub(660)) * 4..(y * w + w.min(w / 2 + 660)) * 4];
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
    Some(best)
}
