//! The focus ring sits behind one native window. Only inactive-display dimming
//! needs full-screen Rune panels or a display topology timer.

use std::{
    collections::HashMap,
    sync::{Arc, Mutex},
    time::Duration,
};

use rune::{
    Color, Cx, El, KeyPolicy, OverlayHandle, OverlayInput, OverlayOptions, OverlayPlacement,
    OverlaySpec, Tx, el,
};
use spaceman::{app::UiFocusCues, macos};

use crate::overlay::{self, DIM_PANEL_NAMES, DISPLAY_CHECK, PanelAction};

const DIM_ALPHA: f32 = 0.24;
const DIM_FADE: Duration = Duration::from_millis(110);

fn ring_color(dark: bool, custom: Option<[u8; 3]>) -> [f32; 4] {
    if let Some(rgb) = custom {
        let [r, g, b] = rgb.map(|channel| f32::from(channel) / 255.0);
        return [r, g, b, 1.0];
    }
    let color = rune_theme_opencode::kit(dark).c.border_focus;
    let [r, g, b, _] = color.alpha(1.0).premul_srgb(1.0);
    [r, g, b, 0.92]
}

#[derive(Default)]
struct DimState {
    display: Option<u32>,
    reduce_motion: bool,
    topology_poll: Option<Arc<dyn Fn() + Send + Sync>>,
    watch_topology: bool,
}

impl DimState {
    fn apply(&mut self, next: Option<u32>, connected: &[u32], reduce_motion: bool) -> PanelAction {
        let previous = std::mem::replace(&mut self.display, next);
        let motion_changed = self.reduce_motion != reduce_motion;
        self.reduce_motion = reduce_motion;
        match (previous, next) {
            (None, None) => PanelAction::Noop,
            (Some(id), None) => PanelAction::Hide {
                instant: reduce_motion || !connected.contains(&id),
            },
            (None, Some(display)) => PanelAction::Show {
                display,
                retarget: true,
                instant: true,
            },
            (Some(old), Some(display)) if old == display && !motion_changed => PanelAction::Noop,
            (Some(old), Some(display)) => PanelAction::Update {
                display,
                retarget: old != display,
                instant: old != display || reduce_motion,
            },
        }
    }
}

struct SharedPanels {
    dims: Vec<OverlayHandle<DimState>>,
    assigned: Vec<Option<u32>>,
    desired: Vec<String>,
    last_connected: HashMap<String, u32>,
}

#[derive(Clone)]
pub struct FocusOverlayDriver {
    shared: Arc<Mutex<SharedPanels>>,
}

#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub fn install<S: 'static>(app: &mut rune::App<S>) -> FocusOverlayDriver {
    let dims: Vec<_> = DIM_PANEL_NAMES
        .iter()
        .map(|&name| {
            let spec = OverlaySpec::new(name, (800.0, 600.0), dim_view)
                .options(OverlayOptions {
                    placement: Some(OverlayPlacement::FullScreen),
                    input: OverlayInput::None,
                    keys: KeyPolicy::None,
                    prewarm: false,
                    ..Default::default()
                })
                .macos_level(macos::CLICK_THROUGH_OVERLAY_LEVEL as isize)
                .release_gpu_when_hidden()
                .poll(topology_poll);
            app.overlay(spec, DimState::default())
        })
        .collect();
    let poll_panel = dims[0].clone();
    let shared = Arc::new(Mutex::new(SharedPanels {
        assigned: vec![None; dims.len()],
        dims,
        desired: Vec::new(),
        last_connected: HashMap::new(),
    }));
    let weak = Arc::downgrade(&shared);
    poll_panel.update(move |state, _| {
        state.topology_poll = Some(Arc::new(move || {
            if let Some(shared) = weak.upgrade()
                && let Ok(mut panels) = shared.lock()
            {
                panels.reconcile(None);
            }
        }));
    });
    FocusOverlayDriver { shared }
}

impl FocusOverlayDriver {
    /// The bridge publishes only changed cues, including same-frame target swaps.
    pub fn apply(&self, cues: UiFocusCues) {
        let color = cues.border.as_ref().and_then(|border| border.color);
        macos::set_focus_border(
            cues.border.as_ref(),
            ring_color(false, color),
            ring_color(true, color),
        );
        if let Ok(mut panels) = self.shared.lock()
            && panels.desired != cues.dimmed_displays
        {
            panels.reconcile(Some(cues.dimmed_displays));
        }
    }
}

