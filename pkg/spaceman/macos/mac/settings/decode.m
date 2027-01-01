/* Settings model, strict `SM_WIRE_SETTINGS` decoder, and `SM_EVENT_SETTINGS_ACTION`
 * emitters (plus their pure decode/emit test hooks).
 *
 * Privacy: the payload carries only user-authored `config.toml` matchers and display
 * metadata. Nothing here reads `config.toml`, `window-memory.json`, or live window titles,
 * and no settings content is ever logged.
 */
#include "settings/shared.h"
#include "spaceman_mac_test.h"

#include <string.h>

/* True while rendering headless previews (every emitter becomes a no-op). */
SM_SETTINGS_HIDDEN bool sm_settings_preview_emit_suppressed = false;

/* ------------------------------------------------------------------------- */
/* Model                                                                     */
/* ------------------------------------------------------------------------- */

@implementation SmSettingsDisplay
@end

@implementation SmSettingsWorkspace
@end

@implementation SmSettingsRule
@end

@implementation SmSettingsDefaultFloat
@end

@implementation SmSettingsShortcut
@end

@implementation SmSettingsLab
@end

@implementation SmSettingsActivityItem
@end

@implementation SmSettingsActivity
@end

@implementation SmSettingsModel

- (BOOL)hasFlag0:(uint8_t)mask {
    return (self.flags0 & mask) != 0;
}

- (BOOL)hasFlag1:(uint8_t)mask {
    return (self.flags1 & mask) != 0;
}

- (SmSettingsWorkspace *)workspaceForRaw:(uint8_t)raw {
    for (SmSettingsWorkspace *ws in self.workspaces) {
        if (ws.raw == raw) {
            return ws;
        }
    }
    return nil;
}

- (SmSettingsDisplay *)displayForSelector:(NSString *)selector {
    if (selector.length == 0) {
        return nil;
    }
    for (SmSettingsDisplay *d in self.displays) {
        if ([d.selector isEqualToString:selector]) {
            return d;
        }
    }
    return nil;
}

- (NSString *)labelForWorkspace:(uint8_t)raw {
    SmSettingsWorkspace *ws = [self workspaceForRaw:raw];
    if (ws.label.length > 0) {
        return ws.label;
    }
    /* Mirrors `WorkspaceId`: 1..10 numbered, 11..36 named A..Z, 37.. pooled per-display
     * copies of 1..10. */
    if (raw >= 1 && raw <= 10) {
        return [NSString stringWithFormat:@"%u", (unsigned)raw];
    }
    if (raw >= 11 && raw <= 36) {
        return [NSString stringWithFormat:@"%c", (char)('A' + (raw - 11))];
    }
    if (raw >= 37 && raw <= SM_WORKSPACE_MAX) {
        return [NSString stringWithFormat:@"%u", (unsigned)(((raw - 37) % 10) + 1)];
    }
    return @"?";
}

@end

/* ------------------------------------------------------------------------- */
/* Strict decoder                                                            */
/* ------------------------------------------------------------------------- */

static BOOL sm_settings_read_bool(SmReader *r, bool *ok) {
    return sm_read_bool_ok(r, ok) ? YES : NO;
}

static uint8_t sm_settings_read_ws(SmReader *r, bool *ok) {
    uint8_t v = sm_read_u8_ok(r, ok);
    if (v < 1u || v > SM_WORKSPACE_MAX) {
        *ok = false;
    }
    return v;
}

/* Returns 0 once the reader has failed, so a rejected count never sizes an allocation. */
static uint8_t sm_settings_read_max(SmReader *r, bool *ok, uint8_t max_value) {
    uint8_t v = sm_read_u8_ok(r, ok);
    if (v > max_value) {
        *ok = false;
    }
    return *ok ? v : 0;
}

SM_SETTINGS_HIDDEN uint16_t sm_settings_read_count(SmReader *r, bool *ok, uint16_t cap) {
    uint16_t n = sm_read_u16_ok(r, ok);
    if (n > cap) {
        *ok = false;
    }
    return *ok ? n : 0;
}

