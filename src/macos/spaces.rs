//! When macOS last changed the active Space (Mission Control desktops and
//! native fullscreen Spaces). `NSWorkspace` posts the change on the main thread
//! while the slide animation can still be running; the worker reads the time
//! to hold layout writes until the slide has settled, because windows from the
//! outgoing and incoming Spaces are both on screen while it runs.
//!
//! A trackpad swipe between desktops shows the arriving desktop's windows as
//! soon as the fingers move, often well before `NSWorkspace` posts the change
//! and sometimes with no change at all (a swipe dragged partway and reversed),
//! so the latest three- or four-finger touch is recorded too (#513).

use std::{
    sync::{
        OnceLock,
        atomic::{AtomicU8, AtomicU64, Ordering},
    },
    time::{Duration, Instant},
};

/// Process-relative reference for the stored timestamps.
static EPOCH: OnceLock<Instant> = OnceLock::new();
/// Nanoseconds after `EPOCH` of the latest change, plus one (zero means none).
static CHANGED_AT: AtomicU64 = AtomicU64::new(0);
/// Nanoseconds after `EPOCH` of the latest multi-finger touch, plus one.
static GESTURE_AT: AtomicU64 = AtomicU64::new(0);
/// Nanoseconds after `EPOCH` of the latest Mission Control / Exposé sighting, plus one.
static MISSION_CONTROL_AT: AtomicU64 = AtomicU64::new(0);
/// Nanoseconds after `EPOCH` of the latest application unhide, plus one.
static UNHIDDEN_AT: AtomicU64 = AtomicU64::new(0);
/// The strongest [`SpaceSignal`] since the main thread last took one (zero means none).
static PENDING: AtomicU8 = AtomicU8::new(0);

/// Why layout may need to wait for a macOS Space slide.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SpaceSignal {
    /// Three or four fingers are sliding: macOS may be changing desktops, or
    /// this is Spaceman's own workspace swipe.
    Gesture,
    /// macOS reported that the active Space changed.
    Changed,
}

impl SpaceSignal {
    const fn code(self) -> u8 {
        match self {
            Self::Gesture => 1,
            Self::Changed => 2,
        }
    }

    const fn from_code(code: u8) -> Option<Self> {
        match code {
            0 => None,
            1 => Some(Self::Gesture),
            _ => Some(Self::Changed),
        }
    }
}

fn epoch() -> Instant {
    *EPOCH.get_or_init(Instant::now)
}

fn record_timestamp(into: &AtomicU64) {
    let elapsed = u64::try_from(epoch().elapsed().as_nanos()).unwrap_or(u64::MAX - 1);
    into.store(elapsed.saturating_add(1), Ordering::Release);
}

/// Leaves `signal` for the main thread; a reported change outranks a gesture.
fn raise(pending: &AtomicU8, signal: SpaceSignal) {
    pending.fetch_max(signal.code(), Ordering::AcqRel);
}

fn take(pending: &AtomicU8) -> Option<SpaceSignal> {
    SpaceSignal::from_code(pending.swap(0, Ordering::AcqRel))
}

fn load(from: &AtomicU64) -> Option<Instant> {
    match from.load(Ordering::Acquire) {
        0 => None,
        stored => Some(epoch() + Duration::from_nanos(stored - 1)),
    }
}

/// Records an active-Space change happening now.
pub(super) fn note_active_space_change() {
    record_timestamp(&CHANGED_AT);
    raise(&PENDING, SpaceSignal::Changed);
}

/// Records three or four fingers on the trackpad now: macOS may be sliding
/// between desktops before it reports any Space change.
pub(super) fn note_space_gesture() {
    record_timestamp(&GESTURE_AT);
    raise(&PENDING, SpaceSignal::Gesture);
}

/// When macOS last changed the active Space, if it has since launch.
#[must_use]
pub fn last_active_space_change() -> Option<Instant> {
    load(&CHANGED_AT)
}

/// Records Mission Control, App Exposé, or Show Desktop on screen now.
pub(super) fn note_mission_control() {
    record_timestamp(&MISSION_CONTROL_AT);
}

/// Records an application unhiding now (`NSWorkspaceDidUnhideApplicationNotification`).
pub(super) fn note_application_unhidden() {
    record_timestamp(&UNHIDDEN_AT);
}

/// When three or four fingers last touched the trackpad, if they have since launch.
#[must_use]
pub fn last_space_gesture() -> Option<Instant> {
    load(&GESTURE_AT)
}

/// When Mission Control, App Exposé, or Show Desktop was last seen on screen.
#[must_use]
pub fn last_mission_control() -> Option<Instant> {
    load(&MISSION_CONTROL_AT)
}

/// When macOS last unhid an application, if it has since launch.
#[must_use]
pub fn last_application_unhide() -> Option<Instant> {
    load(&UNHIDDEN_AT)
}

/// Whether the active Space changed, or a desktop swipe may be under way,
/// since the last call. A change wins when both happened.
#[must_use]
pub fn take_space_signal() -> Option<SpaceSignal> {
    take(&PENDING)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_reported_change_outranks_a_gesture_in_either_order_and_is_taken_once() {
        use SpaceSignal::{Changed, Gesture};
        for (raised, expected) in [
            (vec![], None),
            (vec![Gesture, Gesture], Some(Gesture)),
            (vec![Gesture, Changed], Some(Changed)),
            (vec![Changed, Gesture], Some(Changed)),
        ] {
            let pending = AtomicU8::new(0);
            for signal in raised {
                raise(&pending, signal);
            }
            assert_eq!(take(&pending), expected);
            assert_eq!(take(&pending), None);
        }
    }
}
