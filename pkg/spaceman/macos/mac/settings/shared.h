/* Shared declarations for the native Settings window (`settings.m` + `settings/`).
 *
 * Design: matte graphite surfaces that step lighter toward the front (sidebar, framed
 * inset sheet, cards), continuous corners, one-pixel rims lit from above, and one text
 * spine per pane shared by the title, section labels and cards. Shared UI tokens live here
 * and in `theme.m` (control-local metrics and miniature-display artwork colors stay with
 * their drawers). Every pane is a single flipped, custom-drawn `SmSettingsPaneView`
 * rebuilt from an immutable `SmSettingsModel` into draw nodes and hit targets, so the
 * live window and the headless `preview.m` renderer produce identical pixels.
 *
 * Data flow: all state arrives via `SM_WIRE_SETTINGS`; every mutation leaves as an
 * `SM_EVENT_SETTINGS_ACTION`. Nothing here reads `config.toml`, `window-memory.json`,
 * or any live window title.
 */
#pragma once

#include "internal.h"
#include "overlay_draw.h"

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

#define SM_SETTINGS_UNUSED(x) ((void)(x))
#define SM_SETTINGS_HIDDEN __attribute__((visibility("hidden")))

/* ------------------------------------------------------------------------- */
/* Layout rails (points, flipped: y = 0 at the top)                          */
/* ------------------------------------------------------------------------- */

#define SM_DS_WINDOW_W        860.0
#define SM_DS_WINDOW_H        660.0
#define SM_DS_MIN_W           700.0
#define SM_DS_MIN_H           540.0
#define SM_DS_SIDEBAR_W       208.0
#define SM_DS_BODY_INSET      8.0
/* Pane titles share the macOS 27 traffic lights' center line. */
#define SM_DS_HEADER_CY       26.0
#define SM_DS_PAGE_CLIP_Y     48.0
#define SM_DS_CONTENT_TOP     10.0
/* Smallest side margin; the column stays centered, so the default window shows 32. */
#define SM_DS_PAGE_PAD        20.0
#define SM_DS_MAX_COL_W       580.0
#define SM_DS_BOTTOM_MARGIN   20.0
#define SM_DS_ROW_PX          14.0
#define SM_DS_ROW_ICON_W      26.0
#define SM_DS_ROW_H           40.0
#define SM_DS_DESC_ROW_H      52.0
/* Title + description block inside a described row. */
#define SM_DS_TITLE_H         17.0
#define SM_DS_DETAIL_DY       19.0
#define SM_DS_DETAIL_H        15.0
#define SM_DS_TEXT_H          (SM_DS_DETAIL_DY + SM_DS_DETAIL_H)
#define SM_DS_SECTION_GAP     44.0
#define SM_DS_SECTION_DY      14.0
#define SM_DS_PLAIN_GAP       12.0
#define SM_DS_FIRST_LABEL_H   24.0
#define SM_DS_NAV_INSET       12.0
#define SM_DS_NAV_SEARCH_Y    48.0
#define SM_DS_NAV_SEARCH_H    28.0
#define SM_DS_NAV_TOP         86.0
#define SM_DS_NAV_ROW_H       30.0
#define SM_DS_NAV_ROW_GAP     2.0
#define SM_DS_NAV_TILE        18.0
#define SM_DS_R_BODY          10.0
#define SM_DS_R_CARD          10.0
#define SM_DS_R_NAV           8.0
#define SM_DS_R_CONTROL       7.0
#define SM_DS_HOVER_INSET     4.0
#define SM_DS_R_MODAL         14.0
#define SM_DS_MODAL_HEADER_H  52.0
#define SM_DS_MODAL_FOOTER_H  36.0
#define SM_DS_SWITCH_W        38.0
#define SM_DS_SWITCH_H        22.0
#define SM_DS_KNOB_W          22.0
#define SM_DS_SEG_H           24.0
#define SM_DS_SEG_QUIET_H     22.0
#define SM_DS_SEG_MAX         16
/* Segments share one width while the whole control stays at or under this. */
#define SM_DS_SEG_EQUAL_MAX   240.0
#define SM_DS_BUTTON_H        24.0
#define SM_DS_BUTTON_PAD      11.0
#define SM_DS_BADGE_H         18.0
#define SM_DS_KEY_HINT_H      17.0
#define SM_DS_DOT             6.0
/* Transparent border around macOS icon artwork, as a share of the icon (100 of 1024). */
#define SM_DS_ICON_MARGIN     0.098
#define SM_DS_BANNER_H        58.0
#define SM_DS_LINE            1.32

/* Motion (critically damped springs, rad/s). */
#define SM_DS_OMEGA_SWITCH    30.0
#define SM_DS_OMEGA_THUMB     36.0
#define SM_DS_OMEGA_DISCLOSE  30.0
#define SM_DS_PULSE_HZ        1.2
#define SM_DS_HIGHLIGHT_SEC   1.4
#define SM_DS_SAVED_SEC       2.0
#define SM_DS_DRAG_SLOP       3.0
/* Blood releases the global hotkey hold after this long (`RECORDING_LIMIT_MS`). */
#define SM_DS_RECORD_LIMIT_SEC 60.0
/* Longest `title_contains` filter the modal submits (keeps actions under the event cap). */
#define SM_DS_FILTER_MAX_BYTES 1024

/* Drop target used for the Rules floating box. */
#define SM_SETTINGS_DROP_FLOATING 255

/* ------------------------------------------------------------------------- */
/* Palette (matte graphite, dark + light)                                    */
/* ------------------------------------------------------------------------- */