/* Strict, thread-safe decoder (touches no NSApp state). Returns nil when malformed. */
SM_SETTINGS_HIDDEN SmSettingsModel *sm_settings_decode(const uint8_t *payload, size_t len) {
    if (payload == NULL && len > 0) {
        return nil;
    }
    SmReader r;
    sm_reader_init(&r, payload, len);
    if (!sm_read_header(&r, (uint16_t)SM_WIRE_SETTINGS)) {
        return nil;
    }
    bool ok = true;
    SmSettingsModel *m = [[SmSettingsModel alloc] init];
    m.op = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_OP_CLOSE);
    if (!ok) {
        return nil;
    }
    if (m.op == SM_SETTINGS_OP_CLOSE) {
        if (sm_reader_remaining(&r) != 0) {
            return nil;
        }
        m.pane = (uint8_t)SM_SETTINGS_PANE_KEEP;
        return m;
    }
    m.pane = sm_read_u8_ok(&r, &ok);
    if (m.pane >= SM_SETTINGS_PANE_COUNT && m.pane != SM_SETTINGS_PANE_KEEP) {
        ok = false;
    }
    m.appearance = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_APPEARANCE_LIGHT);
    m.flags0 = sm_read_u8_ok(&r, &ok);
    m.flags1 = sm_read_u8_ok(&r, &ok);
    m.previewOverlay = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_PREVIEW_RECORDING);
    m.highlightSlug = sm_read_opt_nsstring_ok(&r, &ok);
    m.version = sm_read_nsstring_ok(&r, &ok);
    m.configPath = sm_read_nsstring_ok(&r, &ok);
    m.configDisplayPath = sm_read_nsstring_ok(&r, &ok);
    m.journalDisplayPath = sm_read_nsstring_ok(&r, &ok);
    m.permissionListName = sm_read_nsstring_ok(&r, &ok);
    m.errorKind = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_ERR_AGENT);
    m.errorBanner = sm_read_opt_nsstring_ok(&r, &ok);
    if (ok && m.errorKind == SM_SETTINGS_ERR_NONE && m.errorBanner != nil) {
        ok = false;
    }
    m.loginStatus = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_LOGIN_FAILED);
    m.loginError = sm_read_opt_nsstring_ok(&r, &ok);
    m.hudStyle = sm_settings_read_max(&r, &ok, (uint8_t)SM_HUD_STYLE_LAYOUTS);
    m.hudPosition = sm_settings_read_max(&r, &ok, (uint8_t)SM_HUD_POS_TOP);
    m.menuBarIcon = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_MENU_OFF);
    m.mouseFollows = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_MFF_WINDOW);
    m.layoutMode = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_LAYOUT_COLUMNS);
    m.swipeFingers = sm_read_u8_ok(&r, &ok);
    if (m.swipeFingers != 3u && m.swipeFingers != 4u) {
        ok = false;
    }
    m.swipeThreshold = sm_read_u8_ok(&r, &ok);
    if (m.swipeThreshold < 3u || m.swipeThreshold > 40u) {
        ok = false;
    }
    m.updateStatus = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_UPDATE_SWITCH);
    m.updateChannel = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_CHANNEL_DEV);
    m.stampedChannel = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_CHANNEL_DEV);
    m.updateVersion = sm_read_opt_nsstring_ok(&r, &ok);
    m.updateDetail = sm_read_opt_nsstring_ok(&r, &ok);
    if (ok && m.updateStatus == SM_SETTINGS_UPDATE_SWITCH) {
        m.updateSwitchSha256 = sm_read_opt_nsstring_ok(&r, &ok);
    }
    if (ok) {
        bool wantsVersion = m.updateStatus == SM_SETTINGS_UPDATE_READY
            || m.updateStatus == SM_SETTINGS_UPDATE_DOWNLOAD
            || m.updateStatus == SM_SETTINGS_UPDATE_NEEDS_REOPEN
            || m.updateStatus == SM_SETTINGS_UPDATE_SWITCH;
        bool requiresDetail = m.updateStatus == SM_SETTINGS_UPDATE_SWITCH;
        bool allowsDetail = m.updateStatus == SM_SETTINGS_UPDATE_READY
            || m.updateStatus == SM_SETTINGS_UPDATE_NEEDS_REOPEN
            || m.updateStatus == SM_SETTINGS_UPDATE_FAILED
            || m.updateStatus == SM_SETTINGS_UPDATE_SWITCH;
        if ((m.updateVersion != nil) != wantsVersion
            || (requiresDetail && m.updateDetail == nil)
            || (m.updateDetail != nil && !allowsDetail)) {
            ok = false;
        }
    }
    m.gapInner = sm_read_i32_ok(&r, &ok);
    m.gapTop = sm_read_i32_ok(&r, &ok);
    m.gapBottom = sm_read_i32_ok(&r, &ok);
    m.gapLeft = sm_read_i32_ok(&r, &ok);
    m.gapRight = sm_read_i32_ok(&r, &ok);
    m.maxWidth = sm_read_i32_ok(&r, &ok);
    m.maxHeight = sm_read_i32_ok(&r, &ok);
    m.rulesRevision = sm_read_u64_ok(&r, &ok);
    m.shortcutModifier = sm_read_nsstring_ok(&r, &ok);
    m.shortcutOptionKey = sm_settings_read_max(&r, &ok, (uint8_t)SM_OPTION_KEY_RIGHT);
    m.runningModifier = sm_read_opt_nsstring_ok(&r, &ok);
    m.secureInputLabel = sm_read_opt_nsstring_ok(&r, &ok);
    m.secureInputPauses = sm_settings_read_bool(&r, &ok);
    m.recorderState = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_RECORDER_REFUSED);
    m.recorderSeq = sm_read_u32_ok(&r, &ok);
    m.recorderCommand = sm_read_opt_nsstring_ok(&r, &ok);
    m.recorderMessage = sm_read_opt_nsstring_ok(&r, &ok);
    if (!ok) {
        return nil;
    }

    uint16_t activeCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_ACTIVE_WS);
    NSMutableArray<NSNumber *> *active = [[NSMutableArray alloc] initWithCapacity:activeCount];
    for (uint16_t i = 0; ok && i < activeCount; i++) {
        uint8_t raw = sm_settings_read_ws(&r, &ok);
        [active addObject:@(raw)];
    }
    m.activeWorkspaces = active;

    uint16_t displayCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_DISPLAYS);
    NSMutableArray<SmSettingsDisplay *> *displays = [[NSMutableArray alloc] initWithCapacity:displayCount];
    for (uint16_t i = 0; ok && i < displayCount; i++) {
        SmSettingsDisplay *d = [[SmSettingsDisplay alloc] init];
        d.selector = sm_read_nsstring_ok(&r, &ok);
        d.label = sm_read_nsstring_ok(&r, &ok);
        d.title = sm_read_nsstring_ok(&r, &ok);
        d.caption = sm_read_nsstring_ok(&r, &ok);
        d.isBuiltin = sm_settings_read_bool(&r, &ok);
        d.connected = sm_settings_read_bool(&r, &ok);
        d.width = sm_read_i32_ok(&r, &ok);
        d.height = sm_read_i32_ok(&r, &ok);
        [displays addObject:d];
    }
    m.displays = displays;

    uint16_t wsCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_WORKSPACES);
    NSMutableArray<SmSettingsWorkspace *> *workspaces = [[NSMutableArray alloc] initWithCapacity:wsCount];
    bool seen_ws[SM_WORKSPACE_MAX + 1u];
    memset(seen_ws, 0, sizeof(seen_ws));
    for (uint16_t i = 0; ok && i < wsCount; i++) {
        SmSettingsWorkspace *ws = [[SmSettingsWorkspace alloc] init];
        uint8_t raw = sm_settings_read_ws(&r, &ok);
        ws.raw = raw;
        if (ok && raw <= SM_WORKSPACE_MAX) {
            if (seen_ws[raw]) {
                ok = false;
            } else {
                seen_ws[raw] = true;
            }
        }
        ws.label = sm_read_nsstring_ok(&r, &ok);
        ws.isNamed = sm_settings_read_bool(&r, &ok);
        ws.isActive = sm_settings_read_bool(&r, &ok);
        ws.assignedSelector = sm_read_nsstring_ok(&r, &ok);
        ws.defaultSelector = sm_read_nsstring_ok(&r, &ok);
        ws.assignedConnected = sm_settings_read_bool(&r, &ok);
        ws.switchHint = sm_read_opt_nsstring_ok(&r, &ok);
        uint16_t launchCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_LAUNCHES);
        NSMutableArray<NSString *> *launches = [[NSMutableArray alloc] initWithCapacity:launchCount];
        for (uint16_t k = 0; ok && k < launchCount; k++) {
            [launches addObject:sm_read_nsstring_ok(&r, &ok)];
        }
        ws.launches = launches;
        [workspaces addObject:ws];
    }
    m.workspaces = workspaces;

    uint16_t ruleCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_RULES);
    NSMutableArray<SmSettingsRule *> *rules = [[NSMutableArray alloc] initWithCapacity:ruleCount];
    NSMutableSet<NSNumber *> *seenRules = [[NSMutableSet alloc] initWithCapacity:ruleCount];
    for (uint16_t i = 0; ok && i < ruleCount; i++) {
        SmSettingsRule *rule = [[SmSettingsRule alloc] init];
        rule.index = sm_read_u32_ok(&r, &ok);
        if (ok) {
            NSNumber *key = @(rule.index);
            if ([seenRules containsObject:key]) {
                ok = false;
            } else {
                [seenRules addObject:key];
            }
        }
        rule.bundleId = sm_read_opt_nsstring_ok(&r, &ok);
        rule.exactTitle = sm_read_opt_nsstring_ok(&r, &ok);
        rule.titleContains = sm_read_opt_nsstring_ok(&r, &ok);
        rule.action = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_RULE_AUTO);
        rule.workspace = sm_read_u8_ok(&r, &ok);
        if (rule.workspace > SM_WORKSPACE_MAX) {
            ok = false;
        }
        if (rule.action == SM_SETTINGS_RULE_ROUTE && rule.workspace == SM_WORKSPACE_NONE) {
            ok = false;
        }
        if ((rule.action == SM_SETTINGS_RULE_PIN || rule.action == SM_SETTINGS_RULE_IGNORE)
            && rule.workspace != SM_WORKSPACE_NONE) {
            ok = false;
        }
        rule.everyWindow = sm_settings_read_bool(&r, &ok);
        [rules addObject:rule];
    }
    m.rules = rules;

    uint16_t floatCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_DEFAULT_FLOATS);
    NSMutableArray<SmSettingsDefaultFloat *> *floats = [[NSMutableArray alloc] initWithCapacity:floatCount];
    for (uint16_t i = 0; ok && i < floatCount; i++) {
        SmSettingsDefaultFloat *f = [[SmSettingsDefaultFloat alloc] init];
        f.bundleId = sm_read_nsstring_ok(&r, &ok);
        f.overrideMode = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_DEFAULT_OTHER);
        [floats addObject:f];
    }
    m.defaultFloats = floats;

    uint16_t shortcutCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_SHORTCUTS);
    NSMutableArray<SmSettingsShortcut *> *shortcuts = [[NSMutableArray alloc] initWithCapacity:shortcutCount];
    for (uint16_t i = 0; ok && i < shortcutCount; i++) {
        SmSettingsShortcut *sc = [[SmSettingsShortcut alloc] init];
        sc.section = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_SHORTCUT_SEC_TILING);
        sc.recordable = sm_settings_read_bool(&r, &ok);
        sc.isCustom = sm_settings_read_bool(&r, &ok);
        sc.isPausedSecure = sm_settings_read_bool(&r, &ok);
        sc.command = sm_read_nsstring_ok(&r, &ok);
        sc.title = sm_read_nsstring_ok(&r, &ok);
        sc.subtitle = sm_read_opt_nsstring_ok(&r, &ok);
        uint8_t capCount = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_MAX_KEYCAPS);
        NSMutableArray<NSString *> *caps = [[NSMutableArray alloc] initWithCapacity:capCount];
        for (uint8_t k = 0; ok && k < capCount; k++) {
            [caps addObject:sm_read_nsstring_ok(&r, &ok)];
        }
        sc.keycaps = caps;
        [shortcuts addObject:sc];
    }
    m.shortcuts = shortcuts;

    uint16_t labCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_LABS);
    NSMutableArray<SmSettingsLab *> *labs = [[NSMutableArray alloc] initWithCapacity:labCount];
    for (uint16_t i = 0; ok && i < labCount; i++) {
        SmSettingsLab *lab = [[SmSettingsLab alloc] init];
        lab.key = sm_read_nsstring_ok(&r, &ok);
        lab.slug = sm_read_nsstring_ok(&r, &ok);
        lab.group = sm_read_nsstring_ok(&r, &ok);
        lab.title = sm_read_nsstring_ok(&r, &ok);
        lab.subtitle = sm_read_nsstring_ok(&r, &ok);
        lab.enabled = sm_settings_read_bool(&r, &ok);
        lab.supported = sm_settings_read_bool(&r, &ok);
        [labs addObject:lab];
    }
    m.labs = labs;

    if (ok && (m.flags1 & SM_SETTINGS_F1_ACTIVITY_LOADED) != 0) {
        SmSettingsActivity *a = [[SmSettingsActivity alloc] init];
        a.readError = sm_read_opt_nsstring_ok(&r, &ok);
        a.totalEvents = sm_read_u64_ok(&r, &ok);
        a.starts = sm_read_u64_ok(&r, &ok);
        a.restores = sm_read_u64_ok(&r, &ok);
        a.restoreFailures = sm_read_u64_ok(&r, &ok);
        a.recalled = sm_read_u64_ok(&r, &ok);
        a.wrongPlacements = sm_read_u64_ok(&r, &ok);
        a.anomalyCount = sm_read_u64_ok(&r, &ok);
        a.openAnomalies = sm_read_u64_ok(&r, &ok);
        a.topAnomalyLabel = sm_read_opt_nsstring_ok(&r, &ok);
        a.topAnomalyCount = sm_read_u64_ok(&r, &ok);
        a.lastSnapshotAge = sm_read_opt_nsstring_ok(&r, &ok);
        a.previewRssBytes = sm_read_u64_ok(&r, &ok);
        a.previewFdCount = sm_read_u32_ok(&r, &ok);
        uint16_t recentCount = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_ACTIVITY);
        NSMutableArray<SmSettingsActivityItem *> *recent = [[NSMutableArray alloc] initWithCapacity:recentCount];
        for (uint16_t i = 0; ok && i < recentCount; i++) {
            SmSettingsActivityItem *item = [[SmSettingsActivityItem alloc] init];
            item.tone = sm_settings_read_max(&r, &ok, (uint8_t)SM_SETTINGS_TONE_WARNING);
            item.title = sm_read_nsstring_ok(&r, &ok);
            item.detail = sm_read_nsstring_ok(&r, &ok);
            item.age = sm_read_nsstring_ok(&r, &ok);
            [recent addObject:item];
        }
        a.recent = recent;
        m.activity = a;
    }
    if (!ok || sm_reader_remaining(&r) != 0) {
        return nil;
    }
    return m;
}

