/* Non-activating, click-through focus cues for `[labs] focus_border` and
 * `[labs] dim_inactive_displays`. Mirrors oracle `agent/src/focus_overlay.rs`.
 *
 * Two independent, zero-title visual cues:
 *   - Focus Border: one lightweight non-floating borderless `SmFocusBorderPanel`
 *     outset 2 pt around the focused window frame (never full-screen), ordered
 *     directly behind the target window (`orderWindow:NSWindowBelow relativeTo:`)
 *     at the target's `kCGWindowLayer` (`0..<NSMainMenuWindowLevel`), layer-only
 *     (`NSViewLayerContentsRedrawNever`, no `drawRect:`), continuous 14 pt outer
 *     squircle (concentric with 12 pt window corners), 2 pt `border_focus` ring
 *     at alpha 0.92, snapping immediately on focus change/move/resize with brief
 *     reveal/leave alpha fades (snapped on Reduce Motion), released when hidden.
 *   - Focus Dim: one borderless `NSPanel` per dimmed inactive display (pool cap 8)
 *     at `SM_LAYER_CLICK_THROUGH` (4), pure solid-color `CALayer`
 *     (`rgba(0, 0, 0, 0.24)`, zero `drawRect:` bitmap), fading `alphaValue` over
 *     110 ms (snaps on Reduce Motion), released when undimmed or when its display
 *     disconnects.
 */
#include "internal.h"
#include "overlay_draw.h"
#include "overlay_panel.h"
#include "spaceman_mac_test.h"

#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdatomic.h>

static _Atomic uint32_t g_focus_border_window_id = 0u;

uint32_t sm_focus_border_window_id(void) {
    return atomic_load_explicit(&g_focus_border_window_id, memory_order_acquire);
}

static void sm_focus_publish_border_window_id(NSPanel *panel) {
    NSInteger number = panel != nil ? panel.windowNumber : 0;
    uint32_t wid = (number > 0 && number <= (NSInteger)UINT32_MAX) ? (uint32_t)number : 0u;
    atomic_store_explicit(&g_focus_border_window_id, wid, memory_order_release);
}

static const uint32_t kSmFocusMaxDimmed = SM_OVERLAY_POOL;

static const CGFloat kSmFocusRadius = 12.0;
static const CGFloat kSmFocusBorderWidth = 2.0;
/* Concentric outer radius: kSmFocusRadius + kSmFocusBorderWidth (14.0 pt). */
static const CGFloat kSmFocusOuterRadius = 14.0;
static const CGFloat kSmFocusBorderAlpha = 0.92;
static const CGFloat kSmFocusDimAlpha = 0.24;

/* Matches oracle `rune_theme_opencode::kit(dark).c.border_focus` (`v2-border-border-focus`). */
static const uint32_t kSmFocusRingDarkHex = 0xa2bcffu;
static const uint32_t kSmFocusRingLightHex = 0x7698fdu;

static const double kSmFocusRevealFadeSec = SM_OVERLAY_REVEAL_FADE;
static const double kSmFocusBorderLeaveFadeSec = 0.090;
static const double kSmFocusDimFadeSec = 0.110;

/* Focus can arrive before the app has raised its window. Ordered at that moment, the ring
 * would stay behind whatever still covered the window, so order it again as the raise lands. */
static const double kSmFocusBorderSettleSec[] = { 0.05, 0.15, 0.4 };

static NSColor *sm_focus_ring_color(BOOL dark) {
    uint32_t hex = dark ? kSmFocusRingDarkHex : kSmFocusRingLightHex;
    return sm_draw_nscolor(sm_draw_rgb(hex, kSmFocusBorderAlpha));
}

static CALayer *sm_focus_make_ring_layer(BOOL dark, CGFloat scale) {
    CALayer *layer = [CALayer layer];
    layer.cornerRadius = kSmFocusOuterRadius;
    layer.cornerCurve = kCACornerCurveContinuous;
    layer.backgroundColor = NSColor.clearColor.CGColor;
    layer.borderWidth = kSmFocusBorderWidth;
    layer.borderColor = sm_focus_ring_color(dark).CGColor;
    layer.contentsScale = MAX(1.0, scale);
    layer.actions = sm_overlay_no_actions();
    return layer;
}

static CALayer *sm_focus_make_dim_layer(CGFloat scale) {
    CALayer *layer = [CALayer layer];
    layer.backgroundColor = [NSColor colorWithSRGBRed:0.0
                                                green:0.0
                                                 blue:0.0
                                                alpha:kSmFocusDimAlpha].CGColor;
    layer.contentsScale = MAX(1.0, scale);
    layer.actions = sm_overlay_no_actions();
    return layer;
}

/* ------------------------------------------------------------------------- */
/* SMW1 wire model and strict decoder (`SM_WIRE_FOCUS_CUES`)                 */
/* ------------------------------------------------------------------------- */

@interface SmFocusCuesPayload : NSObject
@property(nonatomic, assign) BOOL reduced;
@property(nonatomic, assign) BOOL hasBorder;
@property(nonatomic, copy) NSData *borderDisplayId;
@property(nonatomic, assign) uint32_t borderWindowId;
@property(nonatomic, assign) SmRect borderScreen;
@property(nonatomic, assign) SmRect borderFrame;
@property(nonatomic, strong) NSArray<NSData *> *dimmedDisplays;
@end

@implementation SmFocusCuesPayload
@end

static NSData *sm_focus_read_utf8_data(SmReader *r, bool *ok) {
    const uint8_t *ptr = NULL;
    uint32_t n = 0u;
    if (!*ok || !sm_read_str(r, &ptr, &n)) {
        *ok = false;
        return nil;
    }
    if (n == 0u) {
        return [NSData data];
    }
    NSString *check = [[NSString alloc] initWithBytes:ptr length:n encoding:NSUTF8StringEncoding];
    if (check == nil) {
        *ok = false;
        return nil;
    }
    return [NSData dataWithBytes:ptr length:n];
}

