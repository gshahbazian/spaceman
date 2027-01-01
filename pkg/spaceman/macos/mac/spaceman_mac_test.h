/* Test-only C ABI declarations for `pkg/spaceman/macos` (`TestNative` in `native_tests.blood`).
 *
 * Kept out of `spaceman_mac.h` and marked hidden visibility because Blood v0.0.27
 * `Package`/`Ffi`/`Link` has no `test_c_sources` or `test_c_flags` (and `native_opt_flags`
 * emits no `-DBLOOD_TEST`/`-DNDEBUG`). Release builds dead-strip these symbols and
 * `scripts/build-macos.sh` asserts zero `spaceman_mac_test_` symbols via `/usr/bin/nm`.
 */
#pragma once

#include "spaceman_mac.h"

#define SM_TEST_HOOK __attribute__((visibility("hidden")))

#ifdef __cplusplus
extern "C" {
#endif

SM_TEST_HOOK uint8_t spaceman_mac_test_should_strip_option(const uint8_t *payload, uint64_t payload_len);
SM_TEST_HOOK int32_t spaceman_mac_test_suppress_scroll(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap
);
SM_TEST_HOOK void spaceman_mac_test_guide_origin(
    const SmRect *settings, const SmRect *visible,
    int32_t width, int32_t height, uint8_t protected_mode,
    double *out_x, double *out_y
);
/* Pure `sm_guide_analyze_windows` hook (`permission_guide.m`).
 * Little-endian payload (no header, no trailing bytes):
 *   i32 self_pid, i32 modal_layer, u32 count,
 *   for each: i32 pid, i32 layer, f64 alpha, f64 x, f64 y, f64 width, f64 height,
 *     u8 flags (bit 0 = is_settings_owner, bit 1 = is_system_prompt_owner,
 *               bit 2 = is_ignored_chrome; bits 3..7 must be 0).
 * Returns bitmask (bit 0 = has_settings_frame, bit 1 = has_blocking_sheet_or_prompt),
 * or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_guide_analyze_windows(
    const uint8_t *payload, uint64_t payload_len
);
/* Little-endian payload (no SMW1 header; no trailing bytes; `str` is
 * `u32 byte_len + raw UTF-8`, `opt_str` is `u8 tag` 0 or 1 followed by `str`):
 *   i64     layer
 *   u8      accessory        (0/1)
 *   str     subrole          (e.g. "AXStandardWindow")
 *   u8      modal            (0/1)
 *   u8      fullscreen       (0=Absent, 1=Disabled, 2=Enabled)
 *   u8      zoom             (0=Absent, 1=Disabled, 2=Enabled)
 *   u8      close            (0=Absent, 1=Disabled, 2=Enabled)
 *   u8      close_enabled    (0=Absent, 1=Disabled, 2=Enabled)
 *   u8      minimize_enabled (0=Absent, 1=Disabled, 2=Enabled)
 *   u8      cancel_button    (0/1)
 *   u8      default_button   (0/1)
 *   u8      title_ui_element (0/1)
 *   str     bundle_id
 *   opt_str identifier
 *   opt_str document
 *
 * Returns `UINT32_MAX` on malformed input (NULL non-empty payload, truncated
 * or trailing bytes, or out-of-range flag/button values), otherwise a bitmask
 * (when bit 0 is clear, bits 1..4 stay 0 while bits 5..8 are still computed):
 *   bit 0: valid_subrole
 *   bit 1: is_ignored
 *   bit 2: is_dialog
 *   bit 3: needs_zoom_button
 *   bit 4: is_rescuable_offscreen_dialog
 *   bit 5: is_chromium_popup
 *   bit 6: is_file_panel_identifier
 *   bit 7: is_primary
 *   bit 8: is_buttonless
 */
SM_TEST_HOOK uint32_t spaceman_mac_test_classify(const uint8_t *payload, uint64_t payload_len);
/* Pure SM_WIRE_SETTINGS decode hook (creates zero windows and touches no NSApp).
 * Requires out_cap >= 10 when out_counts != NULL. On SM_OK writes:
 *   [0]=op, [1]=pane, [2]=active_ws, [3]=displays, [4]=workspaces,
 *   [5]=rules, [6]=default_floats, [7]=shortcuts, [8]=labs, [9]=activity_recent.
 * Returns SM_ERR_INVALID on malformed, truncated, out-of-range, or trailing bytes. */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Pure frame-write predicate hook (`apply.m`).
 * `flags`: bit 0 = has_before, bit 1 = has_actual, bit 2 = moved, bit 3 = sized.
 * Returns packed bits (or UINT32_MAX on NULL pointer):
 *   bits 0..1: write_plan (0=PositionThenSize, 1=SizeThenPosition, 2=SizeMoveSize)
 *   bit  2:    drifted
 *   bit  3:    arrived_short
 *   bits 4..7: frame_outcome (SM_OUTCOME_*)
 *   bit  8:    position_matches(actual, target)
 *   bit  9:    parked_at(actual, target) (SM_FRAME_MODE_PARKED, tolerance 64) */
SM_TEST_HOOK uint32_t spaceman_mac_test_frame_logic(
    const SmRect *before, const SmRect *target, const SmRect *actual,
    const SmRect *output, int32_t tolerance, uint8_t flags
);
/* Pure `sm_write_frame_with` / `sm_apply_frame_with` simulation hook (`apply.m`).
 * `mode` 0..2 runs `sm_write_frame_with` for plan `mode` (bit k of `size_fail_mask` /
 * `pos_fail_mask` fails the k-th call with `kAXErrorCannotComplete`).
 * `mode` 3 runs full `sm_apply_frame_with` starting at `before` where `set_size` snaps the
 * window back to `before` (Little Arc #705 re-anchor) and `set_position` moves origin to `target`.
 * Writes call trace bytes ('P' = position, 'S' = size) into `out_calls`, sets `*out_actual`,
 * and sets `*out_meta` = (moved ? 1 : 0) | (sized ? 2 : 0) | (outcome << 4).
 * Returns number of calls written (>= 0), or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_frame_apply(
    uint8_t mode,
    const SmRect *before, const SmRect *target, const SmRect *output,
    int32_t tolerance, uint8_t size_fail_mask, uint8_t pos_fail_mask,
    uint8_t *out_calls, uint64_t out_calls_cap,
    SmRect *out_actual, uint32_t *out_meta
);
/* Pure `focus_first` and `lane_assignment` hook (`apply.m`).
 * Copies `pids` rotated via `sm_focus_first_groups` (when `has_first != 0`) into `out_pids`.
 * Computes `lane_count` for `(app_count, max_lanes)` (0 when `app_count == 0`), writes
 * `(lane_index << 16) | app_index` in lane-major order to `out_lanes[0..app_count]`, and sets
 * `*out_lane_count`. Returns `SM_MAX_APPLY_LANES` (> 0) on success, or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_managed_order(
    const int32_t *pids, uint64_t pids_len,
    int32_t *out_pids, uint64_t out_pids_cap,
    uint8_t has_first, int32_t first_pid,
    uint32_t app_count, uint32_t max_lanes,
    uint32_t *out_lanes, uint64_t out_lanes_cap,
    uint32_t *out_lane_count
);
/* Pure per-app `kAXErrorAPIDisabled` set hook (`apply.m`).
 * Exercises insert, dedup, same-pid new-incarnation replacement, clear on `kAXErrorSuccess` and
 * `kAXErrorCannotComplete`, `sm_clear_app_ax_blocked`, `SM_AX_BLOCKED_CAP` FIFO eviction, and
 * `trusted == false` gating, then clears the set before returning. Returns 0 on success or a
 * positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_ax_blocked_set(void);
/* Pure `SmKeyWindowRecord` layout, `sm_post_key_window_pair`, and SkyLight symbol-resolution
 * hook (`focus.m`). Uses sysctl, dlopen/dlsym, and NSProcessInfo.operatingSystemVersion only
 * (zero WindowServer/HID/AX IPC).
 * Requires `out_record_cap >= 0x100` and `out_info_cap >= 9`. Writes:
 *   [0] = sizeof(SmKeyWindowRecord)
 *   [1] = _Alignof(SmKeyWindowRecord)
 *   [2] = sm_skylight_functions() != NULL ? 1 : 0
 *   [3] = invalid-arg rejection mask: bit 0=(-1,1), bit 1=(0,1), bit 2=(1,0)
 *   [4] = pair return mask: bit 0=(both ok -> true), bit 1=(down fails -> false),
 *         bit 2=(up fails -> false)
 *   [5..7] = packed edges for each of the 3 pair runs: count | (edge0 << 8) | (edge1 << 16)
 *   [8] = host macOS major from NSProcessInfo.operatingSystemVersion (0 on failure),
 *         independent of sm_current_macos_version / sm_parse_macos_major / sm_is_tested_macos_major. */
SM_TEST_HOOK int32_t spaceman_mac_test_key_window_record(
    uint32_t window_id, uint32_t event_type,
    uint8_t *out_record, uint64_t out_record_cap,
    uint32_t *out_info, uint64_t out_info_cap
);
/* Pure macOS major version parser and gate (`focus.m`).
 * Returns 0 = parse failed, 1 = parsed and untested, 2 = parsed and tested. */
SM_TEST_HOOK uint8_t spaceman_mac_test_macos_major(
    const uint8_t *version, uint64_t version_len,
    uint32_t *out_major
);
/* Pure `sm_classify_menu_item` hook (`tabs.m`).
 * Little-endian payload (no header, no trailing bytes):
 *   opt_str identifier, opt_str title, u8 use_system_loctable (0/1),
 *   u32 extra_count, str[extra_count] extra_localized.
 * Returns 0=Other, 1=Title, 2=Selector, or `SM_ERR_INVALID`. */
SM_TEST_HOOK int32_t spaceman_mac_test_tabs_classify(const uint8_t *payload, uint64_t payload_len);
/* Reads AppKit's cached `MenuCommands.loctable` translation count (file read only, no AX).
 * Sets `*out_has_english` to 1 iff "Move Tab to New Window" is present. */
SM_TEST_HOOK uint32_t spaceman_mac_test_tabs_loctable_count(uint8_t *out_has_english);
/* Pure `sm_is_transient_ax_error` bitmask for:
 *   bit 0=CannotComplete, bit 1=APIDisabled, bit 2=NoValue,
 *   bit 3=AttributeUnsupported, bit 4=Failure, bit 5=InvalidUIElement. */
SM_TEST_HOOK uint8_t spaceman_mac_test_tabs_transient_mask(void);
/* Pure `hover_target` hook (`ax.m`); never calls CGWindowList or `sm_note_mission_control`.
 * Little-endian payload (no header, no trailing bytes):
 *   i32 point_x, i32 point_y, i32 own_pid,
 *   u32 screen_count, SmRect[screen_count],
 *   u32 window_count, for each: i32 pid, u32 id, i64 layer, f64 alpha, SmRect frame,
 *     opt_str owner_name, opt_str owner_bundle.
 * Returns SM_OK (sets `*out_window_id`), SM_ERR_NOT_FOUND, or SM_ERR_INVALID. */
SM_TEST_HOOK int32_t spaceman_mac_test_hover_target(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_window_id
);
/* Pure `sm_is_expose_overlay_surface` hook (`ax.m`).
 * Little-endian payload (no header, no trailing bytes):
 *   i64 layer, SmRect frame, u32 screen_count, SmRect[screen_count],
 *   opt_str owner_bundle, opt_str owner_name.
 * Returns 1 (true), 0 (false), or SM_ERR_INVALID. */
SM_TEST_HOOK int32_t spaceman_mac_test_expose_overlay(const uint8_t *payload, uint64_t payload_len);
/* Pure `sm_round_i32` hook (`ax.m`). */
SM_TEST_HOOK int32_t spaceman_mac_test_round_i32(double value);
/* Pure `sm_screen_locked_from` and `sm_session_dict_is_locked` hook (`ax.m`, #963).
 * Returns 0 on success or a positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_screen_lock(void);
/* Pure `sm_is_rescuable_focused_offscreen_window` hook (`observe.m`, #963).
 * Returns 0 on success or a positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_focused_offscreen_rescuable(void);
/* Pure `sm_should_skip_missing_window_id` hook (`observe.m`, #998).
 * Returns 0 on success or a positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_missing_window_id(void);
/* Pure launch-time match hook (`ax.m`):
 *   bit 0 = sm_same_launch(observed, recorded)
 *   bit 1 = sm_kernel_start_matches_launch(observed, recorded). */
SM_TEST_HOOK uint8_t spaceman_mac_test_launch_match(uint64_t observed, uint64_t recorded);
/* Pure `sm_rect_contains_within(rect, point.x, point.y, SM_RESIZE_BORDER_REACH)` hook (`ax.m`). */
SM_TEST_HOOK uint8_t spaceman_mac_test_rect_reaches_point(const SmRect *rect, const SmPoint *point);
/* Reads `getpid()` and `sm_proc_start_ms(getpid(), ...)` (libproc only; no AX/WS/HID).
 * Returns 1 iff self succeeded and `sm_proc_start_ms(0, ...)` returned false. */
SM_TEST_HOOK uint8_t spaceman_mac_test_self_proc_start(int32_t *out_pid, uint64_t *out_started_ms);
/* Scans `NSWorkspace.sharedWorkspace.runningApplications` for the oldest (smallest
 * non-zero `launched_at`) non-terminated app with `pid > 0`, non-empty
 * `bundleIdentifier`, and a valid `sm_proc_start_ms`. Does not call
 * `spaceman_mac_app_bundle_id`. Returns `SM_OK`, `SM_ERR_NOT_FOUND`,
 * `SM_ERR_BUFFER_TOO_SMALL` (setting `*out_len`), or `SM_ERR_INVALID`. */
SM_TEST_HOOK int32_t spaceman_mac_test_sample_bundled_app(
    SmAppId *out_app,
    uint8_t *out_bundle,
    uint64_t out_cap,
    uint64_t *out_len
);
/* Pure focus orchestration hook (`focus.m`); zero AX/SkyLight/WindowServer/sleep IPC.
 * Little-endian payload (no header, no trailing bytes), starting with `u8 mode`:
 *   0 (focus_sequence):         u8 raise_attempt (0..3), u8 frontmost_state (0=fail, 1=ok, 2=unanswered), u8 activate_ok (0/1)
 *                               trace: 'R' raise, 'F' frontmost, 'A' activate; info[0] = SmAppFocus
 *   1 (single_window_sequence): u8 incarnation (0/1), u8 prepare_attempt (0..3),
 *                               u8 skylight_ok (0/1), u8 raise_attempt (0..3)
 *                               trace: 'I' incarnation, 'E' evict, 'P' prepare, 'K' skylight,
 *                               'R' raise; info[0] = SmSingleWindowFocus
 *   2 (interpret_preflight):    u8 main_err (0=Success, 1=InvalidUIElement, 2=AttributeUnsupported,
 *                               3=CannotComplete), u8 main_unanswered (0/1),
 *                               u8 frame_state (0=absent, 1=present, 2=unanswered)
 *                               trace: 'G' has_frame; info[0] = SM_ATTEMPT_* (0..3)
 *   3 (focus_window_with):      u8 frontmost_rule (0=never, 1=always, 2=polls>=p, 3=single>=p,
 *                               4=app>=p), u32 param,
 *                               u8 single_count (1..8), u8[single_count] single_results (0..3),
 *                               u8 app_count (1..8), u8[app_count] app_results (0..3)
 *                               trace: 'S' single, 'A' app; info[0] = focused (0/1)
 *   4 (raise_with_focus):       u8 set_focus (0/1), u8 main_err (0..3), u8 main_unanswered (0/1),
 *                               u8 focused_err (0..3), u8 focused_unanswered (0/1),
 *                               u8 raise_err (0..3), u8 raise_unanswered (0/1)
 *                               trace: 'M' main, 'F' focused, 'R' raise; info[0] = SM_ATTEMPT_*
 * Requires `out_info_cap >= 6`:
 *   [0]=result, [1]=polls, [2]=sleeps, [3]=total_slept_ms,
 *   [4]=all_sleeps_equal_poll (0/1), [5]=reasserts.
 * Returns trace bytes written (>= 0), or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_focus_sequence(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out_calls, uint64_t out_calls_cap,
    uint32_t *out_info, uint64_t out_info_cap
);
/* Pure Finder-desktop focus handoff hook (`focus.m`); zero NSWorkspace/AX/WindowServer IPC.
 * Exercises `sm_is_finder_desktop_entry`, `sm_finder_window_blocks_desktop`,
 * `sm_finder_cg_list_has_blocking_window`, and `sm_focus_desktop_with`.
 * Returns 0 on success or a positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_focus_desktop(void);
/* Pure display geometry/sleep hook (`displays.m`); zero CoreGraphics/AppKit IPC.
 *   mode 0: sm_rect_from_appkit(*a, primary_height) -> *out_rect, returns 1.
 *   mode 1: sm_menu_bar_strip(*a, *b, out_rect) -> returns 1 if present, 0 if hidden.
 *   mode 2: sm_all_displays_asleep(has_online = a->x != 0, count = a->y in 0..32,
 *           ids = 1..count, asleep(id) = (mask >> (id - 1)) & 1) -> returns 1 or 0.
 * Returns `SM_ERR_INVALID` on NULL/out-of-range inputs. */
SM_TEST_HOOK int32_t spaceman_mac_test_display_logic(
    uint8_t mode,
    const SmRect *a, const SmRect *b,
    double primary_height, uint32_t mask,
    SmRect *out_rect
);
/* Pure AXObserver retry-backoff and subscription-sync hook (`events.m`); zero AX/CFRunLoop IPC.
 * Requires `out_info_cap >= 12`. Writes:
 *   [0]=first_delay_ns, [1]=second_delay_ns, [2]=capped_delay_ns,
 *   [3]=sync1_changed | (sync2_changed << 1),
 *   [4]=has_retry_1 | (has_retry_2 << 1), [5]=retry_at_1, [6]=retry_at_2,
 *   [7]=attempt_count, [8]=packed sorted attempt pids (1 byte each),
 *   [9]=exit_sync_changed | (exit_has_next_retry << 1),
 *   [10]=released_count, [11]=released_pid_0.
 * Returns `SM_OK` or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_event_schedule(
    uint64_t *out_info, uint64_t out_info_cap
);
/* Pure workspace-change distributed-notification name/payload validation and binary-plist/JSON
 * round-trip hook (`events.m`, #1076). Never posts to `NSDistributedNotificationCenter`.
 * Returns 0 on success or a positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_workspace_notification(
    const uint8_t *full_json, uint64_t full_json_len,
    const uint8_t *minimal_json, uint64_t minimal_json_len
);
/* Pure key-modifier and secure-input app-name hook (`input.m`); zero HID/CGEventTap/IOKit IPC.
 *   mode 0: sm_carbon_modifiers((CGEventFlags)a) -> *out_val, returns SM_OK.
 *   mode 1: sm_flags_changed((u32)a, (u32)b) -> *out_val = opt_down | (cmd_up << 1)
 *           | (opt_down ? ((u64)(u32)b << 32) : 0), returns SM_OK.
 *   mode 2: sm_app_name_from_path(path, path_len) -> copies into `out`, sets *out_val = len,
 *           returns SM_OK, SM_ERR_NOT_FOUND, or SM_ERR_BUFFER_TOO_SMALL.
 *   mode 3: sm_strip_option_flag((CGEventFlags)a) -> *out_val, returns SM_OK.
 *   mode 4: sm_option_side_from_flags((CGEventFlags)a) -> *out_val, returns SM_OK.
 *   mode 5: sm_option_key_matches((u8)a, (u8)b) -> *out_val (0/1), returns SM_OK.
 *   mode 6: sm_is_sided_option_chord((u32)a) -> *out_val (0/1), returns SM_OK.
 *   mode 7: sm_hotkey_tap_decide sequence from LE payload in `path`:
 *           u8 option_key (0..2), u32 entry_count,
 *           entry_count x { u32 id, u32 key_code, u32 modifiers },
 *           u32 step_count,
 *           step_count x { u32 key_code, u64 flags, u8 step_flags }
 *             (bit 0 = is_key_up, bit 1 = autorepeat, bit 2 = secure_input,
 *              bit 3 = reset_swallowed; bits 4..7 must be 0).
 *           Writes step_count x { u8 decision (0=pass,1=swallow,2=fire), u32 id } into `out`,
 *           sets *out_val = step_count * 5. Returns SM_OK, SM_ERR_INVALID, or
 *           SM_ERR_BUFFER_TOO_SMALL. */
SM_TEST_HOOK int32_t spaceman_mac_test_input_pure(
    uint8_t mode, uint64_t a, uint64_t b,
    const uint8_t *path, uint64_t path_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_val
);
/* Pure `sm_swipe_tap_masks` hook (`swipes.m`). Requires `out_cap >= 4`.
 * Writes `[0]=listen_mask, [1]=scroll_mask, [2]=gesture_bit, [3]=scroll_bit`. */
SM_TEST_HOOK int32_t spaceman_mac_test_swipe_tap_masks(
    uint8_t suppress_scroll,
    uint64_t *out_masks, uint64_t out_cap
);
/* Pure `sm_scroll_event_from_cg` hook (`swipes.m`) via `CGEventCreateScrollWheelEvent`
 * (zero `CGEventSourceButtonState` and zero event tap). Requires `out_meta_cap >= 4`.
 * Writes `out_meta[0]=is_continuous, [1]=phase, [2]=momentum, [3]=phase_consts_match`,
 * plus `*out_dx`, `*out_dy`. */
SM_TEST_HOOK int32_t spaceman_mac_test_scroll_event_from_cg(
    uint8_t pixel_units,
    int32_t wheel1, int32_t wheel2,
    int64_t phase, int64_t momentum,
    uint32_t *out_meta, uint64_t out_meta_cap,
    double *out_dx, double *out_dy
);
/* Pure `sm_swipe_collect_touches` and `sm_swipe_event_touches` hook (`swipes.m`, #1072).
 * Uses runtime-allocated fake touch/event classes (no event tap, no `sm_log` output, no static
 * ObjC class metadata kept in release builds) plus a real `NSEventTypeApplicationDefined` event.
 * Returns 0 on success or a positive failing check index. */
SM_TEST_HOOK int32_t spaceman_mac_test_swipe_collect_touches(void);
/* Pure observation helper hook (`observe.m`); zero AX IPC and zero `sm_log` output.
 * Requires `out_info_cap >= 5`.
 *   mode 0: sm_sanitize_ax_token(input) -> `out`, out_info[0]=len, out_info[1]=max_chars.
 *   mode 1: isolated `SmObserveDiagLog` dedupe/cap/reset -> out_info[0]=cap,
 *           out_info[1]=bitmask (0=first, 1=dup, 2=restarted, 3=all_fill, 4=dup_at_cap, 5=overflow),
 *           out_info[2..4]=len after fill / dup_at_cap / overflow.
 *   mode 2: sm_attrs_is_settable short-circuit on `SM_ATTRS_FAILED(CannotComplete)` ->
 *           out_info[0] bit 0=AXPosition, bit 1=AXSize.
 *   mode 3: sm_interpret_ax_title mapping -> out_info[0] bits 0..5 for
 *           "Work", NoValue, AttributeUnsupported, CannotComplete, APIDisabled, non-string. */
SM_TEST_HOOK int32_t spaceman_mac_test_observe_pure(
    uint8_t mode,
    const uint8_t *input, uint64_t input_len,
    uint8_t *out, uint64_t out_cap,
    uint32_t *out_info, uint64_t out_info_cap
);
/* Pure `sm_login_action_for` hook (`login_item.m`); zero `SMAppService` calls.
 * Returns 0=Noop, 1=Register, 2=Unregister, 3=OpenSettings, or `SM_ERR_INVALID`. */
SM_TEST_HOOK int32_t spaceman_mac_test_login_action(uint8_t op, int32_t current_status);
/* Pure offscreen shadow-cache parity hooks (`hud.m`, `window_overlay.m`); no window or `NSApp`.
 * Writes `out_info[0]=max_channel_diff`, `out_info[1]=max_edge_alpha`, `out_info[2]=reused`,
 * `out_info[3]=cleared` (HUD) or `sm_draw_integer_scale` sanity bitmask `0x7f` (overlay). */
SM_TEST_HOOK int32_t spaceman_mac_test_hud_shadow_cache(
    uint32_t scale, uint32_t pill_width_pt, uint32_t *out_info, uint64_t out_info_cap
);
SM_TEST_HOOK int32_t spaceman_mac_test_wo_shadow_cache(
    uint32_t scale, uint32_t width_pt, uint32_t height_pt,
    uint32_t *out_info, uint64_t out_info_cap
);
/* Offscreen layer checks: shadow stretch, implicit actions, display and resize.
 * Creates a deferred panel on the main thread, never orders it onscreen. */
SM_TEST_HOOK uint32_t spaceman_mac_test_wo_layers(void);
/* Pure SM_WIRE_GHOST_OVERLAY decode hook (creates zero windows and touches no NSApp).
 * Requires out_cap >= 4 when out_counts != NULL. On SM_OK writes:
 *   [0]=reduced, [1]=display_count, [2]=total_slots, [3]=single_slots.
 * Returns SM_ERR_INVALID on malformed, truncated, over-cap, or trailing bytes. */
SM_TEST_HOOK int32_t spaceman_mac_test_ghost_overlay_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Pure Ghost Slots `SlotTier` classification hook (`ghost_overlay.m`).
 * Requires out_info != NULL and out_cap >= 4. Writes:
 *   [0]=tier (0=Hero, 1=Regular, 2=Compact, 3=Micro), [1]=shows_title (0/1),
 *   [2]=shows_status (0/1), [3]=round(icon_size * 100). */
SM_TEST_HOOK int32_t spaceman_mac_test_ghost_slot_tier(
    double width, double height,
    uint32_t *out_info, uint64_t out_cap
);
/* Pure SM_WIRE_FOCUS_CUES decode hook (creates zero windows and touches no NSApp).
 * Requires out_cap >= 4 when out_counts != NULL. On SM_OK writes:
 *   [0]=reduced, [1]=has_border, [2]=dimmed_count, [3]=border_window_id.
 * Returns SM_ERR_INVALID on malformed, truncated, over-cap, or trailing bytes. */
SM_TEST_HOOK int32_t spaceman_mac_test_focus_cues_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Focus border outset geometry, layer guard, and deferred panel constraint hook (`focus_overlay.m`).
 * Never orders a window onscreen. Returns a bitmask (0x3ff on main thread):
 *   bit 0: 2 pt outset rect on all 4 sides
 *   bit 1: 2 pt outset rect flush with menu bar (y = 25) and screen edges
 *   bit 2: ring concentric with the window, split in three for a rounded display's corners
 *   bit 3: wants_border rejects window_id == 0 and accepts non-zero
 *   bit 4: layer guard allows 0, 3, 8 and rejects -1, 24, 25
 *   bit 5: deferred SmFocusBorderPanel keeps constrainFrameRect:toScreen: unchanged and flags set
 *   bit 6: front-to-back 3-state z-order relation (below, drifted, target missing, guards)
 *   bit 7: reorder decision (skip, drift, level change, unassigned border ID, missing, hiding)
 *   bit 8: bounded 50/150/400 ms settle schedule (no early stop, stale gen, re-arm, cancel)
 *   bit 9: raise/app-focus notification filters (no main-queue dispatch while inactive). */
SM_TEST_HOOK uint32_t spaceman_mac_test_focus_border_rules(void);
/* Pure focus-ring corner math. `geometry` is display bottom-left and bottom-right radius,
 * then screen x/y/width/height, then window x/y/width/height. Writes [left, right] radii. */
SM_TEST_HOOK int32_t spaceman_mac_test_focus_bottom_corners(
    const int32_t *geometry, uint64_t geometry_len,
    double *out_radii, uint64_t out_cap
);
/* Pure WindowServer/hover self-exclusion hook for the behind-window focus border (`ax.m`).
 * Returns 0x0f: bit 0 hover skips own border (layers 0/3/8), bit 1 other own-PID window still
 * blocks hover, bit 2 ordinary-entry skips own border (layers 0/3), bit 3 keeps other/foreign/0. */
SM_TEST_HOOK uint32_t spaceman_mac_test_focus_border_exclusion(void);
/* Fixed-width menu bar label measurement hook (`status_item.m`; zero NSStatusItem, zero windows).
 * Requires out_info != NULL and out_cap >= 6. On SM_OK writes:
 *   [0]=bitmask (0x0f: label-font equal, numbers-font equal, "10" > "1", layout_width equal),
 *   [1]=label single-char ceil width, [2]=label "10" ceil width,
 *   [3]=numbers single-char ceil width, [4]=numbers "10" ceil width,
 *   [5]=round(label "A" height * 100). */
SM_TEST_HOOK int32_t spaceman_mac_test_status_label_widths(
    uint32_t *out_info, uint64_t out_cap
);
/* Dry-run Command-Tab watchdog, key-mapping, and marker JSON test hooks (`command_tab.m`). */
SM_TEST_HOOK int32_t spaceman_mac_test_command_tab_watchdog(
    const uint8_t *tmp_dir, uint64_t tmp_dir_len
);
SM_TEST_HOOK int32_t spaceman_mac_test_command_tab_key(
    const uint16_t *letters, uint64_t letters_len,
    int64_t key_code, uint8_t shift,
    uint8_t *out_sub, uint8_t *out_arg, uint8_t *out_repeats
);
SM_TEST_HOOK int32_t spaceman_mac_test_command_tab_marker(
    const uint8_t *json, uint64_t json_len,
    uint32_t *out_agent_pid, uint32_t *out_watchdog_pid
);
/* Pure SM_WIRE_STATUS_ITEM decode hook (`status_item.m`; zero NSStatusItem, windows, or NSApp).
 * Requires out_cap >= 9 when out_counts != NULL. On SM_OK writes:
 *   [0]=flags (bit 0=visible, 1=automatic, 2=hudEnabled, 3=trusted,
 *              4=has statusLine, 5=has secureInputLine, 6=has updateVersion),
 *   [1]=loginStatus, [2]=effective contentKind (PAUSED when !automatic),
 *   [3]=numbers, [4]=layouts, [5]=total_tiles,
 *   [6]=sections (0 when !automatic), [7]=total_rows, [8]=total_pids.
 * Returns SM_ERR_INVALID on malformed, truncated, invalid-UTF-8, non-0/1 bool,
 * over-cap, or trailing bytes, and SM_ERR_BUFFER_TOO_SMALL when out_cap < 9. */
SM_TEST_HOOK int32_t spaceman_mac_test_status_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Pure SM_WIRE_SWITCHER decode hook (`switcher.m`; zero windows, zero NSApp).
 * Requires out_cap >= 8 when out_counts != NULL. On SM_OK writes:
 *   [0]=op, [1]=flags (bit 0=reduceMotion, 1=currentOnly, 2=inDesks,
 *                      3=hasSelected, 4=has previewDrag),
 *   [2]=apps, [3]=total_app_windows, [4]=displays,
 *   [5]=total_workspaces, [6]=total_tiles, [7]=total_floating.
 * Returns SM_ERR_INVALID on malformed, truncated, over-cap, or trailing bytes,
 * and SM_ERR_BUFFER_TOO_SMALL when out_cap < 8. */
SM_TEST_HOOK int32_t spaceman_mac_test_switcher_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Pure Desk Switcher layout, stage-fit, and transform-inversion hook (`switcher.m`;
 * zero windows, zero NSApp). Checks FullscreenDeck chip bounds/hit-testing for
 * 2/4/10/32 tiles in landscape and portrait, 3x36 and 8x36 multi-display stage fit
 * below 0.4, and mid-spring viewRectFromStageRect <-> stagePointFromViewPoint round-trip.
 * Returns 0 on success or a positive failing check index (1..8). */
SM_TEST_HOOK int32_t spaceman_mac_test_switcher_layout(void);
/* Pure SM_WIRE_ONBOARDING decode hook (`onboarding.m`; zero windows, zero NSApp).
 * Requires out_cap >= 8 when out_counts != NULL. On SM_OK writes:
 *   [0]=op, [1]=step, [2]=conflicts, [3]=workspaces, [4]=total_tiles,
 *   [5]=floating, [6]=prompt_keycaps,
 *   [7]=flags0 | (flags1 << 8) | (accessibility << 16) | (loginStatus << 24).
 * Returns SM_ERR_INVALID on malformed, truncated, over-cap, or trailing bytes,
 * and SM_ERR_BUFFER_TOO_SMALL when out_cap < 8. */
SM_TEST_HOOK int32_t spaceman_mac_test_onboarding_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Pure onboarding conflict parity hook (`onboarding.m`; zero CFPreferences/NSWorkspace/NSApp).
 * Little-endian payloads (no SMW1 header, no trailing bytes; `str` = u32 len + UTF-8,
 * `opt_str` = u8 tag 0/1 + str). Does not use the TLS pending slot; sets *out_len on
 * SM_OK and SM_ERR_BUFFER_TOO_SMALL.
 *   mode 0: empty payload -> u32 count, count x { str bundle_id, str name } (kSmKnownWms).
 *   mode 1: opt_str bundle_id, opt_str executable -> opt_str matched_name.
 *   mode 2: u8 kind (0..2), str name -> str label, str action_label.
 *   mode 3: i64 macos_major, u8 stage (0=unset,1=false,2=true), u8 edge[3] (0..2)
 *           -> u8 flags (bit 0=stage_manager, bit 1=edge_tiling), i64 since_major (9 bytes).
 *   mode 4: str a, str b -> u8 order (0=less, 1=equal, 2=greater) via UTF-8 byte order. */
SM_TEST_HOOK int32_t spaceman_mac_test_onboarding_conflicts(
    uint8_t mode,
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);
/* Pure onboarding Try-it stage parity hook (`onboarding_stage.m`; zero windows, zero NSApp).
 * Does not use the TLS pending slot; sets *out_len on SM_OK and SM_ERR_BUFFER_TOO_SMALL.
 *   mode 0: a=desk.mode (0..2), b=desk.focus (0..1)
 *           -> 2 x { f64 x, f64 y, f64 w, f64 h, u8 pose } (66 LE bytes; 0=Tiled,1=Lifted,2=Behind).
 *   mode 1: a=workspace (0..1), b=slot (0..1) -> raw UTF-8 bundle ID (no length prefix). */
SM_TEST_HOOK int32_t spaceman_mac_test_onboarding_stage(
    uint8_t mode, uint8_t a, uint8_t b,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);
/* Pure `sm_restore_command_tab_with` hook (`input.m`; zero SkyLight IPC, zero globals).
 * `fail_mask`: bit 0 = hotkey 1 fails with `fail_code_1` (must be non-zero),
 *   bit 1 = hotkey 2 fails with `fail_code_2` (must be non-zero),
 *   bit 2 = simulate missing SkyLight (calls `sm_restore_command_tab_with(NULL, NULL, ...)`).
 *   Bits 3..7 must be 0.
 * `readback_mask`: bit 0 = hotkey 1 reads back enabled, bit 1 = hotkey 2 reads back enabled.
 *   Bits 2..7 must be 0.
 * Writes `*out_call_mask`: bit 0 = set(1,true), bit 1 = set(2,true), bit 2 = is(1), bit 3 = is(2).
 * Returns `SM_OK`, `SM_RESTORE_READBACK_OFF`, `SM_ERR_UNAVAILABLE`, `SM_ERR_FAILED`, or
 * `SM_ERR_INVALID`. */
SM_TEST_HOOK int32_t spaceman_mac_test_restore_command_tab(
    uint8_t fail_mask,
    int32_t fail_code_1,
    int32_t fail_code_2,
    uint8_t readback_mask,
    uint8_t *out_call_mask,
    uint32_t *out_hotkey,
    int32_t *out_cg_error
);
/* Pure `sm_write_key_table` + `sm_utf16_one_scalar` hook (`input.m`; zero TIS/UCKeyTranslate IPC,
 * does not use the TLS pending slot). Little-endian payload (no SMW1 header, no trailing bytes):
 *   u32 held_state, u32 entry_count (<= 1024),
 *   entry_count x { u16 key_code (< 128), u32 modifier_state,
 *     u8 flags (bit 0 = fail no-dead call, bit 1 = fail dead-state probe; bits 2..7 = 0),
 *     u32 dead_state, u8 utf16_len (0..16), u16[utf16_len] utf16 }.
 * First matching `(key_code, modifier_state)` wins; unmatched pairs emit no scalar.
 * Writes `u16 count, count x { u16 key_code, u8 flags, u32 scalar }` into `out` and sets
 * `*out_len` on `SM_OK` and `SM_ERR_BUFFER_TOO_SMALL`. Returns `SM_ERR_FAILED` when translation
 * fails (including lone UTF-16 surrogates) or `SM_ERR_INVALID` on malformed input. */
SM_TEST_HOOK int32_t spaceman_mac_test_write_key_table(
    const uint8_t *payload,
    uint64_t payload_len,
    uint8_t *out,
    uint64_t out_cap,
    uint64_t *out_len
);
/* Pure `sm_ct_resolve_char_key` hook (`command_tab.m`; zero TIS IPC, does not use TLS slot).
 * Little-endian payload (no SMW1 header, no trailing bytes):
 *   u32 primary_count (<= 512), primary_count x { u16 key_code, u8 flags, u32 scalar },
 *   u32 ascii_count (<= 512),   ascii_count   x { u16 key_code, u8 flags, u32 scalar },
 *   u32 query_count (<= 256),   query_count   x u32 scalar.
 * `flags` allows only `SM_KEY_FLAG_SHIFT` (bit 0) and `SM_KEY_FLAG_DEAD` (bit 1).
 * Writes `query_count` LE `u16` key codes (`0xFFFF` when unresolved) into `out` and sets
 * `*out_len = query_count * 2` on `SM_OK` and `SM_ERR_BUFFER_TOO_SMALL`. */
SM_TEST_HOOK int32_t spaceman_mac_test_command_tab_resolve_keys(
    const uint8_t *payload,
    uint64_t payload_len,
    uint8_t *out,
    uint64_t out_cap,
    uint64_t *out_len
);
/* Pure `SmTouchFilter` sequence hook (`swipes.m`; parity with `TouchFilter`).
 * LE payload (no header, no trailing bytes): u32 op_count, then ops by `u8 tag`:
 *   0: reset()
 *   1: accept(f64 at, u8 count (0..16), u8 began, u8 lifted (0/1), f64 stale_limit,
 *             u8 id_count (0..16), u64[id_count] ids) -> writes 0=skip, 1=accept, 2=restart
 *   2: are_all_new(u8 id_count (0..16), u64[id_count] ids) -> writes 0/1
 * Returns bytes written (>= 0), or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_touch_filter(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap
);
/* Pure `SmFireTracker` sequence hook (`swipes.m`; parity with `Swipe.Tracker`).
 * LE payload (no header, no trailing bytes): f64 initial_threshold (finite, > 0), u32 op_count,
 * then ops by `u8 tag`:
 *   0: reset()
 *   1: set_threshold(f64 threshold) (finite, > 0)
 *   2: hold(f64 at)
 *   3: frame(f64 at, u8 count (0..16), count x { f64 x, f64 y }) -> writes 0, 3, or 4
 * Returns bytes written (>= 0), or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_fire_tracker(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap
);
/* Pure `SmSpaceSlide` sequence hook (`swipes.m`; parity with `SpaceSlide`).
 * LE payload (no header, no trailing bytes): u32 op_count, then ops by `u8 tag`:
 *   0: reset()
 *   1: frame(u8 count (0..16), count x { f64 x, f64 y }) -> writes 0/1
 * Returns bytes written (>= 0), or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_space_slide(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap
);
/* Pure `SmScrubTracker` sequence hook (`swipes.m`; parity with `ScrubTracker`).
 * LE payload (no header, no trailing bytes): u8 initial_fingers (3 or 4), u32 op_count,
 * then ops by `u8 tag`:
 *   0: reset()
 *   1: cancel()
 *   2: hold(f64 at)
 *   3: set_fingers(u8 fingers) (3 or 4; resets tracker only when changed)
 *   4: frame(f64 at, u8 lifted (0/1), u8 count (0..16), count x { f64 x, f64 y })
 *      -> writes bitmask: bit 0 = active, bit 1 = released, bit 2 = cancelled
 *   5: is_active() -> writes 0/1
 * Returns bytes written (>= 0), or negative `SM_ERR_*`. */
SM_TEST_HOOK int32_t spaceman_mac_test_scrub_tracker(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap
);
/* Event-ring and TLS sensitive pending-buffer hook (`runtime.m`; zero windows, zero NSApp).
 * Snapshots and restores `g_ring_*` under `g_ring_mutex` (calling `sm_event_push_locked` so
 * normal/priority pushes do not call `sm_wake_main`, plus `sm_event_push` for the oversized
 * and NULL-payload rejections) and checks: normal fill + fast-path FIFO eviction, 32 KiB
 * priority reserve (normal blocked when priority fills normal limit; priority overflow when
 * full), wrapped-head slow-path compaction, oversized-event `g_ring_dropped`, and `memset_s`
 * zeroing of the calling thread's TLS sensitive pending buffer on `copy_pending`,
 * `discard_pending`, `sm_pending_begin` overwrite, and direct-fit `sm_pending_finish`.
 * Returns 0 on success or a positive failing check index (1..27). */
SM_TEST_HOOK int32_t spaceman_mac_test_runtime_ring_and_pending(void);
/* Pure SM_WIRE_WINDOW_OVERLAY decode hook (`window_overlay.m`; zero windows, zero NSApp).
 * Requires out_cap >= 6 when out_counts != NULL. On SM_OK writes:
 *   [0]=op, [1]=reduced (0/1), [2]=displays, [3]=total_workspaces,
 *   [4]=total_apps, [5]=total_windows.
 * Returns SM_ERR_INVALID on malformed, truncated, over-cap, invalid-UTF-8, or trailing bytes,
 * and SM_ERR_BUFFER_TOO_SMALL when out_cap < 6. */
SM_TEST_HOOK int32_t spaceman_mac_test_wo_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
);
/* Pure Window Overlay card-plan and placement hook (`window_overlay.m`; zero windows, zero NSApp).
 * Checks wide single-row, narrow wrapping, floating-mode, multi-display grouping, centered/clamped/
 * secondary-display placement, overlapping-cover shift, full-cover clamp, and WO_MAX_COVERS cap.
 * Returns 0 on success or a positive failing check index (1..8). */
