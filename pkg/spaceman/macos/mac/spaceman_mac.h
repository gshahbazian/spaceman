/* Sole public C ABI header for `pkg/spaceman/macos` (`namespace spaceman.macos`).
 *
 * Every exported symbol is prefixed `spaceman_mac_`. Zero C-to-Blood callbacks exist:
 * asynchronous OS and UI signals push into a mutex-protected framed event ring (plus a
 * sticky atomic bitmask) and wake the Blood-owned AppKit main loop.
 *
 * Blood v0.0.27 `extern service` parameter lowering (64-bit Darwin):
 *   - `x: S`       -> `const S *`
 *   - `mut x: S`   -> `S *`
 *   - `move x: S`  -> `S` (by value; unused here in favor of `const S *`)
 *   - `xs: [T]`    -> `(const T *ptr, uint64_t len)`
 *   - `mut xs: [T]`-> `(T *ptr, uint64_t cap)`
 *   - `mut n: u64` -> `uint64_t *`
 *
 * Privacy invariant: observed window titles and `AXDocument` values may appear ONLY
 * inside `SM_WIRE_OBSERVATION` and `SM_WIRE_WINDOW_RULE_PROBE` (both marked sensitive
 * and wiped with `memset_s` after copy/overwrite/thread exit). Never log or place them
 * in any UI payload, tooltip, accessibility label, or diagnostic message. Note that
 * `SM_WIRE_SETTINGS` carries only user-authored `config.toml` `[[rules]]` matchers
 * (`title` / `title_contains`), never observed window titles or `window-memory.json`.
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ------------------------------------------------------------------------- */
/* Status codes (`int32_t`)                                                  */
/* ------------------------------------------------------------------------- */

#define SM_OK                    0
#define SM_ERR_UNSUPPORTED       (-1)
#define SM_ERR_PERMISSION        (-2)
#define SM_ERR_INVALID           (-3)
#define SM_ERR_NOT_FOUND         (-4)
#define SM_ERR_BUFFER_TOO_SMALL  (-5)
#define SM_ERR_CANCELLED         (-6)
#define SM_ERR_UNAVAILABLE       (-7)
#define SM_ERR_GONE              (-8)
#define SM_ERR_MAIN_THREAD       (-9)
#define SM_ERR_FAILED            (-10)
/* Positive result for spaceman_mac_restore_command_tab: set_enabled succeeded, readback is off. */
#define SM_RESTORE_READBACK_OFF  1

/* ------------------------------------------------------------------------- */
/* SMW1 binary wire envelope & message kinds                                 */
/* ------------------------------------------------------------------------- */

#define SM_WIRE_MAGIC             0x31574D53u /* "SMW1" little-endian */
#define SM_WIRE_VERSION           1u
#define SM_WIRE_HEADER_SIZE       8u

#define SM_WIRE_DISPLAYS          1u
#define SM_WIRE_OBSERVATION       2u  /* sensitive: title, document */
#define SM_WIRE_WINDOW_FRAMES     3u
#define SM_WIRE_MODAL_CANDIDATES  4u
#define SM_WIRE_WINDOW_OWNERS     5u
#define SM_WIRE_WINDOW_RULE_PROBE 6u  /* sensitive: title */
#define SM_WIRE_KEYBOARD_LAYOUT   7u
#define SM_WIRE_SECURE_INPUT      8u
#define SM_WIRE_STATUS_ITEM       9u
#define SM_WIRE_HUD_COMMAND       10u
#define SM_WIRE_WINDOW_OVERLAY    11u
/* Tag 12 is permanently reserved; the event ring uses headerless frames. */
#define SM_WIRE_WINDOWS_AT_POINT  13u
#define SM_WIRE_SETTINGS          14u /* user-authored config.toml matchers only; never live titles */
#define SM_WIRE_GHOST_OVERLAY     15u
#define SM_WIRE_FOCUS_CUES        16u
#define SM_WIRE_ONBOARDING        17u
#define SM_WIRE_SWITCHER          18u

/* `WorkspaceId` wire encoding: `1..=106` (`WorkspaceId.unique_key()`); `0` = none. */
#define SM_WORKSPACE_NONE         0u
#define SM_WORKSPACE_MAX          106u

/* `SM_WIRE_OBSERVATION` per-app tags. */
#define SM_APP_OBS_COMPLETE       0u
#define SM_APP_OBS_UNAVAILABLE    1u
#define SM_APP_OBS_TERMINATED     2u

/* `SM_WIRE_KEYBOARD_LAYOUT` key-output flags. */
#define SM_KEY_FLAG_SHIFT         (1u << 0)
#define SM_KEY_FLAG_DEAD          (1u << 1)

/* `SM_WIRE_STATUS_ITEM` enums. */
#define SM_LOGIN_DISABLED         0u
#define SM_LOGIN_ENABLED          1u
#define SM_LOGIN_REQUIRES_APPROVAL 2u

#define SM_LOGIN_OP_TOGGLE        0u
#define SM_LOGIN_OP_ENABLE        1u
#define SM_LOGIN_OP_DISABLE       2u
#define SM_LOGIN_OP_OPEN_SETTINGS 3u

#define SM_STATUS_CONTENT_PAUSED  0u
#define SM_STATUS_CONTENT_NUMBERS 1u
#define SM_STATUS_CONTENT_LAYOUTS 2u

/* `SM_WIRE_HUD_COMMAND` enums. */
#define SM_HUD_OP_SYNC_DISPLAYS   0u
#define SM_HUD_OP_TOAST           1u
#define SM_HUD_OP_SET_CONFIG      3u
#define SM_HUD_OP_SHOW_APP_MENU   4u

#define SM_HUD_STYLE_ICONS        0u
#define SM_HUD_STYLE_LAYOUTS      1u

#define SM_HUD_POS_BOTTOM         0u
#define SM_HUD_POS_TOP            1u

#define SM_HUD_PANEL_HIDE         0u
#define SM_HUD_PANEL_HIDE_INSTANT 1u
#define SM_HUD_PANEL_SHOW         2u
#define SM_HUD_PANEL_UPDATE       3u

#define SM_HUD_MENU_SEPARATOR     0u
#define SM_HUD_MENU_TOGGLE_FLOAT  1u
#define SM_HUD_MENU_TOGGLE_PIN    2u
#define SM_HUD_MENU_TOGGLE_ROUTE  3u
#define SM_HUD_MENU_CLEAR_ROUTE   4u

/* `SM_WIRE_WINDOW_OVERLAY` enums and bitmasks. */
#define SM_OVERLAY_OP_HIDE        0u
#define SM_OVERLAY_OP_SHOW        1u

#define SM_OVERLAY_WIN_FLOATING   (1u << 0)
#define SM_OVERLAY_WIN_PINNED     (1u << 1)
#define SM_OVERLAY_WIN_FOCUSED    (1u << 2)