static SmFocusCuesPayload *sm_focus_decode(const uint8_t *data, size_t len) {
    if (data == NULL && len > 0) {
        return nil;
    }
    SmReader r;
    sm_reader_init(&r, data, len);
    if (!sm_read_header(&r, (uint16_t)SM_WIRE_FOCUS_CUES)) {
        return nil;
    }
    bool ok = true;
    uint8_t reduced = sm_read_u8_ok(&r, &ok);
    uint8_t hasBorder = sm_read_u8_ok(&r, &ok);
    if (!ok || reduced > 1u || hasBorder > 1u) {
        return nil;
    }

    NSData *borderDisplayId = nil;
    uint32_t borderWindowId = 0u;
    SmRect borderScreen = { 0, 0, 0, 0 };
    SmRect borderFrame = { 0, 0, 0, 0 };
    if (hasBorder == 1u) {
        borderDisplayId = sm_focus_read_utf8_data(&r, &ok);
        borderWindowId = sm_read_u32_ok(&r, &ok);
        borderScreen = sm_read_rect_ok(&r, &ok);
        borderFrame = sm_read_rect_ok(&r, &ok);
        if (!ok) {
            return nil;
        }
    }

    uint8_t dimmedCount = sm_read_u8_ok(&r, &ok);
    if (!ok || (uint32_t)dimmedCount > kSmFocusMaxDimmed) {
        return nil;
    }
    NSMutableArray<NSData *> *dimmed = [[NSMutableArray alloc] initWithCapacity:dimmedCount];
    for (uint32_t i = 0; i < (uint32_t)dimmedCount; i++) {
        NSData *disp = sm_focus_read_utf8_data(&r, &ok);
        if (!ok || disp == nil) {
            return nil;
        }
        [dimmed addObject:disp];
    }

    if (!ok || sm_reader_remaining(&r) != 0) {
        return nil;
    }

    SmFocusCuesPayload *payload = [[SmFocusCuesPayload alloc] init];
    payload.reduced = (reduced != 0u);
    payload.hasBorder = (hasBorder != 0u);
    payload.borderDisplayId = borderDisplayId;
    payload.borderWindowId = borderWindowId;
    payload.borderScreen = borderScreen;
    payload.borderFrame = borderFrame;
    payload.dimmedDisplays = dimmed;
    return payload;
}

static BOOL sm_focus_payload_wants_border(SmFocusCuesPayload *payload) {
    return payload != nil
        && payload.hasBorder
        && payload.borderWindowId != 0u
        && payload.borderDisplayId.length > 0
        && payload.borderScreen.width > 0 && payload.borderScreen.height > 0
        && payload.borderFrame.width > 0 && payload.borderFrame.height > 0;
}

static NSRect sm_focus_border_panel_rect(SmRect borderFrame, double primaryHeight) {
    NSRect windowRect = NSRectFromCGRect(sm_appkit_from_rect(borderFrame, primaryHeight));
    return NSInsetRect(windowRect, -kSmFocusBorderWidth, -kSmFocusBorderWidth);
}

static bool sm_focus_layer_allowed(int64_t layer) {
    return layer >= 0 && layer < (int64_t)NSMainMenuWindowLevel;
}

static bool sm_focus_target_window_layer(uint32_t window_id, NSWindowLevel *out_level) {
    if (window_id == 0u || out_level == NULL) {
        return false;
    }
    /* CGWindowListCreateDescriptionFromArray takes raw CGWindowID values, not CFNumberRef. */
    const void *values[1] = { (const void *)(uintptr_t)window_id };
    CFArrayRef ids = CFArrayCreate(kCFAllocatorDefault, values, 1, NULL);
    if (ids == NULL) {
        return false;
    }
    CFArrayRef descs = CGWindowListCreateDescriptionFromArray(ids);
    CFRelease(ids);
    if (descs == NULL) {
        return false;
    }
    if (CFArrayGetCount(descs) == 0) {
        CFRelease(descs);
        return false;
    }
    const void *item = CFArrayGetValueAtIndex(descs, 0);
    bool found = false;
    int64_t layer = 0;
    if (item != NULL && CFGetTypeID(item) == CFDictionaryGetTypeID()) {
        CFDictionaryRef dict = (CFDictionaryRef)item;
        int64_t number = 0;
        bool numberOk = sm_dict_i64(dict, kCGWindowNumber, &number)
            && number == (int64_t)window_id;
        const void *onscreenRaw = CFDictionaryGetValue(dict, kCGWindowIsOnscreen);
        bool onscreen = onscreenRaw != NULL
            && CFGetTypeID((CFTypeRef)onscreenRaw) == CFBooleanGetTypeID()
            && CFBooleanGetValue((CFBooleanRef)onscreenRaw) != 0;
        /* Privacy invariant: never read kCGWindowName. */
        if (numberOk && onscreen
            && sm_dict_i64(dict, kCGWindowLayer, &layer)
            && sm_focus_layer_allowed(layer)) {
            found = true;
        }
    }
    CFRelease(descs);
    if (!found) {
        return false;
    }
    *out_level = (NSWindowLevel)layer;
    return true;
}

static BOOL sm_focus_payload_has_desired_cues(SmFocusCuesPayload *payload) {
    if (payload == nil) {
        return NO;
    }
    if (sm_focus_payload_wants_border(payload)) {
        return YES;
    }
    for (NSData *idBytes in payload.dimmedDisplays) {
        if (idBytes.length > 0) {
            return YES;
        }
    }
    return NO;
}

static NSScreen *sm_focus_screen_for_uuid(NSData *uuid, CGDirectDisplayID *out_id) {
    if (uuid == nil || uuid.length == 0 || out_id == NULL) {
        return nil;
    }
    NSScreen *screen = sm_screen_for_uuid((const uint8_t *)uuid.bytes, uuid.length);
    if (screen == nil) {
        return nil;
    }
    id raw = screen.deviceDescription[@"NSScreenNumber"];
    if (![raw isKindOfClass:[NSNumber class]]) {
        return nil;
    }
    *out_id = (CGDirectDisplayID)[(NSNumber *)raw unsignedIntValue];
    return screen;
}

/* ------------------------------------------------------------------------- */
/* Unconstrained non-floating Focus Border panel and layer-only view         */
/* ------------------------------------------------------------------------- */

@interface SmFocusBorderPanel : NSPanel
@end

@implementation SmFocusBorderPanel

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen {
    (void)screen;
    return frameRect;
}

- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)canBecomeMainWindow {
    return NO;
}

@end

static NSPanel *sm_focus_border_panel_create(NSRect frame, NSWindowLevel level, BOOL defer) {
    NSWindowStyleMask mask = NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel;
    SmFocusBorderPanel *panel = [[SmFocusBorderPanel alloc] initWithContentRect:frame
                                                                      styleMask:mask
                                                                        backing:NSBackingStoreBuffered
                                                                          defer:defer];
    panel.title = @"Spaceman Focus Border";
    /* Set floatingPanel = NO before assigning level so AppKit does not override it. */
    panel.floatingPanel = NO;
    panel.becomesKeyOnlyIfNeeded = YES;
    panel.hidesOnDeactivate = NO;
    panel.releasedWhenClosed = NO;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.acceptsMouseMovedEvents = NO;
    panel.ignoresMouseEvents = YES;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.level = level;
    panel.collectionBehavior = (NSWindowCollectionBehavior)SM_OVERLAY_COLLECTION_BEHAVIOR;
    return panel;
}

