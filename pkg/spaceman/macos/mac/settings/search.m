/* Settings search catalog and query filter (plus its pure test hook). */
#include "settings/shared.h"
#include "spaceman_mac_test.h"

/* ------------------------------------------------------------------------- */
/* Search catalog                                                            */
/* ------------------------------------------------------------------------- */

@implementation SmSearchItem
@end

typedef struct SmSearchSpec {
    int pane;
    const char *slug;
    const char *title;
    const char *section;
    const char *aliases;
} SmSearchSpec;

/* Slugs are the canonical `DeepLink` features (so `spaceman://` links and search land on
 * the same anchors), plus a few search-only rows. */
static const SmSearchSpec kSmSearchSpecs[] = {
    { 0, "tiling", "Automatic tiling", "General", "tile tiling auto automatic arrange enable disable" },
    { 0, "login", "Launch at login", "General", "startup login items boot open at login" },
    { 0, "pause-on-builtin-display", "Pause on built-in display", "General", "laptop internal builtin screen pause clamshell" },
    { 0, "accessibility", "Accessibility permission", "General", "permission privacy trust allow" },
    { 0, "hud", "Workspace indicator", "Interface", "hud overlay icons layouts indicator pill" },
    { 0, "indicator-position", "Indicator position", "Interface", "hud top bottom position" },
    { 0, "menu-bar-icon", "Menu bar icon", "Interface", "status item menubar compact hide" },
    { 0, "mouse-follows-focus", "Mouse follows focus", "Navigation", "pointer cursor warp jump" },
    { 0, "updates", "Updates", "Updates", "check update version beta install restart download" },
    { 0, "config", "config.toml", "Configuration", "configuration file edit toml finder settings file" },
    { 0, "setup-tour", "Setup tour", "Configuration", "onboarding welcome setup tour arrange tutorial try it" },
    { 0, "quit", "Quit Spaceman", "Configuration", "exit close restore parked" },
    { 1, "layout", "Tiling layout", "Arrangement", "dwindle columns bsp split layout mode" },
    { 1, "gaps", "Between windows", "Window gaps", "gap gaps window gaps inner spacing padding margin" },
    { 1, "gaps-edges", "Screen edges", "Window gaps", "gap gaps outer margin edges padding top bottom left right customize separately" },
    { 1, "max-width", "Maximum width", "Lone window", "lone single ultrawide center width cap" },
    { 1, "single-window-height", "Maximum height", "Lone window", "lone single height cap" },
    { 2, "per-display-workspaces", "Separate workspaces per display", "Workspaces", "monitor screen display per display" },
    { 2, "displays", "Workspace displays", "Workspaces", "assign monitor monitors display move launch apps open" },
    { 3, "rules", "Apps by workspace", "Rules", "rules route assign app workspace map" },
    { 3, "rules-floating", "Rules without a workspace", "Rules", "auto float tile pin ignore rules floating" },
    { 3, "rules-defaults", "Floating by default", "Rules", "default float tile pin utilities" },
    { 4, "hotkeys", "Workspace shortcuts", "Shortcuts", "modifier option hyper keys hotkeys keybindings control" },
    { 4, "option-key", "Option key", "Shortcuts", "left right both option alt altgr accents symbols option_key" },
    { 4, "reset-shortcuts", "Reset shortcuts", "Shortcuts", "defaults custom bindings reset" },
    { 4, "trackpad-swipe", "Workspace swipe", "Trackpad", "trackpad gesture fingers swipe" },
    { 4, "swipe-distance", "Swipe distance", "Trackpad", "trackpad threshold distance sensitivity" },
    { 4, "shortcuts-switch", "Switch & move shortcuts", "Shortcuts", "keyboard switch move workspace back and forth" },
    { 4, "shortcuts-tiling", "Tiling & window shortcuts", "Shortcuts", "keyboard focus resize float fullscreen swap" },
    { 5, "doctor", "Health", "Activity", "activity doctor restores anomalies memory files stats" },
    { 5, "activity-recent", "Recent activity", "Activity", "journal events log history" },
    { 5, "journal", "Journal", "Diagnostics", "log jsonl diagnostics finder" },
    { 5, "snapshot", "Diagnostic snapshot", "Diagnostics", "save snapshot diagnostics report" },
};

static const char *const kSmSearchCurated[] = {
    "tiling", "hud", "layout", "gaps", "rules", "hotkeys", "trackpad-swipe", "doctor",
};