SM_TEST_HOOK int32_t spaceman_mac_test_wo_layout(void);
/* Pure SM_WIRE_SETTINGS lossless round-trip decode hook (`settings.m`; zero windows, zero NSApp).
 * Decodes via `sm_settings_decode` and re-serializes every decoded `SmSettingsModel` scalar, flag,
 * enum, bool, string, and nested collection/activity field back into canonical SM_WIRE_SETTINGS
 * bytes (including the SMW1 header). Sets *out_len on SM_OK and SM_ERR_BUFFER_TOO_SMALL. */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_decode_fields(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);
/* Pure SM_EVENT_SETTINGS_ACTION emitter hook (`settings.m`; never pushes to the live event ring).
 * Invokes the shared `sm_settings_build_*` helpers for `cmd` (1..42) using LE `args` (no header,
 * no trailing bytes), or `cmd == 255` (empty `args`) to probe unpaired UTF-16 surrogate rejection
 * (returns SM_ERR_FAILED). Enforces `1 <= len <= SM_EVENT_MAX_PAYLOAD` (else SM_ERR_FAILED).
 * Sets *out_len on SM_OK and SM_ERR_BUFFER_TOO_SMALL. */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_emit_action(
    uint8_t cmd,
    const uint8_t *args, uint64_t args_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);