@interface SmFocusBorderView : NSView
- (instancetype)initWithFrame:(NSRect)frameRect dark:(BOOL)dark scale:(CGFloat)scale;
- (void)setDark:(BOOL)dark;
- (void)setContentsScale:(CGFloat)scale;
- (void)syncRingSize:(CGSize)size;
@end

@implementation SmFocusBorderView {
    CALayer *_ringLayer;
    BOOL _dark;
}

- (instancetype)initWithFrame:(NSRect)frameRect dark:(BOOL)dark scale:(CGFloat)scale {
    self = [super initWithFrame:frameRect];
    if (self == nil) {
        return nil;
    }
    _dark = dark;
    CALayer *root = [CALayer layer];
    root.backgroundColor = NSColor.clearColor.CGColor;
    root.contentsScale = MAX(1.0, scale);
    root.actions = sm_overlay_no_actions();
    self.layer = root;
    self.wantsLayer = YES;
    self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
    self.accessibilityElement = NO;

    _ringLayer = sm_focus_make_ring_layer(dark, scale);
    _ringLayer.frame = CGRectMake(0.0, 0.0, frameRect.size.width, frameRect.size.height);
    [root addSublayer:_ringLayer];
    return self;
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    BOOL nextDark = sm_appearance_is_dark(self.effectiveAppearance);
    if (nextDark != _dark) {
        [self setDark:nextDark];
    }
}

- (void)setDark:(BOOL)dark {
    if (_dark == dark) {
        return;
    }
    _dark = dark;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _ringLayer.borderColor = sm_focus_ring_color(dark).CGColor;
    [CATransaction commit];
}

- (void)setContentsScale:(CGFloat)scale {
    CGFloat clamped = MAX(1.0, scale);
    self.layer.contentsScale = clamped;
    _ringLayer.contentsScale = clamped;
}

- (void)syncRingSize:(CGSize)size {
    CGFloat w = MAX(0.0, size.width);
    CGFloat h = MAX(0.0, size.height);
    _ringLayer.frame = CGRectMake(0.0, 0.0, w, h);
    _ringLayer.cornerRadius = MIN(kSmFocusOuterRadius, MIN(w, h) * 0.5);
}

@end

/* ------------------------------------------------------------------------- */
/* Dim panel slot and main-thread controller                                 */
/* ------------------------------------------------------------------------- */

@interface SmFocusDimSlot : NSObject {
@public
    uint32_t index;
    NSPanel *panel;
    BOOL visible;
    BOOL hiding;
    BOOL hasDisplay;
    CGDirectDisplayID displayId;
    CGFloat scale;
    double alpha;
    double alphaTarget;
    double alphaRate;
}
- (BOOL)fitToScreen:(NSScreen *)screen;
- (void)releasePanel;
@end

@implementation SmFocusDimSlot