typedef struct SmSettingsPalette {
    /* Opaque surfaces, back to front. */
    SmDrawColor window_bg;
    SmDrawColor page_bg;
    SmDrawColor group_bg;
    SmDrawColor modal_bg;
    SmDrawColor field_bg;
    /* One-pixel rims lit from above, and hairlines (all translucent). */
    SmDrawColor sheet_rim;
    SmDrawColor card_rim_top;
    SmDrawColor card_rim_bottom;
    SmDrawColor bezel_rim_top;
    SmDrawColor bezel_rim_bottom;
    SmDrawColor well_rim_top;
    SmDrawColor well_rim_bottom;
    SmDrawColor row_sep;
    SmDrawColor card_shadow;
    SmDrawColor control_shadow;
    /* Interaction washes laid over any surface (hover < press < selected). */
    SmDrawColor wash_hover;
    SmDrawColor wash_press;
    SmDrawColor wash_selected;
    SmDrawColor accent;
    SmDrawColor accent_deep;
    SmDrawColor accent_ink;
    SmDrawColor control_well;
    SmDrawColor tonal;
    SmDrawColor thumb_top;
    SmDrawColor thumb_bottom;
    SmDrawColor button_top;
    SmDrawColor button_bottom;
    SmDrawColor switch_off;
    SmDrawColor knob;
    SmDrawColor knob_shade;
    SmDrawColor key_rim;
    SmDrawColor key_top;
    SmDrawColor key_bottom;
    SmDrawColor key_skirt;
    SmDrawColor key_highlight;
    SmDrawColor key_shadow;
    SmDrawColor label_primary;
    SmDrawColor label_secondary;
    SmDrawColor label_tertiary;
    SmDrawColor status_ok;
    SmDrawColor warning;
    SmDrawColor warning_surface;
    SmDrawColor warning_border;
    SmDrawColor danger;
    SmDrawColor danger_surface;
    SmDrawColor danger_border;
    SmDrawColor modal_scrim;
    SmDrawColor modal_shadow;
    SmDrawColor traffic_close;
    SmDrawColor traffic_min;
    SmDrawColor traffic_zoom;
    BOOL is_light;
} SmSettingsPalette;

typedef NS_ENUM(NSInteger, SmSettingsInteract) {
    SmSettingsInteractIdle = 0,
    SmSettingsInteractHover = 1,
    SmSettingsInteractPress = 2,
};

typedef NS_ENUM(NSInteger, SmSettingsButtonTone) {
    SmSettingsButtonStandard = 0,
    SmSettingsButtonAccent = 1,
    SmSettingsButtonQuiet = 2,
    SmSettingsButtonDanger = 3, /* standard at rest, warm red under the pointer */
};

typedef NS_ENUM(NSInteger, SmSettingsSegmentStyle) {
    SmSettingsSegmentRegular = 0,
    SmSettingsSegmentQuiet = 1, /* compact, and rests until its row is hovered */
};

typedef NS_ENUM(NSInteger, SmSettingsAlign) {
    SmSettingsAlignLeft = 0,
    SmSettingsAlignCenter = 1,
    SmSettingsAlignRight = 2,
};

typedef NS_ENUM(NSInteger, SmSettingsInk) {
    SmSettingsInkSecondary = 0,
    SmSettingsInkTertiary = 1,
    SmSettingsInkWarning = 2,
    SmSettingsInkDanger = 3,
    SmSettingsInkAccent = 4,
};

typedef NS_ENUM(NSInteger, SmSettingsKeycapSize) {
    SmSettingsKeycapRow = 0,  /* 22 pt row caps */
    SmSettingsKeycapMini = 1, /* 18 pt inline caps */
};

typedef NS_ENUM(NSInteger, SmSettingsSliderFormat) {
    SmSettingsSliderPoints = 0,      /* "N pt" */
    SmSettingsSliderPointsOrOff = 1, /* "N pt" with 0 shown as "Off"; nonzero values start at 320 */
};

/* One slider's reach and the value it shows. */
typedef struct SmSettingsSliderRange {
    int32_t value;
    int32_t min_value;
    int32_t max_value;
    int32_t step;
    int32_t default_value;
    SmSettingsSliderFormat format;
    /* The value stands for several config values that differ (uneven screen edges): the
     * row stays resettable and releasing on the same value still evens them out. */
    BOOL mixed;
} SmSettingsSliderRange;

/* ------------------------------------------------------------------------- */
/* Decoded `SM_WIRE_SETTINGS` model                                          */
/* ------------------------------------------------------------------------- */

@interface SmSettingsDisplay : NSObject
@property(nonatomic, copy) NSString *selector;
@property(nonatomic, copy) NSString *label;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *caption;
@property(nonatomic, assign) BOOL isBuiltin;
@property(nonatomic, assign) BOOL connected;
@property(nonatomic, assign) int32_t width;
@property(nonatomic, assign) int32_t height;
@end

@interface SmSettingsWorkspace : NSObject
@property(nonatomic, assign) uint8_t raw;
@property(nonatomic, copy) NSString *label;
@property(nonatomic, assign) BOOL isNamed;
@property(nonatomic, assign) BOOL isActive;
@property(nonatomic, copy) NSString *assignedSelector;
@property(nonatomic, copy) NSString *defaultSelector;
@property(nonatomic, assign) BOOL assignedConnected;
@property(nonatomic, copy) NSString *switchHint;
@property(nonatomic, copy) NSArray<NSString *> *launches;
@end

@interface SmSettingsRule : NSObject
@property(nonatomic, assign) uint32_t index;
@property(nonatomic, copy) NSString *bundleId;
@property(nonatomic, copy) NSString *exactTitle;
@property(nonatomic, copy) NSString *titleContains;
@property(nonatomic, assign) uint8_t action;
@property(nonatomic, assign) uint8_t workspace;
@property(nonatomic, assign) BOOL everyWindow;
@end

@interface SmSettingsDefaultFloat : NSObject
@property(nonatomic, copy) NSString *bundleId;
@property(nonatomic, assign) uint8_t overrideMode;
@end

@interface SmSettingsShortcut : NSObject
@property(nonatomic, assign) uint8_t section;
@property(nonatomic, assign) BOOL recordable;
@property(nonatomic, assign) BOOL isCustom;
@property(nonatomic, assign) BOOL isPausedSecure;
@property(nonatomic, copy) NSString *command;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *subtitle;
@property(nonatomic, copy) NSArray<NSString *> *keycaps;
@end

@interface SmSettingsLab : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSString *slug;
@property(nonatomic, copy) NSString *group;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *subtitle;
@property(nonatomic, assign) BOOL enabled;
@property(nonatomic, assign) BOOL supported;
@end