#define SM_DIR_LEFT               0u
#define SM_DIR_UP                 1u
#define SM_DIR_DOWN               2u
#define SM_DIR_RIGHT              3u

#define SM_SWAP_MASK_LEFT         (1u << 0)
#define SM_SWAP_MASK_UP           (1u << 1)
#define SM_SWAP_MASK_DOWN         (1u << 2)
#define SM_SWAP_MASK_RIGHT        (1u << 3)

/* `ApplyOutcome` codes (`uint32_t`). */
#define SM_OUTCOME_APPLIED        0u
#define SM_OUTCOME_CONSTRAINED    1u
#define SM_OUTCOME_DEFERRED       2u
#define SM_OUTCOME_UNAVAILABLE    3u
#define SM_OUTCOME_GONE           4u

/* `spaceman_mac_set_window_frame` mode (`uint8_t`). */
#define SM_FRAME_MODE_POSITION    0u
#define SM_FRAME_MODE_RESTORE     1u
#define SM_FRAME_MODE_FLOAT       2u
#define SM_FRAME_MODE_PARKED      3u

/* `spaceman_mac_detach_tab` return codes (`< 0` is an `SM_ERR_*` with message in `err`). */
#define SM_TAB_DETACHED           0
#define SM_TAB_SINGLE_OR_UNSUPPORTED 1

/* `spaceman_mac_swipes_note` kinds (`uint8_t`). */
#define SM_SWIPE_NOTE_HOLD        0u
#define SM_SWIPE_NOTE_SCRUB_COMMIT 1u
#define SM_SWIPE_NOTE_RESET       2u

/* `SmRecentInput.flags`. */
#define SM_RECENT_INPUT_COMMAND_HELD (1ull << 0)

/* `SmDragOutline.flags`. */
#define SM_DRAG_FLAG_VISIBLE      (1u << 0)
#define SM_DRAG_FLAG_REDUCE_MOTION (1u << 1)

/* `spaceman_mac_mouse_buttons` bitmask. */
#define SM_MOUSE_LEFT             (1u << 0)
#define SM_MOUSE_RIGHT            (1u << 1)
#define SM_MOUSE_CENTER           (1u << 2)

/* `spaceman_mac_permission_guide_settings_state` bitmask (matches oracle). */
#define SM_SETTINGS_FRONTMOST     (1 << 1)
#define SM_SETTINGS_SPACEMAN_ACTIVE (1 << 2)

/* Offscreen preview scene IDs (`spaceman_mac_render_preview_png`). */
#define SM_PREVIEW_STATUS_ITEM    1u
#define SM_PREVIEW_HUD            2u
#define SM_PREVIEW_WINDOW_OVERLAY 3u
#define SM_PREVIEW_DRAG_OUTLINE   4u
#define SM_PREVIEW_GUIDE_LEGACY   5u
#define SM_PREVIEW_GUIDE_PROTECTED 6u
#define SM_PREVIEW_SETTINGS        7u
#define SM_PREVIEW_GHOST_SLOTS     8u
#define SM_PREVIEW_FOCUS_BORDER    9u
#define SM_PREVIEW_FOCUS_DIM       10u
#define SM_PREVIEW_ONBOARDING      11u
#define SM_PREVIEW_SWITCHER        12u

/* ------------------------------------------------------------------------- */
/* Sticky atomic bitmask & framed event-ring kinds                           */
/* ------------------------------------------------------------------------- */

#define SM_STICKY_TERMINATE            (1u << 0)
#define SM_STICKY_SIGNAL_QUIT          (1u << 1)
#define SM_STICKY_AX_DIRTY             (1u << 2)
#define SM_STICKY_AX_WINDOW_CREATED    (1u << 3)
#define SM_STICKY_AX_TITLE_CHANGED     (1u << 4)
#define SM_STICKY_FRONTMOST_CHANGED    (1u << 5)
#define SM_STICKY_ACTIVE_SPACE_CHANGED (1u << 6)
/* Bit 7 (1u << 7) is reserved (formerly SM_STICKY_APP_UNHIDDEN; unhide sets AX_DIRTY). */
#define SM_STICKY_DISPLAYS_CHANGED     (1u << 8)
#define SM_STICKY_SWIPE_TAP_DISABLED   (1u << 9)
#define SM_STICKY_SESSION_LOCKED       (1u << 10)
#define SM_STICKY_POWER_OFF            (1u << 11)
#define SM_STICKY_SPACE_GESTURE        (1u << 12)

/* Framed record header in `poll_events`: `{ u16 kind, u16 flags, u32 len, u8 payload[len] }`. */
#define SM_EVENT_HEADER_SIZE      8u
#define SM_EVENT_MAX_PAYLOAD      4096u

#define SM_EVENT_HOTKEY           1u  /* u32 id (dense 0-based registered index) */
#define SM_EVENT_KEY              2u  /* u8 sub, u32 key_code, u32 modifiers, u8 option_side */
#define SM_EVENT_TOUCH_REPORT     3u  /* f64 at_sec, i32 ptr_x, i32 ptr_y, u8 flags, u8 began, u8 count (<=16), { f64 x, f64 y, u64 id_hash }[] */
#define SM_EVENT_STATUS_ACTION    4u  /* u8 cmd, u8 ws_raw */
#define SM_EVENT_OPEN_URL         5u  /* str url */
#define SM_EVENT_HUD              6u  /* u8 sub, u8 slot, u8 ws_raw, u8 val, f32 x, f32 y, opt_str bundle_id */
#define SM_EVENT_OVERLAY_ACTION   7u  /* u8 cmd, win_id, u8 arg (ws_raw or SM_DIR_*) */
#define SM_EVENT_SETTINGS_ACTION    8u  /* u8 cmd (SM_SETTINGS_CMD_*), cmd-specific LE fields */
#define SM_EVENT_ONBOARDING_ACTION  9u  /* u8 cmd, cmd-specific LE fields */
#define SM_EVENT_SWITCHER_ACTION    10u /* u8 cmd, cmd-specific LE fields */
#define SM_EVENT_COMMAND_TAB        11u /* u8 sub, u8 arg (2 bytes, no SMW1 header) */

/* Return codes for `spaceman_mac_command_tab_arm` (`< 0` is an `SM_ERR_*`). */
#define SM_COMMAND_TAB_ARMED            0
#define SM_COMMAND_TAB_ALREADY_DISABLED 1

/* `SM_EVENT_COMMAND_TAB` sub-kinds. */
#define SM_COMMAND_TAB_SUB_FORWARD      1u  /* arg = 0: Carbon 'SPCT' Cmd+Tab */
#define SM_COMMAND_TAB_SUB_BACKWARD     2u  /* arg = 0: Carbon 'SPCT' Cmd+Shift+Tab */
#define SM_COMMAND_TAB_SUB_KEY          3u  /* arg = SM_SWITCHER_KEY_* */
#define SM_COMMAND_TAB_SUB_WORKSPACE    4u  /* arg = 1..=9 */
#define SM_COMMAND_TAB_SUB_COMMAND_UP   5u  /* arg = 0: scoped tap saw Command released */
#define SM_COMMAND_TAB_SUB_TAP_DISABLED 6u  /* arg = SM_COMMAND_TAB_DISABLE_* */

