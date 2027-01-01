/* Settings modal overlay view (Search and Title contains). */
#include "settings/shared.h"

#include <math.h>

/* ------------------------------------------------------------------------- */
/* Modal view (Search and Title contains)                                    */
/* ------------------------------------------------------------------------- */

#define SM_SEARCH_ROW_H    36.0
#define SM_SEARCH_LIST_PAD 6.0
#define SM_SEARCH_EMPTY_H  56.0

@implementation SmSettingsModalView

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    SM_SETTINGS_UNUSED(event);
    return YES;
}

- (NSRect)cardRect {
    NSSize size = self.bounds.size;
    if (self.kind == SmSettingsModalFilter) {
        CGFloat w = fmin(440.0, size.width - 120.0);
        CGFloat h = 180.0;
        CGFloat y = fmax(96.0, floor((size.height - h) / 2.0 - 40.0));
        return NSMakeRect(floor((size.width - w) / 2.0), y, w, h);
    }
    CGFloat w = fmin(540.0, size.width - 120.0);
    NSUInteger n = self.results.count;
    CGFloat listH = n > 0 ? SM_SEARCH_ROW_H * (CGFloat)n : SM_SEARCH_EMPTY_H;
    CGFloat h = SM_DS_MODAL_HEADER_H + SM_SEARCH_LIST_PAD * 2.0 + listH + SM_DS_MODAL_FOOTER_H;
    return NSMakeRect(floor((size.width - w) / 2.0), 92.0, w, h);
}

- (NSRect)rowRect:(NSUInteger)i {
    NSRect card = [self cardRect];
    return NSMakeRect(card.origin.x + SM_SEARCH_LIST_PAD,
        card.origin.y + SM_DS_MODAL_HEADER_H + SM_SEARCH_LIST_PAD + SM_SEARCH_ROW_H * (CGFloat)i,
        card.size.width - SM_SEARCH_LIST_PAD * 2.0, SM_SEARCH_ROW_H);
}

- (NSRect)fieldWell {
    NSRect card = [self cardRect];
    return NSMakeRect(card.origin.x + 16.0, card.origin.y + 64.0, card.size.width - 32.0, 30.0);
}

- (BOOL)isAdding {
    return self.rule == nil;
}

- (NSString *)targetBundle {
    return self.rule != nil ? self.rule.bundleId : self.bundleId;
}

- (NSString *)primaryLabel {
    if (self.assignment != nil) {
        return @"Set workspace";
    }
    return [self isAdding] ? @"Add" : @"Save";
}

- (NSRect)primaryRect {
    NSRect card = [self cardRect];
    CGFloat w = fmax(sm_settings_button_w(@"", [self primaryLabel]), 64.0);
    return NSMakeRect(NSMaxX(card) - 16.0 - w, NSMaxY(card) - 16.0 - SM_DS_BUTTON_H, w, SM_DS_BUTTON_H);
}

- (NSRect)cancelRect {
    NSRect primary = [self primaryRect];
    CGFloat w = fmax(sm_settings_button_w(@"", @"Cancel"), 64.0);
    return NSMakeRect(primary.origin.x - 8.0 - w, primary.origin.y, w, SM_DS_BUTTON_H);
}

- (NSString *)currentText {
    if (self.field != nil) {
        return self.field.stringValue;
    }
    return self.query != nil ? self.query : @"";
}