SM_TEST_HOOK int32_t spaceman_mac_test_settings_decode(
    const uint8_t *payload, uint64_t payload_len,
    uint32_t *out_counts, uint64_t out_cap
) {
    if (payload == NULL && payload_len > 0) {
        return SM_ERR_INVALID;
    }
    if (out_counts != NULL && out_cap < 10) {
        return SM_ERR_BUFFER_TOO_SMALL;
    }
    @autoreleasepool {
        SmSettingsModel *m = sm_settings_decode(payload, (size_t)payload_len);
        if (m == nil) {
            return SM_ERR_INVALID;
        }
        if (out_counts != NULL) {
            for (uint64_t i = 0; i < 10; i++) {
                out_counts[i] = 0;
            }
            out_counts[0] = m.op;
            out_counts[1] = m.pane;
            if (m.op != SM_SETTINGS_OP_CLOSE) {
                out_counts[2] = (uint32_t)m.activeWorkspaces.count;
                out_counts[3] = (uint32_t)m.displays.count;
                out_counts[4] = (uint32_t)m.workspaces.count;
                out_counts[5] = (uint32_t)m.rules.count;
                out_counts[6] = (uint32_t)m.defaultFloats.count;
                out_counts[7] = (uint32_t)m.shortcuts.count;
                out_counts[8] = (uint32_t)m.labs.count;
                out_counts[9] = (uint32_t)m.activity.recent.count;
            }
        }
    }
    return SM_OK;
}