@interface SmSettingsActivityItem : NSObject
@property(nonatomic, assign) uint8_t tone;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *detail;
@property(nonatomic, copy) NSString *age;
@end

@interface SmSettingsActivity : NSObject
@property(nonatomic, copy) NSString *readError;
@property(nonatomic, assign) uint64_t totalEvents;
@property(nonatomic, assign) uint64_t starts;
@property(nonatomic, assign) uint64_t restores;
@property(nonatomic, assign) uint64_t restoreFailures;
@property(nonatomic, assign) uint64_t recalled;
@property(nonatomic, assign) uint64_t wrongPlacements;
@property(nonatomic, assign) uint64_t anomalyCount;
@property(nonatomic, assign) uint64_t openAnomalies;
@property(nonatomic, copy) NSString *topAnomalyLabel;
@property(nonatomic, assign) uint64_t topAnomalyCount;
@property(nonatomic, copy) NSString *lastSnapshotAge;
@property(nonatomic, assign) uint64_t previewRssBytes;
@property(nonatomic, assign) uint32_t previewFdCount;
@property(nonatomic, copy) NSArray<SmSettingsActivityItem *> *recent;
@end

@interface SmSettingsModel : NSObject
@property(nonatomic, assign) uint8_t op;
@property(nonatomic, assign) uint8_t pane;
@property(nonatomic, assign) uint8_t appearance;
@property(nonatomic, assign) uint8_t flags0;
@property(nonatomic, assign) uint8_t flags1;
@property(nonatomic, assign) uint8_t previewOverlay;
@property(nonatomic, copy) NSString *highlightSlug;
@property(nonatomic, copy) NSString *version;
@property(nonatomic, copy) NSString *configPath;
@property(nonatomic, copy) NSString *configDisplayPath;
@property(nonatomic, copy) NSString *journalDisplayPath;
@property(nonatomic, copy) NSString *permissionListName;
@property(nonatomic, assign) uint8_t errorKind;
@property(nonatomic, copy) NSString *errorBanner;
@property(nonatomic, assign) uint8_t loginStatus;
@property(nonatomic, copy) NSString *loginError;
@property(nonatomic, assign) uint8_t hudStyle;
@property(nonatomic, assign) uint8_t hudPosition;
@property(nonatomic, assign) uint8_t menuBarIcon;
@property(nonatomic, assign) uint8_t mouseFollows;
@property(nonatomic, assign) uint8_t layoutMode;
@property(nonatomic, assign) uint8_t swipeFingers;
@property(nonatomic, assign) uint8_t swipeThreshold;
@property(nonatomic, assign) uint8_t updateStatus;
@property(nonatomic, assign) uint8_t updateChannel;
@property(nonatomic, assign) uint8_t stampedChannel;
@property(nonatomic, copy) NSString *updateVersion;
@property(nonatomic, copy) NSString *updateDetail;
@property(nonatomic, copy) NSString *updateSwitchSha256;
@property(nonatomic, assign) int32_t gapInner;
@property(nonatomic, assign) int32_t gapTop;
@property(nonatomic, assign) int32_t gapBottom;
@property(nonatomic, assign) int32_t gapLeft;
@property(nonatomic, assign) int32_t gapRight;
@property(nonatomic, assign) int32_t maxWidth;
@property(nonatomic, assign) int32_t maxHeight;
@property(nonatomic, assign) uint64_t rulesRevision;
@property(nonatomic, copy) NSString *shortcutModifier;
@property(nonatomic, assign) uint8_t shortcutOptionKey;
@property(nonatomic, copy) NSString *runningModifier;
@property(nonatomic, copy) NSString *secureInputLabel;
@property(nonatomic, assign) BOOL secureInputPauses;
@property(nonatomic, assign) uint8_t recorderState;
@property(nonatomic, assign) uint32_t recorderSeq;
@property(nonatomic, copy) NSString *recorderCommand;
@property(nonatomic, copy) NSString *recorderMessage;
@property(nonatomic, copy) NSArray<NSNumber *> *activeWorkspaces;
@property(nonatomic, copy) NSArray<SmSettingsDisplay *> *displays;
@property(nonatomic, copy) NSArray<SmSettingsWorkspace *> *workspaces;
@property(nonatomic, copy) NSArray<SmSettingsRule *> *rules;
@property(nonatomic, copy) NSArray<SmSettingsDefaultFloat *> *defaultFloats;
@property(nonatomic, copy) NSArray<SmSettingsShortcut *> *shortcuts;
@property(nonatomic, copy) NSArray<SmSettingsLab *> *labs;
@property(nonatomic, strong) SmSettingsActivity *activity;

- (BOOL)hasFlag0:(uint8_t)mask;
- (BOOL)hasFlag1:(uint8_t)mask;
- (SmSettingsWorkspace *)workspaceForRaw:(uint8_t)raw;
- (SmSettingsDisplay *)displayForSelector:(NSString *)selector;
/* "1".."10" / "A".."Z" (pooled per-display IDs fold back onto 1..10), or "?" when unknown. */
- (NSString *)labelForWorkspace:(uint8_t)raw;
@end

/* ------------------------------------------------------------------------- */
/* Decoder & `SM_EVENT_SETTINGS_ACTION` emitters (`settings/decode.m`)       */
/* ------------------------------------------------------------------------- */

/* True while rendering headless previews (every emitter becomes a no-op). */
extern SM_SETTINGS_HIDDEN bool sm_settings_preview_emit_suppressed;

SM_SETTINGS_HIDDEN uint16_t sm_settings_read_count(SmReader *r, bool *ok, uint16_t cap);
/* Strict, thread-safe decoder (touches no NSApp state). Returns nil when malformed. */
SM_SETTINGS_HIDDEN SmSettingsModel *sm_settings_decode(const uint8_t *payload, size_t len);

/* Every emitter returns true once the action is queued; false when it was dropped
 * (oversize, unencodable, ring full, or previewing), so callers skip optimistic state. */