- (NSString *)trimmedText {
    NSString *t = [[self currentText] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t != nil ? t : @"";
}

- (BOOL)tooLong {
    return [[self trimmedText] lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > SM_DS_FILTER_MAX_BYTES;
}

- (BOOL)canSubmit {
    if (self.duplicate || [self tooLong] || [self targetBundle].length == 0) {
        return NO;
    }
    if (![self isAdding] && self.rule.titleContains.length == 0) {
        /* Narrowing an existing app-wide rule needs some text. */
        return [self trimmedText].length > 0;
    }
    /* Adding (when no app-wide rule exists) or editing a filtered rule: empty matches every window. */
    return YES;
}

- (void)installFieldIfNeeded {
    if (self.previewMode || self.field != nil) {
        return;
    }
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSZeroRect];
    f.bordered = NO;
    f.bezeled = NO;
    f.drawsBackground = NO;
    f.focusRingType = NSFocusRingTypeNone;
    f.usesSingleLineMode = YES;
    f.lineBreakMode = NSLineBreakByClipping;
    f.cell.scrollable = YES;
    f.cell.wraps = NO;
    f.font = [NSFont systemFontOfSize:(self.kind == SmSettingsModalSearch ? 15.0 : 13.0)];
    f.delegate = self;
    f.stringValue = self.query != nil ? self.query : @"";
    self.field = f;
    [self addSubview:f];
    [self applyFieldStyle];
}

- (void)applyFieldStyle {
    if (self.field == nil) {
        return;
    }
    SmSettingsPalette pal = self.root.pal;
    NSColor *ink = sm_draw_nscolor(pal.label_primary);
    self.field.textColor = ink;
    /* The live field editor keeps its own colors: restyle it too after a theme change. */
    NSText *editor = self.field.currentEditor;
    if ([editor isKindOfClass:NSTextView.class]) {
        NSTextView *tv = (NSTextView *)editor;
        tv.textColor = ink;
        tv.insertionPointColor = sm_draw_nscolor(pal.accent);
    }
    NSString *placeholder = self.kind == SmSettingsModalSearch ? @"Search settings" : @"Text in the window title";
    NSFont *font = self.field.font;
    if (font == nil) {
        font = [NSFont systemFontOfSize:(self.kind == SmSettingsModalSearch ? 15.0 : 13.0)];
    }
    self.field.placeholderAttributedString = [[NSAttributedString alloc]
        initWithString:placeholder
            attributes:@{
                NSFontAttributeName: font,
                NSForegroundColorAttributeName: sm_draw_nscolor(pal.label_tertiary),
            }];
}

- (void)relayout {
    if (self.field == nil) {
        return;
    }
    NSRect card = [self cardRect];
    if (self.kind == SmSettingsModalSearch) {
        /* The cell pads its text by 2 pt and draws from the top: line both up with the query box. */
        NSRect q = sm_settings_modal_query_rect(card);
        self.field.frame = NSMakeRect(q.origin.x - 2.0, NSMidY(q) - 9.5, q.size.width + 4.0, 19.0);
    } else {
        NSRect well = [self fieldWell];
        self.field.frame = NSMakeRect(well.origin.x + 8.0, well.origin.y + 6.0, well.size.width - 16.0, 18.0);
    }
    [self applyFieldStyle];
}

- (void)refilter {
    if (self.kind != SmSettingsModalSearch) {
        BOOL routing = [self isAdding] && self.addAction == SM_SETTINGS_RULE_ROUTE;
        self.assignment = routing
            ? sm_settings_rules_assignable(self.root.model, self.bundleId, [self currentText]) : nil;
        self.duplicate = self.assignment == nil
            && sm_settings_rules_duplicate(self.root.model, self.rule, [self targetBundle], [self currentText]);
        [self setNeedsDisplay:YES];
        return;
    }
    self.results = sm_settings_search_filter(self.root.model, [self currentText]);
    if (self.selected >= (NSInteger)self.results.count) {
        self.selected = self.results.count > 0 ? (NSInteger)self.results.count - 1 : 0;
    }
    if (self.selected < 0) {
        self.selected = 0;
    }
    [self relayout];
    [self setNeedsDisplay:YES];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    SM_SETTINGS_UNUSED(notification);
    self.query = self.field.stringValue;
    self.selected = 0;
    [self refilter];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)selector {
    SM_SETTINGS_UNUSED(control);
    SM_SETTINGS_UNUSED(textView);
    if (selector == @selector(cancelOperation:)) {
        [self.root closeModal];
        return YES;
    }
    if (selector == @selector(insertNewline:)) {
        [self submit];
        return YES;
    }
    if (selector == @selector(insertTab:) || selector == @selector(insertBacktab:)) {
        /* Keep focus in the field: the modal has no other key-view stops. */
        return YES;
    }
    if (self.kind == SmSettingsModalSearch) {
        if (selector == @selector(moveUp:)) {
            [self moveSelection:-1];
            return YES;
        }
        if (selector == @selector(moveDown:)) {
            [self moveSelection:1];
            return YES;
        }
    }
    return NO;
}

- (void)moveSelection:(NSInteger)delta {
    NSInteger n = (NSInteger)self.results.count;
    if (n == 0) {
        return;
    }
    self.selected = (self.selected + delta + n) % n;
    [self setNeedsDisplay:YES];
}

- (void)submit {
    if (self.kind == SmSettingsModalSearch) {
        [self chooseIndex:self.selected];
        return;
    }
    if (![self canSubmit]) {
        NSBeep();
        return;
    }
    SmSettingsRootView *root = self.root;
    BOOL queued;
    if (self.assignment != nil) {
        queued = sm_settings_rules_assign_workspace(root.model, self.assignment, self.addWorkspace);
    } else if ([self isAdding]) {
        queued = sm_settings_rules_add_filtered(self.bundleId, [self currentText], self.addAction, self.addWorkspace);
    } else {
        queued = sm_settings_rules_commit_filter(root.model, self.rule, [self currentText]);
    }
    if (!queued) {
        /* Nothing was sent: keep the text so it can be retried. */
        NSBeep();
        return;
    }
    [root closeModal];
}

- (void)chooseIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.results.count) {
        return;
    }
    SmSearchItem *item = self.results[(NSUInteger)index];
    SmSettingsRootView *root = self.root;
    [root closeModal];
    [root selectPane:item.pane notify:YES];
    [root revealAnchor:item.slug];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.previewMode) {
        return;
    }
    if (self.trackingArea != nil) {
        [self removeTrackingArea:self.trackingArea];
    }
    self.trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect | NSTrackingMouseEnteredAndExited
          owner:self
       userInfo:nil];
    [self addTrackingArea:self.trackingArea];
}