static NSArray<SmSearchItem *> *sm_search_catalog(SmSettingsModel *m) {
    NSMutableArray<SmSearchItem *> *items = [[NSMutableArray alloc] init];
    size_t n = sizeof(kSmSearchSpecs) / sizeof(kSmSearchSpecs[0]);
    for (size_t i = 0; i < n; i++) {
        const SmSearchSpec *spec = &kSmSearchSpecs[i];
        SmSearchItem *item = [[SmSearchItem alloc] init];
        item.pane = spec->pane;
        item.slug = [NSString stringWithUTF8String:spec->slug];
        item.title = [NSString stringWithUTF8String:spec->title];
        NSString *section = [NSString stringWithUTF8String:spec->section];
        NSString *paneTitle = sm_settings_pane_title(spec->pane);
        item.context = [section isEqualToString:paneTitle] ? paneTitle
                                                           : [NSString stringWithFormat:@"%@ › %@", paneTitle, section];
        item.haystack = [[NSString stringWithFormat:@"%@ %@ %@ %s", item.title, paneTitle, section, spec->aliases]
            lowercaseString];
        [items addObject:item];
    }
    for (SmSettingsLab *lab in m.labs) {
        SmSearchItem *item = [[SmSearchItem alloc] init];
        item.pane = SM_SETTINGS_PANE_LABS;
        item.slug = lab.slug.length > 0 ? lab.slug : lab.key;
        item.title = lab.title;
        item.context = lab.group.length > 0 ? [NSString stringWithFormat:@"Labs › %@", lab.group] : @"Labs";
        item.haystack = [[NSString stringWithFormat:@"%@ labs %@ %@ %@", lab.title, lab.group, lab.subtitle, lab.key]
            lowercaseString];
        [items addObject:item];
    }
    return items;
}

SM_SETTINGS_HIDDEN NSArray<SmSearchItem *> *sm_settings_search_filter(SmSettingsModel *m, NSString *query) {
    NSArray<SmSearchItem *> *catalog = sm_search_catalog(m);
    NSString *q = [[query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if (q.length == 0) {
        NSMutableArray<SmSearchItem *> *curated = [[NSMutableArray alloc] init];
        size_t n = sizeof(kSmSearchCurated) / sizeof(kSmSearchCurated[0]);
        for (size_t i = 0; i < n; i++) {
            NSString *slug = [NSString stringWithUTF8String:kSmSearchCurated[i]];
            if (slug == nil) {
                continue;
            }
            for (SmSearchItem *item in catalog) {
                if ([item.slug isEqualToString:slug]) {
                    [curated addObject:item];
                    break;
                }
            }
        }
        return curated;
    }
    NSArray<NSString *> *tokens = [q componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSMutableArray<SmSearchItem *> *hits[3] = {
        [[NSMutableArray alloc] init], [[NSMutableArray alloc] init], [[NSMutableArray alloc] init],
    };
    for (SmSearchItem *item in catalog) {
        BOOL all = YES;
        for (NSString *t in tokens) {
            if (t.length > 0 && [item.haystack rangeOfString:t].location == NSNotFound) {
                all = NO;
                break;
            }
        }
        if (!all) {
            continue;
        }
        NSString *title = item.title.lowercaseString;
        NSUInteger rank = [title hasPrefix:q] ? 0 : ([title rangeOfString:q].location != NSNotFound ? 1 : 2);
        [hits[rank] addObject:item];
    }
    NSMutableArray<SmSearchItem *> *out = [[NSMutableArray alloc] init];
    for (int i = 0; i < 3; i++) {
        [out addObjectsFromArray:hits[i]];
    }
    if (out.count > 8) {
        return [out subarrayWithRange:NSMakeRange(0, 8)];
    }
    return out;
}
SM_TEST_HOOK int32_t spaceman_mac_test_settings_search(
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
        NSString *query = sm_read_nsstring_ok(&r, &ok);
        uint16_t lab_count = sm_settings_read_count(&r, &ok, (uint16_t)SM_SETTINGS_MAX_LABS);
        NSMutableArray<SmSettingsLab *> *labs = [[NSMutableArray alloc] initWithCapacity:lab_count];
        for (uint16_t i = 0u; ok && i < lab_count; i++) {
            SmSettingsLab *lab = [[SmSettingsLab alloc] init];
            lab.key = sm_read_nsstring_ok(&r, &ok);
            lab.slug = sm_read_nsstring_ok(&r, &ok);
            lab.group = sm_read_nsstring_ok(&r, &ok);
            lab.title = sm_read_nsstring_ok(&r, &ok);
            lab.subtitle = sm_read_nsstring_ok(&r, &ok);
            [labs addObject:lab];
        }
        if (!ok || sm_reader_remaining(&r) != 0u) {
            return SM_ERR_INVALID;
        }
        SmSettingsModel *m = [[SmSettingsModel alloc] init];
        m.labs = labs;
        NSArray<SmSearchItem *> *hits = sm_settings_search_filter(m, query);
        SmBuf b;
        sm_buf_init(&b, false);
        sm_buf_put_u32(&b, (uint32_t)hits.count);
        for (SmSearchItem *item in hits) {
            sm_buf_put_u8(&b, (uint8_t)item.pane);
            sm_settings_buf_put_nsstring(&b, item.slug);
            sm_settings_buf_put_nsstring(&b, item.title);
        }
        if (b.oom) {
            sm_buf_free(&b);
            return SM_ERR_FAILED;
        }
        if (out_len != NULL) {
            *out_len = (uint64_t)b.len;
        }
        if (b.len > 0u && (out == NULL || out_cap < (uint64_t)b.len)) {
            sm_buf_free(&b);
            return SM_ERR_BUFFER_TOO_SMALL;
        }
        if (b.data != NULL && b.len > 0u) {
            memcpy(out, b.data, b.len);
        }
        sm_buf_free(&b);
        return SM_OK;
    }
}