/* `SM_COMMAND_TAB_SUB_KEY` arguments. */
#define SM_SWITCHER_KEY_TAB_FORWARD     1u
#define SM_SWITCHER_KEY_TAB_BACKWARD    2u
#define SM_SWITCHER_KEY_ESCAPE          3u
#define SM_SWITCHER_KEY_GRAVE_FORWARD   4u
#define SM_SWITCHER_KEY_GRAVE_BACKWARD  5u
#define SM_SWITCHER_KEY_THIS_DESK       6u
#define SM_SWITCHER_KEY_FLOAT           7u
#define SM_SWITCHER_KEY_LEFT            8u
#define SM_SWITCHER_KEY_RIGHT           9u
#define SM_SWITCHER_KEY_UP              10u
#define SM_SWITCHER_KEY_DOWN            11u
#define SM_SWITCHER_KEY_BRING           12u
#define SM_SWITCHER_KEY_QUIT            13u
#define SM_SWITCHER_KEY_HIDE            14u

/* `SM_COMMAND_TAB_SUB_TAP_DISABLED` arguments. */
#define SM_COMMAND_TAB_DISABLE_TIMEOUT  0u
#define SM_COMMAND_TAB_DISABLE_USER     1u

/* `SM_EVENT_KEY` sub-kinds. */
#define SM_KEY_SUB_OPTION_CHORD         0u
#define SM_KEY_SUB_OPTION_DOWN          1u
#define SM_KEY_SUB_COMMAND_UP           2u
#define SM_KEY_SUB_TAP_DISABLED_TIMEOUT 3u
#define SM_KEY_SUB_TAP_DISABLED_USER    4u

/* `[shortcuts] option_key` values. */
#define SM_OPTION_KEY_BOTH              0u
#define SM_OPTION_KEY_LEFT              1u
#define SM_OPTION_KEY_RIGHT             2u

/* Physical Option side values (in `SM_EVENT_KEY`). */
#define SM_OPTION_SIDE_NONE             0u
#define SM_OPTION_SIDE_LEFT             1u
#define SM_OPTION_SIDE_RIGHT            2u
#define SM_OPTION_SIDE_BOTH             3u
#define SM_OPTION_SIDE_UNKNOWN          4u

/* Extra bits returned by `spaceman_mac_held_modifiers()` alongside Carbon modifier bits. */
#define SM_HELD_OPTION_LEFT             (1u << 16)
#define SM_HELD_OPTION_RIGHT            (1u << 17)

/* `SM_EVENT_TOUCH_REPORT` flags. */
#define SM_TOUCH_FLAG_LIFTED           (1u << 0)
#define SM_TOUCH_FLAG_BUTTON_DOWN      (1u << 1)
#define SM_TOUCH_FLAG_NATURAL_SCROLL   (1u << 2)
#define SM_TOUCH_FLAG_HAS_IDS          (1u << 3)
#define SM_TOUCH_FLAG_POINTER_PRESSED  (1u << 4)
#define SM_TOUCH_FLAG_POINTER_RELEASED (1u << 5)
#define SM_TOUCH_FLAG_TAP_RESET        (1u << 6)
#define SM_TOUCH_MAX_CONTACTS          16u

/* `SM_EVENT_STATUS_ACTION` commands. */
#define SM_STATUS_CMD_TOGGLE_AUTO      1u
#define SM_STATUS_CMD_TOGGLE_HUD       2u
#define SM_STATUS_CMD_TOGGLE_LOGIN     3u
#define SM_STATUS_CMD_OPEN_SETTINGS    4u
#define SM_STATUS_CMD_OPEN_SHORTCUTS   5u
#define SM_STATUS_CMD_OPEN_SETUP       6u
#define SM_STATUS_CMD_CHECK_UPDATES    7u
#define SM_STATUS_CMD_INSTALL_UPDATE   8u
#define SM_STATUS_CMD_QUIT             9u
#define SM_STATUS_CMD_SWITCH_WORKSPACE 10u

/* `SM_EVENT_HUD` sub-kinds. */
#define SM_HUD_EV_HOVER_CAPSULE        0u
#define SM_HUD_EV_SWITCH_WORKSPACE     1u
#define SM_HUD_EV_SECONDARY_CLICK      2u
#define SM_HUD_EV_MENU_CLOSED          3u
#define SM_HUD_EV_MENU_PICK            4u
#define SM_HUD_EV_DRAWN                5u
#define SM_HUD_EV_DISPLAY_DISCONNECTED 6u

/* `SM_EVENT_OVERLAY_ACTION` commands. */
#define SM_OVERLAY_CMD_MOVE_TO           1u
#define SM_OVERLAY_CMD_TOGGLE_FLOAT      2u
#define SM_OVERLAY_CMD_TOGGLE_PIN        3u
#define SM_OVERLAY_CMD_TOGGLE_FULLSCREEN 4u
#define SM_OVERLAY_CMD_SWAP              5u

/* `SM_WIRE_SETTINGS` ops, panes, appearance, enums, and bitmasks. */
#define SM_SETTINGS_OP_OPEN              0u
#define SM_SETTINGS_OP_UPDATE            1u
#define SM_SETTINGS_OP_CLOSE             2u

#define SM_SETTINGS_PANE_GENERAL         0u
#define SM_SETTINGS_PANE_LAYOUT          1u
#define SM_SETTINGS_PANE_WORKSPACES      2u
#define SM_SETTINGS_PANE_RULES           3u
#define SM_SETTINGS_PANE_SHORTCUTS       4u
#define SM_SETTINGS_PANE_ACTIVITY        5u
#define SM_SETTINGS_PANE_LABS            6u
#define SM_SETTINGS_PANE_COUNT           7u
#define SM_SETTINGS_PANE_KEEP            255u

#define SM_SETTINGS_APPEARANCE_SYSTEM    0u
#define SM_SETTINGS_APPEARANCE_DARK      1u
#define SM_SETTINGS_APPEARANCE_LIGHT     2u

/* `SM_WIRE_SETTINGS` flags0. */
#define SM_SETTINGS_F0_REDUCE_MOTION     (1u << 0)
#define SM_SETTINGS_F0_ACCESSIBILITY     (1u << 1)
#define SM_SETTINGS_F0_AUTOMATIC         (1u << 2)
#define SM_SETTINGS_F0_HAS_BUILTIN       (1u << 3)
#define SM_SETTINGS_F0_PAUSE_ON_BUILTIN  (1u << 4)
#define SM_SETTINGS_F0_HUD_ENABLED       (1u << 5)
#define SM_SETTINGS_F0_PER_DISPLAY_WS    (1u << 6)
#define SM_SETTINGS_F0_FLOAT_NEW_WINDOWS (1u << 7)

