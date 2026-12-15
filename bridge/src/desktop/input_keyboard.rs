use super::{Control, Session, children, class_name, owner};
use std::{sync::mpsc, thread, time::Duration};
use windows::Win32::{
    Foundation::{HWND, LPARAM},
    System::Threading::{AttachThreadInput, GetCurrentThreadId},
    UI::{Controls::EM_SETSEL, Input::KeyboardAndMouse::*, WindowsAndMessaging::*},
};

// Compact modifier flags supplied by the Godot event.
const SHIFT: i32 = 1;
const CTRL: i32 = 2;
const ALT: i32 = 4;

#[derive(Default)]
pub(super) struct Keys {
    pressed: Vec<(i32, u32, Control)>,
    modifiers: Option<thread::JoinHandle<()>>,
}

impl Keys {
    fn finish(&mut self) {
        if let Some(worker) = self.modifiers.take() {
            let _ = worker.join();
        }
    }

    // PostMessage alone does not change the recipient's GetKeyState table.
    // For a chord, a windowless helper shares *only the selected UI thread's*
    // local key state. The game never joins a foreign input queue, and no
    // hardware events are synthesized. Keep the state through the target's
    // next message pump, then restore and detach even if the key was dropped.
    fn chord(&mut self, control: Control, pid: u32, mods: i32) -> bool {
        let target = control.thread;
        let address = control.hwnd.0 as usize;
        let (sender, ready) = mpsc::sync_channel(0);
        let worker = thread::Builder::new()
            .name("Puffin shortcut".into())
            .spawn(move || {
                let mut state = [0u8; 256];
                // SAFETY: create this helper's own message queue. No hooks and no
                // access to global keyboard state. The thread owns no windows.
                unsafe {
                    let helper = GetCurrentThreadId();
                    let _ = PeekMessageW(&mut MSG::default(), None, 0, 0, PM_NOREMOVE);
                    let hwnd = HWND(address as *mut _);
                    if owner(hwnd) != (pid, target)
                        || !AttachThreadInput(helper, target, true).as_bool()
                    {
                        return;
                    }
                    if owner(hwnd) == (pid, target) && GetKeyboardState(&mut state).is_ok() {
                        let saved = state;
                        set_modifiers(&mut state, mods);
                        if SetKeyboardState(&state).is_ok() {
                            if sender.send(()).is_ok() {
                                thread::sleep(Duration::from_millis(48));
                            }
                            // Preserve unrelated key updates if the player
                            // switched apps while the shortcut was pending.
                            if GetKeyboardState(&mut state).is_ok() {
                                for key in [
                                    VK_SHIFT,
                                    VK_CONTROL,
                                    VK_MENU,
                                    VK_LSHIFT,
                                    VK_RSHIFT,
                                    VK_LCONTROL,
                                    VK_RCONTROL,
                                    VK_LMENU,
                                    VK_RMENU,
                                ] {
                                    state[key.0 as usize] = saved[key.0 as usize];
                                }
                                let _ = SetKeyboardState(&state);
                            }
                        }
                    }
                    let _ = AttachThreadInput(helper, target, false);
                }
            });
        let Ok(worker) = worker else { return false };
        self.modifiers = Some(worker);
        ready.recv_timeout(Duration::from_millis(50)).is_ok()
    }
}

impl Drop for Keys {
    fn drop(&mut self) {
        self.finish();
    }
}

fn set_modifiers(state: &mut [u8; 256], mods: i32) {
    for (bit, generic, left, right) in [
        (SHIFT, VK_SHIFT, VK_LSHIFT, VK_RSHIFT),
        (CTRL, VK_CONTROL, VK_LCONTROL, VK_RCONTROL),
        (ALT, VK_MENU, VK_LMENU, VK_RMENU),
    ] {
        let value = if mods & bit != 0 { 0x80 } else { 0 };
        state[generic.0 as usize] = value;
        state[left.0 as usize] = value;
        state[right.0 as usize] = 0;
    }
}

