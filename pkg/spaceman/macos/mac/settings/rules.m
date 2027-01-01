/* Rules pane: a workspace map (5-column grid of tiles holding routed app icons, straight
 * on the page), drag-and-drop between tiles and the Floating tray, per-rule context menus,
 * and the Floating by default card. Rule matchers come only from user-authored
 * `config.toml` `[[rules]]` entries carried in `SM_WIRE_SETTINGS`.
 */
#include "settings/shared.h"
#include "spaceman_mac_test.h"

#include <math.h>
#include <string.h>

#define SM_RULES_TILE_H     84.0
#define SM_RULES_TILE_GAP   10.0
#define SM_RULES_TILE_PAD   12.0
#define SM_RULES_ZONE_PAD   12.0
#define SM_RULES_CHIP_H     28.0

/* ------------------------------------------------------------------------- */
/* Rule helpers                                                              */
/* ------------------------------------------------------------------------- */

NSString *sm_settings_rule_app_name(SmSettingsRule *rule) {
    if (rule.bundleId.length > 0) {
        return sm_settings_app_name(rule.bundleId);
    }
    if (rule.exactTitle.length > 0) {
        return [NSString stringWithFormat:@"“%@”", rule.exactTitle];
    }
    if (rule.titleContains.length > 0) {
        return [NSString stringWithFormat:@"Title contains “%@”", rule.titleContains];
    }
    return @"Rule";
}

static BOOL sm_rule_is_filtered(SmSettingsRule *rule) {
    return rule.titleContains.length > 0 || rule.exactTitle.length > 0;
}

static NSString *sm_rule_tooltip(SmSettingsRule *rule) {
    NSString *name = rule.bundleId.length > 0 ? sm_settings_app_name(rule.bundleId) : @"Window rule";
    if (rule.exactTitle.length > 0) {
        return [NSString stringWithFormat:@"%@ · title is “%@”", name, rule.exactTitle];
    }
    if (rule.titleContains.length > 0) {
        return [NSString stringWithFormat:@"%@ · title contains “%@”", name, rule.titleContains];
    }
    return name;
}

static SmSettingsRule *sm_rule_for_index(SmSettingsModel *m, NSInteger index) {
    for (SmSettingsRule *rule in m.rules) {
        if ((NSInteger)rule.index == index) {
            return rule;
        }
    }
    return nil;
}

/* True when `bundle` has any rule (app-wide or title-filtered), matching oracle `ruled_apps`. */
static BOOL sm_has_any_rule(SmSettingsModel *m, NSString *bundle) {
    if (bundle.length == 0) {
        return NO;
    }
    for (SmSettingsRule *rule in m.rules) {
        if (rule.bundleId.length > 0 && [rule.bundleId caseInsensitiveCompare:bundle] == NSOrderedSame) {
            return YES;
        }
    }
    return NO;
}

NSString *sm_settings_rule_behavior(uint8_t action) {
    switch (action) {
        case SM_SETTINGS_RULE_AUTO:
            return @"Auto";
        case SM_SETTINGS_RULE_TILE:
            return @"Tile";
        case SM_SETTINGS_RULE_FLOAT:
            return @"Float";
        case SM_SETTINGS_RULE_PIN:
            return @"Pinned";
        case SM_SETTINGS_RULE_IGNORE:
            return @"Ignored";
        default:
            return nil;
    }
}

/* Whether a behavior stands on its own, so a workspace can be added to or taken from it. */
static BOOL sm_rule_workspace_optional(uint8_t action) {
    return action == SM_SETTINGS_RULE_AUTO || action == SM_SETTINGS_RULE_TILE || action == SM_SETTINGS_RULE_FLOAT;
}

/* `m` must be the snapshot `rule` came from, so Blood's revision check catches edits that
 * raced a `config.toml` change. */
static BOOL sm_emit_update_rule(SmSettingsModel *m, SmSettingsRule *rule, uint8_t action, uint8_t ws) {
    SmBuf b;
    sm_settings_build_update_rule(&b, rule.index, m.rulesRevision, nil, action, ws, 1u);
    return sm_settings_buf_send(&b) ? YES : NO;
}

/* Moving a rule changes only its workspace when the behavior supports one. */
BOOL sm_settings_rules_assign_workspace(SmSettingsModel *model, SmSettingsRule *rule, uint8_t workspace) {
    uint8_t action = sm_rule_workspace_optional(rule.action) ? rule.action : (uint8_t)SM_SETTINGS_RULE_ROUTE;
    return sm_emit_update_rule(model, rule, action, workspace);
}

static BOOL sm_emit_add_rule(NSString *bundle, NSString *title_contains, uint8_t action, uint8_t ws) {
    SmBuf b;
    sm_settings_build_add_rule(&b, bundle, title_contains, action, ws);
    return sm_settings_buf_send(&b) ? YES : NO;
}

static BOOL sm_emit_rule_command(uint8_t command, SmSettingsModel *m, SmSettingsRule *rule) {
    SmBuf b;
    sm_settings_build_rule_command(&b, command, rule.index, m.rulesRevision);
    return sm_settings_buf_send(&b) ? YES : NO;
}

static NSString *sm_trimmed(NSString *value) {
    NSString *t = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t != nil ? t : @"";
}

/* The rule other than `rule` that already covers exactly these windows, or nil. */
static SmSettingsRule *sm_rule_covering(
    SmSettingsModel *model, SmSettingsRule *rule, NSString *bundle_id, NSString *needle
) {
    for (SmSettingsRule *other in model.rules) {
        if ((rule != nil && other.index == rule.index) || other.bundleId.length == 0) {
            continue;
        }
        if ([other.bundleId caseInsensitiveCompare:bundle_id] != NSOrderedSame || other.exactTitle.length > 0) {
            continue;
        }
        if (needle.length == 0) {
            if (other.titleContains.length == 0) {
                return other;
            }
        } else if (other.titleContains.length > 0 && [other.titleContains caseInsensitiveCompare:needle] == NSOrderedSame) {
            return other;
        }
    }
    return nil;
}

BOOL sm_settings_rules_duplicate(SmSettingsModel *model, SmSettingsRule *rule, NSString *bundle_id, NSString *value) {
    NSString *needle = sm_trimmed(value);
    if (bundle_id.length == 0) {
        return NO;
    }
    /* Keeping an app-wide rule app-wide (or clearing nothing) is not a collision. */
    if (needle.length == 0 && rule != nil && rule.titleContains.length == 0) {
        return NO;
    }
    return sm_rule_covering(model, rule, bundle_id, needle) != nil;
}

