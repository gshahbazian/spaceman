//! Main-thread bridge to the single window-relative focus ring.

use crate::app::UiFocusBorder;

#[repr(C)]
struct Border {
    target: u32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    light: [f32; 4],
    dark: [f32; 4],
}

unsafe extern "C" {
    fn spaceman_set_focus_border(border: *const Border);
}

/// Order the ring behind the target or remove it. Colors are unpremultiplied sRGB.
pub fn set_focus_border(target: Option<&UiFocusBorder>, light: [f32; 4], dark: [f32; 4]) {
    let border = target.map(|cue| Border {
        target: cue.window_id,
        x: cue.frame.x,
        y: cue.frame.y,
        width: cue.frame.width,
        height: cue.frame.height,
        light,
        dark,
    });
    // SAFETY: AppKit checks the main thread and copies the fields synchronously.
    // A null pointer orders the panel out. No Rust references are retained.
    unsafe {
        spaceman_set_focus_border(border.as_ref().map_or(std::ptr::null(), std::ptr::from_ref))
    }
}
