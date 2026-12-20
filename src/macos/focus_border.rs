//! Main-thread bridge to the single window-relative focus ring.

use crate::app::UiFocusBorder;

#[repr(C)]
struct Border {
    target: u32,
    stroke: f32,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    light: [f32; 4],
    dark: [f32; 4],
    bottom: [f32; 2],
}

// Use the larger distance from the two physical edges, not the Dock work area.
fn bottom_corners(cue: &UiFocusBorder, [left, right]: [f32; 2]) -> [f32; 2] {
    let frame = cue.frame;
    let screen = cue.screen;
    let bottom_gap = (screen.y + screen.height - frame.y - frame.height).max(0);
    let radius = |r: f32, gap: i32| (r - 0.5 * gap.max(bottom_gap) as f32).max(16.0);
    [
        radius(left, frame.x - screen.x),
        radius(right, screen.x + screen.width - frame.x - frame.width),
    ]
}

unsafe extern "C" {
    fn spaceman_set_focus_border(border: *const Border);
}

/// Order the ring behind the target or remove it. Colors are unpremultiplied sRGB.
pub fn set_focus_border(target: Option<&UiFocusBorder>, light: [f32; 4], dark: [f32; 4]) {
    let border = target.map(|cue| Border {
        target: cue.window_id,
        stroke: f32::from(cue.stroke_width),
        x: cue.frame.x,
        y: cue.frame.y,
        width: cue.frame.width,
        height: cue.frame.height,
        light,
        dark,
        bottom: bottom_corners(
            cue,
            super::display_ids()
                .get(&cue.display_id)
                .map_or([0.0; 2], |&id| super::display_bottom_radii(id)),
        ),
    });
    // SAFETY: AppKit checks the main thread and copies the fields synchronously.
    // A null pointer orders the panel out. No Rust references are retained.
    unsafe {
        spaceman_set_focus_border(border.as_ref().map_or(std::ptr::null(), std::ptr::from_ref))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Rect;

    #[test]
    fn bottom_corners_follow_the_larger_gap_on_each_side() {
        let mut cue = UiFocusBorder {
            window_id: 1,
            stroke_width: 2,
            color: None,
            display_id: "left".into(),
            screen: Rect {
                x: -1000,
                y: -200,
                width: 1000,
                height: 800,
            },
            frame: Rect {
                x: -994,
                y: 194,
                width: 400,
                height: 400,
            },
        };
        let radii = [40.0, 48.0];
        assert_eq!(bottom_corners(&cue, radii), [37.0, 16.0]);
        cue.frame.width = 974;
        assert_eq!(bottom_corners(&cue, radii), [37.0, 38.0]);
        cue.frame.y = 169;
        assert_eq!(bottom_corners(&cue, radii), [24.5, 32.5]);
        cue.frame.y = 100;
        assert_eq!(bottom_corners(&cue, radii), [16.0; 2]);
    }

    #[test]
    fn overhang_never_exceeds_display_radius_and_square_screens_keep_the_base() {
        let cue = UiFocusBorder {
            window_id: 1,
            stroke_width: 2,
            color: None,
            display_id: "main".into(),
            screen: Rect {
                x: 0,
                y: 0,
                width: 800,
                height: 600,
            },
            frame: Rect {
                x: -10,
                y: 10,
                width: 820,
                height: 600,
            },
        };
        assert_eq!(bottom_corners(&cue, [40.0, 0.0]), [40.0, 16.0]);
        assert_eq!(bottom_corners(&cue, [0.0; 2]), [16.0; 2]);
    }
}
