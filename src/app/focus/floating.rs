//! Focus-only neighbors for floating windows. Like AeroSpace, use each float's
//! center to place it beside a tile in that tile's parent split. Never bind a
//! float to a real slot: directional moves and layout must still see only tiles.

use super::super::*;
use crate::{Axis, Rect};

impl<B: WorkspaceBackend> WorkspaceRuntime<B> {
    pub(super) fn floating_focus_tiles(
        &mut self,
        outputs: &macos::DisplayOutputs,
        mut tiles: Vec<NavigationTile>,
        frames: &std::collections::HashMap<u32, Rect>,
    ) -> Vec<NavigationTile> {
        tiles.retain(|tile| {
            !self.parked.contains_key(&tile.window)
                && (frames.contains_key(&tile.window.window_id)
                    || !self.backend.confirms_set_aside(&tile.window))
        });
        let mut result = Vec::new();
        for visible in self.visible_workspaces(outputs) {
            let workspace = visible.workspace;
            let display = self.layout_settings(visible.output).usable();
            let floats: Vec<_> = self
                .workspaces
                .floating_entries()
                .filter_map(|(window, home)| {
                    if home != workspace || self.parked.contains_key(window) {
                        return None;
                    }
                    let frame = *frames.get(&window.window_id)?;
                    let (width, height) = crate::geometry::overlap(frame, display);
                    (width > 0 && height > 0).then(|| NavigationTile {
                        window: window.clone(),
                        workspace,
                        frame,
                        display: Some(display),
                    })
                })
                .collect();
            if floats.is_empty() {
                continue;
            }
            let mut groups: Vec<_> = tiles
                .extract_if(.., |tile| tile.workspace == workspace)
                .map(|tile| vec![tile])
                .collect();
            let engine = self.workspaces.engine(workspace);
            if groups.is_empty() {
                let mut group = floats;
                order_neighbors(&mut group, display, engine.root_axis(), None);
                result.extend(group);
                continue;
            }
            for float in floats {
                // A center in a gap or beyond the display edge belongs to the closest cell.
                if let Some(group) = groups
                    .iter_mut()
                    .min_by_key(|group| distance_to_cell(float.frame, group[0].frame))
                {
                    group.push(float);
                }
            }
            for mut group in groups {
                if group.len() > 1 {
                    let anchor = &group[0];
                    let axis = engine
                        .slot_for_window(&anchor.window)
                        .and_then(|slot| engine.display_layout().parent_axis(slot))
                        .unwrap_or_else(|| engine.root_axis());
                    let cell = anchor.frame;
                    let anchor_id = anchor.window.window_id;
                    order_neighbors(&mut group, cell, axis, Some(anchor_id));
                }
                result.extend(group);
            }
        }
        result.extend(tiles);
        result
    }
}

fn distance_to_cell(frame: Rect, cell: Rect) -> i64 {
    let (x, y) = super::super::commands::rect_center(frame);
    let dx = i64::from(x - x.clamp(cell.x, cell.x + cell.width));
    let dy = i64::from(y - y.clamp(cell.y, cell.y + cell.height));
    dx * dx + dy * dy
}

// Subdivide only the navigation copy of the anchor's cell. The ordinary edge
// search can then step through even completely overlapping windows.
fn order_neighbors(group: &mut [NavigationTile], cell: Rect, axis: Axis, anchor: Option<u32>) {
    group.sort_by_key(|tile| {
        let frame = tile.frame;
        let center = match axis {
            Axis::Horizontal => 2 * i64::from(frame.x) + i64::from(frame.width),
            Axis::Vertical => 2 * i64::from(frame.y) + i64::from(frame.height),
        };
        let id = tile.window.window_id;
        (center, Some(id) != anchor, id)
    });
    let Ok(count) = i32::try_from(group.len()) else {
        return;
    };
    for (index, tile) in (0..count).zip(group) {
        let mut frame = cell;
        let (start, length) = match axis {
            Axis::Horizontal => (&mut frame.x, &mut frame.width),
            Axis::Vertical => (&mut frame.y, &mut frame.height),
        };
        let step = *length / count;
        let remainder = *length % count;
        *start += step * index + index.min(remainder);
        *length = step + i32::from(index < remainder);
        tile.frame = frame;
    }
}