fn key_bits(vk: u32, up: bool, repeat: bool) -> LPARAM {
    // SAFETY: maps a virtual key to its scan code without touching input.
    let scan = unsafe { MapVirtualKeyW(vk, MAPVK_VK_TO_VSC_EX) };
    let extended = (scan >> 8 == 0xe0) as u32;
    let flags = ((up || repeat) as u32) << 30 | (up as u32) << 31;
    LPARAM((1 | (scan & 0xff) << 16 | extended << 24 | flags) as isize)
}

fn calculator_key(ch: char) -> Option<u32> {
    Some(match ch {
        '0'..='9' => ch as u32,
        '+' => VK_ADD.0 as u32,
        '-' => VK_SUBTRACT.0 as u32,
        '*' => VK_MULTIPLY.0 as u32,
        '/' => VK_DIVIDE.0 as u32,
        '.' | ',' => VK_DECIMAL.0 as u32,
        '=' => VK_RETURN.0 as u32,
        _ => return None,
    })
}

fn edit_control(hwnd: HWND) -> bool {
    let class = class_name(hwnd).to_ascii_lowercase();
    class == "edit" || class.starts_with("richedit")
}

impl Session {
    fn native_focus(&self) -> Option<Control> {
        let mut gui = GUITHREADINFO {
            cbSize: size_of::<GUITHREADINFO>() as u32,
            ..Default::default()
        };
        // SAFETY: ask only about the selected thread. It may have a different
        // top-level window focused, which control() explicitly rejects.
        unsafe { GetGUIThreadInfo(self.client.thread, &mut gui).ok()? };
        self.control(gui.hwndFocus)
    }

    pub(super) fn initial_keyboard(&self) -> Option<Control> {
        if self.chrome || self.calculator {
            return self.control(self.client.hwnd);
        }
        if self.client.exe.eq_ignore_ascii_case("notepad.exe") {
            for hwnd in children(self.client.hwnd) {
                if edit_control(hwnd)
                    && let Some(edit) = self.control(hwnd)
                {
                    return Some(edit);
                }
            }
        }
        self.native_focus()
            .or_else(|| self.control(self.client.hwnd))
    }

    fn keyboard_target(&self) -> Option<Control> {
        if !self.ready() {
            return None;
        }
        // The click is asynchronous. GUIThreadInfo can still report the
        // previous button while the first characters are already arriving.
        if let Some(edit) = self
            .keyboard
            .filter(|&d| self.valid(d) && edit_control(d.hwnd))
        {
            return Some(edit);
        }
        if !self.chrome
            && !self.calculator
            && let Some(focus) = self.native_focus()
            && focus.hwnd != self.client.hwnd
        {
            return Some(focus);
        }
        self.keyboard
            .filter(|&control| self.valid(control))
            .or_else(|| self.initial_keyboard())
    }

    fn character(&self, dest: Control, ch: char, bits: LPARAM) -> bool {
        // WM_CHAR carries one UTF-16 code unit, including surrogate pairs.
        ch.encode_utf16(&mut [0; 2])
            .iter()
            .all(|&unit| self.post(dest, WM_CHAR, unit as usize, bits))
    }

    pub(super) fn text(&mut self, text: &str) -> bool {
        self.keys.finish();
        let Some(dest) = self.keyboard_target() else {
            return false;
        };
        if text.is_empty()
            || text.len() > 16384
            || text
                .chars()
                .any(|c| c.is_control() && !matches!(c, '\t' | '\n' | '\r'))
        {
            return false;
        }
        let rich = class_name(dest.hwnd)
            .to_ascii_lowercase()
            .starts_with("richedit");
        text.replace("\r\n", "\r").chars().all(|c| {
            let ch = if c == '\n' { '\r' } else { c };
            // Rich Edit handles Return during key-down and ignores WM_CHAR
            // carriage returns. Standard Edit consumes the WM_CHAR directly.
            if rich && ch == '\r' {
                let vk = VK_RETURN.0 as u32;
                self.post(dest, WM_KEYDOWN, vk as usize, key_bits(vk, false, false))
                    && self.post(dest, WM_KEYUP, vk as usize, key_bits(vk, true, false))
            } else {
                self.character(dest, ch, LPARAM(1))
            }
        })
    }