- (BOOL)fitToScreen:(NSScreen *)screen {
    if (panel == nil || screen == nil) {
        return NO;
    }
    NSRect frame = screen.frame;
    CGFloat nextScale = MAX(1.0, screen.backingScaleFactor);
    BOOL frameChanged = !NSEqualRects(panel.frame, frame);
    CALayer *layer = panel.contentView.layer;
    BOOL scaleChanged = fabs(scale - nextScale) >= 0.01
        || (layer != nil && fabs(layer.contentsScale - nextScale) >= 0.01);
    if (!frameChanged && !scaleChanged) {
        return NO;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (frameChanged) {
        [panel setFrame:frame display:NO];
        panel.contentView.frame = NSMakeRect(0.0, 0.0, frame.size.width, frame.size.height);
    }
    if (layer != nil) {
        layer.contentsScale = nextScale;
    }
    [CATransaction commit];
    scale = nextScale;
    return YES;
}

- (void)releasePanel {
    sm_overlay_panel_release(&panel);
    visible = NO;
    hiding = NO;
    hasDisplay = NO;
    displayId = 0;
    scale = 0.0;
    alpha = 0.0;
    alphaTarget = 0.0;
    alphaRate = 0.0;
}

@end

static bool sm_focus_step_alpha(double *alpha, double target, double rate, double dt) {
    if (fabs(*alpha - target) <= 0.001) {
        *alpha = target;
        return false;
    }
    double delta = rate * dt;
    if (*alpha < target) {
        *alpha = MIN(target, *alpha + delta);
    } else {
        *alpha = MAX(target, *alpha - delta);
    }
    if (fabs(*alpha - target) <= 0.001) {
        *alpha = target;
        return false;
    }
    return true;
}

@interface SmFocusOverlayController : NSObject
- (void)applyPayload:(SmFocusCuesPayload *)payload;
- (void)applyPayload:(SmFocusCuesPayload *)payload snapOnAppear:(BOOL)snapOnAppear;
- (void)handleScreenParametersChanged;
@end

@implementation SmFocusOverlayController {
    SmFocusCuesPayload *_desired;

    NSPanel *_borderPanel;
    SmFocusBorderView *_borderView;
    BOOL _borderVisible;
    BOOL _borderHiding;
    BOOL _borderHasDisplay;
    BOOL _borderReduceMotion;
    CGDirectDisplayID _borderDisplayId;
    uint32_t _borderWindowId;
    NSWindowLevel _borderLevel;
    SmRect _borderScreen;
    SmRect _borderFrame;
    uint64_t _borderGeneration;
    NSRect _borderPanelRect;
    double _borderPrimaryHeight;
    CGFloat _borderScale;
    double _borderAlpha;
    double _borderAlphaTarget;
    double _borderAlphaRate;

    SmFocusDimSlot *_dims[SM_OVERLAY_POOL];

    SmDisplayLinkDriver *_driver;
    id _screenParamsObserver;
}

- (instancetype)init {
    self = [super init];
    if (self != nil) {
        _borderScale = 1.0;
        for (uint32_t i = 0; i < SM_OVERLAY_POOL; i++) {
            SmFocusDimSlot *slot = [[SmFocusDimSlot alloc] init];
            slot->index = i;
            _dims[i] = slot;
        }
    }
    return self;
}

- (void)dealloc {
    sm_overlay_screen_watch_update(&_screenParamsObserver, NO, nil);
    [_driver invalidate];
}

- (BOOL)hasAnyActivePanel {
    if (_borderPanel != nil) {
        return YES;
    }
    for (uint32_t i = 0; i < SM_OVERLAY_POOL; i++) {
        if (_dims[i]->panel != nil) {
            return YES;
        }
    }
    return NO;
}

- (void)releaseBorderNow {
    _borderView = nil;
    /* Order out and close before clearing the published ID so worker scans never see a live
     * border panel after its exclusion is cleared. */
    sm_overlay_panel_release(&_borderPanel);
    sm_focus_publish_border_window_id(nil);
    _borderVisible = NO;
    _borderHiding = NO;
    _borderHasDisplay = NO;
    _borderDisplayId = 0;
    _borderWindowId = 0u;
    _borderLevel = NSNormalWindowLevel;
    _borderPanelRect = NSZeroRect;
    _borderPrimaryHeight = 0.0;
    _borderAlpha = 0.0;
    _borderAlphaTarget = 0.0;
    _borderAlphaRate = 0.0;
}

- (void)ensureDriver {
    if (_driver != nil) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    _driver = [[SmDisplayLinkDriver alloc] initWithTick:^BOOL(CFTimeInterval dt) {
        SmFocusOverlayController *strongSelf = weakSelf;
        return strongSelf != nil ? [strongSelf step:dt] : NO;
    }];
}

- (void)syncDisconnectWatch {
    BOOL hasPanels = [self hasAnyActivePanel];
    if (!hasPanels) {
        [_driver pause];
        [_driver attachToScreen:nil];
    }
    BOOL watchActive = hasPanels || (_desired != nil);
    if (!watchActive) {
        sm_overlay_screen_watch_update(&_screenParamsObserver, NO, nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    sm_overlay_screen_watch_update(&_screenParamsObserver, YES, ^{
        [weakSelf handleScreenParametersChanged];
    });
}

- (BOOL)updateConnectedPanels {
    BOOL changed = NO;
    if (_borderPanel != nil && _borderHasDisplay) {
        NSScreen *screen = sm_screen_for_display_id(_borderDisplayId);
        if (screen == nil) {
            [self releaseBorderNow];
            changed = YES;
        } else if (fabs(_borderScale - MAX(1.0, screen.backingScaleFactor)) >= 0.01
                   || fabs(_borderPrimaryHeight - sm_primary_screen_height()) >= 0.01) {
            changed = YES;
        }
    }
    for (uint32_t i = 0; i < SM_OVERLAY_POOL; i++) {
        SmFocusDimSlot *slot = _dims[i];
        if (slot->panel == nil || !slot->hasDisplay) {
            continue;
        }
        NSScreen *screen = sm_screen_for_display_id(slot->displayId);
        if (screen == nil) {
            [slot releasePanel];
            changed = YES;
        } else if ([slot fitToScreen:screen]) {
            changed = YES;
        }
    }
    return changed;
}

- (void)handleScreenParametersChanged {
    if (!sm_is_main_thread()) {
        return;
    }
    [self updateConnectedPanels];
    if (_desired != nil) {
        [self applyPayload:_desired snapOnAppear:YES];
    } else {
        [self syncDisconnectWatch];
    }
}

- (void)commitBorderVisuals {
    if (_borderPanel == nil || _borderView == nil) {
        return;
    }
    CGFloat w = MAX(1.0, _borderPanelRect.size.width);
    CGFloat h = MAX(1.0, _borderPanelRect.size.height);
    NSRect frame = NSMakeRect(_borderPanelRect.origin.x, _borderPanelRect.origin.y, w, h);

    if (_borderPanel.level != _borderLevel) {
        _borderPanel.level = _borderLevel;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!NSEqualRects(_borderPanel.frame, frame)) {
        [_borderPanel setFrame:frame display:NO];
        _borderView.frame = NSMakeRect(0.0, 0.0, w, h);
    }
    [_borderView syncRingSize:CGSizeMake(w, h)];
    [CATransaction commit];

    _borderPanel.alphaValue = (CGFloat)MIN(MAX(_borderAlpha, 0.0), 1.0);
}

- (BOOL)step:(CFTimeInterval)dt {
    BOOL anyMoving = NO;

    if (_borderPanel != nil) {
        bool moving = sm_focus_step_alpha(&_borderAlpha, _borderAlphaTarget, _borderAlphaRate, dt);
        _borderPanel.alphaValue = (CGFloat)MIN(MAX(_borderAlpha, 0.0), 1.0);

        if (_borderHiding && _borderAlpha <= 0.001) {
            [self releaseBorderNow];
        } else if (moving) {
            anyMoving = YES;
        }
    }

    for (uint32_t i = 0; i < SM_OVERLAY_POOL; i++) {
        SmFocusDimSlot *slot = _dims[i];
        if (slot->panel == nil) {
            continue;
        }
        bool moving = sm_focus_step_alpha(&slot->alpha, slot->alphaTarget, slot->alphaRate, dt);
        slot->panel.alphaValue = (CGFloat)MIN(MAX(slot->alpha, 0.0), 1.0);
        if (slot->hiding && slot->alpha <= 0.001) {
            [slot releasePanel];
        } else if (moving) {
            anyMoving = YES;
        }
    }

    if (![self hasAnyActivePanel]) {
        [self syncDisconnectWatch];
        return NO;
    }
    return anyMoving;
}

- (void)orderBorderBehindTarget {
    /* Publish before and after ordering so concurrent worker scans exclude the panel immediately. */
    sm_focus_publish_border_window_id(_borderPanel);
    [_borderPanel orderWindow:NSWindowBelow relativeTo:(NSInteger)_borderWindowId];
    sm_focus_publish_border_window_id(_borderPanel);
}

/* Applies the border again as the raise lands. A newer payload cancels what is pending. */
- (void)settleBorder {
    uint64_t generation = ++_borderGeneration;
    if (!sm_focus_payload_wants_border(_desired)) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    for (size_t i = 0; i < sizeof(kSmFocusBorderSettleSec) / sizeof(kSmFocusBorderSettleSec[0]); i++) {
        dispatch_time_t when = dispatch_time(
            DISPATCH_TIME_NOW, (int64_t)(kSmFocusBorderSettleSec[i] * NSEC_PER_SEC));
        dispatch_after(when, dispatch_get_main_queue(), ^{
            SmFocusOverlayController *strongSelf = weakSelf;
            if (strongSelf != nil && strongSelf->_borderGeneration == generation) {
                [strongSelf applyPayload:strongSelf->_desired dims:NO snapOnAppear:NO];
            }
        });
    }
}

- (BOOL)applyBorderFromPayload:(SmFocusCuesPayload *)payload
                  reduceMotion:(BOOL)reduceMotion
                  snapOnAppear:(BOOL)snapOnAppear
                          dark:(BOOL)dark
                 primaryHeight:(double)primaryHeight
                  driverScreen:(NSScreen * __autoreleasing *)outDriverScreen {
    BOOL wantBorder = sm_focus_payload_wants_border(payload);

    CGDirectDisplayID targetId = 0;
    NSScreen *screen = nil;
    NSWindowLevel targetLevel = NSNormalWindowLevel;
    if (wantBorder) {
        screen = sm_focus_screen_for_uuid(payload.borderDisplayId, &targetId);
        if (screen == nil
            || !sm_focus_target_window_layer(payload.borderWindowId, &targetLevel)) {
            wantBorder = NO;
        }
    }

    if (!wantBorder) {
        if (!_borderVisible && !_borderHiding) {
            return NO;
        }
        _borderVisible = NO;
        _borderReduceMotion = reduceMotion;
        BOOL disconnected = (_borderHasDisplay && sm_screen_for_display_id(_borderDisplayId) == nil);
        if (_borderPanel == nil || disconnected || reduceMotion) {
            [self releaseBorderNow];
            return NO;
        }
        _borderHiding = YES;
        _borderAlphaTarget = 0.0;
        _borderAlphaRate = 1.0 / kSmFocusBorderLeaveFadeSec;
        if (*outDriverScreen == nil && _borderHasDisplay) {
            *outDriverScreen = sm_screen_for_display_id(_borderDisplayId);
        }
        return YES;
    }

    if (*outDriverScreen == nil) {
        *outDriverScreen = screen;
    }

    BOOL retarget = !_borderHasDisplay || _borderDisplayId != targetId;
    BOOL wasVisible = _borderVisible && !_borderHiding;
    BOOL wasHiding = _borderHiding;
    BOOL primaryHeightChanged = _borderHasDisplay && fabs(_borderPrimaryHeight - primaryHeight) >= 0.01;
    CGFloat scale = MAX(1.0, screen.backingScaleFactor);

    if (wasVisible && !retarget && !primaryHeightChanged
        && _borderWindowId == payload.borderWindowId
        && _borderLevel == targetLevel
        && sm_rect_equal(_borderScreen, payload.borderScreen)
        && sm_rect_equal(_borderFrame, payload.borderFrame)
        && _borderReduceMotion == reduceMotion
        && fabs(_borderScale - scale) < 0.01) {
        [_borderView setDark:dark];
        [self orderBorderBehindTarget];
        return NO;
    }

    NSRect targetFrame = sm_focus_border_panel_rect(payload.borderFrame, primaryHeight);
    BOOL snapAlpha = reduceMotion || (snapOnAppear && (!wasVisible || retarget));
    _borderVisible = YES;
    _borderHiding = NO;
    _borderHasDisplay = YES;
    _borderDisplayId = targetId;
    _borderWindowId = payload.borderWindowId;
    _borderLevel = targetLevel;
    _borderScreen = payload.borderScreen;
    _borderFrame = payload.borderFrame;
    _borderPanelRect = targetFrame;
    _borderPrimaryHeight = primaryHeight;
    _borderReduceMotion = reduceMotion;
    _borderScale = scale;

    if (_borderPanel == nil) {
        _borderPanel = sm_focus_border_panel_create(targetFrame, targetLevel, NO);
        _borderPanel.alphaValue = snapAlpha ? 1.0 : 0.0;

        _borderView = [[SmFocusBorderView alloc]
            initWithFrame:NSMakeRect(0.0, 0.0, targetFrame.size.width, targetFrame.size.height)
                     dark:dark
                    scale:scale];
        _borderPanel.contentView = _borderView;
    } else {
        [_borderView setDark:dark];
        [_borderView setContentsScale:scale];
    }

    if (snapAlpha) {
        _borderAlpha = 1.0;
        _borderAlphaTarget = 1.0;
        _borderAlphaRate = 0.0;
    } else if (!wasVisible && !wasHiding) {
        _borderAlpha = 0.0;
        _borderAlphaTarget = 1.0;
        _borderAlphaRate = 1.0 / kSmFocusRevealFadeSec;
    } else {
        _borderAlphaTarget = 1.0;
        _borderAlphaRate = 1.0 / kSmFocusRevealFadeSec;
    }

    [self commitBorderVisuals];
    [self orderBorderBehindTarget];
    return fabs(_borderAlpha - _borderAlphaTarget) > 0.001 ? YES : NO;
}

- (BOOL)applyDimsFromPayload:(SmFocusCuesPayload *)payload
                reduceMotion:(BOOL)reduceMotion
                snapOnAppear:(BOOL)snapOnAppear
                driverScreen:(NSScreen * __autoreleasing *)outDriverScreen {
    CGDirectDisplayID wanted[SM_OVERLAY_POOL];
    NSScreen *wantedScreens[SM_OVERLAY_POOL];
    uint32_t wantedCount = 0u;

    for (NSData *idBytes in payload.dimmedDisplays) {
        if (wantedCount >= SM_OVERLAY_POOL || idBytes.length == 0) {
            continue;
        }
        CGDirectDisplayID nativeId = 0;
        NSScreen *screen = sm_focus_screen_for_uuid(idBytes, &nativeId);
        if (screen == nil) {
            continue;
        }
        BOOL dup = NO;
        for (uint32_t k = 0; k < wantedCount; k++) {
            if (wanted[k] == nativeId) {
                dup = YES;
                break;
            }
        }
        if (dup) {
            continue;
        }
        wanted[wantedCount] = nativeId;
        wantedScreens[wantedCount] = screen;
        wantedCount++;
    }


    /* Stable slot assignment: keep already-assigned displays on their existing slot. */
    int32_t slotToWanted[SM_OVERLAY_POOL];
    BOOL wantedUsed[SM_OVERLAY_POOL];
    for (uint32_t i = 0; i < SM_OVERLAY_POOL; i++) {
        slotToWanted[i] = -1;
        wantedUsed[i] = NO;
    }
    for (uint32_t w = 0; w < wantedCount; w++) {
        for (uint32_t s = 0; s < SM_OVERLAY_POOL; s++) {
            SmFocusDimSlot *slot = _dims[s];
            if (slotToWanted[s] < 0 && slot->hasDisplay && slot->displayId == wanted[w]) {
                slotToWanted[s] = (int32_t)w;
                wantedUsed[w] = YES;
                break;
            }
        }
    }
    for (uint32_t w = 0; w < wantedCount; w++) {
        if (wantedUsed[w]) {
            continue;
        }
        for (uint32_t s = 0; s < SM_OVERLAY_POOL; s++) {
            if (slotToWanted[s] < 0) {
                slotToWanted[s] = (int32_t)w;
                wantedUsed[w] = YES;
                break;
            }
        }
    }

    BOOL needsTick = NO;
    for (uint32_t s = 0; s < SM_OVERLAY_POOL; s++) {
        SmFocusDimSlot *slot = _dims[s];
        int32_t w = slotToWanted[s];
        if (w < 0) {
            if (!slot->visible && !slot->hiding) {
                continue;
            }
            slot->visible = NO;
            BOOL disconnected = (slot->hasDisplay && sm_screen_for_display_id(slot->displayId) == nil);
            if (slot->panel == nil || disconnected || reduceMotion) {
                [slot releasePanel];
                continue;
            }
            slot->hiding = YES;
            slot->alphaTarget = 0.0;
            slot->alphaRate = 1.0 / kSmFocusDimFadeSec;
            if (*outDriverScreen == nil && slot->hasDisplay) {
                *outDriverScreen = sm_screen_for_display_id(slot->displayId);
            }
            needsTick = YES;
            continue;
        }

        CGDirectDisplayID nativeId = wanted[w];
        NSScreen *screen = wantedScreens[w];
        NSRect frame = screen.frame;
        CGFloat scale = MAX(1.0, screen.backingScaleFactor);
        if (*outDriverScreen == nil) {
            *outDriverScreen = screen;
        }

        BOOL wasVisible = slot->visible && !slot->hiding;
        BOOL wasHiding = slot->hiding;
        BOOL retarget = !slot->hasDisplay || slot->displayId != nativeId;

        slot->visible = YES;
        slot->hiding = NO;
        slot->hasDisplay = YES;
        slot->displayId = nativeId;

        BOOL snapAlpha = reduceMotion || (snapOnAppear && (!wasVisible || retarget || slot->panel == nil));
        BOOL refit = NO;
        if (slot->panel == nil) {
            NSString *title = [NSString stringWithFormat:@"Spaceman Focus Dim %u", slot->index + 1u];
            slot->panel = sm_overlay_panel_create(
                title,
                frame,
                (NSWindowLevel)SM_LAYER_CLICK_THROUGH
            );
            slot->panel.ignoresMouseEvents = YES;
            slot->panel.acceptsMouseMovedEvents = NO;
            slot->panel.alphaValue = snapAlpha ? 1.0 : 0.0;

            NSView *veil = [[NSView alloc]
                initWithFrame:NSMakeRect(0.0, 0.0, frame.size.width, frame.size.height)];
            veil.layer = sm_focus_make_dim_layer(scale);
            veil.wantsLayer = YES;
            veil.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
            veil.accessibilityElement = NO;
            slot->panel.contentView = veil;
            slot->scale = scale;
            refit = YES;
        } else {
            refit = [slot fitToScreen:screen];
        }

        if (snapAlpha) {
            slot->alpha = 1.0;
            slot->alphaTarget = 1.0;
            slot->alphaRate = 0.0;
            slot->panel.alphaValue = 1.0;
        } else if ((!wasVisible && !wasHiding) || retarget) {
            if (!wasVisible && !wasHiding) {
                slot->alpha = 0.0;
            }
            slot->alphaTarget = 1.0;
            slot->alphaRate = 1.0 / kSmFocusDimFadeSec;
            slot->panel.alphaValue = (CGFloat)MIN(MAX(slot->alpha, 0.0), 1.0);
        } else {
            slot->alphaTarget = 1.0;
            slot->alphaRate = 1.0 / kSmFocusDimFadeSec;
        }

        if (!snapOnAppear || !wasVisible || retarget || refit) {
            [slot->panel orderFrontRegardless];
        }
        if (fabs(slot->alpha - slot->alphaTarget) > 0.001) {
            needsTick = YES;
        }
    }
    return needsTick;
}

- (void)applyPayload:(SmFocusCuesPayload *)payload {
    _desired = sm_focus_payload_has_desired_cues(payload) ? payload : nil;
    [self applyPayload:payload snapOnAppear:NO];
    [self settleBorder];
}

- (void)applyPayload:(SmFocusCuesPayload *)payload snapOnAppear:(BOOL)snapOnAppear {
    [self applyPayload:payload dims:YES snapOnAppear:snapOnAppear];
}

- (void)applyPayload:(SmFocusCuesPayload *)payload dims:(BOOL)dims snapOnAppear:(BOOL)snapOnAppear {
    BOOL reduceMotion = payload.reduced || sm_overlay_reduce_motion();
    BOOL dark = sm_appearance_is_dark(NSApp != nil ? NSApp.effectiveAppearance : nil);
    double primaryHeight = sm_primary_screen_height();

    NSScreen *driverScreen = nil;
    BOOL borderTick = [self applyBorderFromPayload:payload
                                      reduceMotion:reduceMotion
                                      snapOnAppear:snapOnAppear
                                              dark:dark
                                     primaryHeight:primaryHeight
                                      driverScreen:&driverScreen];
    BOOL dimTick = dims && [self applyDimsFromPayload:payload
                                         reduceMotion:reduceMotion
                                         snapOnAppear:snapOnAppear
                                         driverScreen:&driverScreen];

    [self syncDisconnectWatch];
    if ((borderTick || dimTick) && [self hasAnyActivePanel]) {
        [self ensureDriver];
        [_driver attachToScreen:driverScreen];
        [_driver start];
    }
}

@end

static SmFocusOverlayController *g_focus_overlay = nil;

int32_t spaceman_mac_focus_cues_apply(const uint8_t *data, uint64_t len) {
    if (!sm_is_main_thread()) {
        return SM_ERR_MAIN_THREAD;
    }
    if (data == NULL && len > 0) {
        return SM_ERR_INVALID;
    }
    @autoreleasepool {
        SmFocusCuesPayload *payload = sm_focus_decode(data, (size_t)len);
        if (payload == nil) {
            return SM_ERR_INVALID;
        }
        if (g_focus_overlay == nil) {
            if (!sm_focus_payload_has_desired_cues(payload)) {
                return SM_OK;
            }
            g_focus_overlay = [[SmFocusOverlayController alloc] init];
        }
        [g_focus_overlay applyPayload:payload];
    }
    return SM_OK;
}

/* ------------------------------------------------------------------------- */
/* Offscreen preview builders (`SM_PREVIEW_FOCUS_BORDER`, `..._FOCUS_DIM`)   */
/* ------------------------------------------------------------------------- */

static CALayer *sm_focus_preview_mock_window(CGRect rect, BOOL active, CGFloat radius) {
    CALayer *win = [CALayer layer];
    win.frame = rect;
    win.cornerRadius = MIN(radius, MIN(rect.size.width, rect.size.height) * 0.5);
    win.cornerCurve = kCACornerCurveContinuous;
    win.masksToBounds = YES;
    win.backgroundColor = [NSColor colorWithSRGBRed:(active ? 0.135 : 0.115)
                                              green:(active ? 0.145 : 0.125)
                                               blue:(active ? 0.175 : 0.152)
                                              alpha:0.94].CGColor;
    win.borderWidth = 1.0;
    win.borderColor = [NSColor colorWithSRGBRed:1.0
                                          green:1.0
                                           blue:1.0
                                          alpha:(active ? 0.12 : 0.08)].CGColor;

    CGFloat barH = MIN(32.0, rect.size.height * 0.2);
    CALayer *bar = [CALayer layer];
    bar.frame = CGRectMake(0.0, rect.size.height - barH, rect.size.width, barH);
    bar.backgroundColor = [NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.04].CGColor;
    [win addSublayer:bar];

    /* Three muted window-control dots (title-free). */
    CGFloat dotSize = MIN(10.0, MAX(6.0, barH * 0.32));
    CGFloat dotY = (barH - dotSize) * 0.5;
    for (int i = 0; i < 3; i++) {
        CALayer *dot = [CALayer layer];
        dot.frame = CGRectMake(12.0 + (CGFloat)i * (dotSize + 6.0), dotY, dotSize, dotSize);
        dot.cornerRadius = dotSize * 0.5;
        dot.backgroundColor = [NSColor colorWithSRGBRed:1.0
                                                  green:1.0
                                                   blue:1.0
                                                  alpha:(active ? 0.22 : 0.12)].CGColor;
        [bar addSublayer:dot];
    }

    /* Subtle abstract content bars so the 24% dim veil contrast reads clearly. */
    CGFloat pad = MIN(20.0, rect.size.width * 0.06);
    CGFloat lineW = MAX(0.0, rect.size.width - pad * 2.0);
    CGFloat top = rect.size.height - barH - pad;
    const CGFloat widths[4] = { 0.42, 0.78, 0.64, 0.52 };
    for (int i = 0; i < 4; i++) {
        CGFloat y = top - (CGFloat)(i + 1) * 18.0;
        if (y < pad || lineW <= 20.0) {
            break;
        }
        CALayer *line = [CALayer layer];
        line.frame = CGRectMake(pad, y, lineW * widths[i], 8.0);
        line.cornerRadius = 4.0;
        line.backgroundColor = [NSColor colorWithSRGBRed:1.0
                                                   green:1.0
                                                    blue:1.0
                                                   alpha:(i == 0 ? 0.16 : 0.08)].CGColor;
        [win addSublayer:line];
    }
    return win;
}

NSView *sm_preview_build_focus_border(const uint8_t *payload, size_t len, CGSize size) {
    if ((payload == NULL && len > 0) || !(size.width > 0.0) || !(size.height > 0.0)) {
        return nil;
    }
    SmFocusCuesPayload *decoded = sm_focus_decode(payload, len);
    if (decoded == nil) {
        return nil;
    }

    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0.0, 0.0, size.width, size.height)];
    host.layer = [CALayer layer];
    host.wantsLayer = YES;
    host.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
    host.layer.backgroundColor = NSColor.clearColor.CGColor;
    host.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

    if (decoded.hasBorder
        && decoded.borderScreen.width > 0 && decoded.borderScreen.height > 0
        && decoded.borderFrame.width > 0 && decoded.borderFrame.height > 0) {
        CGFloat sx = size.width / (CGFloat)decoded.borderScreen.width;
        CGFloat sy = size.height / (CGFloat)decoded.borderScreen.height;
        CGFloat localX = ((CGFloat)decoded.borderFrame.x - (CGFloat)decoded.borderScreen.x) * sx;
        CGFloat localTop = ((CGFloat)decoded.borderFrame.y - (CGFloat)decoded.borderScreen.y) * sy;
        CGFloat localW = MAX(1.0, (CGFloat)decoded.borderFrame.width * sx);
        CGFloat localH = MAX(1.0, (CGFloat)decoded.borderFrame.height * sy);
        CGFloat localY = size.height - localTop - localH;
        CGRect focusedRect = CGRectMake(localX, localY, localW, localH);

        /* Add a companion unfocused mock tile on the opposite side when room permits. */
        CGFloat margin = 16.0 * sx;
        CGFloat gap = 16.0 * sx;
        if (localX > size.width * 0.35) {
            CGFloat leftW = localX - margin - gap;
            if (leftW > 80.0) {
                [host.layer addSublayer:sm_focus_preview_mock_window(
                    CGRectMake(margin, localY, leftW, localH), NO, kSmFocusRadius)];
            }
        } else if (localX + localW + gap + 80.0 < size.width - margin) {
            CGFloat rightX = localX + localW + gap;
            CGFloat rightW = size.width - margin - rightX;
            [host.layer addSublayer:sm_focus_preview_mock_window(
                CGRectMake(rightX, localY, rightW, localH), NO, kSmFocusRadius)];
        }

        CGRect ringRect = CGRectInset(focusedRect, -kSmFocusBorderWidth, -kSmFocusBorderWidth);
        CALayer *ring = sm_focus_make_ring_layer(YES, 2.0);
        ring.frame = ringRect;
        ring.cornerRadius = MIN(kSmFocusOuterRadius, MIN(ringRect.size.width, ringRect.size.height) * 0.5);
        [host.layer addSublayer:ring];

        [host.layer addSublayer:sm_focus_preview_mock_window(focusedRect, YES, kSmFocusRadius)];
    }
    return host;
}

static CALayer *sm_focus_preview_mock_display(CGRect frame, BOOL active, BOOL dimmed, BOOL showRing) {
    CALayer *disp = [CALayer layer];
    disp.frame = frame;
    disp.cornerRadius = 12.0;
    disp.cornerCurve = kCACornerCurveContinuous;
    disp.masksToBounds = YES;
    disp.borderWidth = 1.0;
    disp.borderColor = [NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.14].CGColor;

    CAGradientLayer *wall = [CAGradientLayer layer];
    wall.frame = CGRectMake(0.0, 0.0, frame.size.width, frame.size.height);
    wall.startPoint = CGPointMake(0.0, 0.0);
    wall.endPoint = CGPointMake(1.0, 1.0);
    wall.colors = @[
        (__bridge id)[NSColor colorWithSRGBRed:0.14 green:0.20 blue:0.32 alpha:1.0].CGColor,
        (__bridge id)[NSColor colorWithSRGBRed:0.24 green:0.30 blue:0.46 alpha:1.0].CGColor,
    ];
    [disp addSublayer:wall];

    CGFloat barH = 16.0;
    CALayer *menuBar = [CALayer layer];
    menuBar.frame = CGRectMake(0.0, frame.size.height - barH, frame.size.width, barH);
    menuBar.backgroundColor = [NSColor colorWithSRGBRed:0.0 green:0.0 blue:0.0 alpha:0.28].CGColor;
    [disp addSublayer:menuBar];

    CGFloat pad = 12.0;
    CGFloat gap = 10.0;
    CGFloat usableW = MAX(20.0, frame.size.width - pad * 2.0);
    CGFloat usableH = MAX(20.0, frame.size.height - barH - pad * 2.0);
    CGFloat leftW = floor((usableW - gap) * 0.54);
    CGFloat rightW = usableW - gap - leftW;
    CGRect leftRect = CGRectMake(pad, pad, leftW, usableH);
    CGRect rightRect = CGRectMake(pad + leftW + gap, pad, rightW, usableH);

    if (showRing) {
        CGRect ringRect = CGRectInset(leftRect, -kSmFocusBorderWidth, -kSmFocusBorderWidth);
        CALayer *ring = sm_focus_make_ring_layer(YES, 2.0);
        ring.frame = ringRect;
        ring.cornerRadius = MIN(9.0 + kSmFocusBorderWidth, MIN(ringRect.size.width, ringRect.size.height) * 0.5);
        [disp addSublayer:ring];
    }
    [disp addSublayer:sm_focus_preview_mock_window(leftRect, active, 9.0)];
    [disp addSublayer:sm_focus_preview_mock_window(rightRect, NO, 9.0)];
    if (dimmed) {
        CALayer *veil = sm_focus_make_dim_layer(2.0);
        veil.frame = CGRectMake(0.0, 0.0, frame.size.width, frame.size.height);
        [disp addSublayer:veil];
    }
    return disp;
}

NSView *sm_preview_build_focus_dim(const uint8_t *payload, size_t len, CGSize size) {
    if ((payload == NULL && len > 0) || !(size.width > 0.0) || !(size.height > 0.0)) {
        return nil;
    }
    SmFocusCuesPayload *decoded = sm_focus_decode(payload, len);
    if (decoded == nil) {
        return nil;
    }

    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0.0, 0.0, size.width, size.height)];
    host.layer = [CALayer layer];
    host.wantsLayer = YES;
    host.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
    host.layer.backgroundColor = NSColor.clearColor.CGColor;
    host.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

    /* Side-by-side dual-display stage: active display on the left, dimmed display on the right. */
    CGFloat outer = 32.0;
    CGFloat gap = 24.0;
    CGFloat dispW = MAX(40.0, floor((size.width - outer * 2.0 - gap) * 0.5));
    CGFloat dispH = MIN(MAX(40.0, size.height - outer * 2.0), floor(dispW * 9.0 / 16.0));
    CGFloat dispY = round((size.height - dispH) * 0.5);
    CGFloat leftX = round((size.width - (dispW * 2.0 + gap)) * 0.5);
    CGFloat rightX = leftX + dispW + gap;

    BOOL dimRight = (decoded.dimmedDisplays.count > 0);
    [host.layer addSublayer:sm_focus_preview_mock_display(
        CGRectMake(leftX, dispY, dispW, dispH), YES, NO, decoded.hasBorder)];
    [host.layer addSublayer:sm_focus_preview_mock_display(
        CGRectMake(rightX, dispY, dispW, dispH), NO, dimRight, NO)];
    return host;
}