/* Pure Settings search-ranking hook (`settings.m`; zero windows, zero NSApp).
 * LE payload (no header, no trailing bytes):
 *   str query, u16 lab_count (<= SM_SETTINGS_MAX_LABS),
 *   lab_count x { str key, str slug, str group, str title, str subtitle }.
 * Writes LE output: u32 count, count x { u8 pane, str slug, str title }.
 * Sets *out_len on SM_OK and SM_ERR_BUFFER_TOO_SMALL. */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_search(
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);
/* Pure Settings rules helper hook (`settings/rules.m`; zero windows, never pushes to live ring).
 * LE payload (no header, no trailing bytes); `rule` =
 *   u32 index, opt_str bundle_id, opt_str exact_title, opt_str title_contains, u8 action, u8 ws.
 *   mode 0 (duplicate): u16 count (<= SM_SETTINGS_MAX_RULES), count x rule,
 *     u8 has_editing (0/1), [u32 editing_index], opt_str bundle_id, str value.
 *     Returns 1 (duplicate) or 0 (not duplicate); *out_len = 0.
 *   mode 1 (commit_filter): u64 revision, u8 has_rule (0/1), [rule], str value.
 *     Returns 0 (no-op, *out_len = 0) or 1 (writes UPDATE_RULE payload to `out`).
 *   mode 2 (add_filtered): str bundle_id, str value, u8 action, u8 workspace.
 *     Returns 0 (rejected empty bundle_id, *out_len = 0) or 1 (writes ADD_RULE payload to `out`).
 * Returns negative SM_ERR_* on invalid input, SM_ERR_BUFFER_TOO_SMALL (with *out_len set), or
 * SM_ERR_FAILED on OOM / payload > SM_EVENT_MAX_PAYLOAD. */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_rules(
    uint8_t mode,
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);
/* Pure Settings shortcut-modifier parser hook (`settings/rules.m`).
 * Returns SM_ERR_INVALID on NULL non-empty or invalid UTF-8; otherwise packed bits:
 *   bit 0=control, bit 1=option, bit 2=shift, bit 3=command, bit 4=unknown,
 *   bits 5..7=(choice + 1) where 0=custom(-1), 1=alt(0), 2=ctrl+alt(1), 3=ctrl+alt+cmd(2). */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_parse_modifier(
    const uint8_t *utf8, uint64_t len
);
/* Pure Settings slider-snap hook (`settings/controls.m`).
 * `format`: 0 = SmSettingsSliderPoints, 1 = SmSettingsSliderPointsOrOff (other -> 0).
 * Returns the snapped int32_t value from `sm_slider_snap`. */
