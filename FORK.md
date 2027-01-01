# Spaceman fork, in Blood

Changes on `gabe/blood` relative to
[upstream `blood`](https://github.com/anomalyco/spaceman/tree/blood). They port the Rust fork on
`gabe/main`, which shares no Git history with this branch.

## Focus

- **Floating windows:** Set `labs.focus_floating_windows = true` to include floats in
  `⌥H/J/K/L` and `spaceman ctl focus`. Off by default.
  - Navigation follows window centers and local split direction, so overlapping floats stay
    reachable without changing the layout or move commands.

## Window rules

- `action = "auto"` bypasses `float_new_windows` for an app. Main windows tile while
  recognized dialogs and utility windows float.
- Add `workspace = "B"` to `auto`, `tile`, or `float` to set both behavior and destination
  in one first-match rule. Add `windows = "all"` to send every matching new window there.
- In Settings > Rules, drag an app to a workspace and right-click it to change behavior.

## Appearance

- **Focus border:** Adds to upstream's `labs.focus_border`, a click-through ring behind the
  focused window.
  - `focus_border_width` accepts 1 to 8 pt (default 2). `focus_border_color` accepts `#RRGGBB`
    (default follows the theme). Neither changes window gaps. Both keys go under `[settings]`,
    are file-only and reload live.
  - Adapts each bottom corner to rounded displays when SkyLight reports the display radii.
  - Uses a 16 pt window corner radius. Upstream's 12 pt leaves a gap at the corners.

Unlike `gabe/main`, there is no menu bar font setting. Upstream's labels are already fixed-width
(SF Mono, 12 pt). Remove `menu_bar_font` and `menu_bar_font_size` from a config made for
`gabe/main`, because unknown keys reject the whole file.

Fullscreen Layout ignoring the single-window size caps is now upstream's, off by default. Set
`labs.fullscreen_ignores_caps = true` to keep the `gabe/main` behavior.

## Maintenance

- [Build and install](scripts/build-and-install-spaceman-fork) signs with a local Apple
  Development identity, verifies the bundle and config, then replaces and restarts Spaceman.
- [Rebase on upstream latest](.agents/skills/rebase-on-upstream-latest/SKILL.md) checks for
  dropped patches, regressions, and config incompatibilities in a separate worktree.
- Run CLI parity against a `spaceman` binary built from `gabe/main`, not the frozen upstream
  oracle, whose help and `config show` output lack the fork's keys. Four config help cases
  differ because `gabe/main` also lists its font keys and lacks `fullscreen_ignores_caps`.
- Update this file with each fork change. Remove entries when upstream adopts them.