/* ------------------------------------------------------------------------- */
/* Emitters                                                                  */
/* ------------------------------------------------------------------------- */

void sm_settings_buf_begin(SmBuf *b, uint8_t cmd) {
    sm_buf_init(b, false);
    sm_buf_put_u8(b, cmd);
}

void sm_settings_buf_put_nsstring(SmBuf *b, NSString *s) {
    NSData *data = [(s != nil ? s : @"") dataUsingEncoding:NSUTF8StringEncoding];
    if (s.length > 0 && data == nil) {
        /* Unpaired surrogates: fail closed rather than silently sending "". */
        b->oom = true;
        return;
    }
    sm_buf_put_str(b, (const char *)data.bytes, (size_t)data.length);
}

void sm_settings_buf_put_opt_nsstring(SmBuf *b, NSString *s) {
    if (s == nil) {
        sm_buf_put_u8(b, 0u);
        return;
    }
    sm_buf_put_u8(b, 1u);
    sm_settings_buf_put_nsstring(b, s);
}

void sm_settings_build_u8(SmBuf *b, uint8_t cmd, uint8_t value) {
    sm_settings_buf_begin(b, cmd);
    sm_buf_put_u8(b, value);
}

void sm_settings_build_str(SmBuf *b, uint8_t cmd, NSString *value) {
    sm_settings_buf_begin(b, cmd);
    sm_settings_buf_put_nsstring(b, value);
}