/* `SM_WIRE_SETTINGS` flags1. */
#define SM_SETTINGS_F1_TRACKPAD_SWIPE    (1u << 0)
#define SM_SETTINGS_F1_SUPPRESS_SCROLL   (1u << 1)
#define SM_SETTINGS_F1_SHORTCUT_DEFAULTS (1u << 2)
#define SM_SETTINGS_F1_CUSTOM_SHORTCUTS  (1u << 3)
#define SM_SETTINGS_F1_PREV_SHORTCUTS    (1u << 4)
#define SM_SETTINGS_F1_OPTION_CLICK_KEEP (1u << 5)
#define SM_SETTINGS_F1_CUSTOM_WS_ORDER   (1u << 6)
#define SM_SETTINGS_F1_ACTIVITY_LOADED   (1u << 7)

/* `SM_WIRE_SETTINGS` preview_overlay (live always sends 0). */
#define SM_SETTINGS_PREVIEW_NONE         0u
#define SM_SETTINGS_PREVIEW_SEARCH       1u
#define SM_SETTINGS_PREVIEW_FILTER       2u
#define SM_SETTINGS_PREVIEW_RECORDING    3u

/* `SM_WIRE_SETTINGS` error_kind. */
#define SM_SETTINGS_ERR_NONE             0u
#define SM_SETTINGS_ERR_CONFIG           1u
#define SM_SETTINGS_ERR_UI               2u
#define SM_SETTINGS_ERR_AGENT            3u

/* `SM_WIRE_SETTINGS` login_status (extends SM_LOGIN_* with Failed = 3). */
#define SM_SETTINGS_LOGIN_FAILED         3u

/* `SM_WIRE_SETTINGS` choice enums. */
#define SM_SETTINGS_HUD_OFF              0u
#define SM_SETTINGS_HUD_ICONS            1u
#define SM_SETTINGS_HUD_LAYOUTS          2u

#define SM_SETTINGS_MENU_FULL            0u
#define SM_SETTINGS_MENU_COMPACT         1u
#define SM_SETTINGS_MENU_OFF             2u

#define SM_SETTINGS_MFF_OFF              0u
#define SM_SETTINGS_MFF_DISPLAY          1u
#define SM_SETTINGS_MFF_WINDOW           2u

#define SM_SETTINGS_LAYOUT_DWINDLE       0u
#define SM_SETTINGS_LAYOUT_COLUMNS       1u

#define SM_SETTINGS_SWIPE_OFF            0u
#define SM_SETTINGS_SWIPE_THREE          1u
#define SM_SETTINGS_SWIPE_FOUR           2u

#define SM_SETTINGS_RULE_ROUTE           0u
#define SM_SETTINGS_RULE_FLOAT           1u
#define SM_SETTINGS_RULE_PIN             2u
#define SM_SETTINGS_RULE_TILE            3u
#define SM_SETTINGS_RULE_IGNORE          4u
#define SM_SETTINGS_RULE_AUTO            5u

#define SM_SETTINGS_DEFAULT_FLOAT        0u
#define SM_SETTINGS_DEFAULT_TILE         1u
#define SM_SETTINGS_DEFAULT_PIN          2u
#define SM_SETTINGS_DEFAULT_OTHER        3u

#define SM_SETTINGS_SHORTCUT_SEC_SWITCH  0u
#define SM_SETTINGS_SHORTCUT_SEC_TILING  1u

#define SM_SETTINGS_RECORDER_IDLE        0u
#define SM_SETTINGS_RECORDER_SAVED       1u
#define SM_SETTINGS_RECORDER_REFUSED     2u

#define SM_SETTINGS_TONE_NEUTRAL         0u
#define SM_SETTINGS_TONE_OK              1u
#define SM_SETTINGS_TONE_WARNING         2u

/* `SM_WIRE_SETTINGS` update_status (matches `spaceman.runtime.UiUpdateStatus`). */
#define SM_SETTINGS_UPDATE_UNAVAILABLE   0u
#define SM_SETTINGS_UPDATE_SOURCE_BUILD  1u
#define SM_SETTINGS_UPDATE_IDLE          2u
#define SM_SETTINGS_UPDATE_CHECKING      3u
#define SM_SETTINGS_UPDATE_UP_TO_DATE    4u
#define SM_SETTINGS_UPDATE_DOWNLOADING   5u
#define SM_SETTINGS_UPDATE_READY         6u  /* requires update_version; optional update_detail */
#define SM_SETTINGS_UPDATE_DOWNLOAD      7u  /* requires update_version */
#define SM_SETTINGS_UPDATE_INSTALLING    8u
#define SM_SETTINGS_UPDATE_NEEDS_REOPEN  9u  /* requires update_version; optional update_detail */
#define SM_SETTINGS_UPDATE_FAILED        10u /* optional update_detail */
#define SM_SETTINGS_UPDATE_SWITCH        11u /* requires update_version and update_detail (target channel) */

/* `SM_WIRE_SETTINGS` update_channel (selected) and stamped_channel (home); 0 when unstamped/disabled. */
#define SM_SETTINGS_CHANNEL_NONE         0u
#define SM_SETTINGS_CHANNEL_BETA         1u
#define SM_SETTINGS_CHANNEL_STABLE       2u
#define SM_SETTINGS_CHANNEL_DEV          3u

/* `SM_SETTINGS_CMD_RECORD_SHORTCUT` modifier bitmask. */
#define SM_SETTINGS_MOD_CONTROL          (1u << 0)
#define SM_SETTINGS_MOD_OPTION           (1u << 1)
#define SM_SETTINGS_MOD_SHIFT            (1u << 2)
#define SM_SETTINGS_MOD_COMMAND          (1u << 3)
#define SM_SETTINGS_MOD_ALL              (SM_SETTINGS_MOD_CONTROL | SM_SETTINGS_MOD_OPTION | SM_SETTINGS_MOD_SHIFT | SM_SETTINGS_MOD_COMMAND)

/* `SM_WIRE_SETTINGS` count caps. */
#define SM_SETTINGS_MAX_ACTIVE_WS        64u
#define SM_SETTINGS_MAX_DISPLAYS         16u
#define SM_SETTINGS_MAX_WORKSPACES       64u
#define SM_SETTINGS_MAX_LAUNCHES         32u
#define SM_SETTINGS_MAX_RULES            512u
#define SM_SETTINGS_MAX_DEFAULT_FLOATS   64u
#define SM_SETTINGS_MAX_SHORTCUTS        128u
#define SM_SETTINGS_MAX_KEYCAPS          8u
#define SM_SETTINGS_MAX_LABS             16u
#define SM_SETTINGS_MAX_ACTIVITY         16u