/* ------------------------------------------------------------------------- */
/* Test hooks (never order a window onscreen; panel check uses defer:YES)    */
/* ------------------------------------------------------------------------- */

SM_TEST_HOOK int32_t spaceman_mac_test_focus_cues_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
) {
    if (payload == NULL && payload_len > 0) {
        return SM_ERR_INVALID;
    }
    if (out_counts != NULL && out_cap < 4u) {
        return SM_ERR_BUFFER_TOO_SMALL;
    }
    @autoreleasepool {
        SmFocusCuesPayload *decoded = sm_focus_decode(payload, (size_t)payload_len);
        if (decoded == nil) {
            return SM_ERR_INVALID;
        }
        if (out_counts != NULL) {
            out_counts[0] = decoded.reduced ? 1u : 0u;
            out_counts[1] = decoded.hasBorder ? 1u : 0u;
            out_counts[2] = (uint32_t)decoded.dimmedDisplays.count;
            out_counts[3] = decoded.borderWindowId;
        }
        return SM_OK;
    }
}

SM_TEST_HOOK uint32_t spaceman_mac_test_focus_border_rules(void) {
    @autoreleasepool {
        uint32_t bits = 0u;

        NSRect normal = sm_focus_border_panel_rect((SmRect){ 100, 25, 600, 800 }, 900.0);
        if (NSEqualRects(normal, NSMakeRect(98.0, 73.0, 604.0, 804.0))) {
            bits |= 1u;
        }

        NSRect flush = sm_focus_border_panel_rect((SmRect){ 0, 25, 1440, 875 }, 900.0);
        if (NSEqualRects(flush, NSMakeRect(-2.0, -2.0, 1444.0, 879.0))) {
            bits |= 2u;
        }

        if (fabs(kSmFocusOuterRadius - 14.0) < 1e-6
            && fabs(kSmFocusBorderWidth - 2.0) < 1e-6
            && fabs(kSmFocusOuterRadius - (kSmFocusRadius + kSmFocusBorderWidth)) < 1e-6) {
            bits |= 4u;
        }

        SmFocusCuesPayload *sample = [[SmFocusCuesPayload alloc] init];
        sample.hasBorder = YES;
        sample.borderDisplayId = [@"main" dataUsingEncoding:NSUTF8StringEncoding];
        sample.borderScreen = (SmRect){ 0, 0, 1440, 900 };
        sample.borderFrame = (SmRect){ 10, 40, 500, 400 };
        sample.borderWindowId = 0u;
        BOOL rejectsZero = !sm_focus_payload_wants_border(sample);
        sample.borderWindowId = 42u;
        BOOL acceptsLive = sm_focus_payload_wants_border(sample);
        if (rejectsZero && acceptsLive) {
            bits |= 8u;
        }

        if (sm_focus_layer_allowed(0)
            && sm_focus_layer_allowed(3)
            && sm_focus_layer_allowed(8)
            && sm_focus_layer_allowed((int64_t)NSMainMenuWindowLevel - 1)
            && !sm_focus_layer_allowed(-1)
            && !sm_focus_layer_allowed((int64_t)NSMainMenuWindowLevel)
            && !sm_focus_layer_allowed((int64_t)NSStatusWindowLevel)) {
            bits |= 16u;
        }

        if ([NSThread isMainThread]) {
            NSPanel *panel = sm_focus_border_panel_create(flush, NSNormalWindowLevel, YES);
            NSRect constrainedNil = [panel constrainFrameRect:flush toScreen:nil];
            NSPanel *floating = sm_focus_border_panel_create(normal, NSFloatingWindowLevel, YES);
            if (panel != nil
                && NSEqualRects(panel.frame, flush)
                && NSEqualRects(constrainedNil, flush)
                && !panel.floatingPanel
                && panel.level == NSNormalWindowLevel
                && panel.collectionBehavior == (NSWindowCollectionBehavior)SM_OVERLAY_COLLECTION_BEHAVIOR
                && !panel.canBecomeKeyWindow
                && !panel.canBecomeMainWindow
                && panel.ignoresMouseEvents
                && !panel.acceptsMouseMovedEvents
                && !floating.floatingPanel
                && floating.level == NSFloatingWindowLevel
                && sm_focus_border_window_id() == 0u) {
                bits |= 32u;
            }
        }
        return bits;
    }
}