SmSettingsRule *sm_settings_rules_assignable(SmSettingsModel *model, NSString *bundle_id, NSString *value) {
    if (bundle_id.length == 0) {
        return nil;
    }
    SmSettingsRule *rule = sm_rule_covering(model, nil, bundle_id, sm_trimmed(value));
    if (rule == nil || rule.workspace != 0u || !sm_rule_workspace_optional(rule.action)) {
        return nil;
    }
    return rule;
}

static BOOL sm_settings_rules_build_commit_filter(
    SmBuf *b, SmSettingsModel *model, SmSettingsRule *rule, NSString *value, BOOL *out_has_action
) {
    *out_has_action = NO;
    if (rule == nil || rule.exactTitle.length > 0) {
        return YES;
    }
    NSString *trimmed = sm_trimmed(value);
    NSString *existing = rule.titleContains != nil ? rule.titleContains : @"";
    if ([trimmed isEqualToString:existing]) {
        return YES;
    }
    sm_settings_build_update_rule(
        b, rule.index, model.rulesRevision, trimmed.length > 0 ? trimmed : nil,
        rule.action, rule.workspace, 0u
    );
    *out_has_action = YES;
    return YES;
}

BOOL sm_settings_rules_commit_filter(SmSettingsModel *model, SmSettingsRule *rule, NSString *value) {
    SmBuf b;
    memset(&b, 0, sizeof(b));
    BOOL has_action = NO;
    (void)sm_settings_rules_build_commit_filter(&b, model, rule, value, &has_action);
    if (!has_action) {
        return YES;
    }
    return sm_settings_buf_send(&b) ? YES : NO;
}

static BOOL sm_settings_rules_build_add_filtered(
    SmBuf *b, NSString *bundle_id, NSString *value, uint8_t action, uint8_t workspace
) {
    if (bundle_id.length == 0) {
        return NO;
    }
    NSString *trimmed = sm_trimmed(value);
    sm_settings_build_add_rule(b, bundle_id, trimmed.length > 0 ? trimmed : nil, action, workspace);
    return YES;
}

BOOL sm_settings_rules_add_filtered(NSString *bundle_id, NSString *value, uint8_t action, uint8_t workspace) {
    SmBuf b;
    memset(&b, 0, sizeof(b));
    if (!sm_settings_rules_build_add_filtered(&b, bundle_id, value, action, workspace)) {
        return NO;
    }
    return sm_settings_buf_send(&b) ? YES : NO;
}

static SmSettingsRule *sm_rules_test_read_rule(SmReader *r, bool *ok) {
    SmSettingsRule *rule = [[SmSettingsRule alloc] init];
    rule.index = sm_read_u32_ok(r, ok);
    rule.bundleId = sm_read_opt_nsstring_ok(r, ok);
    rule.exactTitle = sm_read_opt_nsstring_ok(r, ok);
    rule.titleContains = sm_read_opt_nsstring_ok(r, ok);
    rule.action = sm_read_u8_ok(r, ok);
    rule.workspace = sm_read_u8_ok(r, ok);
    return rule;
}

static int32_t sm_rules_test_copy_action(SmBuf *b, uint8_t *out, uint64_t out_cap, uint64_t *out_len) {
    if (b->oom || b->len == 0u || b->len > SM_EVENT_MAX_PAYLOAD) {
        sm_buf_free(b);
        return SM_ERR_FAILED;
    }
    if (out_len != NULL) {
        *out_len = (uint64_t)b->len;
    }
    if (out == NULL || out_cap < (uint64_t)b->len) {
        sm_buf_free(b);
        return SM_ERR_BUFFER_TOO_SMALL;
    }
    if (b->data != NULL && b->len > 0u) {
        memcpy(out, b->data, b->len);
    }
    sm_buf_free(b);
    return 1;
}

SM_TEST_HOOK int32_t spaceman_mac_test_settings_rules(
    uint8_t mode,
    const uint8_t *payload, uint64_t payload_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (payload == NULL && payload_len > 0u) {
        return SM_ERR_INVALID;
    }
    @autoreleasepool {
        SmReader r;
        sm_reader_init(&r, payload, (size_t)payload_len);
        bool ok = true;
        if (mode == 0u) {
            uint16_t count = sm_read_u16_ok(&r, &ok);
            if (!ok || count > SM_SETTINGS_MAX_RULES) {
                return SM_ERR_INVALID;
            }
            NSMutableArray<SmSettingsRule *> *rules = [[NSMutableArray alloc] initWithCapacity:count];
            for (uint16_t i = 0u; ok && i < count; i++) {
                [rules addObject:sm_rules_test_read_rule(&r, &ok)];
            }
            bool has_editing = sm_read_bool_ok(&r, &ok);
            SmSettingsRule *editing = nil;
            if (ok && has_editing) {
                uint32_t editing_index = sm_read_u32_ok(&r, &ok);
                if (ok) {
                    for (SmSettingsRule *cand in rules) {
                        if (cand.index == editing_index) {
                            editing = cand;
                            break;
                        }
                    }
                    if (editing == nil) {
                        ok = false;
                    }
                }
            }
            NSString *bundle_id = sm_read_opt_nsstring_ok(&r, &ok);
            NSString *value = sm_read_nsstring_ok(&r, &ok);
            if (!ok || sm_reader_remaining(&r) != 0u) {
                return SM_ERR_INVALID;
            }
            SmSettingsModel *model = [[SmSettingsModel alloc] init];
            model.rules = rules;
            return sm_settings_rules_duplicate(model, editing, bundle_id, value) ? 1 : 0;
        }
        if (mode == 1u) {
            uint64_t revision = sm_read_u64_ok(&r, &ok);
            bool has_rule = sm_read_bool_ok(&r, &ok);
            SmSettingsRule *rule = (ok && has_rule) ? sm_rules_test_read_rule(&r, &ok) : nil;
            NSString *value = sm_read_nsstring_ok(&r, &ok);
            if (!ok || sm_reader_remaining(&r) != 0u) {
                return SM_ERR_INVALID;
            }
            SmSettingsModel *model = [[SmSettingsModel alloc] init];
            model.rulesRevision = revision;
            SmBuf b;
            memset(&b, 0, sizeof(b));
            BOOL has_action = NO;
            (void)sm_settings_rules_build_commit_filter(&b, model, rule, value, &has_action);
            if (!has_action) {
                return 0;
            }
            return sm_rules_test_copy_action(&b, out, out_cap, out_len);
        }
        if (mode == 2u) {
            NSString *bundle_id = sm_read_nsstring_ok(&r, &ok);
            NSString *value = sm_read_nsstring_ok(&r, &ok);
            uint8_t action = sm_read_u8_ok(&r, &ok);
            uint8_t workspace = sm_read_u8_ok(&r, &ok);
            if (!ok || sm_reader_remaining(&r) != 0u) {
                return SM_ERR_INVALID;
            }
            SmBuf b;
            memset(&b, 0, sizeof(b));
            if (!sm_settings_rules_build_add_filtered(&b, bundle_id, value, action, workspace)) {
                return 0;
            }
            return sm_rules_test_copy_action(&b, out, out_cap, out_len);
        }
        return SM_ERR_INVALID;
    }
}