bool sm_settings_emit(uint8_t cmd);
bool sm_settings_emit_u8(uint8_t cmd, uint8_t value);
void sm_settings_buf_begin(SmBuf *b, uint8_t cmd);
void sm_settings_buf_put_nsstring(SmBuf *b, NSString *s);
void sm_settings_buf_put_opt_nsstring(SmBuf *b, NSString *s);
/* Pure `SM_EVENT_SETTINGS_ACTION` payload builders shared by live emitters and test hooks. */
void sm_settings_build_u8(SmBuf *b, uint8_t cmd, uint8_t value);
void sm_settings_build_str(SmBuf *b, uint8_t cmd, NSString *value);
void sm_settings_build_u8_str(SmBuf *b, uint8_t cmd, uint8_t tag, NSString *value);
void sm_settings_build_str_u8(SmBuf *b, uint8_t cmd, NSString *value, uint8_t tag);
void sm_settings_build_toggle_ws_launch(SmBuf *b, uint8_t ws, NSString *bundle_id);
void sm_settings_build_spacing(
    SmBuf *b, int32_t inner, int32_t top, int32_t bottom, int32_t left, int32_t right,
    int32_t max_w, int32_t max_h
);
void sm_settings_build_record_shortcut(
    SmBuf *b, NSString *command, uint16_t key_code, uint8_t mods, NSString *chars
);
void sm_settings_build_add_rule(
    SmBuf *b, NSString *bundle, NSString *title_contains, uint8_t action, uint8_t ws
);
void sm_settings_build_update_rule(
    SmBuf *b, uint32_t index, uint64_t revision, NSString *title_contains,
    uint8_t action, uint8_t ws, uint8_t keep_title
);
void sm_settings_build_rule_command(SmBuf *b, uint8_t command, uint32_t index, uint64_t revision);
/* Pushes `b` (priority) when valid and frees it. */
bool sm_settings_buf_send(SmBuf *b);

/* ------------------------------------------------------------------------- */
/* Theme (`settings/theme.m`)                                                */
/* ------------------------------------------------------------------------- */

SmSettingsPalette sm_settings_palette(BOOL light);
SmDrawColor sm_settings_ink(SmSettingsPalette pal, SmSettingsInk ink);
SmDrawColor sm_settings_alpha(SmDrawColor c, CGFloat alpha);
/* Translucent overlay for a hovered or pressed surface (clear while idle). */
SmDrawColor sm_settings_wash(SmSettingsPalette pal, SmSettingsInteract fx);
NSFont *sm_settings_font(CGFloat size, NSFontWeight weight);
NSFont *sm_settings_tabular_font(CGFloat size, NSFontWeight weight);
/* Grouped decimal count ("1,680"). */
NSString *sm_settings_count(uint64_t n);
/* Draws `s` vertically centered in `box`, aligned horizontally, tail-truncated to fit. */
void sm_settings_text(NSString *s, NSFont *font, SmDrawColor color, NSRect box, SmSettingsAlign align);
/* Draws `s` centered on line `cy`, starting at `x`, tail-truncated at `w`. */
void sm_settings_text_line(NSString *s, NSFont *font, SmDrawColor color, CGFloat x, CGFloat cy, CGFloat w, SmSettingsAlign align);
/* Draws a one-line title centered on `cy` with explicit tracking. */
void sm_settings_text_tracked(NSString *s, NSFont *font, SmDrawColor color, CGFloat kern, CGFloat x, CGFloat cy);
/* Draws a 13 pt title (plus an 11.5 pt detail line when given) centered in `row`. */
void sm_settings_text_block(
    NSRect row, CGFloat x, CGFloat w, NSString *title, NSFontWeight weight, SmDrawColor title_ink, NSString *detail,
    SmDrawColor detail_ink
);
/* Draws `s` with its ink (not its line box) optically centered on `center`. */
void sm_settings_text_ink_centered(CGContextRef ctx, NSString *s, NSFont *font, SmDrawColor color, NSPoint center);
/* Draws a tinted SF Symbol aspect-fit and centered in `box`. Returns NO if unavailable. */
BOOL sm_settings_symbol(CGContextRef ctx, NSString *name, NSRect box, CGFloat point_size, NSFontWeight weight, SmDrawColor color);
/* One device pixel in user space (0.5 pt on Retina and in 2x previews, 1 pt on 1x). */
CGFloat sm_settings_pixel(CGContextRef ctx);
/* Returns a retained continuous-corner (squircle) path that eases into a plain capsule as
 * `radius` nears half the short side, or NULL for an empty rect. */
CGPathRef sm_settings_create_round_path(NSRect r, CGFloat radius);
void sm_settings_fill_round(CGContextRef ctx, NSRect r, CGFloat radius, SmDrawColor fill);
/* Strokes a `width` border just inside `r`. */
void sm_settings_stroke_inside(CGContextRef ctx, NSRect r, CGFloat radius, CGFloat width, SmDrawColor color);
/* Fill plus a uniform one-pixel inner border (clear colors draw nothing). */
void sm_settings_round(CGContextRef ctx, NSRect r, CGFloat radius, SmDrawColor fill, SmDrawColor border);
/* One-pixel inner rim that falls from `top` to `bottom`, like light from above. */
void sm_settings_rim(CGContextRef ctx, NSRect r, CGFloat radius, SmDrawColor top, SmDrawColor bottom);
void sm_settings_gradient_round(CGContextRef ctx, NSRect r, CGFloat radius, SmDrawColor top, SmDrawColor bottom);
/* Vertical gradient across the current clip, from `top` at `y0` to `bottom` at `y1`. */
void sm_settings_vertical_gradient(CGContextRef ctx, SmDrawColor top, SmDrawColor bottom, CGFloat y0, CGFloat y1);
/* One device pixel thick (crisp on 1x and 2x): the hairline ends at `y`, the vline at `x`. */
void sm_settings_hairline(CGContextRef ctx, CGFloat x, CGFloat y, CGFloat w, SmDrawColor color);
void sm_settings_vline(CGContextRef ctx, CGFloat x, CGFloat y, CGFloat h, SmDrawColor color);
/* Shadow for an opaque surface drawn right after it. */
void sm_settings_shadow(CGContextRef ctx, NSRect r, CGFloat radius, CGFloat dy, CGFloat blur, SmDrawColor color, CGFloat scale);
/* Shadow or glow painted only outside `r`, so translucent surfaces stay clean. */
void sm_settings_glow(CGContextRef ctx, NSRect r, CGFloat radius, CGFloat dy, CGFloat blur, SmDrawColor color, CGFloat scale);
/* Keyboard focus: a crisp accent rim inside a soft translucent halo. */
void sm_settings_focus_ring(CGContextRef ctx, NSRect r, CGFloat radius, SmSettingsPalette pal);
void sm_settings_dot(CGContextRef ctx, CGFloat cx, CGFloat cy, CGFloat d, SmDrawColor color);