SM_TEST_HOOK int32_t spaceman_mac_test_settings_slider_snap(
    double raw, int32_t min_value, int32_t max_value, int32_t step, uint8_t format
);
/* Pure Permission Guide open-wait deadline hook (`permission_guide.m`; zero windows, zero NSApp).
 * Checks 15.0 s wait expiry (0, 14.99, 15.0, 15.01 s), `saw_window`, reopen reset, `opened_at <= 0`,
 * clock skew, and NaN/Inf. Returns SM_OK (0) or a positive failing check index (1..9). */
SM_TEST_HOOK int32_t spaceman_mac_test_permission_guide_deadline(void);
/* Runtime bundle-id, pump wait-mode, termination-gate, isolated log-rotation, and Space-signal
 * sticky-bit hook (`runtime.m`; zero windows, zero NSApp, does not touch stderr or `g_log_fd`).
 * Uses a temporary `mkdtemp` directory and cleans it up before returning, and restores the two
 * Space sticky bits in `g_sticky_bits` (leaving `displays.m`'s `g_space_gesture_ns` and
 * `g_space_changed_ns` stamped to `now_ns`). Returns SM_OK (0) or failing check index (1..30). */
SM_TEST_HOOK int32_t spaceman_mac_test_runtime_log_and_bundle(void);
/* Icon-cache TTL, LRU, and icon-bearing eviction hook (`icons.m`; zero NSWorkspace lookups, zero
 * windows, saves and restores `g_icon_cache` under `g_icon_lock`).
 * Returns SM_OK (0) or a positive failing check index (1..15). */
