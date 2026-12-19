use serde_json::Value;

const MAX_EVENT_BYTES: usize = 16 * 1024;
static mut INPUT: [u8; MAX_EVENT_BYTES] = [0; MAX_EVENT_BYTES];

#[unsafe(no_mangle)]
pub extern "C" fn puffin_alloc(len: u32) -> u32 {
    if len as usize > MAX_EVENT_BYTES {
        return u32::MAX;
    }
    (&raw mut INPUT).cast::<u8>() as u32
}

#[unsafe(no_mangle)]
pub extern "C" fn puffin_event(ptr: u32, len: u32) -> u64 {
    let input = (&raw const INPUT).cast::<u8>();
    if ptr != input as u32 || len as usize > MAX_EVENT_BYTES {
        return 0;
    }
    // Puffin Bay writes the event into this buffer before entering the guest.
    // Each call has its own instance and this handler only reads the buffer.
    let event = unsafe { std::slice::from_raw_parts(input, len as usize) };
    let Ok(event) = serde_json::from_slice::<Value>(event) else {
        return 0;
    };
    if event["api"] != 1 || event["event"] != "command" || event["data"]["command"] != "hello" {
        return 0;
    }
    let response = br#"{"notice":"Hello from an add-on!","status":"Hello Island is active"}"#;
    (u64::from(response.as_ptr() as u32) << 32) | response.len() as u64
}