void sm_settings_build_u8_str(SmBuf *b, uint8_t cmd, uint8_t tag, NSString *value) {
    sm_settings_buf_begin(b, cmd);
    sm_buf_put_u8(b, tag);
    sm_settings_buf_put_nsstring(b, value);
}

void sm_settings_build_str_u8(SmBuf *b, uint8_t cmd, NSString *value, uint8_t tag) {
    sm_settings_buf_begin(b, cmd);
    sm_settings_buf_put_nsstring(b, value);
    sm_buf_put_u8(b, tag);
}

void sm_settings_build_toggle_ws_launch(SmBuf *b, uint8_t ws, NSString *bundle_id) {
    sm_settings_buf_begin(b, (uint8_t)SM_SETTINGS_CMD_TOGGLE_WS_LAUNCH);
    sm_buf_put_u8(b, ws);
    sm_settings_buf_put_opt_nsstring(b, bundle_id);
}

void sm_settings_build_spacing(
    SmBuf *b, int32_t inner, int32_t top, int32_t bottom, int32_t left, int32_t right,
    int32_t max_w, int32_t max_h
) {
    sm_settings_buf_begin(b, (uint8_t)SM_SETTINGS_CMD_SET_SPACING);
    sm_buf_put_i32(b, inner);
    sm_buf_put_i32(b, top);
    sm_buf_put_i32(b, bottom);
    sm_buf_put_i32(b, left);
    sm_buf_put_i32(b, right);
    sm_buf_put_i32(b, max_w);
    sm_buf_put_i32(b, max_h);
}

void sm_settings_build_record_shortcut(
    SmBuf *b, NSString *command, uint16_t key_code, uint8_t mods, NSString *chars
) {
    sm_settings_buf_begin(b, (uint8_t)SM_SETTINGS_CMD_RECORD_SHORTCUT);
    sm_settings_buf_put_nsstring(b, command);
    sm_buf_put_u16(b, key_code);
    sm_buf_put_u8(b, (uint8_t)(mods & SM_SETTINGS_MOD_ALL));
    sm_settings_buf_put_nsstring(b, chars != nil ? chars : @"");
}

/* Pinned and ignored windows never open on a fixed workspace. */
static uint8_t sm_rule_action_workspace(uint8_t action, uint8_t ws) {
    return action == SM_SETTINGS_RULE_PIN || action == SM_SETTINGS_RULE_IGNORE ? 0u : ws;
}

void sm_settings_build_add_rule(
    SmBuf *b, NSString *bundle, NSString *title_contains, uint8_t action, uint8_t ws
) {
    sm_settings_buf_begin(b, (uint8_t)SM_SETTINGS_CMD_ADD_RULE);
    sm_settings_buf_put_nsstring(b, bundle);
    sm_settings_buf_put_opt_nsstring(b, title_contains);
    sm_buf_put_u8(b, action);
    sm_buf_put_u8(b, sm_rule_action_workspace(action, ws));
}

void sm_settings_build_update_rule(
    SmBuf *b, uint32_t index, uint64_t revision, NSString *title_contains,
    uint8_t action, uint8_t ws, uint8_t keep_title
) {
    sm_settings_buf_begin(b, (uint8_t)SM_SETTINGS_CMD_UPDATE_RULE);
    sm_buf_put_u32(b, index);
    sm_buf_put_u64(b, revision);
    sm_settings_buf_put_opt_nsstring(b, title_contains);
    sm_buf_put_u8(b, action);
    sm_buf_put_u8(b, sm_rule_action_workspace(action, ws));
    sm_buf_put_u8(b, keep_title);
}

void sm_settings_build_rule_command(SmBuf *b, uint8_t command, uint32_t index, uint64_t revision) {
    sm_settings_buf_begin(b, command);
    sm_buf_put_u32(b, index);
    sm_buf_put_u64(b, revision);
}

bool sm_settings_buf_send(SmBuf *b) {
    bool sent = false;
    if (!sm_settings_preview_emit_suppressed) {
        if (b->oom) {
            sm_log("spaceman: dropped settings action after allocation failure");
        } else if (b->len > 0u) {
            /* Pass oversized buffers to `sm_event_push` so the ring counts and logs the drop. */
            uint32_t len = b->len > (size_t)UINT32_MAX ? UINT32_MAX : (uint32_t)b->len;
            sent = sm_event_push((uint16_t)SM_EVENT_SETTINGS_ACTION, 0, b->data, len, true);
        }
    }
    sm_buf_free(b);
    return sent;
}

bool sm_settings_emit(uint8_t cmd) {
    SmBuf b;
    sm_settings_buf_begin(&b, cmd);
    return sm_settings_buf_send(&b);
}

bool sm_settings_emit_u8(uint8_t cmd, uint8_t value) {
    SmBuf b;
    sm_settings_build_u8(&b, cmd, value);
    return sm_settings_buf_send(&b);
}

static int32_t sm_settings_test_copy_buf(
    SmBuf *b, bool enforce_event_limit, uint8_t *out, uint64_t out_cap, uint64_t *out_len
) {
    if (b->oom || (enforce_event_limit && (b->len == 0u || b->len > SM_EVENT_MAX_PAYLOAD))) {
        sm_buf_free(b);
        return SM_ERR_FAILED;
    }
    if (out_len != NULL) {
        *out_len = (uint64_t)b->len;
    }
    if (b->len > 0u && (out == NULL || out_cap < (uint64_t)b->len)) {
        sm_buf_free(b);
        return SM_ERR_BUFFER_TOO_SMALL;
    }
    if (b->data != NULL && b->len > 0u) {
        memcpy(out, b->data, b->len);
    }
    sm_buf_free(b);
    return SM_OK;
}