/* `fg` flattened over the opaque `bg`. */
static SmDrawColor sm_flatten(SmDrawColor fg, SmDrawColor bg) {
    CGFloat t = fg.a;
    fg.a = 1.0;
    return sm_draw_mix(bg, fg, t);
}

/* `backing` is the opaque color behind the icon: it cuts the filter dot out of the artwork. */
static void sm_draw_rule_icon(
    CGContextRef ctx, SmSettingsRule *rule, NSRect r, SmSettingsPalette pal, SmDrawColor backing, CGFloat alpha
) {
    if (rule.bundleId.length > 0) {
        sm_settings_draw_bundle_icon(ctx, rule.bundleId, r, pal, alpha);
    } else {
        NSRect body = NSInsetRect(r, r.size.width * SM_DS_ICON_MARGIN, r.size.width * SM_DS_ICON_MARGIN);
        CGFloat radius = body.size.width * 0.2237;
        sm_settings_gradient_round(ctx, body, radius, sm_settings_alpha(pal.button_top, alpha), sm_settings_alpha(pal.button_bottom, alpha));
        sm_settings_rim(ctx, body, radius, sm_settings_alpha(pal.bezel_rim_top, alpha), sm_settings_alpha(pal.bezel_rim_bottom, alpha));
        sm_settings_symbol(ctx, @"textformat", NSInsetRect(body, 2.0, 2.0), body.size.width * 0.5, NSFontWeightSemibold,
            sm_settings_alpha(pal.label_secondary, alpha));
    }
    if (sm_rule_is_filtered(rule)) {
        CGFloat d = fmax(round(r.size.width * 0.27), 5.0);
        CGFloat cx = NSMaxX(r) - d * 0.45;
        CGFloat cy = r.origin.y + d * 0.45;
        sm_settings_dot(ctx, cx, cy, d + 3.0, sm_settings_alpha(backing, alpha));
        sm_settings_dot(ctx, cx, cy, d, sm_settings_alpha(pal.accent, alpha));
    }
}

/* ------------------------------------------------------------------------- */
/* Menus                                                                     */
/* ------------------------------------------------------------------------- */

/* One behavior choice. It keeps the rule's workspace and is checked while it applies. */
static NSMenuItem *sm_rule_behavior_item(
    SmSettingsPaneView *v, SmSettingsModel *m, SmSettingsRule *rule, NSString *title, uint8_t action
) {
    NSMenuItem *item = sm_settings_menu_item(title, ^(SmSettingsPaneView *pv) {
        SM_SETTINGS_UNUSED(pv);
        if (action != rule.action) {
            (void)sm_emit_update_rule(m, rule, action, rule.workspace);
        }
    }, v);
    item.state = action == rule.action ? NSControlStateValueOn : NSControlStateValueOff;
    return item;
}

/* Every action pairs `rule` with `m`, the snapshot it came from (never a newer model). */
static NSMenu *sm_build_rule_menu(SmSettingsPaneView *v, SmSettingsModel *m, SmSettingsRule *rule) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Rule"];
    [menu addItem:sm_settings_menu_header(sm_rule_tooltip(rule))];
    if (rule.bundleId.length > 0 && rule.exactTitle.length == 0) {
        NSString *title = rule.titleContains.length > 0 ? @"Edit title filter…" : @"Title contains…";
        [menu addItem:sm_settings_menu_item(title, ^(SmSettingsPaneView *pv) {
            [pv.root openFilterForRule:rule];
        }, v)];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    BOOL routed = rule.workspace != 0u;
    if (routed) {
        [menu addItem:sm_rule_behavior_item(v, m, rule, @"Use global defaults", (uint8_t)SM_SETTINGS_RULE_ROUTE)];
    }
    [menu addItem:sm_rule_behavior_item(v, m, rule, @"Auto · classify by window", (uint8_t)SM_SETTINGS_RULE_AUTO)];
    [menu addItem:sm_rule_behavior_item(v, m, rule, @"Tile", (uint8_t)SM_SETTINGS_RULE_TILE)];
    [menu addItem:sm_rule_behavior_item(v, m, rule, @"Float", (uint8_t)SM_SETTINGS_RULE_FLOAT)];
    if (!routed) {
        [menu addItem:sm_rule_behavior_item(v, m, rule, @"Pin on all workspaces", (uint8_t)SM_SETTINGS_RULE_PIN)];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenu *sub = [[NSMenu alloc] initWithTitle:@"Move to workspace"];
    for (SmSettingsWorkspace *ws in m.workspaces) {
        if (ws.raw == rule.workspace) {
            continue;
        }
        uint8_t raw = ws.raw;
        [sub addItem:sm_settings_menu_item([NSString stringWithFormat:@"Workspace %@", ws.label], ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            (void)sm_settings_rules_assign_workspace(m, rule, raw);
        }, v)];
    }
    if (sub.numberOfItems > 0) {
        NSMenuItem *moveItem = [[NSMenuItem alloc] initWithTitle:@"Move to workspace" action:NULL keyEquivalent:@""];
        moveItem.submenu = sub;
        [menu addItem:moveItem];
    }
    if (routed && sm_rule_workspace_optional(rule.action)) {
        [menu addItem:sm_settings_menu_item(@"Remove workspace", ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            (void)sm_emit_update_rule(m, rule, rule.action, 0u);
        }, v)];
    }
    if (routed && !sm_rule_is_filtered(rule)) {
        NSMenuItem *every = sm_settings_menu_item(@"Route all new windows", ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            (void)sm_emit_rule_command((uint8_t)SM_SETTINGS_CMD_TOGGLE_RULE_WINDOWS, m, rule);
        }, v);
        every.state = rule.everyWindow ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:every];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:sm_settings_menu_item(@"Remove rule", ^(SmSettingsPaneView *pv) {
        SM_SETTINGS_UNUSED(pv);
        (void)sm_emit_rule_command((uint8_t)SM_SETTINGS_CMD_REMOVE_RULE, m, rule);
    }, v)];
    return menu;
}

static void sm_rule_context_menu(SmSettingsPaneView *v, SmSettingsModel *m, SmSettingsRule *rule, NSRect anchor) {
    [v popUpMenu:sm_build_rule_menu(v, m, rule) inRect:anchor];
}