/* Loads the Spaceman app icon (bundle `AppIcon.icns`; live builds may use the app icon). */
NSImage *sm_settings_app_icon(BOOL preview_mode);
/* Draws `icon` in `r`, or a vector Spaceman mark (navy squircle + three blue tiles). */
void sm_settings_draw_app_mark(CGContextRef ctx, NSRect r, NSImage *icon);
/* Draws an app icon by bundle ID, or a muted monogram squircle when unavailable. */
void sm_settings_draw_bundle_icon(CGContextRef ctx, NSString *bundle_id, NSRect r, SmSettingsPalette pal, CGFloat alpha);
NSString *sm_settings_app_name(NSString *bundle_id);
/* 16 pt menu image for `bundle_id` (nil when unavailable). */
NSImage *sm_settings_menu_icon(NSString *bundle_id);

/* ------------------------------------------------------------------------- */
/* Controls (`settings/controls.m`)                                          */
/* ------------------------------------------------------------------------- */

#define SM_SETTINGS_SLIDER_KNOB 16.0

typedef struct SmSettingsSegmentLayout {
    NSUInteger count;
    CGFloat w[SM_DS_SEG_MAX];
    CGFloat total;
} SmSettingsSegmentLayout;

SM_SETTINGS_HIDDEN CGFloat sm_settings_clamp(CGFloat v, CGFloat lo, CGFloat hi);
/* Equal widths keep short controls calm; long ones fall back to content widths. */
SM_SETTINGS_HIDDEN SmSettingsSegmentLayout sm_settings_segment_layout(
    NSArray<NSString *> *labels, SmSettingsSegmentStyle style
);

CGFloat sm_settings_segmented_w(NSArray<NSString *> *labels, SmSettingsSegmentStyle style);
CGFloat sm_settings_button_w(NSString *symbol, NSString *label);
CGFloat sm_settings_keycaps_w(NSArray<NSString *> *glyphs, SmSettingsKeycapSize size);

NSFont *sm_settings_section_font(void);

SM_SETTINGS_HIDDEN void sm_settings_draw_card(
    CGContextRef ctx, NSRect r, CGFloat radius, SmSettingsPalette pal, CGFloat scale
);
/* Raised control surface (buttons, pop-ups, chips) with its hover or press wash. */
void sm_settings_draw_bezel(
    CGContextRef ctx, NSRect r, CGFloat radius, SmSettingsInteract fx, SmSettingsPalette pal, CGFloat scale
);
SM_SETTINGS_HIDDEN void sm_settings_draw_switch(
    CGContextRef ctx, NSRect r, CGFloat t, CGFloat vel, SmSettingsInteract fx, SmSettingsPalette pal, CGFloat scale
);
/* `lift` raises a quiet control to full chrome (always 1 for the regular style). */
SM_SETTINGS_HIDDEN void sm_settings_draw_segmented(
    CGContextRef ctx, NSRect r, NSArray<NSString *> *labels, SmSettingsSegmentStyle style, CGFloat thumb, BOOL has_thumb,
    NSInteger hover, CGFloat lift, SmSettingsPalette pal, CGFloat scale
);
SM_SETTINGS_HIDDEN void sm_settings_draw_slider(
    CGContextRef ctx, NSRect track, CGFloat fraction, SmSettingsInteract fx, BOOL focused,
    SmSettingsPalette pal, CGFloat scale
);
SM_SETTINGS_HIDDEN void sm_settings_draw_hover_pill(
    CGContextRef ctx, NSRect row, SmSettingsInteract fx, SmSettingsPalette pal
);
SM_SETTINGS_HIDDEN void sm_settings_draw_section_label(NSRect block, NSString *title, SmSettingsPalette pal);
SM_SETTINGS_HIDDEN void sm_settings_draw_row_text(
    CGContextRef ctx, NSRect row, CGFloat text_w, NSString *symbol, NSString *title, NSString *subtitle,
    SmDrawColor subtitle_color, SmSettingsPalette pal
);
void sm_settings_draw_button(
    CGContextRef ctx, NSRect r, NSString *symbol, NSString *label, SmSettingsButtonTone tone,
    SmSettingsInteract fx, SmSettingsPalette pal, CGFloat scale
);
/* Lays out `glyphs` right-aligned ending at `right_x`, centered on `cy`; returns the left x. */
CGFloat sm_settings_draw_keycaps(
    CGContextRef ctx, NSArray<NSString *> *glyphs, CGFloat right_x, CGFloat cy, SmSettingsKeycapSize size,
    SmSettingsPalette pal, CGFloat scale
);
/* Small capsule badge: measure with `sm_settings_badge_w`, then draw in `r` (a narrower `r`
 * tail-truncates the label inside the capsule). */
CGFloat sm_settings_badge_w(NSString *symbol, NSString *label);
void sm_settings_draw_badge(
    CGContextRef ctx, NSRect r, NSString *symbol, NSString *label, SmDrawColor ink, SmDrawColor fill, SmDrawColor border
);
/* Pop-up button (label + up/down chevrons). `lift` fades its bezel in: 1 is the standard
 * control, 0 rests as plain text inside a quiet row. */
