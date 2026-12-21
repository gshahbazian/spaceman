//! Accordion: a split whose tiles stack in its frame, the focused one in front,
//! while directional focus walks the stack as if it were still split.

use super::super::focus::FOCUS_SETTLE;
use super::*;

fn config() -> Config {
    Config::parse("version = 1\n[settings]\nlayout = \"columns\"\n").unwrap()
}

/// `(1 / 2 / 3) | 4` on the main display with the column stacked, tile 2 focused.
fn stacked_column() -> (WorkspaceRuntime<FakeBackend>, [crate::PhysicalWindowId; 4]) {
    let windows = [window(10), window(20), window(30), window(40)];
    let backend = FakeBackend {
        focused: Some(windows[1].clone()),
        ..FakeBackend::default()
    };
    let mut runtime = runtime_with_config(backend, config());
    for window in &windows {
        bind(&mut runtime, WorkspaceId::ONE, window);
    }
    let engine = runtime.workspaces.engine_mut(WorkspaceId::ONE);
    assert!(engine.move_window_relative(&windows[1], &windows[0], Direction::Down));
    assert!(engine.move_window_relative(&windows[2], &windows[1], Direction::Down));
    runtime
        .toggle_accordion(outputs(), &AtomicBool::new(false))
        .unwrap();
    (runtime, windows)
}

fn applied(
    runtime: &WorkspaceRuntime<FakeBackend>,
    window: &crate::PhysicalWindowId,
) -> crate::Rect {
    runtime
        .backend
        .calls
        .iter()
        .rev()
        .find_map(|call| match call {
            BackendCall::Apply(applied, frame) if applied == window => Some(*frame),
            _ => None,
        })
        .unwrap()
}

fn focus(runtime: &mut WorkspaceRuntime<FakeBackend>, direction: Direction) {
    runtime
        .focus_relative(direction, outputs(), &AtomicBool::new(false))
        .unwrap();
    runtime.focus.age_request(FOCUS_SETTLE);
}

#[test]
fn stacked_tiles_share_the_column_beside_the_main_tile() {
    let (runtime, [first, second, third, main]) = stacked_column();
    let column = applied(&runtime, &first);
    assert_eq!(applied(&runtime, &second), column);
    assert_eq!(applied(&runtime, &third), column);
    let main = applied(&runtime, &main);
    assert!(column.x + column.width <= main.x, "{column:?} {main:?}");
    assert!(
        column.height > 700,
        "the column spans the display: {column:?}"
    );
}

#[test]
fn up_and_down_walk_the_stack_and_across_returns_to_the_stacked_tile_in_front() {
    let (mut runtime, [first, second, third, main]) = stacked_column();

    focus(&mut runtime, Direction::Down);
    assert_eq!(runtime.backend.focused.as_ref(), Some(&third));
    focus(&mut runtime, Direction::Up);
    assert_eq!(runtime.backend.focused.as_ref(), Some(&second));
    focus(&mut runtime, Direction::Up);
    assert_eq!(runtime.backend.focused.as_ref(), Some(&first));

    focus(&mut runtime, Direction::Right);
    assert_eq!(runtime.backend.focused.as_ref(), Some(&main));
    // Tile 1 is in front of the stack, so coming back lands on it, not on
    // whichever stacked cell lines up with the main tile's center.
    focus(&mut runtime, Direction::Left);
    assert_eq!(runtime.backend.focused, Some(first));
}

#[test]
fn toggling_again_restores_the_split_column() {
    let (mut runtime, [first, second, ..]) = stacked_column();
    runtime
        .toggle_accordion(outputs(), &AtomicBool::new(false))
        .unwrap();
    let (top, middle) = (applied(&runtime, &first), applied(&runtime, &second));
    assert_eq!(top.x, middle.x);
    assert!(top.y + top.height <= middle.y, "{top:?} {middle:?}");
}