static void sm_rules_overflow_menu(
    SmSettingsPaneView *v, SmSettingsModel *m, NSString *ws_label, NSArray<SmSettingsRule *> *overflow, NSRect anchor
) {
    if (overflow.count == 0 || v.model.rulesRevision != m.rulesRevision) {
        return;
    }
    NSString *header = [NSString stringWithFormat:@"Workspace %@ · %lu more", ws_label, (unsigned long)overflow.count];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:header];
    [menu addItem:sm_settings_menu_header(header)];
    for (SmSettingsRule *rule in overflow) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:sm_rule_tooltip(rule) action:NULL keyEquivalent:@""];
        item.image = sm_settings_menu_icon(rule.bundleId);
        item.submenu = sm_build_rule_menu(v, m, rule);
        [menu addItem:item];
    }
    [v popUpMenu:menu inRect:anchor];
}

static NSString *sm_rules_overflow_tooltip(NSArray<SmSettingsRule *> *overflow) {
    NSMutableArray<NSString *> *names = [[NSMutableArray alloc] init];
    NSUInteger cap = MIN(overflow.count, (NSUInteger)8);
    for (NSUInteger i = 0; i < cap; i++) {
        [names addObject:sm_settings_rule_app_name(overflow[i])];
    }
    if (overflow.count > cap) {
        [names addObject:[NSString stringWithFormat:@"+%lu more", (unsigned long)(overflow.count - cap)]];
    }
    return [names componentsJoinedByString:@", "];
}

/* Running apps menu: `ws == 0` floats the pick, otherwise routes it to `ws`. */
static void sm_rules_add_menu(SmSettingsPaneView *v, uint8_t ws, NSRect anchor) {
    SmSettingsModel *m = v.model;
    NSString *header = ws == 0 ? @"Float an app"
                               : [NSString stringWithFormat:@"Add to Workspace %@", [m labelForWorkspace:ws]];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:header];
    [menu addItem:sm_settings_menu_header(header)];
    NSArray<NSRunningApplication *> *apps = [v runningRegularApps];
    for (NSRunningApplication *app in apps) {
        NSString *bundle = [app.bundleIdentifier copy];
        BOOL ruled = sm_has_any_rule(m, bundle);
        NSString *name = app.localizedName.length > 0 ? app.localizedName : sm_settings_app_name(bundle);
        NSString *title = ruled ? [name stringByAppendingString:@"…"] : name;
        uint8_t action = ws == 0 ? (uint8_t)SM_SETTINGS_RULE_FLOAT : (uint8_t)SM_SETTINGS_RULE_ROUTE;
        NSMenuItem *item = sm_settings_menu_item(title, ^(SmSettingsPaneView *pv) {
            if (sm_has_any_rule(pv.model, bundle)) {
                /* Already has a rule: ask which windows this rule covers. */
                [pv.root openFilterToAddBundle:bundle action:action workspace:ws];
            } else {
                (void)sm_emit_add_rule(bundle, nil, action, ws);
            }
        }, v);
        item.image = sm_settings_menu_icon(bundle);
        if (ruled) {
            item.toolTip = @"Adds a rule for windows whose title contains some text";
        }
        [menu addItem:item];
    }
    if (apps.count == 0) {
        [menu addItem:sm_settings_menu_header(@"No apps running")];
    }
    [v popUpMenu:menu inRect:anchor];
}

/* ------------------------------------------------------------------------- */
/* Drag & drop                                                               */
/* ------------------------------------------------------------------------- */

static NSInteger sm_rules_drop_at(SmSettingsPaneView *v, NSPoint p) {
    for (NSNumber *key in v.dropRects) {
        if (NSMouseInRect(p, v.dropRects[key].rectValue, YES)) {
            return key.integerValue;
        }
    }
    return -1;
}

static SmSettingsDragBlock sm_rule_drag_block(SmSettingsModel *model, SmSettingsRule *rule, NSRect anchor) {
    NSInteger index = (NSInteger)rule.index;
    return ^(SmSettingsPaneView *pv, NSPoint p, NSInteger phase) {
        if (phase == 0) {
            pv.dragRule = index;
            pv.dragOrigin = p;
            pv.dragPoint = p;
            pv.dragging = NO;
            pv.dropTarget = -1;
            return;
        }
        if (phase == 1) {
            if (!pv.dragging && hypot(p.x - pv.dragOrigin.x, p.y - pv.dragOrigin.y) > SM_DS_DRAG_SLOP) {
                pv.dragging = YES;
            }
            if (pv.dragging) {
                pv.dragPoint = p;
                pv.dropTarget = sm_rules_drop_at(pv, p);
                NSEvent *currentEvent = [NSApp currentEvent];
                if (currentEvent != nil) {
                    [pv autoscroll:currentEvent];
                }
                [pv setNeedsDisplay:YES];
            }
            return;
        }
        BOOL wasDragging = pv.dragging;
        NSInteger target = pv.dropTarget;
        pv.dragging = NO;
        pv.dragRule = -1;
        pv.dropTarget = -1;
        [pv setNeedsDisplay:YES];
        if (phase == 3) {
            return;
        }
        SmSettingsModel *m = model;
        SmSettingsRule *current = sm_rule_for_index(m, index);
        if (current == nil) {
            return;
        }
        if (!wasDragging) {
            /* A model adopted on release may have renumbered the rules: no menu for a stale snapshot. */
            if (pv.model.rulesRevision != m.rulesRevision) {
                return;
            }
            sm_rule_context_menu(pv, m, current, anchor);
            return;
        }
        if (target == SM_SETTINGS_DROP_FLOATING) {
            /* Dropping a rule here clears its workspace. A plain route has no other behavior,
             * so it floats; chips dropped back on their own card stay as they are. */
            if (current.workspace != 0u) {
                uint8_t action = sm_rule_workspace_optional(current.action)
                    ? current.action : (uint8_t)SM_SETTINGS_RULE_FLOAT;
                (void)sm_emit_update_rule(m, current, action, 0u);
            }
        } else if (target > 0 && target <= (NSInteger)SM_WORKSPACE_MAX) {
            if (current.workspace != (uint8_t)target) {
                (void)sm_settings_rules_assign_workspace(m, current, (uint8_t)target);
            }
        }
    };
}

void sm_settings_rules_draw_drag(SmSettingsPaneView *v, CGContextRef ctx) {
    if (!v.dragging || v.dragRule < 0) {
        return;
    }
    SmSettingsRule *rule = sm_rule_for_index(v.model, v.dragRule);
    if (rule == nil) {
        return;
    }
    CGFloat size = 32.0;
    NSRect r = NSMakeRect(v.dragPoint.x - size / 2.0, v.dragPoint.y - size / 2.0 - 2.0, size, size);
    sm_settings_glow(ctx, NSInsetRect(r, 3.0, 3.0), 6.0, 5.0, 12.0, sm_draw_black(0.40), v.shadowScale);
    sm_draw_rule_icon(ctx, rule, r, v.pal, v.pal.page_bg, 1.0);
}