/* `SM_EVENT_SETTINGS_ACTION` commands (payload starts with `u8 cmd`). */
#define SM_SETTINGS_CMD_CLOSED                 1u  /* (none) */
#define SM_SETTINGS_CMD_SELECT_PANE            2u  /* u8 pane (0..6) */
#define SM_SETTINGS_CMD_TOGGLE_AUTOMATIC       3u  /* (none) */
#define SM_SETTINGS_CMD_OPEN_ACCESSIBILITY     4u  /* (none) */
#define SM_SETTINGS_CMD_TOGGLE_LAUNCH_AT_LOGIN 5u  /* (none) */
#define SM_SETTINGS_CMD_OPEN_LOGIN_ITEMS       6u  /* (none) */
#define SM_SETTINGS_CMD_SET_PAUSE_ON_BUILTIN   7u  /* u8 on (0/1) */
#define SM_SETTINGS_CMD_SET_HUD_MODE           8u  /* u8 mode (0=Off,1=Icons,2=Layouts) */
#define SM_SETTINGS_CMD_SET_HUD_POSITION       9u  /* u8 pos (0=Bottom,1=Top) */
#define SM_SETTINGS_CMD_SET_MENU_BAR_ICON      10u /* u8 icon (0=Full,1=Compact,2=Off) */
#define SM_SETTINGS_CMD_SET_MOUSE_FOLLOWS      11u /* u8 mode (0=Off,1=Display,2=Window) */
#define SM_SETTINGS_CMD_OPEN_CONFIG            12u /* (none) */
#define SM_SETTINGS_CMD_REVEAL_CONFIG          13u /* (none) */
#define SM_SETTINGS_CMD_QUIT                   14u /* (none) */
#define SM_SETTINGS_CMD_SET_LAYOUT             15u /* u8 mode (0=Dwindle,1=Columns) */
#define SM_SETTINGS_CMD_SET_SPACING            16u /* 7 x i32: inner,top,bottom,left,right,max_w,max_h */
#define SM_SETTINGS_CMD_SET_PER_DISPLAY_WS     17u /* u8 on (0/1) */
#define SM_SETTINGS_CMD_SET_WORKSPACE_MONITOR  18u /* u8 ws_raw, str selector */
#define SM_SETTINGS_CMD_TOGGLE_WS_LAUNCH       19u /* u8 ws_raw, opt_str bundle_id (None=clear) */
#define SM_SETTINGS_CMD_ADD_RULE               20u /* str bundle_id, opt_str title_contains, u8 action, u8 ws_raw */
#define SM_SETTINGS_CMD_UPDATE_RULE            21u /* u32 index, u64 revision, opt_str title_contains, u8 action, u8 ws_raw, u8 keep_filter */
#define SM_SETTINGS_CMD_REMOVE_RULE            22u /* u32 index, u64 revision */
#define SM_SETTINGS_CMD_SET_DEFAULT_FLOAT      23u /* str bundle_id, u8 mode (0=Float,1=Tile,2=Pin) */
#define SM_SETTINGS_CMD_SET_SHORTCUT_MODIFIER  24u /* str modifier */
#define SM_SETTINGS_CMD_RESET_SHORTCUTS        25u /* (none) */
#define SM_SETTINGS_CMD_SET_RECORDING          26u /* u8 active (0/1), str command */
#define SM_SETTINGS_CMD_RECORD_SHORTCUT        27u /* str command, u16 key_code, u8 mods, str chars */
#define SM_SETTINGS_CMD_UNBIND_SHORTCUT        28u /* str command */
#define SM_SETTINGS_CMD_SET_SWIPE_MODE         29u /* u8 mode (0=Off,1=Three,2=Four) */
#define SM_SETTINGS_CMD_SET_SWIPE_THRESHOLD    30u /* u8 percent (3..40) */
#define SM_SETTINGS_CMD_SET_LAB                31u /* str key, u8 on (0/1) */
#define SM_SETTINGS_CMD_SAVE_SNAPSHOT          32u /* (none) */
#define SM_SETTINGS_CMD_REVEAL_JOURNAL         33u /* (none) */
#define SM_SETTINGS_CMD_REFRESH_ACTIVITY       34u /* (none) */
#define SM_SETTINGS_CMD_DISMISS_ERROR          35u /* (none) */
#define SM_SETTINGS_CMD_CHECK_UPDATES          36u /* (none) */
#define SM_SETTINGS_CMD_INSTALL_UPDATE         37u /* (none) */
#define SM_SETTINGS_CMD_DOWNLOAD_UPDATE        38u /* (none) */
#define SM_SETTINGS_CMD_SET_UPDATE_CHANNEL     39u /* u8 channel (1=Beta,2=Stable,3=Dev) */
#define SM_SETTINGS_CMD_CONFIRM_UPDATE_SWITCH  40u /* str sha256 (displayed switch offer digest) */
#define SM_SETTINGS_CMD_RUN_SETUP              41u /* (none) */
#define SM_SETTINGS_CMD_SET_SHORTCUT_OPTION_KEY 42u /* u8 option_key (0=Both,1=Left,2=Right) */
#define SM_SETTINGS_CMD_TOGGLE_RULE_WINDOWS    43u /* u32 index, u64 revision */

/* `SM_WIRE_ONBOARDING` conflict kinds and live-only sound cues. */
#define SM_ONBOARDING_CONFLICT_STAGE_MANAGER   0u
#define SM_ONBOARDING_CONFLICT_EDGE_TILING     1u
#define SM_ONBOARDING_CONFLICT_WINDOW_MANAGER  2u

#define SM_ONBOARDING_SOUND_NONE               0u
#define SM_ONBOARDING_SOUND_TICK               1u
#define SM_ONBOARDING_SOUND_CHIME              2u

/* ------------------------------------------------------------------------- */
/* Flat `@repr(C)` structs (all <= 56 bytes, zero implicit padding)          */
/* ------------------------------------------------------------------------- */

typedef struct SmRect {
    int32_t x;
    int32_t y;
    int32_t width;
    int32_t height;
} SmRect;

typedef struct SmPoint {
    int32_t x;
    int32_t y;
} SmPoint;

typedef struct SmAppId {
    uint64_t launched_at;
    int32_t pid;
    uint32_t reserved;
} SmAppId;

typedef struct SmWindowId {
    uint64_t launched_at;
    int32_t pid;
    uint32_t window_id;
} SmWindowId;

typedef struct SmPlacement {
    SmWindowId window;
    SmRect frame;
    uint64_t slot_id;
    uint32_t flags;
    uint32_t reserved;
} SmPlacement;

typedef struct SmApplyResult {
    SmWindowId window;
    SmRect target;
    SmRect actual;
    uint32_t outcome;
    uint32_t has_actual;
} SmApplyResult;

typedef struct SmApplyOptions {
    SmRect output;
    SmWindowId dragged;
    SmAppId first_app;
    int32_t frame_tolerance;
    uint8_t has_dragged;
    uint8_t has_first_app;
    uint8_t observed_only;
    uint8_t cancel_interruptible;
} SmApplyOptions;

