use std::collections::HashMap;

use crate::{Axis, Direction, Rect, ResizeDirection, SlotId, config::LayoutMode};

use super::super::{Child, LayoutTree, Node};

const OUTPUT: Rect = Rect {
    x: 0,
    y: 0,
    width: 1200,
    height: 800,
};

fn leaf(id: u64) -> Child {
    Child {
        weight: 1,
        node: Node::Leaf(SlotId(id)),
    }
}

fn split(axis: Axis, accordion: bool, children: Vec<Child>) -> Node {
    Node::Split {
        axis,
        auto_axis: false,
        accordion,
        children,
    }
}

/// A column of tiles 1-3 on the left half beside a main tile 4 on the right.
fn column_beside_main() -> LayoutTree {
    LayoutTree {
        root: split(
            Axis::Horizontal,
            false,
            vec![
                Child {
                    weight: 1,
                    node: split(Axis::Vertical, false, vec![leaf(1), leaf(2), leaf(3)]),
                },
                leaf(4),
            ],
        ),
    }
}

fn frame(tree: &LayoutTree, slot: u64) -> Rect {
    tree.placements(OUTPUT)
        .into_iter()
        .find(|(id, _)| *id == SlotId(slot))
        .unwrap()
        .1
}

fn order(tree: &LayoutTree) -> Vec<u64> {
    tree.slots().into_iter().map(|slot| slot.0).collect()
}

fn slots(ids: &[u64]) -> Vec<crate::Slot> {
    ids.iter()
        .map(|&id| crate::Slot {
            id: SlotId(id),
            binding: crate::BindingState::Bound(crate::PhysicalWindowId {
                app: crate::AppInstanceId {
                    pid: 1,
                    launched_at: 1,
                },
                window_id: id as u32,
            }),
        })
        .collect()
}

const LEFT_HALF: Rect = Rect {
    x: 0,
    y: 0,
    width: 600,
    height: 800,
};

#[test]
fn a_stacked_column_fills_its_half_beside_the_main_tile() {
    let mut tree = column_beside_main();
    let split_frames = tree.placements(OUTPUT);

    assert!(tree.toggle_accordion(SlotId(2)));

    for slot in 1..=3 {
        assert_eq!(frame(&tree, slot), LEFT_HALF);
    }
    assert_eq!(
        frame(&tree, 4),
        Rect {
            x: 600,
            ..LEFT_HALF
        }
    );
    // Navigation still reads the column as thirds, so up and down walk the stack.
    assert_eq!(tree.split_placements(OUTPUT), split_frames);

    assert!(tree.toggle_accordion(SlotId(2)));
    assert_eq!(tree.placements(OUTPUT), split_frames);
}

#[test]
fn toggling_the_main_tile_stacks_the_root() {
    let mut tree = column_beside_main();
    assert!(tree.toggle_accordion(SlotId(4)));
    assert_eq!(frame(&tree, 4), OUTPUT);
    assert_eq!(frame(&tree, 1).width, OUTPUT.width);
    assert!(!tree.toggle_accordion(SlotId(9)));
}

#[test]
fn saved_state_without_the_flag_loads_and_the_flag_round_trips() {
    let tree = column_beside_main();
    let json = serde_json::to_string(&tree).unwrap();
    assert!(!json.contains("accordion"), "{json}");
    let restored: LayoutTree = serde_json::from_str(&json).unwrap();
    assert_eq!(restored, tree);

    let mut stacked = tree;
    stacked.toggle_accordion(SlotId(1));
    let json = serde_json::to_string(&stacked).unwrap();
    assert!(json.contains("\"accordion\":true"), "{json}");
    let restored: LayoutTree = serde_json::from_str(&json).unwrap();
    assert_eq!(restored, stacked);
}

#[test]
fn a_tile_opened_from_a_stacked_tile_joins_the_stack() {
    for mode in [LayoutMode::Dwindle, LayoutMode::Columns] {
        let mut tree = column_beside_main();
        tree.toggle_accordion(SlotId(2));
        assert!(tree.sync_near(
            Axis::Horizontal,
            &slots(&[1, 2, 3, 4, 5]),
            Some(SlotId(2)),
            mode,
            OUTPUT,
        ));
        assert_eq!(order(&tree), [1, 2, 5, 3, 4], "{mode:?}");
        assert_eq!(frame(&tree, 5), LEFT_HALF, "{mode:?}");
    }
}

#[test]
fn a_tile_moved_onto_a_stacked_tile_joins_the_stack_from_any_side() {
    let mut tree = column_beside_main();
    tree.toggle_accordion(SlotId(1));
    assert!(tree.move_relative(SlotId(4), SlotId(2), Direction::Right));
    assert_eq!(order(&tree), [1, 2, 4, 3]);
    for slot in 1..=4 {
        assert_eq!(frame(&tree, slot), OUTPUT);
    }
}

#[test]
fn a_stack_closing_to_its_last_tile_keeps_the_layout_valid() {
    let mut tree = column_beside_main();
    tree.toggle_accordion(SlotId(1));
    let remaining = slots(&[1, 4]);
    tree.sync_near(
        Axis::Horizontal,
        &remaining,
        None,
        LayoutMode::Columns,
        OUTPUT,
    );
    assert!(tree.validate(&remaining).is_ok());
    assert_eq!(frame(&tree, 1), LEFT_HALF);
}

#[test]
fn resizing_a_stacked_tile_resizes_its_stack() {
    let mut tree = column_beside_main();
    tree.toggle_accordion(SlotId(2));
    assert!(tree.resize_by(SlotId(2), ResizeDirection::Grow, 50, OUTPUT));
    let grown = frame(&tree, 2);
    assert!(grown.width > LEFT_HALF.width, "{grown:?}");
    assert_eq!(grown.height, OUTPUT.height);
    assert_eq!(frame(&tree, 1), grown);
    assert_eq!(frame(&tree, 3), grown);
}