    pub(super) fn key(
        &mut self,
        vk: i32,
        unicode: i32,
        down: bool,
        mods: i32,
        repeat: bool,
    ) -> bool {
        if !(0..=254).contains(&vk) || mods & !(SHIFT | CTRL | ALT) != 0 || !self.ready() {
            return false;
        }
        if matches!(vk, 0x10..=0x12 | 0xa0..=0xa5) {
            // Modifiers are represented on the actual chord, and never left
            // depressed if the game loses focus before the physical release.
            return true;
        }
        if !down {
            if let Some(i) = self.keys.pressed.iter().position(|k| k.0 == vk) {
                let (_, key, dest) = self.keys.pressed.swap_remove(i);
                return self.post(dest, WM_KEYUP, key as usize, key_bits(key, true, false));
            }
            // Printable characters have no corresponding virtual-key down.
            return true;
        }
        self.keys.finish();
        let Some(dest) = self.keyboard_target() else {
            return false;
        };
        if vk == VK_A.0 as i32 && mods == CTRL && edit_control(dest.hwnd) {
            // The classic Edit control has no built-in Ctrl+A accelerator.
            return self.post(dest, EM_SETSEL, 0, LPARAM(-1));
        }
        let printable = char::from_u32(unicode as u32).filter(|c| !c.is_control());
        let mut key = vk as u32;
        let mut chord = mods;
        if let Some(ch) = printable
            && (mods & (CTRL | ALT) == 0 || mods & (CTRL | ALT) == CTRL | ALT)
        {
            if self.calculator
                && let Some(mapped) = calculator_key(ch)
            {
                key = mapped;
                chord = 0;
            } else {
                // Sending both WM_KEYDOWN and WM_CHAR would type twice in
                // applications using TranslateMessage.
                return self.character(dest, ch, key_bits(key, false, repeat));
            }
        }
        if key == 0
            || matches!(key, 0x1b | 0x5b | 0x5c)
            || (chord & ALT != 0 && matches!(key, 0x09 | 0x73))
            || (chord != 0 && !self.keys.chord(dest, self.client.pid, chord))
        {
            return false;
        }
        if !self.post(dest, WM_KEYDOWN, key as usize, key_bits(key, false, repeat)) {
            return false;
        }
        if !self.keys.pressed.iter().any(|k| k.0 == vk) {
            self.keys.pressed.push((vk, key, dest));
        }
        true
    }

    pub(super) fn release(&mut self) {
        self.release_pointer();
        for (_, vk, dest) in std::mem::take(&mut self.keys.pressed) {
            self.post(dest, WM_KEYUP, vk as usize, key_bits(vk, true, false));
        }
        self.keys.finish();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn modifier_mapping_is_scoped_and_composable() {
        let mut keys = [0u8; 256];
        keys[VK_CAPITAL.0 as usize] = 1;
        set_modifiers(&mut keys, SHIFT | CTRL);
        for key in [VK_CONTROL, VK_LCONTROL, VK_SHIFT, VK_LSHIFT] {
            assert_eq!(keys[key.0 as usize], 128);
        }
        assert_eq!(keys[VK_CAPITAL.0 as usize], 1);
        assert_eq!(keys[VK_MENU.0 as usize], 0);
    }

    #[test]
    fn key_flags_and_mapped_calculator_operations() {
        assert_eq!(key_bits(65, true, false).0 >> 30, 3);
        assert_eq!(key_bits(65, false, true).0 >> 30, 1);
        assert_eq!(calculator_key('8'), Some(56));
        assert_eq!(calculator_key('+'), Some(VK_ADD.0 as u32));
        assert_eq!(calculator_key('='), Some(VK_RETURN.0 as u32));
        assert_eq!(calculator_key('X'), None);
    }
}