CGFloat sm_settings_popup_w(NSString *label);
void sm_settings_draw_popup(
    CGContextRef ctx, NSRect pop, NSString *label, SmDrawColor label_ink, SmSettingsInteract fx, CGFloat lift,
    SmSettingsPalette pal, CGFloat scale
);
/* Flat key hint ("esc") sized to its text; returns its width. */
CGFloat sm_settings_key_hint_w(NSString *key);
void sm_settings_draw_key_hint(CGContextRef ctx, NSRect r, NSString *key, SmSettingsPalette pal);
void sm_settings_draw_modal_chrome(CGContextRef ctx, NSRect full, NSRect card, SmSettingsPalette pal, CGFloat scale);
/* Text box of the modal header's query field. */
NSRect sm_settings_modal_query_rect(NSRect card);
void sm_settings_draw_modal_header(
    CGContextRef ctx, NSRect card, NSString *symbol, NSString *query, NSString *placeholder, BOOL draw_query,
    SmSettingsPalette pal
);
/* `hints` alternates keys and their labels. */
void sm_settings_draw_modal_footer(CGContextRef ctx, NSRect card, NSArray<NSString *> *hints, SmSettingsPalette pal);

/* ------------------------------------------------------------------------- */
/* Pane view: custom-drawn content with draw nodes, hit targets and springs  */
/* ------------------------------------------------------------------------- */

@class SmSettingsPaneView;
@class SmSettingsRootView;

typedef void (^SmSettingsDrawBlock)(SmSettingsPaneView *v, CGContextRef ctx);
typedef void (^SmSettingsActionBlock)(SmSettingsPaneView *v);
typedef void (^SmSettingsIndexBlock)(SmSettingsPaneView *v, NSInteger index);
/* Mutating callbacks return whether their action was queued (optimistic state only then). */
typedef BOOL (^SmSettingsToggleBlock)(SmSettingsPaneView *v, BOOL next);
typedef BOOL (^SmSettingsChooseBlock)(SmSettingsPaneView *v, NSInteger index);
typedef BOOL (^SmSettingsCommitBlock)(SmSettingsPaneView *v, int32_t value);
/* `phase`: 0 = down, 1 = dragged, 2 = up, 3 = cancelled. */
typedef void (^SmSettingsDragBlock)(SmSettingsPaneView *v, NSPoint p, NSInteger phase);

@interface SmSettingsHit : NSObject
@property(nonatomic, assign) NSRect rect;
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) SmSettingsActionBlock click;
@property(nonatomic, copy) SmSettingsActionBlock rightClick;
@property(nonatomic, copy) SmSettingsDragBlock drag;
@property(nonatomic, copy) NSString *tooltip;
@end

@interface SmSettingsNode : NSObject
@property(nonatomic, assign) NSRect frame;
@property(nonatomic, assign) NSRect clip;
@property(nonatomic, assign) CGFloat alpha;
@property(nonatomic, copy) SmSettingsDrawBlock draw;
@end

@interface SmSettingsSliderSpec : NSObject
@property(nonatomic, assign) SmSettingsSliderRange range;
@property(nonatomic, copy) SmSettingsCommitBlock commit;
@end

@interface SmSettingsPaneView : NSView
@property(nonatomic, weak) SmSettingsRootView *root;
@property(nonatomic, strong) SmSettingsModel *model;
@property(nonatomic, strong) SmSettingsModel *pendingModel;
@property(nonatomic, assign) SmSettingsPalette pal;
@property(nonatomic, assign) NSInteger pane;
@property(nonatomic, assign) BOOL previewMode;
@property(nonatomic, assign) BOOL reduceMotion;
@property(nonatomic, assign) CGFloat columnX;
@property(nonatomic, assign) CGFloat columnW;
@property(nonatomic, assign) CGFloat viewportHeight;
@property(nonatomic, assign) CGFloat shadowScale;
/* Builder cursor (y of the next block) and card state. */
@property(nonatomic, assign) CGFloat cursorY;
@property(nonatomic, assign) NSInteger blockCount;
/* Left inset of the current card's row separators: its rows' text spine. */
@property(nonatomic, assign) CGFloat separatorInset;
/* Internal card/disclosure/slider state shared with `settings/builders.m`. */
@property(nonatomic, strong) NSMutableDictionary<NSString *, SmSettingsSliderSpec *> *sliderSpecs;
@property(nonatomic, assign) CGFloat cardTop;
@property(nonatomic, assign) NSUInteger cardNodeIndex;
@property(nonatomic, assign) NSInteger cardRowCount;
@property(nonatomic, copy) NSString *cardTitle;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *cardSeparators;
@property(nonatomic, assign) NSRect buildClip;
@property(nonatomic, assign) CGFloat buildAlpha;
@property(nonatomic, strong) NSMutableArray<SmSettingsNode *> *nodes;
@property(nonatomic, strong) NSMutableArray<SmSettingsHit *> *hits;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSValue *> *anchors;
/* Optimistic values and slider drafts (cleared by every model update). */
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *optimistic;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *drafts;
/* UI-only disclosure choices that survive model updates (nil = automatic). */
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *disclosures;
@property(nonatomic, copy) NSString *hoverKey;
@property(nonatomic, copy) NSString *pressKey;
@property(nonatomic, assign) BOOL pressInside;
@property(nonatomic, assign) NSPoint pointer;
@property(nonatomic, assign) BOOL pointerInside;
/* Whether the pointer was already tracked over the view before the current press
 * (NO for a first-mouse click into an inactive window). */
@property(nonatomic, assign) BOOL pointerWasInside;
@property(nonatomic, copy) NSString *focusedSlider;
/* Set by arrow keys and cleared by every click: only then does the slider show a focus ring. */
@property(nonatomic, assign) BOOL keyboardFocus;
/* Shortcut recorder. */
@property(nonatomic, copy) NSString *recordingCommand;
@property(nonatomic, assign) NSUInteger heldModifiers;
@property(nonatomic, copy) NSString *refusalCommand;
@property(nonatomic, copy) NSString *refusalMessage;
@property(nonatomic, copy) NSString *savedCommand;
@property(nonatomic, assign) CFTimeInterval savedUntil;
@property(nonatomic, assign) uint32_t lastRecorderSeq;
@property(nonatomic, assign) CFTimeInterval recordStart;
/* Highlight pulse on a searched row. */
@property(nonatomic, copy) NSString *highlightSlug;
@property(nonatomic, assign) CFTimeInterval highlightStart;
/* Rules drag. */
@property(nonatomic, assign) NSInteger dragRule;
@property(nonatomic, assign) NSPoint dragOrigin;
@property(nonatomic, assign) NSPoint dragPoint;
@property(nonatomic, assign) BOOL dragging;
@property(nonatomic, assign) NSInteger dropTarget;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSValue *> *dropRects;
@property(nonatomic, assign) BOOL dragActive;

