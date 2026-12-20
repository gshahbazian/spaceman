#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

typedef struct {
    CGWindowID target;
    int32_t x, y, width, height;
    float light[4], dark[4];
} SpacemanBorder;

static const CGFloat stroke = 2;
static const CGFloat windowRadius = 16;

@interface SpacemanRingView : NSView
@property NSColor *light;
@property NSColor *dark;
@end

@implementation SpacemanRingView
- (BOOL)wantsUpdateLayer { return YES; }

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

- (void)updateLayer {
    NSAppearanceName appearance = [self.effectiveAppearance bestMatchFromAppearancesWithNames:
        @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
    NSColor *color = [appearance isEqualToString:NSAppearanceNameDarkAqua] ? self.dark : self.light;
    self.layer.borderColor = color.CGColor;
    self.layer.borderWidth = stroke;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.cornerRadius = windowRadius + stroke;
}
@end

@interface SpacemanRingPanel : NSPanel
@end

@implementation SpacemanRingPanel
- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen {
    // The target is already positioned. Clamping its outline below the menu
    // bar hides the top stroke behind the window and shifts the bottom down.
    return frameRect;
}
@end

static NSPanel *makeRing(void) {
    NSPanel *panel = [[SpacemanRingPanel alloc] initWithContentRect:NSZeroRect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.ignoresMouseEvents = YES;
    panel.hidesOnDeactivate = NO;
    panel.excludedFromWindowsMenu = YES;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.collectionBehavior = NSWindowCollectionBehaviorTransient |
        NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorMoveToActiveSpace;
    SpacemanRingView *view = [[SpacemanRingView alloc] initWithFrame:NSZeroRect];
    view.wantsLayer = YES;
    panel.contentView = view;
    [panel setAccessibilityElement:NO];
    return panel;
}

static NSColor *ringColor(const float rgba[4]) {
    return [NSColor colorWithSRGBRed:rgba[0] green:rgba[1] blue:rgba[2] alpha:rgba[3]];
}

void spaceman_set_focus_border(const SpacemanBorder *border) {
    if (!NSThread.isMainThread) return;
    static NSPanel *panel;
    if (!border || !border->target || border->width <= 0 || border->height <= 0) {
        [panel orderOut:nil];
        return;
    }

    // A stale relative window number silently orders the ring at the back of
    // the desktop. Check only the target, not the entire window stack.
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionIncludingWindow, border->target));
    NSDictionary *target = windows.firstObject;
    if (![target[(__bridge NSString *)kCGWindowIsOnscreen] boolValue]) {
        [panel orderOut:nil];
        return;
    }

    // AppKit uses the primary screen's bottom left, AX its top left. Expand
    // outwards because the target window covers the entire interior of the ring.
    CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
    NSRect frame = NSMakeRect(border->x, top - border->y - border->height,
                              border->width, border->height);
    if (!panel) panel = makeRing();
    SpacemanRingView *view = (SpacemanRingView *)panel.contentView;
    if (!view.light) {
        view.light = ringColor(border->light);
        view.dark = ringColor(border->dark);
        view.needsDisplay = YES;
    }
    [panel setFrame:NSInsetRect(frame, -stroke, -stroke) display:YES];
    // Click-through alone does not exclude a window from the screenshot picker.
    // Never order front, even briefly when changing targets.
    [panel orderWindow:NSWindowBelow relativeTo:border->target];
}