SM_TEST_HOOK int32_t spaceman_mac_test_settings_decode_fields(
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
        SmSettingsModel *m = sm_settings_decode(payload, (size_t)payload_len);
        if (m == nil) {
            return SM_ERR_INVALID;
        }
        SmBuf b;
        sm_buf_init(&b, false);
        sm_buf_put_header(&b, (uint16_t)SM_WIRE_SETTINGS);
        sm_buf_put_u8(&b, m.op);
        if (m.op == SM_SETTINGS_OP_CLOSE) {
            return sm_settings_test_copy_buf(&b, false, out, out_cap, out_len);
        }
        sm_buf_put_u8(&b, m.pane);
        sm_buf_put_u8(&b, m.appearance);
        sm_buf_put_u8(&b, m.flags0);
        sm_buf_put_u8(&b, m.flags1);
        sm_buf_put_u8(&b, m.previewOverlay);
        sm_settings_buf_put_opt_nsstring(&b, m.highlightSlug);
        sm_settings_buf_put_nsstring(&b, m.version);
        sm_settings_buf_put_nsstring(&b, m.configPath);
        sm_settings_buf_put_nsstring(&b, m.configDisplayPath);
        sm_settings_buf_put_nsstring(&b, m.journalDisplayPath);
        sm_settings_buf_put_nsstring(&b, m.permissionListName);
        sm_buf_put_u8(&b, m.errorKind);
        sm_settings_buf_put_opt_nsstring(&b, m.errorBanner);
        sm_buf_put_u8(&b, m.loginStatus);
        sm_settings_buf_put_opt_nsstring(&b, m.loginError);
        sm_buf_put_u8(&b, m.hudStyle);
        sm_buf_put_u8(&b, m.hudPosition);
        sm_buf_put_u8(&b, m.menuBarIcon);
        sm_buf_put_u8(&b, m.mouseFollows);
        sm_buf_put_u8(&b, m.layoutMode);
        sm_buf_put_u8(&b, m.swipeFingers);
        sm_buf_put_u8(&b, m.swipeThreshold);
        sm_buf_put_u8(&b, m.updateStatus);
        sm_buf_put_u8(&b, m.updateChannel);
        sm_buf_put_u8(&b, m.stampedChannel);
        sm_settings_buf_put_opt_nsstring(&b, m.updateVersion);
        sm_settings_buf_put_opt_nsstring(&b, m.updateDetail);
        if (m.updateStatus == SM_SETTINGS_UPDATE_SWITCH) {
            sm_settings_buf_put_opt_nsstring(&b, m.updateSwitchSha256);
        }
        sm_buf_put_i32(&b, m.gapInner);
        sm_buf_put_i32(&b, m.gapTop);
        sm_buf_put_i32(&b, m.gapBottom);
        sm_buf_put_i32(&b, m.gapLeft);
        sm_buf_put_i32(&b, m.gapRight);
        sm_buf_put_i32(&b, m.maxWidth);
        sm_buf_put_i32(&b, m.maxHeight);
        sm_buf_put_u64(&b, m.rulesRevision);
        sm_settings_buf_put_nsstring(&b, m.shortcutModifier);
        sm_buf_put_u8(&b, m.shortcutOptionKey);
        sm_settings_buf_put_opt_nsstring(&b, m.runningModifier);
        sm_settings_buf_put_opt_nsstring(&b, m.secureInputLabel);
        sm_buf_put_u8(&b, m.secureInputPauses ? 1u : 0u);
        sm_buf_put_u8(&b, m.recorderState);
        sm_buf_put_u32(&b, m.recorderSeq);
        sm_settings_buf_put_opt_nsstring(&b, m.recorderCommand);
        sm_settings_buf_put_opt_nsstring(&b, m.recorderMessage);

        sm_buf_put_u16(&b, (uint16_t)m.activeWorkspaces.count);
        for (NSNumber *raw in m.activeWorkspaces) {
            sm_buf_put_u8(&b, raw.unsignedCharValue);
        }

        sm_buf_put_u16(&b, (uint16_t)m.displays.count);
        for (SmSettingsDisplay *d in m.displays) {
            sm_settings_buf_put_nsstring(&b, d.selector);
            sm_settings_buf_put_nsstring(&b, d.label);
            sm_settings_buf_put_nsstring(&b, d.title);
            sm_settings_buf_put_nsstring(&b, d.caption);
            sm_buf_put_u8(&b, d.isBuiltin ? 1u : 0u);
            sm_buf_put_u8(&b, d.connected ? 1u : 0u);
            sm_buf_put_i32(&b, d.width);
            sm_buf_put_i32(&b, d.height);
        }

        sm_buf_put_u16(&b, (uint16_t)m.workspaces.count);
        for (SmSettingsWorkspace *ws in m.workspaces) {
            sm_buf_put_u8(&b, ws.raw);
            sm_settings_buf_put_nsstring(&b, ws.label);
            sm_buf_put_u8(&b, ws.isNamed ? 1u : 0u);
            sm_buf_put_u8(&b, ws.isActive ? 1u : 0u);
            sm_settings_buf_put_nsstring(&b, ws.assignedSelector);
            sm_settings_buf_put_nsstring(&b, ws.defaultSelector);
            sm_buf_put_u8(&b, ws.assignedConnected ? 1u : 0u);
            sm_settings_buf_put_opt_nsstring(&b, ws.switchHint);
            sm_buf_put_u16(&b, (uint16_t)ws.launches.count);
            for (NSString *bid in ws.launches) {
                sm_settings_buf_put_nsstring(&b, bid);
            }
        }

        sm_buf_put_u16(&b, (uint16_t)m.rules.count);
        for (SmSettingsRule *rule in m.rules) {
            sm_buf_put_u32(&b, rule.index);
            sm_settings_buf_put_opt_nsstring(&b, rule.bundleId);
            sm_settings_buf_put_opt_nsstring(&b, rule.exactTitle);
            sm_settings_buf_put_opt_nsstring(&b, rule.titleContains);
            sm_buf_put_u8(&b, rule.action);
            sm_buf_put_u8(&b, rule.workspace);
            sm_buf_put_u8(&b, rule.everyWindow ? 1u : 0u);
        }

        sm_buf_put_u16(&b, (uint16_t)m.defaultFloats.count);
        for (SmSettingsDefaultFloat *f in m.defaultFloats) {
            sm_settings_buf_put_nsstring(&b, f.bundleId);
            sm_buf_put_u8(&b, f.overrideMode);
        }

        sm_buf_put_u16(&b, (uint16_t)m.shortcuts.count);
        for (SmSettingsShortcut *sc in m.shortcuts) {
            sm_buf_put_u8(&b, sc.section);
            sm_buf_put_u8(&b, sc.recordable ? 1u : 0u);
            sm_buf_put_u8(&b, sc.isCustom ? 1u : 0u);
            sm_buf_put_u8(&b, sc.isPausedSecure ? 1u : 0u);
            sm_settings_buf_put_nsstring(&b, sc.command);
            sm_settings_buf_put_nsstring(&b, sc.title);
            sm_settings_buf_put_opt_nsstring(&b, sc.subtitle);
            sm_buf_put_u8(&b, (uint8_t)sc.keycaps.count);
            for (NSString *cap in sc.keycaps) {
                sm_settings_buf_put_nsstring(&b, cap);
            }
        }

        sm_buf_put_u16(&b, (uint16_t)m.labs.count);
        for (SmSettingsLab *lab in m.labs) {
            sm_settings_buf_put_nsstring(&b, lab.key);
            sm_settings_buf_put_nsstring(&b, lab.slug);
            sm_settings_buf_put_nsstring(&b, lab.group);
            sm_settings_buf_put_nsstring(&b, lab.title);
            sm_settings_buf_put_nsstring(&b, lab.subtitle);
            sm_buf_put_u8(&b, lab.enabled ? 1u : 0u);
            sm_buf_put_u8(&b, lab.supported ? 1u : 0u);
        }

        if ((m.flags1 & SM_SETTINGS_F1_ACTIVITY_LOADED) != 0 && m.activity != nil) {
            SmSettingsActivity *a = m.activity;
            sm_settings_buf_put_opt_nsstring(&b, a.readError);
            sm_buf_put_u64(&b, a.totalEvents);
            sm_buf_put_u64(&b, a.starts);
            sm_buf_put_u64(&b, a.restores);
            sm_buf_put_u64(&b, a.restoreFailures);
            sm_buf_put_u64(&b, a.recalled);
            sm_buf_put_u64(&b, a.wrongPlacements);
            sm_buf_put_u64(&b, a.anomalyCount);
            sm_buf_put_u64(&b, a.openAnomalies);
            sm_settings_buf_put_opt_nsstring(&b, a.topAnomalyLabel);
            sm_buf_put_u64(&b, a.topAnomalyCount);
            sm_settings_buf_put_opt_nsstring(&b, a.lastSnapshotAge);
            sm_buf_put_u64(&b, a.previewRssBytes);
            sm_buf_put_u32(&b, a.previewFdCount);
            sm_buf_put_u16(&b, (uint16_t)a.recent.count);
            for (SmSettingsActivityItem *item in a.recent) {
                sm_buf_put_u8(&b, item.tone);
                sm_settings_buf_put_nsstring(&b, item.title);
                sm_settings_buf_put_nsstring(&b, item.detail);
                sm_settings_buf_put_nsstring(&b, item.age);
            }
        }
        return sm_settings_test_copy_buf(&b, false, out, out_cap, out_len);
    }
}