- (void)applyModel:(SmSettingsModel *)model;
- (void)rebuildLayout;
- (void)addNode:(NSRect)frame draw:(SmSettingsDrawBlock)draw;
- (SmSettingsHit *)addHit:(NSRect)rect key:(NSString *)key click:(SmSettingsActionBlock)click;
- (SmSettingsInteract)interact:(NSString *)key;
- (NSInteger)hoverIndexForPrefix:(NSString *)prefix;
/* Whether the pointer rests anywhere in `rect` (never while dragging or previewing). */
- (BOOL)pointerIn:(NSRect)rect;
/* Re-reads the pointer after the content moved under it. */
- (void)contentDidScroll;
- (CGFloat)anim:(NSString *)key target:(CGFloat)target omega:(CGFloat)omega;
/* Registers a quiet row control's current rect during layout so removed or off-screen rows
 * drop stale lift springs without snapping visible ones in flight. */
- (void)trackLiftRow:(NSString *)key row:(NSRect)row;
/* Smoothly lifts a quiet row control on hover (or targets 1 when `forced`). */
- (CGFloat)rowLift:(NSString *)key row:(NSRect)row forced:(BOOL)forced;
- (void)resetLiftSprings;
- (CGFloat)animVelocity:(NSString *)key;
- (void)setOptimisticValue:(double)value forKey:(NSString *)key;
- (double)optimisticValueForKey:(NSString *)key fallback:(double)fallback;
- (CGFloat)recordPulse;
- (void)startRecording:(NSString *)command;
- (void)stopRecordingAndNotify:(BOOL)notify;
- (void)pulseAnchor:(NSString *)slug;
- (NSRect)anchorRect:(NSString *)slug;
- (void)popUpMenu:(NSMenu *)menu inRect:(NSRect)rect;
- (void)cancelMenus;
/* Cancels menus, recording, and any press or drag in flight (flushing deferred models). */
- (void)cancelInteraction;
/* True while a press, drag, or popup menu is active. */
- (BOOL)isInteracting;
/* Clears search highlight and saved-shortcut badges and drops their wakeup timer. */
- (void)clearTransientEffects;
- (NSArray<NSRunningApplication *> *)runningRegularApps;
@end

/* Builder helpers (`settings/builders.m`). Rows use the card started by `sm_b_begin_card`,
 * which also resets `separatorInset` to the spine of rows with a leading icon. */
CGFloat sm_b_begin_card(SmSettingsPaneView *v, NSString *title);
NSRect sm_b_row(SmSettingsPaneView *v, CGFloat h);
NSRect sm_b_end_card(SmSettingsPaneView *v);
/* Ends a block whose rows sit straight on the page: a section label, but no card. */
NSRect sm_b_end_plain(SmSettingsPaneView *v);
/* Animated disclosure block: returns the full-height block (NSZeroRect while collapsed) and
 * clips / fades every node added until `sm_b_disclose_end`. `key` must start with "dis.". */
NSRect sm_b_disclose_begin(SmSettingsPaneView *v, NSString *key, BOOL visible, CGFloat h);
void sm_b_disclose_end(SmSettingsPaneView *v);
void sm_b_anchor(SmSettingsPaneView *v, NSString *slug, NSRect rect);
NSRect sm_b_trailing(NSRect row, CGFloat w, CGFloat h);
void sm_b_row_text(
    SmSettingsPaneView *v, NSRect row, NSString *symbol, NSString *title, NSString *subtitle,
    SmSettingsInk ink, CGFloat trailing_w
);
void sm_b_hover(SmSettingsPaneView *v, NSRect row, NSString *key);
/* Trailing capsule switch whose hit covers the whole row (no text). */
void sm_b_switch(SmSettingsPaneView *v, NSRect row, NSString *key, BOOL on, SmSettingsToggleBlock toggle);
void sm_b_switch_row(
    SmSettingsPaneView *v, NSRect row, NSString *key, NSString *symbol, NSString *title, NSString *subtitle,
    SmSettingsInk ink, BOOL on, SmSettingsToggleBlock toggle
);
NSRect sm_b_segmented(
    SmSettingsPaneView *v, NSRect row, NSString *key, NSArray<NSString *> *labels, NSInteger selected,
    SmSettingsChooseBlock choose
);
/* `row` lifts a quiet control out of its resting chrome while hovered. */
NSRect sm_b_segmented_in(
    SmSettingsPaneView *v, NSRect rect, NSRect row, NSString *key, NSArray<NSString *> *labels,
    SmSettingsSegmentStyle style, NSInteger selected, SmSettingsChooseBlock choose
);
NSRect sm_b_button(
    SmSettingsPaneView *v, NSRect rect, NSString *key, NSString *symbol, NSString *label,
    SmSettingsButtonTone tone, SmSettingsActionBlock click
);
/* Right-aligned button(s) on the row rail; returns the total width used (incl. gaps). */
CGFloat sm_b_row_buttons(
    SmSettingsPaneView *v, NSRect row, NSString *key, NSArray<NSString *> *labels,
    NSArray<NSString *> *symbols, SmSettingsButtonTone tone, SmSettingsIndexBlock click
);
void sm_b_banner(
    SmSettingsPaneView *v, SmSettingsInk tone, NSString *symbol, NSString *title, NSString *subtitle,
    NSString *button, SmSettingsActionBlock action, SmSettingsActionBlock dismiss
);
void sm_b_note(SmSettingsPaneView *v, NSString *text, SmSettingsInk ink);
/* Caption drawn right-aligned on a section-label line, starting past its title. */
void sm_b_section_caption(SmSettingsPaneView *v, CGFloat card_top, NSString *title, NSString *caption);
/* Slider row; commits on release (and on arrow keys while focused). */
void sm_b_slider_row(
    SmSettingsPaneView *v, NSRect row, NSString *key, NSString *symbol, NSString *title, NSString *detail,
    SmSettingsSliderRange range, SmSettingsCommitBlock commit
);
NSMenuItem *sm_settings_menu_item(NSString *title, SmSettingsActionBlock action, SmSettingsPaneView *v);
NSMenuItem *sm_settings_menu_header(NSString *title);

