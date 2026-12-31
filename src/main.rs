mod editor;
mod output;
mod scene;

use global_hotkey::{
    GlobalHotKeyEvent, GlobalHotKeyManager, HotKeyState,
    hotkey::{HotKey, Modifiers},
};
use std::cell::RefCell;

unsafe extern "C" {
    fn run_app();
    fn request_capture();
}

fn main() {
    #[cfg(debug_assertions)]
    if std::env::args().nth(1).as_deref() == Some("--self-test") {
        unsafe extern "C" {
            fn integration_test();
        }
        unsafe { integration_test() }
        return;
    }

    #[cfg(debug_assertions)]
    if std::env::args().nth(1).as_deref() == Some("--check-displays") {
        unsafe extern "C" {
            fn check_displays();
        }
        unsafe { check_displays() }
        return;
    }
    GlobalHotKeyEvent::set_event_handler(Some(|event: GlobalHotKeyEvent| {
        if event.state == HotKeyState::Pressed {
            // Enqueue only. The Carbon handler still holds the manager lock.
            unsafe { request_capture() }
        }
    }));
    unsafe { run_app() }
}

thread_local! {
    static BINDING: RefCell<Option<(GlobalHotKeyManager,HotKey)>> = const { RefCell::new(None) };
}

// Called on the AppKit main thread. Only physical letters/digits are allowed,
// never media keys (which require an event tap).
#[unsafe(no_mangle)]
extern "C" fn bind_key(key: u8, flags: u32) -> bool {
    if !(key.is_ascii_uppercase() || key.is_ascii_digit()) || flags & 7 == 0 {
        return false;
    }
    let mut mods = Modifiers::empty();
    for (bit, m) in [
        (1, Modifiers::CONTROL),
        (2, Modifiers::ALT),
        (4, Modifiers::META),
        (8, Modifiers::SHIFT),
    ] {
        if flags & bit != 0 {
            mods |= m;
        }
    }
    let Ok(code) = (key as char).to_string().parse::<HotKey>() else {
        return false;
    };
    let new = HotKey::new(Some(mods), code.key);
    BINDING.with_borrow_mut(|binding| {
        if let Some((manager, old)) = binding {
            if *old == new {
                return true;
            }
            if manager.register(new).is_err() {
                return false;
            }
            if manager.unregister(*old).is_err() {
                let _ = manager.unregister(new);
                return false;
            }
            *old = new;
        } else {
            let Ok(manager) = GlobalHotKeyManager::new() else {
                return false;
            };
            if manager.register(new).is_err() {
                return false;
            }
            *binding = Some((manager, new));
        }
        true
    })
}
