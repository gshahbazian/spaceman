---
name: rebase-on-upstream-latest
description: Review upstream Spaceman changes on the Blood branch, trial-rebase gabe/blood, test fork features and config compatibility, and suggest dotfiles updates.
---

# Rebase Spaceman on upstream latest

Default to the latest `upstream/blood`. Honor an explicit tag or revision. `gabe/main` is the
older Rust fork of `upstream/dev` and shares no history with this branch, so never rebase one onto
the other. Assessment alone does not install, edit dotfiles, move `gabe/blood`, or push. Follow
existing authorization without asking again.

## Assess and trial-rebase

1. Read `AGENTS.md` and `FORK.md`. Record the original branch, HEAD, and worktree status. Verify
   `origin` is `gshahbazian/spaceman` and `upstream` is `anomalyco/spaceman`.
   Fetch both remotes. Record `remote_sha=$(git rev-parse origin/gabe/blood)` for the push lease.
   Stop if local `gabe/blood` is missing, behind, or diverged from its remote. Preserve local
   commits and uncommitted work.
2. Pin `old_tip` to local `gabe/blood`, `old_base` to `git merge-base "$old_tip" upstream/blood`,
   and `target` to the requested upstream commit SHA. If the target predates the fork base or is
   on another line of development, explain before proceeding. If already current, say so rather
   than rewriting history.
3. Review commits and diffs from `old_base` to `target`. Compare them with
   `git log --oneline "$old_base..$old_tip"`. Identify breaking changes, overlapping upstream
   fixes, and fork commits that might now be redundant.
4. Compare the `toolchain` pin in `workspace.blood` at both revisions. If it moved, read that
   Blood release's notes and expect syntax or lint changes in fork code.
5. Read `~/Library/Application Support/Spaceman/config.toml` through its symlink, if it is one.
   Check Labs, named workspaces and displays, float/tile rules, and explicit bindings against
   the new behavior.
6. Create a fresh `gabe/check-upstream-<short-target-sha>` branch in a temporary worktree from
   `old_tip`. Never overwrite an existing trial. In that worktree run
   `git rebase --onto "$target" "$old_base"`. Leave feature branches untouched.
7. Record conflicts before resolving. Preserve upstream fixes and the fork's behavior,
   including floating focus, the local signing/install script, and this skill. Check for silently
   skipped commits. Stop and ask if behavior conflicts or a replacement is ambiguous. Keep commit
   titles lowercase.
8. Record `trial_tip`. Build the parity oracle from `gabe/main` (`cargo build` in its checkout;
   the binary is `target/debug/spaceman`), then review the following in the trial worktree:

   ```bash
   scripts/install-toolchain.sh
   git range-diff "$old_base..$old_tip" "$target..$trial_tip"
   git diff --check "$target..$trial_tip"
   bash -n scripts/build-and-install-spaceman-fork
   SPACEMAN_ORACLE=<gabe/main spaceman binary> scripts/check.sh all
   .build/spaceman config check "$HOME/Library/Application Support/Spaceman/config.toml"
   ```

   Verify the floating-focus regression tests ran, including overlapping windows, nested splits,
   and multiple displays. For UI edits, render previews with `scripts/build-macos.sh --previews`.
9. Report the target, trial branch, worktree path, SHA, conflicts and resolutions, dropped or
   changed commits, test totals, failures, skips, and config results. Distinguish automated checks
   from live testing. Separate required compatibility fixes from optional improvements. Leave the
   original checkout unchanged and keep the trial available for review.

## Only when requested

- **Config edits:** Edit the symlink target, not the symlink. Validate a temporary copy first.
  Don't enable new keys on an incompatible running build.
- **Install or live-test:** From the tested checkout run
  `./scripts/build-and-install-spaceman-fork`. This signs, replaces, and restarts the installed
  app. Reuse the existing Apple Development identity. Check `~/.local/bin/spaceman ctl status` and
  `~/.local/bin/spaceman doctor`. Do not rearrange or close user windows.
- **Promote:** Verify the trial is clean, checks passed, and `gabe/blood` still points at
  `old_tip`. Save a `gabe/backup-<short-old-tip>` branch first. Move only `gabe/blood` to the
  tested `trial_tip`, respecting checked-out worktrees and refusing to discard local changes.
  Never rewrite `blood`, `gabe/main`, or feature branches.
- **Push:** Verify the fetched remote SHA still matches the original lease. Run
  `git push --force-with-lease="refs/heads/gabe/blood:$remote_sha" origin gabe/blood:refs/heads/gabe/blood`
  using the SHA recorded before the trial. Stop on rejection; never refresh the lease just to
  retry. Verify local, remote, and tested tips match.