#[test]
fn dragging_a_stacked_window_edge_moves_the_stack_boundary() {
    let mut tree = column_beside_main();
    tree.toggle_accordion(SlotId(2));
    let dragged = Rect {
        width: 700,
        ..LEFT_HALF
    };
    assert!(tree.resize(SlotId(2), dragged, OUTPUT));
    for slot in 1..=3 {
        assert_eq!(frame(&tree, slot).width, 700);
    }
    assert_eq!(frame(&tree, 4).x, 700);
}

#[test]
fn minimum_heights_never_regroup_a_stack() {
    let mut tree = column_beside_main();
    tree.toggle_accordion(SlotId(2));
    // Three 500pt-tall windows cannot share 800pt as a split, but stacked each
    // gets all of it.
    let minimums: HashMap<_, _> = (1..=3).map(|id| (SlotId(id), (300, 500))).collect();
    let fitted = tree.fitted(OUTPUT, &minimums);
    assert_eq!(fitted, None);
}

#[test]
fn moving_across_a_stack_takes_the_tile_out_beside_it() {
    for (direction, expected) in [
        (Direction::Right, [1, 3, 2, 4]),
        (Direction::Left, [2, 1, 3, 4]),
    ] {
        let mut tree = column_beside_main();
        tree.toggle_accordion(SlotId(1));
        assert!(tree.move_out_of_accordion(SlotId(2), direction));
        assert_eq!(order(&tree), expected, "{direction:?}");
        assert_eq!(frame(&tree, 1), frame(&tree, 3), "{direction:?}");
        assert_ne!(frame(&tree, 2), frame(&tree, 1), "{direction:?}");
        assert_eq!(frame(&tree, 2).height, OUTPUT.height, "{direction:?}");
    }
}

#[test]
fn moving_an_unstacked_tile_is_not_a_move_out() {
    let mut tree = column_beside_main();
    assert!(!tree.move_out_of_accordion(SlotId(2), Direction::Right));
    tree.toggle_accordion(SlotId(1));
    assert!(!tree.move_out_of_accordion(SlotId(4), Direction::Left));
}

#[test]
fn moving_along_a_stacked_row_takes_the_tile_out_too() {
    // A whole row stacked: it shows no axis, so left and right leave it.
    let mut tree = LayoutTree {
        root: split(Axis::Horizontal, true, vec![leaf(7), leaf(2), leaf(1)]),
    };
    assert!(tree.move_out_of_accordion(SlotId(2), Direction::Right));
    assert_eq!(order(&tree), [7, 1, 2]);
    assert_eq!(frame(&tree, 7), LEFT_HALF);
    assert_eq!(frame(&tree, 1), LEFT_HALF);
    assert_eq!(
        frame(&tree, 2),
        Rect {
            x: 600,
            ..LEFT_HALF
        }
    );
}

#[test]
fn moving_down_a_stacked_column_takes_the_tile_out_below_it() {
    let mut tree = column_beside_main();
    tree.toggle_accordion(SlotId(1));
    assert!(tree.move_out_of_accordion(SlotId(2), Direction::Down));
    let top = Rect {
        height: 400,
        ..LEFT_HALF
    };
    assert_eq!(frame(&tree, 1), top);
    assert_eq!(frame(&tree, 3), top);
    assert_eq!(frame(&tree, 2), Rect { y: 400, ..top });
}
#[test]
fn the_last_tile_left_in_a_stack_stops_stacking() {
    let mut tree = LayoutTree {
        root: split(
            Axis::Horizontal,
            false,
            vec![
                Child {
                    weight: 1,
                    node: split(Axis::Vertical, true, vec![leaf(1), leaf(2)]),
                },
                leaf(3),
            ],
        ),
    };
    assert!(tree.move_out_of_accordion(SlotId(1), Direction::Right));
    assert_eq!(order(&tree), [2, 1, 3]);
    assert!(!serde_json::to_string(&tree).unwrap().contains("accordion"));
}

#[test]
fn a_tile_leaves_a_stack_filling_the_workspace() {
    let mut tree = LayoutTree {
        root: split(Axis::Vertical, true, vec![leaf(1), leaf(2), leaf(3)]),
    };
    assert!(tree.move_out_of_accordion(SlotId(2), Direction::Right));
    assert_eq!(frame(&tree, 1), LEFT_HALF);
    assert_eq!(frame(&tree, 3), LEFT_HALF);
    assert_eq!(
        frame(&tree, 2),
        Rect {
            x: 600,
            ..LEFT_HALF
        }
    );
}

#[test]
fn a_tile_leaves_a_stack_into_a_new_split_across_its_parent() {
    // A stacked top row over tile 3: leaving to the right splits the top half.
    let mut tree = LayoutTree {
        root: split(
            Axis::Vertical,
            false,
            vec![
                Child {
                    weight: 1,
                    node: split(Axis::Vertical, true, vec![leaf(1), leaf(2)]),
                },
                leaf(3),
            ],
        ),
    };
    assert!(tree.move_out_of_accordion(SlotId(1), Direction::Right));
    let top_half = Rect {
        height: 400,
        ..OUTPUT
    };
    assert_eq!(
        frame(&tree, 2),
        Rect {
            width: 600,
            ..top_half
        }
    );
    assert_eq!(
        frame(&tree, 1),
        Rect {
            x: 600,
            width: 600,
            ..top_half
        }
    );
    assert_eq!(frame(&tree, 3).y, 400);
}