- (void)mouseMoved:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger row = -1;
    NSString *key = nil;
    if (self.kind == SmSettingsModalSearch) {
        for (NSUInteger i = 0; i < self.results.count; i++) {
            if (NSMouseInRect(p, [self rowRect:i], YES)) {
                row = (NSInteger)i;
                break;
            }
        }
    } else if (NSMouseInRect(p, [self primaryRect], YES)) {
        key = @"primary";
    } else if (NSMouseInRect(p, [self cancelRect], YES)) {
        key = @"cancel";
    }
    BOOL keySame = (key == nil && self.hoverKey == nil) || (key != nil && [key isEqualToString:self.hoverKey]);
    if (row != self.hoverRow || !keySame) {
        self.hoverRow = row;
        self.hoverKey = key;
        [self setNeedsDisplay:YES];
    }
}

- (void)mouseExited:(NSEvent *)event {
    SM_SETTINGS_UNUSED(event);
    self.hoverRow = -1;
    self.hoverKey = nil;
    [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
    if (self.previewMode) {
        return;
    }
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSRect card = [self cardRect];
    if (!NSMouseInRect(p, card, YES)) {
        [self.root closeModal];
        return;
    }
    if (self.kind == SmSettingsModalSearch) {
        for (NSUInteger i = 0; i < self.results.count; i++) {
            if (NSMouseInRect(p, [self rowRect:i], YES)) {
                [self chooseIndex:(NSInteger)i];
                return;
            }
        }
        [self.window makeFirstResponder:self.field];
        return;
    }
    if (NSMouseInRect(p, [self primaryRect], YES)) {
        [self submit];
        return;
    }
    if (NSMouseInRect(p, [self cancelRect], YES)) {
        [self.root closeModal];
        return;
    }
    [self.window makeFirstResponder:self.field];
}

- (void)scrollWheel:(NSEvent *)event {
    SM_SETTINGS_UNUSED(event);
}

- (void)drawRect:(NSRect)dirtyRect {
    SM_SETTINGS_UNUSED(dirtyRect);
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    if (ctx == NULL) {
        return;
    }
    SmSettingsPalette pal = self.root.pal;
    CGFloat scale = 1.0;
    sm_draw_metrics_for_view(self.previewMode ? nil : self, ctx, 1.0, NULL, &scale);
    NSRect card = [self cardRect];
    sm_settings_draw_modal_chrome(ctx, self.bounds, card, pal, scale);
    if (self.kind == SmSettingsModalSearch) {
        [self drawSearch:ctx card:card pal:pal];
    } else {
        [self drawFilter:ctx card:card pal:pal scale:scale];
    }
}

- (void)drawSearch:(CGContextRef)ctx card:(NSRect)card pal:(SmSettingsPalette)pal {
    sm_settings_draw_modal_header(ctx, card, @"magnifyingglass", [self currentText], @"Search settings",
        self.field == nil, pal);
    if (self.results.count == 0) {
        NSString *q = [self currentText];
        sm_settings_text([NSString stringWithFormat:@"No settings match “%@”", q], sm_settings_font(12.5, NSFontWeightRegular),
            pal.label_secondary, NSMakeRect(card.origin.x + 16.0, card.origin.y + SM_DS_MODAL_HEADER_H + SM_SEARCH_LIST_PAD,
                card.size.width - 32.0, SM_SEARCH_EMPTY_H), SmSettingsAlignCenter);
    }
    for (NSUInteger i = 0; i < self.results.count; i++) {
        SmSearchItem *item = self.results[i];
        NSRect row = [self rowRect:i];
        BOOL selected = (NSInteger)i == self.selected;
        BOOL hovered = (NSInteger)i == self.hoverRow;
        if (selected) {
            CGFloat a = pal.is_light ? 0.12 : 0.26;
            sm_settings_gradient_round(ctx, row, 8.0, sm_settings_alpha(pal.accent, a), sm_settings_alpha(pal.accent, a * 0.75));
            sm_settings_rim(ctx, row, 8.0, sm_settings_alpha(pal.accent_ink, 0.45), sm_settings_alpha(pal.accent_ink, 0.18));
        } else if (hovered) {
            sm_settings_fill_round(ctx, row, 8.0, pal.wash_hover);
        }
        sm_settings_symbol(ctx, sm_settings_pane_symbol(item.pane), NSMakeRect(row.origin.x + 10.0, NSMidY(row) - 8.0, 18.0, 16.0),
            13.0, NSFontWeightMedium, selected ? pal.accent_ink : pal.label_secondary);
        NSFont *ctxFont = sm_settings_font(11.5, NSFontWeightRegular);
        CGFloat cw = fmin(ceil(sm_draw_text_width(item.context, ctxFont)), row.size.width * 0.45);
        sm_settings_text(item.context, ctxFont, selected ? pal.label_secondary : pal.label_tertiary,
            NSMakeRect(NSMaxX(row) - 12.0 - cw, row.origin.y, cw, row.size.height), SmSettingsAlignRight);
        sm_settings_text(item.title, sm_settings_font(13.0, NSFontWeightMedium), pal.label_primary,
            NSMakeRect(row.origin.x + 38.0, row.origin.y, row.size.width - 38.0 - cw - 24.0, row.size.height),
            SmSettingsAlignLeft);
    }
    sm_settings_draw_modal_footer(ctx, card, @[ @"↑↓", @"Navigate", @"↵", @"Open", @"esc", @"Close" ], pal);
}

- (void)drawFilter:(CGContextRef)ctx card:(NSRect)card pal:(SmSettingsPalette)pal scale:(CGFloat)scale {
    SmSettingsRule *rule = self.rule;
    NSString *bundle = [self targetBundle];
    NSRect icon = NSMakeRect(card.origin.x + 16.0 - 34.0 * SM_DS_ICON_MARGIN, card.origin.y + 15.0, 34.0, 34.0);
    sm_settings_draw_bundle_icon(ctx, bundle, icon, pal, 1.0);
    CGFloat tx = NSMaxX(icon) + 7.0;
    CGFloat tw = NSMaxX(card) - 16.0 - tx;
    sm_settings_text_line([self isAdding] ? @"Add a rule for windows titled" : @"Title contains",
        sm_settings_font(14.0, NSFontWeightSemibold), pal.label_primary, tx, NSMidY(icon) - 8.5, tw, SmSettingsAlignLeft);
    NSString *appName = rule != nil ? sm_settings_rule_app_name(rule) : sm_settings_app_name(bundle);
    sm_settings_text_line(appName, sm_settings_font(11.5, NSFontWeightRegular), pal.label_secondary, tx, NSMidY(icon) + 9.0, tw,
        SmSettingsAlignLeft);
    NSRect well = [self fieldWell];
    BOOL focused = self.field == nil
        || (self.field.currentEditor != nil && self.window.firstResponder == self.field.currentEditor);
    sm_settings_fill_round(ctx, well, SM_DS_R_CONTROL, pal.field_bg);
    if (focused) {
        sm_settings_focus_ring(ctx, well, SM_DS_R_CONTROL, pal);
    } else {
        /* Recessed well; in light mode field_bg matches modal_bg, so keep the bottom edge legible. */
        sm_settings_rim(ctx, well, SM_DS_R_CONTROL, pal.well_rim_top,
            pal.is_light ? pal.well_rim_top : pal.well_rim_bottom);
    }
    if (self.field == nil) {
        NSString *text = [self currentText];
        NSFont *font = sm_settings_font(13.0, NSFontWeightRegular);
        NSRect box = NSMakeRect(well.origin.x + 10.0, well.origin.y, well.size.width - 20.0, well.size.height);
        if (text.length > 0) {
            sm_settings_text(text, font, pal.label_primary, box, SmSettingsAlignLeft);
            CGFloat caret = fmin(box.origin.x + sm_draw_text_width(text, font) + 1.5, NSMaxX(box));
            sm_settings_fill_round(ctx, NSMakeRect(caret, NSMidY(well) - 8.0, 2.0, 16.0), 1.0, pal.accent);
        } else {
            sm_settings_text(@"Text in the window title", font, pal.label_tertiary, box, SmSettingsAlignLeft);
        }
    }
    NSRect note = NSMakeRect(card.origin.x + 16.0, NSMaxY(well) + 8.0, card.size.width - 32.0, 16.0);
    NSFont *noteFont = sm_settings_font(11.5, NSFontWeightRegular);
    if (self.duplicate) {
        NSString *why = [self trimmedText].length == 0 ? @"This app already has a rule for every window"
                                                       : @"Another rule already matches this title";
        sm_settings_text(why, noteFont, pal.danger, note, SmSettingsAlignLeft);
    } else if ([self tooLong]) {
        sm_settings_text(@"That's too long for a title filter", noteFont, pal.danger, note, SmSettingsAlignLeft);
    } else if (self.assignment != nil) {
        NSString *keep = [NSString stringWithFormat:@"Sets the workspace of the existing rule and keeps %@",
                          sm_settings_rule_behavior(self.assignment.action)];
        sm_settings_text(keep, noteFont, pal.label_tertiary, note, SmSettingsAlignLeft);
    } else {
        NSString *hint = (self.isAdding || rule.titleContains.length > 0) ? @"Leave empty to match every window of this app"
                                                                          : @"Matches windows whose title includes this text";
        sm_settings_text(hint, noteFont, pal.label_tertiary, note, SmSettingsAlignLeft);
    }
    BOOL enabled = [self canSubmit];
    SmSettingsInteract primaryFx = [self.hoverKey isEqualToString:@"primary"] && !self.previewMode
        ? SmSettingsInteractHover : SmSettingsInteractIdle;
    SmSettingsInteract cancelFx = [self.hoverKey isEqualToString:@"cancel"] && !self.previewMode
        ? SmSettingsInteractHover : SmSettingsInteractIdle;
    sm_settings_draw_button(ctx, [self cancelRect], @"", @"Cancel", SmSettingsButtonStandard, cancelFx, pal, scale);
    NSRect primary = [self primaryRect];
    CGContextSaveGState(ctx);
    if (!enabled) {
        /* Fade fill, rim and label together, bounded to the button. */
        CGContextSetAlpha(ctx, 0.45);
        CGContextBeginTransparencyLayerWithRect(ctx, NSRectToCGRect(NSInsetRect(primary, -4.0, -4.0)), NULL);
    }
    sm_settings_draw_button(ctx, primary, @"", [self primaryLabel], SmSettingsButtonAccent,
        enabled ? primaryFx : SmSettingsInteractIdle, pal, scale);
    if (!enabled) {
        CGContextEndTransparencyLayer(ctx);
    }
    CGContextRestoreGState(ctx);
}

@end
