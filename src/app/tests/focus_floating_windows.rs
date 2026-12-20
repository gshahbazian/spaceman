use super::*;

fn setup() -> WorkspaceRuntime<FakeBackend> {
    let config = Config::parse("version = 1\n[labs]\nfocus_floating_windows = true\n").unwrap();
    runtime_with_config(FakeBackend::default(), config)
}

fn float(
    rt: &mut WorkspaceRuntime<FakeBackend>,
    id: u32,
    workspace: WorkspaceId,
    rect: crate::Rect,
) {
    rt.workspaces.own_floating(window(id), workspace);
    rt.backend.frames.insert(window(id), rect);
}

fn step(rt: &mut WorkspaceRuntime<FakeBackend>, direction: Direction, expected: u32) {
    rt.focus_relative(direction, outputs(), &AtomicBool::new(false))
        .unwrap();
    assert_eq!(rt.backend.focused, Some(window(expected)));
}

#[test]
fn overlapping_floats_follow_centers_not_stacking_and_leave_the_layout_alone() {
    let mut rt = setup();
    bind(&mut rt, WorkspaceId::ONE, &window(50));
    let before = rt.navigation_tiles(&outputs());
    float(&mut rt, 30, WorkspaceId::ONE, frame(290));
    float(&mut rt, 10, WorkspaceId::ONE, frame(300)); // same center as the tile
    float(&mut rt, 20, WorkspaceId::ONE, frame(310));
    rt.backend.focused = Some(window(30));
    rt.backend.stacking = Some(vec![20, 10, 30, 50]);
    step(&mut rt, Direction::Right, 50);
    step(&mut rt, Direction::Right, 10);
    step(&mut rt, Direction::Right, 20);
    step(&mut rt, Direction::Left, 10);
    step(&mut rt, Direction::Left, 50);
    assert_eq!(rt.navigation_tiles(&outputs()), before);
}

#[test]
fn floats_only_skip_hidden_windows_and_cross_displays_at_the_edge() {
    let mut rt = setup();
    float(&mut rt, 40, WorkspaceId::ONE, frame(0));
    float(&mut rt, 30, WorkspaceId::ONE, frame(50));
    float(&mut rt, 20, WorkspaceId::ONE, frame(50));
    float(&mut rt, 10, WorkspaceId::ONE, frame(25));
    rt.backend.ordered_out.insert(10);
    float(&mut rt, 55, WorkspaceId::new(2).unwrap(), frame(30));
    float(&mut rt, 60, WorkspaceId::SIX, frame(1050));
    rt.backend.focused = Some(window(40));
    step(&mut rt, Direction::Right, 20);
    step(&mut rt, Direction::Right, 30);
    step(&mut rt, Direction::Right, 60);
    step(&mut rt, Direction::Left, 30);
}

#[test]
fn a_float_overhanging_the_edge_stays_with_its_workspace() {
    let mut rt = setup();
    bind(&mut rt, WorkspaceId::ONE, &window(10));
    bind(&mut rt, WorkspaceId::ONE, &window(20));
    bind(&mut rt, WorkspaceId::SIX, &window(30));
    float(&mut rt, 40, WorkspaceId::ONE, frame(850));
    rt.backend.focused = Some(window(20));
    assert_eq!(
        rt.focus_target(Some(&window(20)), Direction::Right, &outputs()),
        Some(window(40))
    );
    step(&mut rt, Direction::Right, 40);
    step(&mut rt, Direction::Right, 30);
    step(&mut rt, Direction::Left, 40);
    step(&mut rt, Direction::Left, 20);
}

#[test]
fn center_over_a_nested_vertical_split_uses_up_and_down() {
    let mut rt = setup();
    for id in [10, 20, 30] {
        bind(&mut rt, WorkspaceId::ONE, &window(id));
    }
    let engine = rt.workspaces.engine_mut(WorkspaceId::ONE);
    assert!(engine.move_window_relative(&window(30), &window(20), Direction::Down));
    let right = rt
        .navigation_tiles(&outputs())
        .into_iter()
        .find(|tile| tile.window == window(20))
        .unwrap();
    float(
        &mut rt,
        40,
        WorkspaceId::ONE,
        crate::Rect {
            y: right.frame.y + 20,
            ..right.frame
        },
    );
    rt.backend.focused = Some(window(20));
    step(&mut rt, Direction::Down, 40);
    step(&mut rt, Direction::Down, 30);
    step(&mut rt, Direction::Up, 40);
    step(&mut rt, Direction::Up, 20);
}

#[test]
fn disabled_by_default_and_missing_frames_do_not_break_tile_navigation() {
    for mut rt in [runtime(FakeBackend::default()), setup()] {
        bind(&mut rt, WorkspaceId::ONE, &window(10));
        bind(&mut rt, WorkspaceId::ONE, &window(20));
        float(&mut rt, 30, WorkspaceId::ONE, frame(200));
        rt.backend.focused = Some(window(10));
        rt.backend.server_snapshot_unavailable = rt.config.labs().focus_floating_windows;
        step(&mut rt, Direction::Right, 20);
    }
}