impl SharedPanels {
    fn reconcile(&mut self, desired: Option<Vec<String>>) {
        let connected = overlay::display_ids();
        if let Some(desired) = desired {
            self.desired = desired;
        } else if self.last_connected == connected {
            return;
        }
        self.last_connected = connected;
        let reduce_motion = overlay::reduce_motion();
        let connected_ids: Vec<_> = self.last_connected.values().copied().collect();
        let mut wanted: Vec<_> = self
            .desired
            .iter()
            .filter_map(|id| self.last_connected.get(id).copied())
            .collect();
        wanted.sort_unstable();
        wanted.dedup();
        self.assigned = overlay::assign_panels(&self.assigned, &wanted);
        let watch = !self.desired.is_empty();
        for (handle, &target) in self.dims.iter().zip(&self.assigned) {
            let panel = handle.clone();
            let connected = connected_ids.clone();
            handle.update_if(move |state, tx| {
                if state.topology_poll.is_some() && state.watch_topology != watch {
                    state.watch_topology = watch;
                    if watch {
                        tx.wake_after(DISPLAY_CHECK);
                    }
                }
                match state.apply(target, &connected, reduce_motion) {
                    PanelAction::Noop => false,
                    PanelAction::Show { display, .. } => {
                        panel.set_display(overlay::native(display));
                        tx.instant();
                        if reduce_motion {
                            panel.show();
                        } else {
                            panel.fade_in(DIM_FADE);
                        }
                        true
                    }
                    PanelAction::Update {
                        display,
                        retarget,
                        instant,
                    } => {
                        if retarget {
                            panel.set_display(overlay::native(display));
                        }
                        if instant {
                            tx.instant();
                        }
                        true
                    }
                    PanelAction::Hide { instant } => {
                        if instant {
                            tx.instant();
                            panel.hide();
                        } else {
                            panel.fade_out(DIM_FADE);
                        }
                        false
                    }
                }
            });
        }
    }
}

fn topology_poll(state: &mut DimState, _clock: f64, tx: &mut Tx) -> bool {
    if state.watch_topology
        && let Some(check) = &state.topology_poll
    {
        check();
        tx.wake_after(DISPLAY_CHECK);
    }
    false
}

fn dim_view(_state: &DimState, _cx: &mut Cx<DimState>) -> El {
    el().key("focus-dim-overlay")
        .w_full()
        .h_full()
        .fill(Color::BLACK.alpha(DIM_ALPHA))
        .a11y_hidden()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn custom_border_is_opaque_in_both_appearances() {
        for dark in [false, true] {
            assert_eq!(ring_color(dark, Some([255; 3])), [1.0; 4]);
            assert_eq!(ring_color(dark, None)[3], 0.92);
        }
    }

    #[test]
    fn assign_dim_panels_keeps_existing_slots_stable_and_clears_active_display() {
        let first = overlay::assign_panels(&[None, None, None, None], &[2, 3]);
        assert_eq!(first, vec![Some(2), Some(3), None, None]);
        let second = overlay::assign_panels(&first, &[1, 3]);
        assert_eq!(second, vec![Some(1), Some(3), None, None]);
        assert_eq!(
            overlay::assign_panels(&second, &[]),
            vec![None, None, None, None]
        );
    }

    #[test]
    fn dim_state_tracks_visibility_retarget_and_disconnect_hide() {
        let all = [1, 2, 3];
        let mut state = DimState::default();
        assert_eq!(state.apply(None, &all, false), PanelAction::Noop);
        assert_eq!(
            state.apply(Some(2), &all, false),
            PanelAction::Show {
                display: 2,
                retarget: true,
                instant: true
            }
        );
        assert_eq!(state.apply(Some(2), &all, false), PanelAction::Noop);
        assert_eq!(
            state.apply(Some(3), &all, false),
            PanelAction::Update {
                display: 3,
                retarget: true,
                instant: true
            }
        );
        assert_eq!(
            state.apply(None, &all, false),
            PanelAction::Hide { instant: false }
        );
        assert_eq!(state.apply(None, &all, false), PanelAction::Noop);
        state.apply(Some(3), &all, false);
        assert_eq!(
            state.apply(None, &[1, 2], false),
            PanelAction::Hide { instant: true }
        );
    }
}