static void sm_register_rule_hit(SmSettingsPaneView *v, SmSettingsRule *rule, NSRect r) {
    NSString *key = [NSString stringWithFormat:@"rule.%u", rule.index];
    SmSettingsHit *hit = [v addHit:r key:key click:nil];
    SmSettingsModel *model = v.model;
    hit.drag = sm_rule_drag_block(model, rule, r);
    hit.tooltip = sm_rule_tooltip(rule);
    hit.rightClick = ^(SmSettingsPaneView *pv) {
        sm_rule_context_menu(pv, model, rule, r);
    };
}

/* ------------------------------------------------------------------------- */
/* Rules pane                                                                */
/* ------------------------------------------------------------------------- */

/* How one tile packs its app icons. */
typedef struct SmTileIcons {
    CGFloat size;
    CGFloat gap;
    CGFloat top;
    NSUInteger per_row;
    NSUInteger shown; /* icons drawn; the rest fold into a "+N" chip in the next slot */
} SmTileIcons;

/* Packs icons so their artwork, not its transparent border, meets the tile's padding. */
static SmTileIcons sm_tile_pack(NSUInteger count, CGFloat inner_w, CGFloat size, CGFloat gap, NSUInteger max_rows) {
    SmTileIcons icons = { size, gap, 0.0, 1u, count };
    CGFloat border = size * SM_DS_ICON_MARGIN;
    icons.per_row = (NSUInteger)fmax(1.0, floor((inner_w + border * 2.0 + gap + 0.01) / (size + gap)));
    NSUInteger slots = icons.per_row * max_rows;
    if (count > slots) {
        icons.shown = slots - 1u;
    }
    NSUInteger rows = MAX((MIN(count, slots) + icons.per_row - 1u) / icons.per_row, (NSUInteger)1);
    CGFloat top = SM_RULES_TILE_H - SM_RULES_TILE_PAD + border - (size + gap) * (CGFloat)rows + gap;
    icons.top = floor(top * 2.0) / 2.0;
    return icons;
}

/* Large icons while they fit one row, then up to two rows of smaller ones. */
static SmTileIcons sm_tile_icons(NSUInteger count, CGFloat inner_w) {
    SmTileIcons large = sm_tile_pack(count, inner_w, 28.0, 2.0, 1u);
    return count <= large.per_row ? large : sm_tile_pack(count, inner_w, 22.0, 0.0, 2u);
}

static NSRect sm_tile_icon_rect(NSRect tile, SmTileIcons icons, NSUInteger slot) {
    CGFloat step = icons.size + icons.gap;
    CGFloat x = tile.origin.x + SM_RULES_TILE_PAD - icons.size * SM_DS_ICON_MARGIN;
    return NSMakeRect(x + step * (CGFloat)(slot % icons.per_row), tile.origin.y + icons.top + step * (CGFloat)(slot / icons.per_row),
        icons.size, icons.size);
}

static NSFont *sm_tile_overflow_font(NSString *extra) {
    return sm_settings_tabular_font(extra.length >= 3 ? 8.0 : 9.5, NSFontWeightSemibold);
}

static NSRect sm_tile_overflow_rect(NSRect tile, SmTileIcons icons, NSUInteger slot, NSString *extra) {
    CGFloat border = icons.size * SM_DS_ICON_MARGIN;
    NSRect chip = NSInsetRect(sm_tile_icon_rect(tile, icons, slot), border, border);
    CGFloat needW = ceil(sm_draw_text_width(extra, sm_tile_overflow_font(extra))) + 4.0;
    CGFloat maxW = fmax(chip.size.width, NSMaxX(tile) - 6.0 - chip.origin.x);
    chip.size.width = fmin(fmax(chip.size.width, needW), maxW);
    return chip;
}