SM_TEST_HOOK int32_t spaceman_mac_test_icon_cache(void);
/* Scriptable swipe-monitor orchestration hook (`swipes.m`; saves and restores `g_swipe`, zero taps,
 * never pushes to the live event ring or sets live sticky bits). LE `ops` (no SMW1 header, no
 * trailing bytes): `u32 op_count` (<= 4096), then `op_count` tagged ops:
 *   0: configure(u8 active, u8 fingers (3|4), u8 suppress, u8 scrub, u8 in_place, f64 threshold)
 *   1: set_env(u8 flags [bit0=natural_scroll, bit1=fail_push], i32 ptr_x, i32 ptr_y)
 *   2: gesture(f64 at, u8 began, u8 flags [bit0=lifted, bit1=identified, bit2=live_down],
 *              u8 count (0..16), count x { f64 x, f64 y, u64 id })
 *   3: feed_frame(f64 at, u8 flags [bit0=pointer_down, bit1=lifted], u8 count (0..16),
 *                 count x { f64 x, f64 y })
 *   4: pointer_pressed(f64 at)
 *   5: mouse(u8 kind [0=left_down, 1=left_dragged, 2=left_up, 3=other_down], f64 at)
 *   6: tap_reset(f64 at)
 *   7: scroll(f64 at, u8 is_continuous, u32 phase, u32 momentum, f64 delta_x, f64 delta_y)
 *   8: note(u8 kind [0..SM_SWIPE_NOTE_RESET], f64 at)
 *   9: snapshot()
 * Writes LE `u32 record_count` followed by tagged records (1=report, 2=sticky, 3=space_gesture,
 * 4=reenable_taps, 5=natural_scroll, 6=scroll, 7=snapshot). Sets *out_len on SM_OK and
 * SM_ERR_BUFFER_TOO_SMALL; returns SM_ERR_MAIN_THREAD off the main thread, SM_ERR_INVALID on
 * malformed input, or SM_ERR_FAILED on OOM. */
SM_TEST_HOOK int32_t spaceman_mac_test_swipe_orchestration(
    const uint8_t *ops,
    uint64_t ops_len,
    uint8_t *out,
    uint64_t out_cap,
    uint64_t *out_len
);
/* Mocked Command-Tab arm/disarm/rollback/recover lifecycle hook (`command_tab.m`; zero SkyLight,
 * zero child processes, zero taps, zero `sm_log` output).
 * Returns SM_OK (0) or a positive failing check index (1..16). */
SM_TEST_HOOK int32_t spaceman_mac_test_command_tab_lifecycle(void);

#ifdef __cplusplus
}
#endif