/* Pane builders. */
void sm_settings_build_pane(SmSettingsPaneView *v);
void sm_settings_build_rules(SmSettingsPaneView *v);
void sm_settings_build_shortcuts(SmSettingsPaneView *v);

/* Pane metadata. */
NSString *sm_settings_pane_title(NSInteger pane);
NSString *sm_settings_pane_symbol(NSInteger pane);

/* Rules helpers shared with the root view's Title contains modal. */
NSString *sm_settings_rule_app_name(SmSettingsRule *rule);
/* "Auto", "Tile", "Float", "Pinned", "Ignored", or nil for a plain route. */
NSString *sm_settings_rule_behavior(uint8_t action);
/* The rule covering exactly these windows whose behavior can take a workspace, or nil. */
SmSettingsRule *sm_settings_rules_assignable(SmSettingsModel *model, NSString *bundle_id, NSString *value);
/* Sends `rule` to `workspace`, keeping its behavior. */
BOOL sm_settings_rules_assign_workspace(SmSettingsModel *model, SmSettingsRule *rule, uint8_t workspace);
/* True when submitting `value` would collide with another rule for `bundle_id`
 * (case-insensitive): the same title filter, or a second app-wide rule when `value` is
 * empty. `rule` is the rule being edited (nil when adding). */
BOOL sm_settings_rules_duplicate(SmSettingsModel *model, SmSettingsRule *rule, NSString *bundle_id, NSString *value);
/* Edits `rule`'s title filter with UPDATE_RULE (an empty value makes it app-wide). Skips
 * the no-op when unchanged; returns NO only when the action could not be queued. */
BOOL sm_settings_rules_commit_filter(SmSettingsModel *model, SmSettingsRule *rule, NSString *value);
/* Adds a rule (filtered, or app-wide when `value` is empty) for an already-ruled app, with ADD_RULE. */
BOOL sm_settings_rules_add_filtered(NSString *bundle_id, NSString *value, uint8_t action, uint8_t workspace);
/* Draws the floating icon under the pointer while a rule is being dragged. */
void sm_settings_rules_draw_drag(SmSettingsPaneView *v, CGContextRef ctx);

/* ------------------------------------------------------------------------- */
/* Search catalog & modal (`settings/search.m`, `settings/modal.m`)          */
/* ------------------------------------------------------------------------- */

@interface SmSearchItem : NSObject
@property(nonatomic, assign) NSInteger pane;
@property(nonatomic, copy) NSString *slug;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *context;
@property(nonatomic, copy) NSString *haystack;
@end

SM_SETTINGS_HIDDEN NSArray<SmSearchItem *> *sm_settings_search_filter(SmSettingsModel *m, NSString *query);

typedef NS_ENUM(NSInteger, SmSettingsModalKind) {
    SmSettingsModalNone = 0,
    SmSettingsModalSearch = 1,
    SmSettingsModalFilter = 2,
};

@interface SmSettingsModalView : NSView <NSTextFieldDelegate>
@property(nonatomic, weak) SmSettingsRootView *root;
@property(nonatomic, assign) SmSettingsModalKind kind;
@property(nonatomic, assign) BOOL previewMode;
@property(nonatomic, copy) NSString *query;
@property(nonatomic, strong) NSArray<SmSearchItem *> *results;
@property(nonatomic, assign) NSInteger selected;
@property(nonatomic, assign) NSInteger hoverRow;
@property(nonatomic, copy) NSString *hoverKey;
@property(nonatomic, strong) NSTextField *field;
/* Edit mode: the rule whose filter changes. Add mode: nil, with the app and target below. */
@property(nonatomic, strong) SmSettingsRule *rule;
@property(nonatomic, copy) NSString *bundleId;
@property(nonatomic, assign) uint8_t addAction;
@property(nonatomic, assign) uint8_t addWorkspace;
@property(nonatomic, assign) BOOL duplicate;
/* Add mode: the rule that already covers these windows and can take the workspace, or nil. */
@property(nonatomic, strong) SmSettingsRule *assignment;
@property(nonatomic, strong) NSTrackingArea *trackingArea;
- (void)installFieldIfNeeded;
/* Restyles the field and its live field editor (text, caret, placeholder) from `root.pal`. */
- (void)applyFieldStyle;
- (void)relayout;
- (void)refilter;
@end

/* ------------------------------------------------------------------------- */
/* Root view & window (`settings/root_view.m`, `settings.m`)                 */
/* ------------------------------------------------------------------------- */

@interface SmSettingsRootView : NSView
@property(nonatomic, strong) SmSettingsModel *model;
@property(nonatomic, assign) SmSettingsPalette pal;
@property(nonatomic, assign) BOOL previewMode;
@property(nonatomic, assign) NSInteger pane;
@property(nonatomic, strong) SmSettingsPaneView *paneView;
@property(nonatomic, assign) SmSettingsModalKind modalKind;

- (instancetype)initWithFrame:(NSRect)frame previewMode:(BOOL)preview;
- (void)applyModel:(SmSettingsModel *)model opening:(BOOL)opening;
- (void)selectPane:(NSInteger)pane notify:(BOOL)notify;
- (void)relayoutChildren;
- (void)openSearch;
/* Edits an existing rule's title filter (UPDATE_RULE). */
- (void)openFilterForRule:(SmSettingsRule *)rule;
/* Adds a filtered rule for an already-ruled app (ADD_RULE with `action` / `workspace`). */
- (void)openFilterToAddBundle:(NSString *)bundleId action:(uint8_t)action workspace:(uint8_t)workspace;
- (void)closeModal;
- (void)revealAnchor:(NSString *)slug;
- (void)refreshPalette;
/* Fades the header hairline and scroll edges to match the scroll position. */
- (void)updateEdgeFades;
/* Rebuilds Rules after a deferred app launch/quit once interaction and modals end. */
- (void)flushPendingRulesRefresh;
- (void)cancelInteraction;
- (void)clearHover;
- (void)resetForClose;
@end