static void sm_build_workspace_map(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    NSArray<SmSettingsWorkspace *> *workspaces = m.workspaces;
    if (workspaces.count == 0) {
        return;
    }
    NSUInteger cols = 5;
    NSUInteger rows = (workspaces.count + cols - 1) / cols;
    CGFloat tileW = floor((v.columnW - SM_RULES_TILE_GAP * (CGFloat)(cols - 1)) / (CGFloat)cols);
    CGFloat gridH = SM_RULES_TILE_H * (CGFloat)rows + SM_RULES_TILE_GAP * (CGFloat)(rows - 1);

    NSString *title = @"Apps by workspace";
    CGFloat top = sm_b_begin_card(v, title);
    sm_b_section_caption(v, top, title, @"Drag to move · right-click for options");
    NSRect grid = sm_b_row(v, gridH);
    sm_b_anchor(v, @"rules", NSMakeRect(grid.origin.x, grid.origin.y, grid.size.width, SM_RULES_TILE_H));

    for (NSUInteger i = 0; i < workspaces.count; i++) {
        SmSettingsWorkspace *ws = workspaces[i];
        NSRect tile = NSMakeRect(
            grid.origin.x + (tileW + SM_RULES_TILE_GAP) * (CGFloat)(i % cols),
            grid.origin.y + (SM_RULES_TILE_H + SM_RULES_TILE_GAP) * (CGFloat)(i / cols), tileW, SM_RULES_TILE_H
        );
        uint8_t raw = ws.raw;
        v.dropRects[@(raw)] = [NSValue valueWithRect:tile];
        NSMutableArray<SmSettingsRule *> *routed = [[NSMutableArray alloc] init];
        for (SmSettingsRule *rule in m.rules) {
            if (rule.workspace == raw) {
                [routed addObject:rule];
            }
        }
        SmTileIcons icons = sm_tile_icons(routed.count, tileW - SM_RULES_TILE_PAD * 2.0);
        NSArray<SmSettingsRule *> *shown = [routed subarrayWithRange:NSMakeRange(0, icons.shown)];
        NSUInteger hidden = routed.count > icons.shown ? routed.count - icons.shown : 0u;
        NSArray<SmSettingsRule *> *overflow = hidden == 0u
            ? nil
            : [routed subarrayWithRange:NSMakeRange(icons.shown, hidden)];
        NSString *extra = hidden == 0u ? nil
            : (hidden > 99u ? @"99+" : [NSString stringWithFormat:@"+%lu", (unsigned long)hidden]);
        NSRect extraChip = extra != nil ? sm_tile_overflow_rect(tile, icons, shown.count, extra) : NSZeroRect;
        NSString *tileKey = [NSString stringWithFormat:@"tile.%u", raw];
        NSString *extraKey = [NSString stringWithFormat:@"tilemore.%u", raw];
        NSString *addKey = [NSString stringWithFormat:@"tileadd.%u", raw];
        NSString *label = ws.label;
        NSString *hint = ws.switchHint;
        BOOL active = ws.isActive;
        NSRect plus = NSMakeRect(NSMaxX(tile) - 27.0, tile.origin.y + 5.0, 22.0, 22.0);

        [v addHit:tile key:tileKey click:nil];
        [v addNode:tile draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
            SmSettingsPalette pal = pv.pal;
            BOOL isDrop = pv.dragging && pv.dropTarget == (NSInteger)raw;
            BOOL hovered = [pv pointerIn:tile];
            /* Occupied tiles are raised cards; empty ones stay close to the page. */
            BOOL quiet = shown.count == 0 && !active && !isDrop;
            SmDrawColor fill = quiet ? sm_draw_mix(pal.page_bg, pal.group_bg, 0.45) : pal.group_bg;
            if (active) {
                fill = sm_flatten(sm_settings_alpha(pal.accent, pal.is_light ? 0.07 : 0.13), fill);
            }
            if (isDrop) {
                fill = sm_flatten(sm_settings_alpha(pal.accent, pal.is_light ? 0.12 : 0.20), fill);
            } else if (hovered) {
                fill = sm_flatten(pal.wash_hover, fill);
            }
            if (!quiet) {
                sm_settings_shadow(ctx, tile, SM_DS_R_CARD, 1.0, 3.0, pal.card_shadow, pv.shadowScale);
            }
            sm_settings_fill_round(ctx, tile, SM_DS_R_CARD, fill);
            if (isDrop) {
                sm_settings_stroke_inside(ctx, tile, SM_DS_R_CARD, 1.5, pal.accent);
            } else if (active) {
                sm_settings_rim(ctx, tile, SM_DS_R_CARD, sm_settings_alpha(pal.accent_ink, 0.55), sm_settings_alpha(pal.accent_ink, 0.28));
            } else {
                CGFloat a = quiet ? 0.7 : 1.0;
                sm_settings_rim(ctx, tile, SM_DS_R_CARD, sm_settings_alpha(pal.card_rim_top, a), sm_settings_alpha(pal.card_rim_bottom, a));
            }
            NSFont *numberFont = sm_settings_tabular_font(13.0, NSFontWeightSemibold);
            NSRect head = NSMakeRect(tile.origin.x + SM_RULES_TILE_PAD, tile.origin.y + 7.0, tile.size.width - SM_RULES_TILE_PAD * 2.0, 18.0);
            CGFloat labelMaxW = hovered ? fmax(plus.origin.x - 4.0 - head.origin.x, 0.0) : head.size.width;
            CGFloat labelW = fmin(ceil(sm_draw_text_width(label, numberFont)), labelMaxW);
            sm_settings_text(label, numberFont, active ? pal.accent_ink : (quiet ? pal.label_secondary : pal.label_primary),
                NSMakeRect(head.origin.x, head.origin.y, labelMaxW, head.size.height), SmSettingsAlignLeft);
            CGFloat leftEnd = head.origin.x + labelW;
            if (active && leftEnd + 10.0 <= head.origin.x + labelMaxW) {
                sm_settings_dot(ctx, leftEnd + 7.5, NSMidY(head), 5.0, pal.accent_ink);
                leftEnd += 10.0;
            }
            if (hovered) {
                sm_settings_draw_button(ctx, plus, @"plus", @"", SmSettingsButtonStandard, [pv interact:addKey], pal, pv.shadowScale);
            } else {
                CGFloat hintX = leftEnd + 6.0;
                CGFloat hintW = NSMaxX(head) - hintX;
                if (hintW >= 12.0) {
                    sm_settings_text(hint, sm_settings_tabular_font(11.0, NSFontWeightRegular), pal.label_tertiary,
                        NSMakeRect(hintX, head.origin.y, hintW, head.size.height), SmSettingsAlignRight);
                }
            }
            for (NSUInteger s = 0; s < shown.count; s++) {
                BOOL lifted = pv.dragging && pv.dragRule == (NSInteger)shown[s].index;
                sm_draw_rule_icon(ctx, shown[s], sm_tile_icon_rect(tile, icons, s), pal, fill, lifted ? 0.3 : 1.0);
            }
            if (extra != nil) {
                SmSettingsInteract fx = [pv interact:extraKey];
                SmDrawColor chipFill = sm_flatten(sm_settings_wash(pal, fx), sm_flatten(pal.tonal, fill));
                SmDrawColor chipInk = fx == SmSettingsInteractIdle ? pal.label_secondary : pal.label_primary;
                sm_settings_round(ctx, extraChip, 5.0, chipFill, pal.row_sep);
                sm_settings_text(extra, sm_tile_overflow_font(extra), chipInk, NSInsetRect(extraChip, 1.5, 0.0),
                    SmSettingsAlignCenter);
            }
        }];
        for (NSUInteger s = 0; s < shown.count; s++) {
            sm_register_rule_hit(v, shown[s], sm_tile_icon_rect(tile, icons, s));
        }
        if (overflow != nil) {
            SmSettingsModel *snapshot = m;
            SmSettingsHit *extraHit = [v addHit:NSInsetRect(extraChip, -1.5, -1.5) key:extraKey click:^(SmSettingsPaneView *pv) {
                sm_rules_overflow_menu(pv, snapshot, label, overflow, extraChip);
            }];
            extraHit.rightClick = ^(SmSettingsPaneView *pv) {
                sm_rules_overflow_menu(pv, snapshot, label, overflow, extraChip);
            };
            extraHit.tooltip = sm_rules_overflow_tooltip(overflow);
        }
        SmSettingsHit *addHit = [v addHit:plus key:addKey click:^(SmSettingsPaneView *pv) {
            /* The + only shows on hover: ignore a first-mouse click that lands on it unseen. */
            if (!pv.pointerWasInside) {
                return;
            }
            sm_rules_add_menu(pv, raw, plus);
        }];
        addHit.tooltip = @"Add an app";
    }
    sm_b_end_plain(v);
}

/* Secondary chip text: the action tag plus the title matcher that tells rules apart. */
static NSString *sm_chip_tag(SmSettingsRule *rule) {
    NSString *tag = sm_settings_rule_behavior(rule.action);
    if (rule.bundleId.length > 0) {
        NSString *matcher = nil;
        if (rule.exactTitle.length > 0) {
            matcher = [NSString stringWithFormat:@"= “%@”", rule.exactTitle];
        } else if (rule.titleContains.length > 0) {
            matcher = [NSString stringWithFormat:@"“%@”", rule.titleContains];
        }
        if (matcher != nil) {
            tag = tag != nil ? [NSString stringWithFormat:@"%@ · %@", tag, matcher] : matcher;
        }
    }
    return tag;
}

#define SM_CHIP_PAD   5.0
#define SM_CHIP_ICON  18.0
#define SM_CHIP_GAP   6.0