SM_TEST_HOOK int32_t spaceman_mac_test_settings_emit_action(
    uint8_t cmd,
    const uint8_t *args, uint64_t args_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (args == NULL && args_len > 0u) {
        return SM_ERR_INVALID;
    }
    @autoreleasepool {
        SmReader r;
        sm_reader_init(&r, args, (size_t)args_len);
        bool ok = true;
        SmBuf b;
        memset(&b, 0, sizeof(b));
        bool built = false;
        switch (cmd) {
            case SM_SETTINGS_CMD_CLOSED:
            case SM_SETTINGS_CMD_TOGGLE_AUTOMATIC:
            case SM_SETTINGS_CMD_OPEN_ACCESSIBILITY:
            case SM_SETTINGS_CMD_TOGGLE_LAUNCH_AT_LOGIN:
            case SM_SETTINGS_CMD_OPEN_LOGIN_ITEMS:
            case SM_SETTINGS_CMD_OPEN_CONFIG:
            case SM_SETTINGS_CMD_REVEAL_CONFIG:
            case SM_SETTINGS_CMD_QUIT:
            case SM_SETTINGS_CMD_RESET_SHORTCUTS:
            case SM_SETTINGS_CMD_SAVE_SNAPSHOT:
            case SM_SETTINGS_CMD_REVEAL_JOURNAL:
            case SM_SETTINGS_CMD_REFRESH_ACTIVITY:
            case SM_SETTINGS_CMD_DISMISS_ERROR:
            case SM_SETTINGS_CMD_CHECK_UPDATES:
            case SM_SETTINGS_CMD_INSTALL_UPDATE:
            case SM_SETTINGS_CMD_DOWNLOAD_UPDATE:
            case SM_SETTINGS_CMD_RUN_SETUP:
                if (sm_reader_remaining(&r) == 0u) {
                    sm_settings_buf_begin(&b, cmd);
                    built = true;
                }
                break;
            case SM_SETTINGS_CMD_SELECT_PANE:
            case SM_SETTINGS_CMD_SET_PAUSE_ON_BUILTIN:
            case SM_SETTINGS_CMD_SET_HUD_MODE:
            case SM_SETTINGS_CMD_SET_HUD_POSITION:
            case SM_SETTINGS_CMD_SET_MENU_BAR_ICON:
            case SM_SETTINGS_CMD_SET_MOUSE_FOLLOWS:
            case SM_SETTINGS_CMD_SET_LAYOUT:
            case SM_SETTINGS_CMD_SET_PER_DISPLAY_WS:
            case SM_SETTINGS_CMD_SET_SWIPE_MODE:
            case SM_SETTINGS_CMD_SET_SWIPE_THRESHOLD:
            case SM_SETTINGS_CMD_SET_UPDATE_CHANNEL:
            case SM_SETTINGS_CMD_SET_SHORTCUT_OPTION_KEY: {
                uint8_t v = sm_read_u8_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_u8(&b, cmd, v);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_SET_SPACING: {
                int32_t inner = sm_read_i32_ok(&r, &ok);
                int32_t top = sm_read_i32_ok(&r, &ok);
                int32_t bottom = sm_read_i32_ok(&r, &ok);
                int32_t left = sm_read_i32_ok(&r, &ok);
                int32_t right = sm_read_i32_ok(&r, &ok);
                int32_t max_w = sm_read_i32_ok(&r, &ok);
                int32_t max_h = sm_read_i32_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_spacing(&b, inner, top, bottom, left, right, max_w, max_h);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_SET_WORKSPACE_MONITOR:
            case SM_SETTINGS_CMD_SET_RECORDING: {
                uint8_t tag = sm_read_u8_ok(&r, &ok);
                NSString *s = sm_read_nsstring_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_u8_str(&b, cmd, tag, s);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_TOGGLE_WS_LAUNCH: {
                uint8_t ws = sm_read_u8_ok(&r, &ok);
                NSString *bid = sm_read_opt_nsstring_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_toggle_ws_launch(&b, ws, bid);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_ADD_RULE: {
                NSString *bundle = sm_read_nsstring_ok(&r, &ok);
                NSString *title = sm_read_opt_nsstring_ok(&r, &ok);
                uint8_t action = sm_read_u8_ok(&r, &ok);
                uint8_t ws = sm_read_u8_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_add_rule(&b, bundle, title, action, ws);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_UPDATE_RULE: {
                uint32_t index = sm_read_u32_ok(&r, &ok);
                uint64_t rev = sm_read_u64_ok(&r, &ok);
                NSString *title = sm_read_opt_nsstring_ok(&r, &ok);
                uint8_t action = sm_read_u8_ok(&r, &ok);
                uint8_t ws = sm_read_u8_ok(&r, &ok);
                uint8_t keep = sm_read_u8_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_update_rule(&b, index, rev, title, action, ws, keep);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_REMOVE_RULE:
            case SM_SETTINGS_CMD_TOGGLE_RULE_WINDOWS: {
                uint32_t index = sm_read_u32_ok(&r, &ok);
                uint64_t rev = sm_read_u64_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_rule_command(&b, cmd, index, rev);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_SET_DEFAULT_FLOAT:
            case SM_SETTINGS_CMD_SET_LAB: {
                NSString *s = sm_read_nsstring_ok(&r, &ok);
                uint8_t tag = sm_read_u8_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_str_u8(&b, cmd, s, tag);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_SET_SHORTCUT_MODIFIER:
            case SM_SETTINGS_CMD_UNBIND_SHORTCUT:
            case SM_SETTINGS_CMD_CONFIRM_UPDATE_SWITCH: {
                NSString *s = sm_read_nsstring_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_str(&b, cmd, s);
                    built = true;
                }
                break;
            }
            case SM_SETTINGS_CMD_RECORD_SHORTCUT: {
                NSString *command = sm_read_nsstring_ok(&r, &ok);
                uint16_t key_code = sm_read_u16_ok(&r, &ok);
                uint8_t mods = sm_read_u8_ok(&r, &ok);
                NSString *chars = sm_read_nsstring_ok(&r, &ok);
                if (ok && sm_reader_remaining(&r) == 0u) {
                    sm_settings_build_record_shortcut(&b, command, key_code, mods, chars);
                    built = true;
                }
                break;
            }
            case 255u: {
                if (sm_reader_remaining(&r) == 0u) {
                    unichar bad = 0xD800u;
                    NSString *unpaired = [[NSString alloc] initWithCharacters:&bad length:1u];
                    sm_settings_build_str(&b, (uint8_t)SM_SETTINGS_CMD_SET_SHORTCUT_MODIFIER, unpaired);
                    built = true;
                }
                break;
            }
            default:
                break;
        }
        if (!built) {
            return SM_ERR_INVALID;
        }
        return sm_settings_test_copy_buf(&b, true, out, out_cap, out_len);
    }
}
