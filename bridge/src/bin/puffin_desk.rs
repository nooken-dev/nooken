// A separate small GUI host keeps the original HWND alive if Godot exits
// unexpectedly. There is no listening socket or app discovery command.
fn main() {
    if gameos_bridge::run_window_host().is_err() {
        std::process::exit(1);
    }
}