/* Recessed tray with a dashed edge; lights up while a dragged app can land in it. */
static void sm_draw_drop_zone(CGContextRef ctx, NSRect box, BOOL lit, SmSettingsPalette pal) {
    SmDrawColor fill = lit ? sm_settings_alpha(pal.accent, pal.is_light ? 0.08 : 0.14) : sm_settings_alpha(pal.control_well, 0.5);
    sm_settings_fill_round(ctx, box, SM_DS_R_CARD, fill);
    CGPathRef path = sm_settings_create_round_path(NSInsetRect(box, 0.5, 0.5), SM_DS_R_CARD - 0.5);
    if (path == NULL) {
        return;
    }
    const CGFloat dash[2] = { 4.0, 3.5 };
    CGContextSaveGState(ctx);
    CGContextSetLineDash(ctx, 0.0, dash, 2);
    CGContextSetLineWidth(ctx, lit ? 1.5 : 1.0);
    sm_draw_set_stroke(ctx, lit ? pal.accent : sm_settings_alpha(pal.row_sep, 1.8));
    CGContextAddPath(ctx, path);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
    CGPathRelease(path);
}

static void sm_draw_rule_chip(
    CGContextRef ctx, SmSettingsRule *rule, NSRect f, SmSettingsInteract fx, SmSettingsPalette pal, CGFloat scale
) {
    sm_settings_draw_bezel(ctx, f, f.size.height / 2.0, fx, pal, scale);
    NSRect icon = NSMakeRect(f.origin.x + SM_CHIP_PAD, NSMidY(f) - SM_CHIP_ICON / 2.0, SM_CHIP_ICON, SM_CHIP_ICON);
    sm_draw_rule_icon(ctx, rule, icon, pal, sm_draw_mix(pal.button_top, pal.button_bottom, 0.3), 1.0);
    NSString *name = sm_settings_rule_app_name(rule);
    NSFont *font = sm_settings_font(12.0, NSFontWeightMedium);
    CGFloat x = NSMaxX(icon) + SM_CHIP_GAP;
    CGFloat w = fmin(ceil(sm_draw_text_width(name, font)), NSMaxX(f) - 10.0 - x);
    sm_settings_text(name, font, pal.label_primary, NSMakeRect(x, f.origin.y, w + 1.0, f.size.height), SmSettingsAlignLeft);
    x += w + SM_CHIP_GAP;
    NSString *tag = sm_chip_tag(rule);
    NSRect pill = NSMakeRect(x, NSMidY(f) - SM_DS_BADGE_H / 2.0, NSMaxX(f) - SM_CHIP_PAD - x, SM_DS_BADGE_H);
    if (tag.length > 0 && pill.size.width + 0.5 >= fmin(sm_settings_badge_w(nil, tag), 28.0)) {
        sm_settings_draw_badge(ctx, pill, nil, tag, pal.label_secondary, pal.tonal, sm_settings_alpha(pal.row_sep, 0.0));
    }
}

/* An app-wide Tile override of a default-float app shows in the Floating by default card. */
static BOOL sm_is_default_float_tile(SmSettingsModel *m, SmSettingsRule *rule) {
    if (rule.action != SM_SETTINGS_RULE_TILE || rule.bundleId.length == 0 || sm_rule_is_filtered(rule)) {
        return NO;
    }
    for (SmSettingsDefaultFloat *entry in m.defaultFloats) {
        if ([entry.bundleId caseInsensitiveCompare:rule.bundleId] == NSOrderedSame) {
            return YES;
        }
    }
    return NO;
}

static void sm_build_floating_card(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    NSMutableArray<SmSettingsRule *> *chips = [[NSMutableArray alloc] init];
    for (SmSettingsRule *rule in m.rules) {
        if (rule.workspace != 0u || sm_is_default_float_tile(m, rule)) {
            continue;
        }
        [chips addObject:rule];
    }

    NSString *title = @"No fixed workspace";
    CGFloat top = sm_b_begin_card(v, title);
    sm_b_section_caption(v, top, title, @"Right-click a rule to change its behavior");
    CGFloat innerX = v.columnX + SM_RULES_ZONE_PAD;
    CGFloat innerW = v.columnW - SM_RULES_ZONE_PAD * 2.0;
    NSFont *nameFont = sm_settings_font(12.0, NSFontWeightMedium);

    /* Flow layout for chips plus a trailing Add button. */
    NSMutableArray<NSValue *> *frames = [[NSMutableArray alloc] init];
    CGFloat x = innerX;
    CGFloat y = top + SM_RULES_ZONE_PAD;
    for (SmSettingsRule *rule in chips) {
        NSString *tag = sm_chip_tag(rule);
        CGFloat w = SM_CHIP_PAD + SM_CHIP_ICON + SM_CHIP_GAP + ceil(sm_draw_text_width(sm_settings_rule_app_name(rule), nameFont)) + 10.0;
        if (tag.length > 0) {
            /* The tag pill hugs the chip's rounded end. */
            w += SM_CHIP_GAP + sm_settings_badge_w(nil, tag) - 10.0 + SM_CHIP_PAD;
        }
        w = fmin(ceil(w), innerW);
        if (x + w > innerX + innerW + 0.5 && x > innerX) {
            x = innerX;
            y += SM_RULES_CHIP_H + 8.0;
        }
        [frames addObject:[NSValue valueWithRect:NSMakeRect(x, y, w, SM_RULES_CHIP_H)]];
        x += w + 8.0;
    }
    BOOL empty = chips.count == 0;
    CGFloat addW = sm_settings_button_w(@"plus", @"Add app");
    if (x + addW > innerX + innerW + 0.5 && x > innerX) {
        x = innerX;
        y += SM_RULES_CHIP_H + 8.0;
    }
    NSRect box = sm_b_row(v, y + SM_RULES_CHIP_H + SM_RULES_ZONE_PAD - top);
    v.dropRects[@(SM_SETTINGS_DROP_FLOATING)] = [NSValue valueWithRect:box];
    sm_b_anchor(v, @"rules-floating", box);
    /* With no chips the Add button sits on the right, leaving room for its hover wash inside the dashed edge. */
    NSRect add = NSMakeRect(empty ? innerX + innerW - addW + 4.0 : x, y + (SM_RULES_CHIP_H - SM_DS_BUTTON_H) / 2.0, addW, SM_DS_BUTTON_H);

    NSArray<SmSettingsRule *> *chipRules = [chips copy];
    NSArray<NSValue *> *chipFrames = [frames copy];
    [v addNode:box draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        BOOL isDrop = pv.dragging && pv.dropTarget == SM_SETTINGS_DROP_FLOATING;
        sm_draw_drop_zone(ctx, box, isDrop, pal);
        for (NSUInteger i = 0; i < chipRules.count; i++) {
            SmSettingsRule *rule = chipRules[i];
            NSRect f = chipFrames[i].rectValue;
            BOOL lifted = pv.dragging && pv.dragRule == (NSInteger)rule.index;
            CGContextSaveGState(ctx);
            if (lifted) {
                /* Fade the chip as one layer so its fill, icon and text don't show through. */
                CGContextSetAlpha(ctx, 0.35);
                CGContextBeginTransparencyLayerWithRect(ctx, NSRectToCGRect(NSInsetRect(f, -4.0, -4.0)), NULL);
            }
            sm_draw_rule_chip(ctx, rule, f, [pv interact:[NSString stringWithFormat:@"rule.%u", rule.index]], pal, pv.shadowScale);
            if (lifted) {
                CGContextEndTransparencyLayer(ctx);
            }
            CGContextRestoreGState(ctx);
        }
        if (empty) {
            sm_settings_text(isDrop ? @"Drop to float" : @"Drag an app here to float it", sm_settings_font(12.0, NSFontWeightRegular),
                isDrop ? pal.accent_ink : pal.label_secondary,
                NSMakeRect(innerX + 2.0, box.origin.y, add.origin.x - innerX - 14.0, box.size.height), SmSettingsAlignLeft);
        }
    }];
    for (NSUInteger i = 0; i < chipRules.count; i++) {
        sm_register_rule_hit(v, chipRules[i], chipFrames[i].rectValue);
    }
    sm_b_button(v, add, @"rules.float.add", @"plus", @"Add app", SmSettingsButtonQuiet, ^(SmSettingsPaneView *pv) {
        sm_rules_add_menu(pv, 0u, add);
    });
    sm_b_end_plain(v);
}