typedef struct SmHotkeySpec {
    uint32_t id;
    uint32_t key_code;
    uint32_t modifiers;
} SmHotkeySpec;

typedef struct SmTopology {
    uint32_t builtin;
    uint32_t external;
} SmTopology;

typedef struct SmRecentInput {
    double key_down;
    double mouse_down;
    double modifiers_changed;
    uint64_t flags; /* bit0 = SM_RECENT_INPUT_COMMAND_HELD */
} SmRecentInput;

typedef struct SmSpaceTimes {
    uint64_t now_ns;
    uint64_t changed_ns;
    uint64_t gesture_ns;
    uint64_t mission_control_ns;
    uint64_t unhidden_ns;
} SmSpaceTimes;

typedef struct SmSwipeConfig {
    uint8_t enabled;
    uint8_t fingers;
    uint8_t threshold_pct;
    uint8_t scrub_mode;
    uint8_t suppress_scroll;
    uint8_t pad0;
    uint8_t pad1;
    uint8_t pad2;
} SmSwipeConfig;

typedef struct SmDragOutline {
    uint32_t flags; /* SM_DRAG_FLAG_* */
    uint32_t reserved;
    SmRect screen;
    SmRect frame;
} SmDragOutline;

typedef struct SmPollHeader {
    uint32_t sticky_bits;
    uint32_t dropped;
    uint64_t written;
} SmPollHeader;

typedef struct SmOsVersion {
    uint32_t major;
    uint32_t minor;
    uint32_t patch;
} SmOsVersion;

#ifndef __cplusplus
_Static_assert(sizeof(SmRect) == 16 && _Alignof(SmRect) == 4, "SmRect ABI");
_Static_assert(sizeof(SmPoint) == 8 && _Alignof(SmPoint) == 4, "SmPoint ABI");
_Static_assert(sizeof(SmAppId) == 16 && _Alignof(SmAppId) == 8, "SmAppId ABI");
_Static_assert(sizeof(SmWindowId) == 16 && _Alignof(SmWindowId) == 8, "SmWindowId ABI");
_Static_assert(sizeof(SmPlacement) == 48 && _Alignof(SmPlacement) == 8, "SmPlacement ABI");
_Static_assert(sizeof(SmApplyResult) == 56 && _Alignof(SmApplyResult) == 8, "SmApplyResult ABI");
_Static_assert(sizeof(SmApplyOptions) == 56 && _Alignof(SmApplyOptions) == 8, "SmApplyOptions ABI");
_Static_assert(sizeof(SmHotkeySpec) == 12 && _Alignof(SmHotkeySpec) == 4, "SmHotkeySpec ABI");
_Static_assert(sizeof(SmTopology) == 8 && _Alignof(SmTopology) == 4, "SmTopology ABI");
_Static_assert(sizeof(SmRecentInput) == 32 && _Alignof(SmRecentInput) == 8, "SmRecentInput ABI");
_Static_assert(sizeof(SmSpaceTimes) == 40 && _Alignof(SmSpaceTimes) == 8, "SmSpaceTimes ABI");
_Static_assert(sizeof(SmSwipeConfig) == 8 && _Alignof(SmSwipeConfig) == 1, "SmSwipeConfig ABI");
_Static_assert(sizeof(SmDragOutline) == 40 && _Alignof(SmDragOutline) == 4, "SmDragOutline ABI");
_Static_assert(sizeof(SmPollHeader) == 16 && _Alignof(SmPollHeader) == 8, "SmPollHeader ABI");
_Static_assert(sizeof(SmOsVersion) == 12 && _Alignof(SmOsVersion) == 4, "SmOsVersion ABI");
#endif

/* ------------------------------------------------------------------------- */
/* 1. App & main-loop (`MainNative`, main thread only)                       */
/* ------------------------------------------------------------------------- */

int32_t spaceman_mac_app_init(void);
void spaceman_mac_app_set_dock_icon(uint8_t visible);
int32_t spaceman_mac_pump(uint32_t timeout_ms, uint32_t tolerance_ms);
/* If the event ring is empty, atomically drains sticky_bits and dropped into *header
 * (written = 0) and returns 1. Otherwise leaves sticky_bits/dropped untouched, writes
 * the queued ring byte count into header->written, and returns 0 (or 0 on invalid/off-main). */
uint8_t spaceman_mac_poll_sticky_if_empty(SmPollHeader *header);
int32_t spaceman_mac_poll_events(SmPollHeader *header, uint8_t *out, uint64_t out_cap);
void spaceman_mac_terminate_allow_next(void);
void spaceman_mac_terminate_reply(uint8_t should_terminate);
void spaceman_mac_terminate_cancel(void);
/* Last-resort `_exit(code)` when the worker remains wedged past the 15 s + 5 s
 * quit restore deadline. Does not flush or close state itself; the caller must
 * close `control.sock` and flush `state_writer` before calling. */
