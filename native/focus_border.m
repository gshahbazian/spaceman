#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

typedef struct {
    CGWindowID target;
    float stroke;
    int32_t x, y, width, height;
    float light[4], dark[4];
    float bottom[2];
} SpacemanBorder;

static const CGFloat windowRadius = 16;

@interface SpacemanRingView : NSView
@property NSColor *light;
@property NSColor *dark;
@property CGFloat stroke;
@property CGFloat bottomLeft;
@property CGFloat bottomRight;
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
    // CALayer has one continuous radius per layer. On rounded displays clip
    // three copies of the same outline to the top and two lower quadrants.
    CGFloat stroke = self.stroke;
    CALayer *root = self.layer;
    if (self.bottomLeft <= windowRadius && self.bottomRight <= windowRadius) {
        root.sublayers = nil;
        root.borderColor = color.CGColor;
        root.borderWidth = stroke;
        root.cornerCurve = kCACornerCurveContinuous;
        root.cornerRadius = windowRadius + stroke;
        return;
    }
    root.borderWidth = 0;
    CGRect bounds = root.bounds;
    CGRect bottom, sections[3];
    CGRectDivide(bounds, &bottom, &sections[0], floor(CGRectGetHeight(bounds) / 2), CGRectMinYEdge);
    CGRectDivide(bottom, &sections[1], &sections[2], floor(CGRectGetWidth(bounds) / 2), CGRectMinXEdge);
    CGFloat radii[] = {windowRadius, self.bottomLeft, self.bottomRight};
    for (NSUInteger i = 0; i < 3; i++) {
        if (root.sublayers.count <= i) {
            CALayer *clip = [CALayer layer];
            clip.masksToBounds = YES;
            [clip addSublayer:[CALayer layer]];
            [root addSublayer:clip];
        }
        CALayer *clip = root.sublayers[i];
        clip.frame = sections[i];
        CALayer *outline = clip.sublayers.firstObject;
        outline.frame = CGRectOffset(bounds, -sections[i].origin.x, -sections[i].origin.y);
        outline.borderWidth = stroke;
        outline.borderColor = color.CGColor;
        outline.cornerRadius = radii[i] + stroke;
        outline.cornerCurve = kCACornerCurveContinuous;
    }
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
    view.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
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
    if (view.stroke != border->stroke || view.bottomLeft != border->bottom[0] ||
        view.bottomRight != border->bottom[1]) {
        view.stroke = border->stroke;
        view.bottomLeft = border->bottom[0];
        view.bottomRight = border->bottom[1];
        view.needsDisplay = YES;
    }
    NSColor *light = ringColor(border->light);
    NSColor *dark = ringColor(border->dark);
    if (![view.light isEqual:light] || ![view.dark isEqual:dark]) {
        view.light = light;
        view.dark = dark;
        view.needsDisplay = YES;
    }
    NSRect outline = NSInsetRect(frame, -view.stroke, -view.stroke);
    if (!NSEqualSizes(panel.frame.size, outline.size)) view.needsDisplay = YES;
    [panel setFrame:outline display:YES];
    // Click-through alone does not exclude a window from the screenshot picker.
    // Never order front, even briefly when changing targets.
    [panel orderWindow:NSWindowBelow relativeTo:border->target];
}