static NSString *sm_default_mode_label(uint8_t mode) {
    switch (mode) {
        case SM_SETTINGS_DEFAULT_TILE:
            return @"Tile";
        case SM_SETTINGS_DEFAULT_PIN:
            return @"Pin on all workspaces";
        case SM_SETTINGS_DEFAULT_OTHER:
            return @"Custom rule";
        case SM_SETTINGS_DEFAULT_FLOAT:
        default:
            return @"Float";
    }
}

static void sm_default_float_menu(SmSettingsPaneView *v, SmSettingsDefaultFloat *entry, NSRect anchor) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Default"];
    NSString *bundle = [entry.bundleId copy];
    const uint8_t modes[3] = { SM_SETTINGS_DEFAULT_FLOAT, SM_SETTINGS_DEFAULT_TILE, SM_SETTINGS_DEFAULT_PIN };
    for (int i = 0; i < 3; i++) {
        uint8_t mode = modes[i];
        NSMenuItem *item = sm_settings_menu_item(sm_default_mode_label(mode), ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            SmBuf b;
            sm_settings_build_str_u8(&b, (uint8_t)SM_SETTINGS_CMD_SET_DEFAULT_FLOAT, bundle, mode);
            sm_settings_buf_send(&b);
        }, v);
        item.state = entry.overrideMode == mode ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:item];
    }
    [v popUpMenu:menu inRect:anchor];
}

static void sm_build_default_floats(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    NSMutableArray<SmSettingsDefaultFloat *> *rows = [[NSMutableArray alloc] init];
    if (v.previewMode) {
        for (SmSettingsDefaultFloat *d in m.defaultFloats) {
            if (d.overrideMode != SM_SETTINGS_DEFAULT_FLOAT && d.overrideMode != SM_SETTINGS_DEFAULT_OTHER && rows.count < 4) {
                [rows addObject:d];
            }
        }
        NSUInteger plain = 0;
        for (SmSettingsDefaultFloat *d in m.defaultFloats) {
            if (rows.count >= 4 || plain >= 3) {
                break;
            }
            if (d.overrideMode == SM_SETTINGS_DEFAULT_FLOAT) {
                [rows addObject:d];
                plain++;
            }
        }
    } else {
        NSMutableSet<NSString *> *running = [[NSMutableSet alloc] init];
        for (NSRunningApplication *app in [v runningRegularApps]) {
            [running addObject:app.bundleIdentifier.lowercaseString];
        }
        for (SmSettingsDefaultFloat *d in m.defaultFloats) {
            /* `Other` means a custom rule already owns the app: it shows in the map or
             * the Floating card, not here. */
            if (d.overrideMode == SM_SETTINGS_DEFAULT_OTHER) {
                continue;
            }
            if (d.overrideMode != SM_SETTINGS_DEFAULT_FLOAT || [running containsObject:d.bundleId.lowercaseString]) {
                [rows addObject:d];
            }
        }
    }
    if (rows.count == 0) {
        return;
    }
    sm_b_begin_card(v, @"Floating by default");
    BOOL anchored = NO;
    for (SmSettingsDefaultFloat *d in rows) {
        NSRect row = sm_b_row(v, SM_DS_ROW_H);
        if (!anchored) {
            sm_b_anchor(v, @"rules-defaults", row);
            anchored = YES;
        }
        NSString *label = sm_default_mode_label(d.overrideMode);
        NSRect pop = sm_b_trailing(row, sm_settings_popup_w(label), SM_DS_BUTTON_H);
        NSString *key = [NSString stringWithFormat:@"default.%@", d.bundleId];
        NSString *bundle = d.bundleId;
        NSString *name = sm_settings_app_name(bundle);
        BOOL overridden = d.overrideMode != SM_SETTINGS_DEFAULT_FLOAT;
        sm_b_hover(v, row, key);
        [v addNode:row draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
            SmSettingsPalette pal = pv.pal;
            sm_settings_draw_bundle_icon(ctx, bundle, NSMakeRect(row.origin.x + SM_DS_ROW_PX - 2.0, NSMidY(row) - 10.0, 20.0, 20.0), pal, 1.0);
            CGFloat x = row.origin.x + SM_DS_ROW_PX + SM_DS_ROW_ICON_W;
            sm_settings_text(name, sm_settings_font(13.0, NSFontWeightMedium), pal.label_primary,
                NSMakeRect(x, row.origin.y, pop.origin.x - 12.0 - x, row.size.height), SmSettingsAlignLeft);
            sm_settings_draw_popup(ctx, pop, label, overridden ? pal.accent_ink : pal.label_primary, [pv interact:key], 1.0, pal,
                pv.shadowScale);
        }];
        SmSettingsDefaultFloat *entry = d;
        [v addHit:row key:key click:^(SmSettingsPaneView *pv) {
            sm_default_float_menu(pv, entry, pop);
        }];
    }
    sm_b_end_card(v);
}

void sm_settings_build_rules(SmSettingsPaneView *v) {
    sm_build_workspace_map(v);
    sm_build_floating_card(v);
    sm_build_default_floats(v);
}
