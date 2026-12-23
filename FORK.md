# Spaceman fork

Changes on `gabe/main` relative to [upstream `dev`](https://github.com/anomalyco/spaceman/tree/dev).

## Focus and workspaces

- **Floating windows** — Set `labs.focus_floating_windows = true` to include floats in
  `⌥H/J/K/L` and `spaceman ctl focus`. Off by default.
  - Navigation follows window centers and local split direction, so overlapping floats stay
    reachable without changing the layout or move commands.
- **Last used window** — `spaceman ctl focus recent --global` toggles between the last two
  windows across workspaces and displays, even within one app. Unbound by default. Native
  `⌘Tab` stays available.
- **Focus after close** — Prefer the most recently used window on the current workspace.
  - If the workspace is empty, try to focus Finder without opening or raising a window.
    If that fails, the parked app may still receive keystrokes.
  - For 1 second after a confirmed close, ignore focus moving to another app’s parked window
    unless a keypress or click intervenes. Simultaneous intentional activations can be missed.
  - For same-app windows, allow up to 400 ms for WindowServer to confirm a close during animation.

## Window rules

- `action = "auto"` bypasses `float_new_windows` for an app. Main windows tile while
  recognized dialogs and utility windows float.
- Add `workspace = "B"` to `auto`, `tile`, or `float` to set both behavior and destination
  in one first-match rule. Add `windows = "all"` to send every matching new window there.
- In Settings › Rules, drag an app to a workspace and right-click it to change behavior.

## Fullscreen Layout

- `⌥⇧F` overrides `single_window_max_width` and `single_window_max_height` so even a lone
  window fills the padded work area. Toggling back restores the caps.
- Drag outlines and launch previews use the same fullscreen bounds.

## Appearance

- **Focus border** — Enable `labs.focus_border` for a click-through AppKit ring behind the
  focused window. It tracks the window ID to handle overlapping windows with identical frames.
  - Stays aligned at the menu bar. Uses a 16 pt corner radius to match macOS windows.
  - Adapts each bottom corner to rounded displays when SkyLight reports the display radii.
  - Stays steady during trackpad swipes, as does `labs.dim_inactive_displays`. Upstream clears
    both on every possible desktop swipe, so they blink during slow HUD pans. They now hide only
    once macOS reports a Space change, up to about a second into a native desktop swipe.
  - `focus_border_width` accepts 1–8 pt (default 2). `focus_border_color` accepts `#RRGGBB`
    (default follows the theme). Neither changes window gaps.
- **Menu bar labels** — Set `menu_bar_font` to an installed PostScript name such as
  `Menlo-Regular` to keep single-character workspace labels the same width.
  - `menu_bar_font_size` accepts 8–16 pt (default 12 for a named font).

The four appearance keys under `[settings]` are file-only and reload live.

## Maintenance

- [Build and install](scripts/build-and-install-spaceman-fork) signs with a local Apple
  Development identity, verifies the bundle and config, then replaces and restarts Spaceman.
- [Rebase on upstream latest](.agents/skills/rebase-on-upstream-latest/SKILL.md) checks for
  dropped patches, regressions, and config incompatibilities in a separate worktree.
- Update this file with each fork change. Remove entries when upstream adopts them.