void spaceman_mac_force_exit(int32_t code);
int32_t spaceman_mac_bundle_id(uint8_t *out, uint64_t out_cap, uint64_t *out_len);
int32_t spaceman_mac_bundle_path(uint8_t *out, uint64_t out_cap, uint64_t *out_len);
int32_t spaceman_mac_bundle_info_string(
    const uint8_t *key, uint64_t key_len,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
uint8_t spaceman_mac_path_writable(const uint8_t *path, uint64_t path_len);
void spaceman_mac_os_version(SmOsVersion *out);
int32_t spaceman_mac_redirect_stderr(const uint8_t *path, uint64_t path_len);
int32_t spaceman_mac_open_url(const uint8_t *url, uint64_t url_len);
int32_t spaceman_mac_open_file(const uint8_t *path, uint64_t path_len);
int32_t spaceman_mac_reveal_file(const uint8_t *path, uint64_t path_len);
uint8_t spaceman_mac_reduce_motion(void);
void spaceman_mac_install_stop_signals(void);
uint8_t spaceman_mac_stop_requested(void);
/* Resolves a display name for `bundle_id`, falling back to its last dot-separated
 * component. Returns SM_ERR_NOT_FOUND only for empty or trailing-dot bundle IDs. */
int32_t spaceman_mac_app_name(
    const uint8_t *bundle_id, uint64_t bundle_id_len,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);

/* ------------------------------------------------------------------------- */
/* 2. Displays & AX event monitor (`MainNative`, main thread only)           */
/* ------------------------------------------------------------------------- */

int32_t spaceman_mac_displays_snapshot(uint8_t *out, uint64_t out_cap, uint64_t *out_len);
int32_t spaceman_mac_events_start(void);
void spaceman_mac_events_stop(void);
void spaceman_mac_events_refresh_apps(void);
void spaceman_mac_events_invalidate(void);
/* Posts a title-free, plist-safe JSON v1 object on `NSDistributedNotificationCenter`
 * (`anomaly.spaceman.workspace-changed` for the release bundle, or
 * `anomaly.spaceman.blood-dev.workspace-changed` for dev and unbundled binaries) in the current
 * user session with `deliverImmediately:YES` (#1076). Main thread only; rejects `null` values. */
int32_t spaceman_mac_post_workspace_changed(const uint8_t *json, uint64_t json_len);

/* ------------------------------------------------------------------------- */
/* 3. Hotkeys, keyboard layout & input taps (`MainNative`, main thread only) */
/* ------------------------------------------------------------------------- */

/* Replaces the active Carbon `'SPMN'` hotkey set. Each `specs[i]`'s `OSStatus` is
 * written to `statuses[i]` (`0` = registered). Successfully registered hotkeys receive
 * dense 0-based `EventHotKeyID.id` values (0, 1, 2, ...) matching `HotkeyTable`'s index.
 * If zero specs succeed, nothing stays registered. On success, `*out_generation` receives
 * a strictly increasing non-zero handle for `spaceman_mac_hotkeys_unregister`. */
int32_t spaceman_mac_hotkeys_replace(
    const SmHotkeySpec *specs, uint64_t specs_len,
    uint8_t option_key,
    int32_t *statuses, uint64_t statuses_cap,
    uint64_t *out_generation
);
void spaceman_mac_hotkeys_unregister(uint64_t generation);
void spaceman_mac_hotkeys_clear(void);
int32_t spaceman_mac_keyboard_layout(
    uint8_t fingerprint_only,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_keys_set_enabled(uint8_t enabled);
int32_t spaceman_mac_option_click_set_enabled(uint8_t enabled, uint8_t option_key);
int32_t spaceman_mac_swipes_configure(const SmSwipeConfig *config);
uint8_t spaceman_mac_swipes_is_healthy(void);
void spaceman_mac_swipes_note(uint8_t kind, double at_sec);
/* Command-Tab symbolic guard, `'SPCT'` Carbon hotkeys, scoped HID tap, and app actions. */
int32_t spaceman_mac_command_tab_arm(
    const uint8_t *marker_path, uint64_t marker_path_len,
    uint32_t *out_watchdog_pid, uint8_t *out_tap_ready
);
/* Returns `SM_OK` once both symbolic hotkeys are confirmed back on, `SM_RESTORE_READBACK_OFF`
 * (incomplete recovery; marker retained, watchdog left to retry on EOF), or negative `SM_ERR_*`. */
int32_t spaceman_mac_command_tab_disarm(void);
uint8_t spaceman_mac_command_tab_watchdog_alive(void);
/* When enabling, verifies `CGEventTapIsEnabled` and returns non-`SM_OK` if the tap stays off. */
int32_t spaceman_mac_command_tab_tap_set_enabled(uint8_t enabled);
/* Unlinks the marker only on `SM_OK`; retains it on `SM_RESTORE_READBACK_OFF` or `SM_ERR_*`. */
int32_t spaceman_mac_command_tab_recover(
    const uint8_t *marker_path, uint64_t marker_path_len,
    uint8_t *out_had_marker, uint8_t *out_readable,
    uint32_t *out_agent_pid, uint32_t *out_hotkey, int32_t *out_cg_error
);
/* Blocking entry point for `spaceman-agent --symbolic-hotkey-watchdog`.
 * Pass `dry_run_record_len == 0` in production; non-empty skips SkyLight and writes `restored\n`. */
int32_t spaceman_mac_run_symbolic_hotkey_watchdog(
    const uint8_t *marker_path, uint64_t marker_path_len,
    const uint8_t *dry_run_record, uint64_t dry_run_record_len
);
int32_t spaceman_mac_quit_application(const uint8_t *bundle_id, uint64_t bundle_id_len);
int32_t spaceman_mac_hide_application(const uint8_t *bundle_id, uint64_t bundle_id_len);

/* ------------------------------------------------------------------------- */
/* 4. UI surfaces & offscreen preview (`MainNative`, main thread only)       */
/* ------------------------------------------------------------------------- */

int32_t spaceman_mac_status_item_apply(const uint8_t *payload, uint64_t payload_len);
int32_t spaceman_mac_hud_apply(const uint8_t *payload, uint64_t payload_len);
int32_t spaceman_mac_window_overlay_apply(const uint8_t *payload, uint64_t payload_len);
int32_t spaceman_mac_settings_apply(const uint8_t *payload, uint64_t payload_len);
int32_t spaceman_mac_onboarding_apply(const uint8_t *data, uint64_t len);
int32_t spaceman_mac_switcher_apply(const uint8_t *data, uint64_t len);
uint8_t spaceman_mac_onboarding_is_key(void);
int32_t spaceman_mac_onboarding_read_conflicts(uint8_t *out, uint64_t out_cap, uint64_t *out_len);
int32_t spaceman_mac_onboarding_resolve_conflict(uint8_t kind, int32_t pid);
void spaceman_mac_onboarding_play_sound(uint8_t cue);
int32_t spaceman_mac_drag_overlay_apply(
    const uint8_t *display_id, uint64_t display_id_len,
    const SmDragOutline *outline
);
int32_t spaceman_mac_ghost_overlay_apply(const uint8_t *data, uint64_t len);
int32_t spaceman_mac_focus_cues_apply(const uint8_t *data, uint64_t len);
void spaceman_mac_permission_guide_show(void);
void spaceman_mac_permission_guide_close(void);
uint8_t spaceman_mac_permission_guide_active(void);
int32_t spaceman_mac_permission_guide_settings_state(void);
uint8_t spaceman_mac_permission_guide_prompt_trust(void);
int32_t spaceman_mac_render_preview_png(
    uint32_t scene,
    const uint8_t *payload, uint64_t payload_len,
    uint32_t width_pt, uint32_t height_pt, uint32_t scale,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);

/* ------------------------------------------------------------------------- */
/* 5. Runtime/common (`WorkerNative`, thread-safe / `shareable`)             */
/* ------------------------------------------------------------------------- */

int32_t spaceman_mac_copy_pending(uint8_t *out, uint64_t out_cap);
/* Wipes (if sensitive), clears, and shrinks any oversized TLS pending reply buffer. */
void spaceman_mac_discard_pending(void);
void spaceman_mac_wake_main(void);
/* Cancels any open NSMenu tracking on the main run loop (common modes) for urgent exit commands. */
void spaceman_mac_cancel_open_menus(void);
/* Writes an already-formatted log line through the mutex-guarded redirected log sink (with
 * 64 KiB batched rotation and STDERR_FILENO re-dup2). Returns 1 if handled (redirected file or
 * TTY initialized via spaceman_mac_redirect_stderr), else 0 so callers fall back to file I/O. */
uint8_t spaceman_mac_log_write(const uint8_t *bytes, uint64_t len);
/* Writes a `[secs.mmm] `-prefixed log line (caller includes trailing newline) through the
 * mutex-guarded redirected log sink when initialized; drops silently otherwise. */
void spaceman_mac_log_stamped(const uint8_t *bytes, uint64_t len);
uint64_t spaceman_mac_now_ns(void);
void spaceman_mac_sleep_ms(uint64_t ms);
void spaceman_mac_cancel_set(uint8_t cancelled);
uint8_t spaceman_mac_cancel_get(void);
uint8_t spaceman_mac_accessibility_trusted(void);
uint8_t spaceman_mac_permission_guide_drag_supported(void);
int32_t spaceman_mac_permission_guide_list_name(
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
uint8_t spaceman_mac_displays_asleep(void);
int32_t spaceman_mac_display_topology(SmTopology *out);
uint8_t spaceman_mac_screen_locked(void);
void spaceman_mac_space_times(SmSpaceTimes *out);
/* Cheap enabled-only Secure Event Input check (no IOKit or proc_pidpath lookup). */
uint8_t spaceman_mac_secure_input_enabled(void);
int32_t spaceman_mac_secure_input(uint8_t *out, uint64_t out_cap, uint64_t *out_len);
/* Returns -1 when either SkyLight symbol is unavailable, 1 when both
 * Command-Tab (1) and Command-Shift-Tab (2) are enabled, else 0. */
int32_t spaceman_mac_command_tab_enabled(void);
/* Attempts both Command-Tab (1) and Command-Shift-Tab (2) independently before returning the
 * first failure. Returns SM_OK (both set and read on), SM_RESTORE_READBACK_OFF (both set, first
 * hotkey still reading off written to *out_hotkey with *out_cg_error = 0), SM_ERR_UNAVAILABLE
 * (SkyLight missing), or SM_ERR_FAILED (sets *out_hotkey and *out_cg_error for first failure). */
int32_t spaceman_mac_restore_command_tab(uint32_t *out_hotkey, int32_t *out_cg_error);
/* Returns 1 iff `0 < pid <= INT32_MAX` and `kill((pid_t)pid, 0) == 0`, else 0. */
uint8_t spaceman_mac_process_alive(uint32_t pid);
uint8_t spaceman_mac_launch_application(const uint8_t *bundle_id, uint64_t bundle_id_len);
int32_t spaceman_mac_login_item_status(void);
int32_t spaceman_mac_login_item_set(
    uint8_t op,
    uint8_t *err_out, uint64_t err_cap, uint64_t *err_len
);

/* ------------------------------------------------------------------------- */
/* 6. Observe & WindowServer (`WorkerNative`, thread-safe / `shareable`)     */
/* ------------------------------------------------------------------------- */

/* When `cancel_interruptible != 0`, checks `spaceman_mac_cancel_get()` before each app
 * and returns `SM_ERR_CANCELLED` if set. When `0`, ignores the cancel flag. */
int32_t spaceman_mac_observe_snapshot(
    uint64_t cycle,
    const SmRect *output,
    uint8_t cancel_interruptible,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
uint8_t spaceman_mac_is_process_running(const SmAppId *app);
/* Copies `app`'s bundle identifier (UTF-8, no NUL) into `out` after verifying incarnation.
 * Makes no AX calls. Returns SM_OK, SM_ERR_INVALID, SM_ERR_GONE (dead/mismatched/no bundle ID),
 * or SM_ERR_BUFFER_TOO_SMALL (sets `*out_len` to required byte length; does not use TLS slot). */
int32_t spaceman_mac_app_bundle_id(
    const SmAppId *app,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
uint8_t spaceman_mac_confirms_no_windows(const SmAppId *app);
uint8_t spaceman_mac_confirms_set_aside(const SmWindowId *window);
uint8_t spaceman_mac_confirms_native_fullscreen(const SmWindowId *window);
uint8_t spaceman_mac_confirms_app_native_fullscreen(const SmAppId *app);
/* Returns 1 iff Spaceman itself is still Accessibility-trusted, `app`'s most recent AX call
 * returned `kAXErrorAPIDisabled`, and `app`'s process incarnation still matches. Zero AX IPC. */
uint8_t spaceman_mac_is_app_accessibility_blocked(const SmAppId *app);
int32_t spaceman_mac_window_frame(const SmWindowId *window, SmRect *out_frame);
int32_t spaceman_mac_window_server_frame(
    const SmWindowId *window, SmRect *out_frame, int64_t *out_layer
);
/* Returns `SM_OK` iff `window` is visible-alpha on a modal-rescue layer (0, 3, 8). */
int32_t spaceman_mac_modal_window_frame(
    const SmWindowId *window, SmRect *out_frame, int64_t *out_layer
);
int32_t spaceman_mac_window_server_frames(
    uint8_t onscreen_only,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_onscreen_window_order(
    uint32_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_window_owners(
    const uint32_t *ids, uint64_t ids_len,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_modal_window_candidates(
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_windows_at_point(
    const SmPoint *point,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_is_rescuable_offscreen(const SmWindowId *window, uint8_t *out_rescuable);
int32_t spaceman_mac_window_rule_probe(
    const SmWindowId *window,
    uint8_t *out, uint64_t out_cap, uint64_t *out_len
);
int32_t spaceman_mac_focused_window(SmWindowId *out_window);
int32_t spaceman_mac_frontmost_app(SmAppId *out_app);
uint8_t spaceman_mac_frontmost_is_desktop(void);
uint8_t spaceman_mac_mission_control_active(const SmRect *screens, uint64_t screens_len);
int32_t spaceman_mac_pointer_location(SmPoint *out_point);
int32_t spaceman_mac_hover_window_at(
    const SmPoint *point,
    const SmRect *screens, uint64_t screens_len,
    uint32_t *out_window_id
);
uint8_t spaceman_mac_left_mouse_down(void);
uint32_t spaceman_mac_mouse_buttons(void);
uint32_t spaceman_mac_held_modifiers(void);
int32_t spaceman_mac_recent_input(SmRecentInput *out);

/* ------------------------------------------------------------------------- */
/* 7. Apply, focus & tabs (`WorkerNative`, thread-safe / `shareable`)        */
/* ------------------------------------------------------------------------- */

int32_t spaceman_mac_apply_managed(
    const SmPlacement *placements, uint64_t placements_len,
    const SmApplyOptions *options,
    SmApplyResult *results, uint64_t results_cap,
    uint64_t *out_count
);
uint32_t spaceman_mac_set_window_frame(
    const SmWindowId *window, const SmRect *target, uint8_t mode
);
uint8_t spaceman_mac_raise_window(const SmWindowId *window);
uint8_t spaceman_mac_focus_window(const SmWindowId *window);
int32_t spaceman_mac_desktop_app(SmAppId *out_app);
uint8_t spaceman_mac_focus_desktop(const SmWindowId *holder);
uint8_t spaceman_mac_warp_pointer(const SmPoint *point);
uint8_t spaceman_mac_window_has_multiple_tabs(const SmWindowId *window);
int32_t spaceman_mac_detach_tab(
    const SmWindowId *window,
    uint8_t *err_out, uint64_t err_cap, uint64_t *err_len
);

#ifdef __cplusplus
}
#endif
