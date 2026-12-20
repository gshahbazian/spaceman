---
name: rebase-on-upstream-latest
description: Review upstream Spaceman changes, trial-rebase gabe/main, test fork features and config compatibility, and suggest dotfiles updates.
---

# Rebase Spaceman on upstream latest

Default to the latest `upstream/dev`. If asked for the latest stable release, use
`gh release view --repo anomalyco/spaceman --json tagName --jq .tagName` instead.
Honor an explicit tag or revision. Assessment alone does not install, edit dotfiles,
move `gabe/main`, or push. Follow existing authorization without asking again.

## Assess and trial-rebase

1. Read `AGENTS.md`. Record the original branch, HEAD, and worktree status. Verify
   `origin` is `gshahbazian/spaceman` and `upstream` is `anomalyco/spaceman`.
   Fetch both remotes and upstream tags. Record `remote_sha=$(git rev-parse origin/gabe/main)`
   for the push lease. Stop if local `gabe/main` is missing, behind, or diverged
   from its remote. Preserve local commits and uncommitted work.
2. Pin `old_tip` to local `gabe/main`, `old_base` to `git merge-base "$old_tip" upstream/dev`,
   and `target` to the requested upstream commit SHA. If the target predates the
   fork base or is on another line of development, explain before proceeding.
   If already current, say so rather than rewriting history.
3. Review `changelog/`, commits and diffs from `old_base` to `target`. Compare
   them with `git log --oneline "$old_base..$old_tip"`. Identify breaking changes,
   overlapping upstream fixes, and fork commits that might now be redundant.
4. Read `~/Library/Application Support/Spaceman/config.toml` through its symlink
   (normally `../dotfiles/spaceman/config.toml` relative to the original checkout).
   Check Labs, named workspaces and displays, float/tile rules, and the explicit
   Meh focus/switch and Option+Shift move bindings against the new behavior.
5. Create a fresh `gabe/check-upstream-<short-target-sha>` branch in a temporary
   worktree from `old_tip`. Never overwrite an existing trial. In that worktree run
   `git rebase --onto "$target" "$old_base"`. Leave feature branches untouched.
6. Record conflicts before resolving. Preserve upstream fixes and the fork's
   behavior, including floating focus, the local signing/install script, and this
   skill. Check for silently skipped commits. Stop and ask if behavior conflicts
   or a replacement is ambiguous. Keep commit titles lowercase.
7. Record `trial_tip` and review the following in the trial worktree:

   ```bash
   git range-diff "$old_base..$old_tip" "$target..$trial_tip"
   git diff --check "$target..$trial_tip"
   bash -n scripts/build-and-install-spaceman-fork
   scripts/check --no-web
   target/debug/spaceman config check "$HOME/Library/Application Support/Spaceman/config.toml"
   ```

   Run full `scripts/check` for website changes or before merging. Verify the
   floating-focus regression tests ran, including overlapping windows, nested
   splits, and multiple displays. Follow the repo's snapshot guidance for UI edits.
8. Report the target, trial branch, worktree path, SHA, conflicts and resolutions,
   dropped or changed commits, test totals, failures, skips, and config results.
   Distinguish automated checks from live testing. Separate required compatibility
   fixes from optional improvements. Leave the original checkout unchanged and
   keep the trial available for review.

## Only when requested

- **Config edits:** Edit the symlink target, not the symlink. Validate a temporary
  copy first. Don't enable new keys on an incompatible running build.
- **Install or live-test:** From the tested checkout run
  `./scripts/build-and-install-spaceman-fork`. This signs, replaces, and restarts
  the installed app. Reuse the existing Apple Development identity. Check
  `~/.local/bin/spaceman ctl status` and `~/.local/bin/spaceman doctor`. Respect
  `AGENTS.md` live-test restrictions; do not rearrange or close user windows.
- **Promote:** Verify the trial is clean, checks passed, and `gabe/main` still
  points at `old_tip`. Save a `gabe/backup-<short-old-tip>` branch first. Move
  only `gabe/main` to the tested `trial_tip`, respecting checked-out worktrees
  and refusing to discard local changes. Never rewrite `dev` or feature branches.
- **Push:** Verify the fetched remote SHA still matches the original lease. Run
  `git push --force-with-lease="refs/heads/gabe/main:$remote_sha" origin gabe/main:refs/heads/gabe/main`
  using the SHA recorded before the trial. Stop on rejection; never refresh the
  lease just to retry. Verify local, remote, and tested tips match.
