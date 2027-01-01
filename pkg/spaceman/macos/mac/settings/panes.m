/* Settings panes: General, Layout (live miniature preview), Workspaces, Activity, and
 * Labs, plus the shared error banner and pane metadata. Every pane is built with the
 * card / row helpers from `settings/controls.m` and only emits
 * `SM_EVENT_SETTINGS_ACTION`s; nothing here touches `config.toml` directly.
 */
#include "settings/shared.h"

#include <limits.h>
#include <libproc.h>
#include <math.h>
#include <sys/resource.h>
#include <unistd.h>

#define SM_EMIT_BLOCK(cmd_) ^(SmSettingsPaneView *pv_) { \
    SM_SETTINGS_UNUSED(pv_); \
    sm_settings_emit((uint8_t)(cmd_)); \
}

#define SM_EMIT_BUTTON_BLOCK(cmd_) ^(SmSettingsPaneView *pv_, NSInteger index_) { \
    SM_SETTINGS_UNUSED(pv_); \
    SM_SETTINGS_UNUSED(index_); \
    sm_settings_emit((uint8_t)(cmd_)); \
}

#define SM_EMIT_INDEX_BLOCK(cmd_) ^BOOL(SmSettingsPaneView *pv_, NSInteger index_) { \
    SM_SETTINGS_UNUSED(pv_); \
    return sm_settings_emit_u8((uint8_t)(cmd_), (uint8_t)index_) ? YES : NO; \
}

static void sm_settings_build_error_banner(SmSettingsPaneView *v);
static void sm_settings_build_general(SmSettingsPaneView *v);
static void sm_settings_build_layout(SmSettingsPaneView *v);
static void sm_settings_build_workspaces(SmSettingsPaneView *v);
static void sm_settings_build_activity(SmSettingsPaneView *v);
static void sm_settings_build_labs(SmSettingsPaneView *v);

/* ------------------------------------------------------------------------- */
/* Pane metadata & dispatch                                                  */
/* ------------------------------------------------------------------------- */

NSString *sm_settings_pane_title(NSInteger pane) {
    switch (pane) {
        case SM_SETTINGS_PANE_LAYOUT:
            return @"Layout";
        case SM_SETTINGS_PANE_WORKSPACES:
            return @"Workspaces";
        case SM_SETTINGS_PANE_RULES:
            return @"Rules";
        case SM_SETTINGS_PANE_SHORTCUTS:
            return @"Shortcuts";
        case SM_SETTINGS_PANE_ACTIVITY:
            return @"Activity";
        case SM_SETTINGS_PANE_LABS:
            return @"Labs";
        case SM_SETTINGS_PANE_GENERAL:
        default:
            return @"General";
    }
}

NSString *sm_settings_pane_symbol(NSInteger pane) {
    switch (pane) {
        case SM_SETTINGS_PANE_LAYOUT:
            return @"rectangle.split.2x1";
        case SM_SETTINGS_PANE_WORKSPACES:
            return @"display.2";
        case SM_SETTINGS_PANE_RULES:
            return @"square.grid.2x2";
        case SM_SETTINGS_PANE_SHORTCUTS:
            return @"keyboard";
        case SM_SETTINGS_PANE_ACTIVITY:
            return @"clock.arrow.circlepath";
        case SM_SETTINGS_PANE_LABS:
            return @"flask";
        case SM_SETTINGS_PANE_GENERAL:
        default:
            return @"gearshape";
    }
}

void sm_settings_build_pane(SmSettingsPaneView *v) {
    sm_settings_build_error_banner(v);
    switch (v.pane) {
        case SM_SETTINGS_PANE_LAYOUT:
            sm_settings_build_layout(v);
            break;
        case SM_SETTINGS_PANE_WORKSPACES:
            sm_settings_build_workspaces(v);
            break;
        case SM_SETTINGS_PANE_RULES:
            sm_settings_build_rules(v);
            break;
        case SM_SETTINGS_PANE_SHORTCUTS:
            sm_settings_build_shortcuts(v);
            break;
        case SM_SETTINGS_PANE_ACTIVITY:
            sm_settings_build_activity(v);
            break;
        case SM_SETTINGS_PANE_LABS:
            sm_settings_build_labs(v);
            break;
        case SM_SETTINGS_PANE_GENERAL:
        default:
            sm_settings_build_general(v);
            break;
    }
}

/* Error banner shared by every pane (no-op when `error_kind == 0`). */
static void sm_settings_build_error_banner(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    if (m == nil || m.errorKind == SM_SETTINGS_ERR_NONE) {
        return;
    }
    NSString *title = @"Spaceman couldn't apply that change";
    NSString *button = nil;
    SmSettingsActionBlock action = nil;
    if (m.errorKind == SM_SETTINGS_ERR_CONFIG) {
        title = @"config.toml needs attention";
        button = @"Edit";
        action = SM_EMIT_BLOCK(SM_SETTINGS_CMD_OPEN_CONFIG);
    } else if (m.errorKind == SM_SETTINGS_ERR_UI) {
        title = @"Settings couldn't update";
    }
    /* Only UI errors are dismissable; config and agent errors clear when their cause does. */
    SmSettingsActionBlock dismiss = m.errorKind == SM_SETTINGS_ERR_UI ? SM_EMIT_BLOCK(SM_SETTINGS_CMD_DISMISS_ERROR) : nil;
    sm_b_banner(v, SmSettingsInkDanger, @"exclamationmark.triangle.fill", title, m.errorBanner, button, action, dismiss);
}

/* ------------------------------------------------------------------------- */
/* General                                                                   */
/* ------------------------------------------------------------------------- */

static NSString *sm_active_workspaces_text(SmSettingsModel *m) {
    if (m.activeWorkspaces.count == 0) {
        return nil;
    }
    NSMutableArray<NSString *> *labels = [[NSMutableArray alloc] init];
    for (NSNumber *n in m.activeWorkspaces) {
        [labels addObject:[m labelForWorkspace:(uint8_t)n.unsignedIntValue]];
        if (labels.count >= 8) {
            break;
        }
    }
    NSString *joined = [labels componentsJoinedByString:@", "];
    if (m.activeWorkspaces.count > labels.count) {
        joined = [joined stringByAppendingString:@", …"];
    }
    return m.activeWorkspaces.count == 1
        ? [NSString stringWithFormat:@"Active on workspace %@", joined]
        : [NSString stringWithFormat:@"Active on workspaces %@", joined];
}

typedef struct SmUpdateChannelSpec {
    uint8_t channel;
    NSString *__unsafe_unretained name;
    NSString *__unsafe_unretained detail;
    NSString *__unsafe_unretained copy;
} SmUpdateChannelSpec;

static const SmUpdateChannelSpec kSmUpdateChannels[] = {
    { SM_SETTINGS_CHANNEL_BETA,   @"Beta",   @"Beta channel",   @"Early preview releases" },
    { SM_SETTINGS_CHANNEL_STABLE, @"Stable", @"Stable channel", @"Tested releases" },
    { SM_SETTINGS_CHANNEL_DEV,    @"Dev",    @"Dev channel",    @"Every change merged to dev" },
};

static const SmUpdateChannelSpec *sm_update_channel_spec(uint8_t channel) {
    size_t n = sizeof(kSmUpdateChannels) / sizeof(kSmUpdateChannels[0]);
    for (size_t i = 0; i < n; i++) {
        if (kSmUpdateChannels[i].channel == channel) {
            return &kSmUpdateChannels[i];
        }
    }
    return NULL;
}

static NSString *sm_update_channel_name(uint8_t channel) {
    const SmUpdateChannelSpec *spec = sm_update_channel_spec(channel);
    return spec != NULL ? spec->name : nil;
}

static NSString *sm_update_channel_detail(uint8_t channel) {
    const SmUpdateChannelSpec *spec = sm_update_channel_spec(channel);
    return spec != NULL ? spec->detail : nil;
}

static NSString *sm_update_channel_copy(uint8_t channel) {
    const SmUpdateChannelSpec *spec = sm_update_channel_spec(channel);
    return spec != NULL ? spec->copy : nil;
}

static NSString *sm_update_switch_channel_label(NSString *raw, uint8_t fallback) {
    if ([raw isEqualToString:@"beta"]) {
        return @"Beta";
    }
    if ([raw isEqualToString:@"stable"]) {
        return @"Stable";
    }
    if ([raw isEqualToString:@"dev"]) {
        return @"Dev";
    }
    if (raw.length > 0) {
        return raw;
    }
    return sm_update_channel_name(fallback) ?: @"channel";
}

static void sm_settings_build_updates_card(SmSettingsPaneView *v, SmSettingsModel *m) {
    NSString *ch = sm_update_channel_detail(m.updateChannel);
    NSString *title = @"Updates unavailable";
    NSString *detail = @"Updates are turned off for this copy";
    SmSettingsInk detailInk = SmSettingsInkSecondary;
    NSString *buttonLabel = nil;
    SmSettingsButtonTone buttonTone = SmSettingsButtonStandard;
    uint8_t buttonCmd = 0u;
    NSString *switchSha = nil;

    switch (m.updateStatus) {
        case SM_SETTINGS_UPDATE_SOURCE_BUILD:
            title = @"Built from source";
            detail = @"Updates are disabled for local builds";
            break;
        case SM_SETTINGS_UPDATE_IDLE:
            title = @"Updates";
            detail = ch;
            buttonLabel = @"Check";
            buttonTone = SmSettingsButtonStandard;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_CHECK_UPDATES;
            break;
        case SM_SETTINGS_UPDATE_CHECKING:
            title = @"Checking for updates\u2026";
            detail = ch;
            break;
        case SM_SETTINGS_UPDATE_UP_TO_DATE:
            title = @"Spaceman is up to date";
            detail = ch;
            buttonLabel = @"Check";
            buttonTone = SmSettingsButtonStandard;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_CHECK_UPDATES;
            break;
        case SM_SETTINGS_UPDATE_DOWNLOADING:
            title = @"Downloading update\u2026";
            detail = ch;
            break;
        case SM_SETTINGS_UPDATE_READY:
            title = [NSString stringWithFormat:@"Spaceman %@ is ready", m.updateVersion ?: @""];
            if (m.updateDetail.length > 0) {
                detail = m.updateDetail;
                detailInk = SmSettingsInkWarning;
            } else {
                detail = @"Windows are restored before it restarts";
            }
            buttonLabel = @"Install & restart";
            buttonTone = SmSettingsButtonAccent;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_INSTALL_UPDATE;
            break;
        case SM_SETTINGS_UPDATE_SWITCH: {
            NSString *targetLabel = sm_update_switch_channel_label(m.updateDetail, m.updateChannel);
            title = [NSString stringWithFormat:@"Spaceman %@ is on %@", m.updateVersion ?: @"", targetLabel];
            detail = @"Switching installs it";
            buttonLabel = [NSString stringWithFormat:@"Switch to %@", targetLabel];
            buttonTone = SmSettingsButtonAccent;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_CONFIRM_UPDATE_SWITCH;
            switchSha = [m.updateSwitchSha256 copy] ?: @"";
            break;
        }
        case SM_SETTINGS_UPDATE_DOWNLOAD:
            title = [NSString stringWithFormat:@"Spaceman %@ is out", m.updateVersion ?: @""];
            detail = @"Move Spaceman to Applications to update in place";
            buttonLabel = @"Download";
            buttonTone = SmSettingsButtonAccent;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_DOWNLOAD_UPDATE;
            break;
        case SM_SETTINGS_UPDATE_INSTALLING:
            title = @"Restarting\u2026";
            detail = @"Installing update";
            break;
        case SM_SETTINGS_UPDATE_NEEDS_REOPEN:
            title = [NSString stringWithFormat:@"Spaceman %@ is installed", m.updateVersion ?: @""];
            detail = m.updateDetail.length > 0 ? m.updateDetail : @"Quit and reopen Spaceman to finish updating";
            detailInk = SmSettingsInkWarning;
            buttonLabel = @"Quit Spaceman";
            buttonTone = SmSettingsButtonAccent;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_QUIT;
            break;
        case SM_SETTINGS_UPDATE_FAILED:
            if (m.updateDetail.length > 0) {
                title = @"The update didn't install";
                detail = m.updateDetail;
            } else {
                title = @"Couldn't check for updates";
                detail = @"It tries again soon";
            }
            detailInk = SmSettingsInkWarning;
            buttonLabel = @"Check again";
            buttonTone = SmSettingsButtonStandard;
            buttonCmd = (uint8_t)SM_SETTINGS_CMD_CHECK_UPDATES;
            break;
        case SM_SETTINGS_UPDATE_UNAVAILABLE:
        default:
            break;
    }

    sm_b_begin_card(v, @"Updates");
    NSRect updateRow = sm_b_row(v, detail.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
    CGFloat trailingW = 0.0;
    if (buttonLabel != nil) {
        CGFloat buttonW = 0.0;
        if (buttonCmd == (uint8_t)SM_SETTINGS_CMD_CONFIRM_UPDATE_SWITCH) {
            NSString *offerSha = switchSha ?: @"";
            buttonW = sm_b_row_buttons(v, updateRow, @"general.updates", @[ buttonLabel ], @[ @"" ], buttonTone,
                ^(SmSettingsPaneView *pv_, NSInteger index_) {
                    SM_SETTINGS_UNUSED(pv_);
                    SM_SETTINGS_UNUSED(index_);
                    SmBuf b;
                    sm_settings_build_str(&b, (uint8_t)SM_SETTINGS_CMD_CONFIRM_UPDATE_SWITCH, offerSha);
                    (void)sm_settings_buf_send(&b);
                });
        } else {
            buttonW = sm_b_row_buttons(v, updateRow, @"general.updates", @[ buttonLabel ], @[ @"" ], buttonTone,
                SM_EMIT_BUTTON_BLOCK(buttonCmd));
        }
        trailingW = buttonW + 12.0;
    }
    sm_b_row_text(v, updateRow, @"arrow.triangle.2.circlepath", title, detail, detailInk, trailingW);
    sm_b_anchor(v, @"updates", updateRow);

    BOOL updatesEnabled = m.updateStatus != SM_SETTINGS_UPDATE_SOURCE_BUILD
        && m.updateStatus != SM_SETTINGS_UPDATE_UNAVAILABLE
        && m.stampedChannel != SM_SETTINGS_CHANNEL_NONE;
    if (updatesEnabled) {
        BOOL isBetaBuild = m.stampedChannel == SM_SETTINGS_CHANNEL_BETA;
        NSArray<NSString *> *channelLabels = isBetaBuild
            ? @[ @"Beta", @"Stable", @"Dev" ]
            : @[ @"Stable", @"Dev" ];
        NSInteger selected = 0;
        if (isBetaBuild) {
            if (m.updateChannel == SM_SETTINGS_CHANNEL_STABLE) {
                selected = 1;
            } else if (m.updateChannel == SM_SETTINGS_CHANNEL_DEV) {
                selected = 2;
            }
        } else if (m.updateChannel == SM_SETTINGS_CHANNEL_DEV) {
            selected = 1;
        }
        NSInteger shown = (NSInteger)llround([v optimisticValueForKey:@"general.updateChannel" fallback:(double)selected]);
        uint8_t shownChannel = (uint8_t)SM_SETTINGS_CHANNEL_STABLE;
        if (isBetaBuild) {
            shownChannel = shown == 0 ? (uint8_t)SM_SETTINGS_CHANNEL_BETA
                : (shown == 2 ? (uint8_t)SM_SETTINGS_CHANNEL_DEV : (uint8_t)SM_SETTINGS_CHANNEL_STABLE);
        } else if (shown == 1) {
            shownChannel = (uint8_t)SM_SETTINGS_CHANNEL_DEV;
        }
        NSString *channelCopy = sm_update_channel_copy(shownChannel);
        NSRect channelRow = sm_b_row(v, channelCopy.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
        sm_b_row_text(v, channelRow, @"arrow.triangle.branch", @"Update channel", channelCopy, SmSettingsInkSecondary,
            sm_settings_segmented_w(channelLabels, SmSettingsSegmentRegular) + 12.0);
        sm_b_segmented(v, channelRow, @"general.updateChannel", channelLabels, selected,
            ^BOOL(SmSettingsPaneView *pv, NSInteger index) {
                SM_SETTINGS_UNUSED(pv);
                uint8_t wire = 0u;
                if (isBetaBuild) {
                    if (index == 0) {
                        wire = (uint8_t)SM_SETTINGS_CHANNEL_BETA;
                    } else if (index == 1) {
                        wire = (uint8_t)SM_SETTINGS_CHANNEL_STABLE;
                    } else if (index == 2) {
                        wire = (uint8_t)SM_SETTINGS_CHANNEL_DEV;
                    }
                } else {
                    if (index == 0) {
                        wire = (uint8_t)SM_SETTINGS_CHANNEL_STABLE;
                    } else if (index == 1) {
                        wire = (uint8_t)SM_SETTINGS_CHANNEL_DEV;
                    }
                }
                if (wire == 0u) {
                    return NO;
                }
                return sm_settings_emit_u8((uint8_t)SM_SETTINGS_CMD_SET_UPDATE_CHANNEL, wire) ? YES : NO;
            });
        sm_b_anchor(v, @"update-channel", channelRow);
    }
    sm_b_end_card(v);
}

static void sm_settings_build_general(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    BOOL trusted = [m hasFlag0:SM_SETTINGS_F0_ACCESSIBILITY];
    BOOL automatic = [m hasFlag0:SM_SETTINGS_F0_AUTOMATIC];
    NSString *list = m.permissionListName.length > 0 ? m.permissionListName : @"Accessibility";

    if (!trusted) {
        sm_b_banner(v, SmSettingsInkWarning, @"lock.shield", @"Allow Spaceman to arrange windows",
            [NSString stringWithFormat:@"System Settings › Privacy & Security › %@", list], @"Open Settings",
            SM_EMIT_BLOCK(SM_SETTINGS_CMD_OPEN_ACCESSIBILITY), nil);
        sm_b_anchor(v, @"accessibility", NSMakeRect(v.columnX, v.cursorY - SM_DS_BANNER_H, v.columnW, SM_DS_BANNER_H));
    }

    sm_b_begin_card(v, nil);
    if (!trusted) {
        /* Tiling cannot start without the permission: a status row, not a dead switch. */
        NSRect autoRow = sm_b_row(v, SM_DS_DESC_ROW_H);
        NSString *autoSub = [NSString stringWithFormat:@"Requires %@ permission", list];
        sm_b_row_text(v, autoRow, @"rectangle.split.3x1", @"Automatic tiling", autoSub, SmSettingsInkWarning, 64.0);
        NSFont *offFont = sm_settings_font(12.0, NSFontWeightMedium);
        CGFloat offW = ceil(sm_draw_text_width(@"Off", offFont));
        /* Sized to its content, so "Off" ends on the same edge as the switches below. */
        NSRect status = sm_b_trailing(autoRow, SM_DS_DOT + 6.0 + offW, 18.0);
        [v addNode:status draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
            SmSettingsPalette pal = pv.pal;
            sm_settings_dot(ctx, status.origin.x + SM_DS_DOT / 2.0, NSMidY(status), SM_DS_DOT, pal.label_tertiary);
            sm_settings_text(@"Off", offFont, pal.label_tertiary,
                NSMakeRect(status.origin.x + SM_DS_DOT + 6.0, status.origin.y, offW, status.size.height),
                SmSettingsAlignLeft);
        }];
        sm_b_anchor(v, @"tiling", autoRow);
    } else {
        NSString *autoSub = automatic ? sm_active_workspaces_text(m) : @"Windows stay where you place them";
        NSRect autoRow = sm_b_row(v, autoSub.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
        sm_b_switch_row(v, autoRow, @"general.auto", @"rectangle.split.3x1", @"Automatic tiling", autoSub,
            SmSettingsInkSecondary, automatic, ^BOOL(SmSettingsPaneView *pv, BOOL next) {
                SM_SETTINGS_UNUSED(pv);
                SM_SETTINGS_UNUSED(next);
                return sm_settings_emit((uint8_t)SM_SETTINGS_CMD_TOGGLE_AUTOMATIC) ? YES : NO;
            });
        sm_b_anchor(v, @"tiling", autoRow);
    }

    BOOL pause = [m hasFlag0:SM_SETTINGS_F0_PAUSE_ON_BUILTIN];
    /* Keep an enabled pause visible in clamshell mode so it can still be turned off. */
    if ([m hasFlag0:SM_SETTINGS_F0_HAS_BUILTIN] || pause) {
        NSRect pauseRow = sm_b_row(v, SM_DS_ROW_H);
        sm_b_switch_row(v, pauseRow, @"general.pause", @"laptopcomputer", @"Pause on built-in display", nil,
            SmSettingsInkSecondary, pause, ^BOOL(SmSettingsPaneView *pv, BOOL next) {
                SM_SETTINGS_UNUSED(pv);
                return sm_settings_emit_u8((uint8_t)SM_SETTINGS_CMD_SET_PAUSE_ON_BUILTIN, next ? 1u : 0u) ? YES : NO;
            });
        sm_b_anchor(v, @"pause-on-builtin-display", pauseRow);
    }

    NSString *loginSub = nil;
    SmSettingsInk loginInk = SmSettingsInkSecondary;
    BOOL loginOn = m.loginStatus == SM_LOGIN_ENABLED || m.loginStatus == SM_LOGIN_REQUIRES_APPROVAL;
    BOOL needsApproval = m.loginStatus == SM_LOGIN_REQUIRES_APPROVAL;
    if (needsApproval) {
        loginSub = @"Approve Spaceman in Login Items";
        loginInk = SmSettingsInkWarning;
    } else if (m.loginStatus == SM_SETTINGS_LOGIN_FAILED) {
        loginSub = m.loginError.length > 0 ? m.loginError : @"macOS didn't accept the change";
        loginInk = SmSettingsInkDanger;
    }
    NSRect loginRow = sm_b_row(v, loginSub.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
    CGFloat openW = needsApproval ? sm_settings_button_w(@"", @"Open") : 0.0;
    sm_b_hover(v, loginRow, @"general.login");
    sm_b_row_text(v, loginRow, @"arrow.up.forward.app", @"Launch at login", loginSub, loginInk,
        SM_DS_SWITCH_W + 12.0 + (needsApproval ? openW + 12.0 : 0.0));
    sm_b_switch(v, loginRow, @"general.login", loginOn, ^BOOL(SmSettingsPaneView *pv, BOOL next) {
        SM_SETTINGS_UNUSED(pv);
        SM_SETTINGS_UNUSED(next);
        return sm_settings_emit((uint8_t)SM_SETTINGS_CMD_TOGGLE_LAUNCH_AT_LOGIN) ? YES : NO;
    });
    if (needsApproval) {
        NSRect b = NSMakeRect(NSMaxX(loginRow) - SM_DS_ROW_PX - SM_DS_SWITCH_W - 12.0 - openW,
            NSMidY(loginRow) - SM_DS_BUTTON_H / 2.0, openW, SM_DS_BUTTON_H);
        sm_b_button(v, b, @"general.login.open", @"", @"Open", SmSettingsButtonStandard,
            SM_EMIT_BLOCK(SM_SETTINGS_CMD_OPEN_LOGIN_ITEMS));
    }
    sm_b_anchor(v, @"login", loginRow);
    sm_b_end_card(v);

    /* Interface */
    sm_b_begin_card(v, @"Interface");
    NSInteger hudMode = [m hasFlag0:SM_SETTINGS_F0_HUD_ENABLED] ? (NSInteger)m.hudStyle + 1 : 0;
    NSInteger hudShown = (NSInteger)llround([v optimisticValueForKey:@"general.hud" fallback:(double)hudMode]);
    NSRect hudRow = sm_b_row(v, SM_DS_ROW_H);
    NSArray<NSString *> *hudLabels = @[ @"Off", @"Icons", @"Layouts" ];
    sm_b_row_text(v, hudRow, @"rectangle.bottomthird.inset.filled", @"Workspace indicator", nil, SmSettingsInkSecondary,
        sm_settings_segmented_w(hudLabels, SmSettingsSegmentRegular) + 12.0);
    sm_b_segmented(v, hudRow, @"general.hud", hudLabels, hudMode, SM_EMIT_INDEX_BLOCK(SM_SETTINGS_CMD_SET_HUD_MODE));
    sm_b_anchor(v, @"hud", hudRow);

    NSRect posRow = sm_b_disclose_begin(v, @"dis.general.hudpos", hudShown != 0, SM_DS_ROW_H);
    if (!NSIsEmptyRect(posRow)) {
        NSArray<NSString *> *posLabels = @[ @"Bottom", @"Top" ];
        sm_b_row_text(v, posRow, @"arrow.up.and.down", @"Indicator position", nil, SmSettingsInkSecondary,
            sm_settings_segmented_w(posLabels, SmSettingsSegmentRegular) + 12.0);
        sm_b_segmented(v, posRow, @"general.hudpos", posLabels, (NSInteger)m.hudPosition,
            SM_EMIT_INDEX_BLOCK(SM_SETTINGS_CMD_SET_HUD_POSITION));
        sm_b_anchor(v, @"indicator-position", posRow);
    }
    sm_b_disclose_end(v);

    NSInteger menuShown = (NSInteger)llround([v optimisticValueForKey:@"general.menubar" fallback:(double)m.menuBarIcon]);
    NSString *menuSub = menuShown == SM_SETTINGS_MENU_OFF ? @"Reopen Spaceman from Spotlight to open Settings" : nil;
    NSRect menuRow = sm_b_row(v, menuSub != nil ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
    NSArray<NSString *> *menuLabels = @[ @"Full", @"Compact", @"Off" ];
    sm_b_row_text(v, menuRow, @"menubar.rectangle", @"Menu bar icon", menuSub, SmSettingsInkSecondary,
        sm_settings_segmented_w(menuLabels, SmSettingsSegmentRegular) + 12.0);
    sm_b_segmented(v, menuRow, @"general.menubar", menuLabels, (NSInteger)m.menuBarIcon,
        SM_EMIT_INDEX_BLOCK(SM_SETTINGS_CMD_SET_MENU_BAR_ICON));
    sm_b_anchor(v, @"menu-bar-icon", menuRow);
    sm_b_end_card(v);

    /* Navigation */
    sm_b_begin_card(v, @"Navigation");
    NSInteger mffShown = (NSInteger)llround([v optimisticValueForKey:@"general.mff" fallback:(double)m.mouseFollows]);
    NSString *mffSub = nil;
    if (mffShown == SM_SETTINGS_MFF_DISPLAY) {
        mffSub = @"The pointer jumps to the focused display";
    } else if (mffShown == SM_SETTINGS_MFF_WINDOW) {
        mffSub = @"The pointer jumps to the focused window";
    }
    NSRect mffRow = sm_b_row(v, mffSub != nil ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
    NSArray<NSString *> *mffLabels = @[ @"Off", @"Display", @"Window" ];
    sm_b_row_text(v, mffRow, @"cursorarrow.rays", @"Mouse follows focus", mffSub, SmSettingsInkSecondary,
        sm_settings_segmented_w(mffLabels, SmSettingsSegmentRegular) + 12.0);
    sm_b_segmented(v, mffRow, @"general.mff", mffLabels, (NSInteger)m.mouseFollows,
        SM_EMIT_INDEX_BLOCK(SM_SETTINGS_CMD_SET_MOUSE_FOLLOWS));
    sm_b_anchor(v, @"mouse-follows-focus", mffRow);
    sm_b_end_card(v);

    /* Updates */
    sm_settings_build_updates_card(v, m);

    /* Configuration */
    sm_b_begin_card(v, @"Configuration");
    NSRect cfgRow = sm_b_row(v, SM_DS_DESC_ROW_H);
    CGFloat cfgW = sm_b_row_buttons(v, cfgRow, @"general.config", @[ @"Show in Finder", @"Edit" ], @[ @"", @"" ],
        SmSettingsButtonStandard, ^(SmSettingsPaneView *pv, NSInteger index) {
            SM_SETTINGS_UNUSED(pv);
            (void)sm_settings_emit(index == 0 ? (uint8_t)SM_SETTINGS_CMD_REVEAL_CONFIG : (uint8_t)SM_SETTINGS_CMD_OPEN_CONFIG);
        });
    NSString *cfgPath = m.configDisplayPath.length > 0 ? m.configDisplayPath : m.configPath;
    sm_b_row_text(v, cfgRow, @"doc.text", @"config.toml", cfgPath, SmSettingsInkSecondary, cfgW + 12.0);
    sm_b_anchor(v, @"config", cfgRow);

    NSRect tourRow = sm_b_row(v, SM_DS_ROW_H);
    CGFloat tourW = sm_b_row_buttons(v, tourRow, @"general.setup-tour", @[ @"Run" ], @[ @"" ],
        SmSettingsButtonStandard, SM_EMIT_BUTTON_BLOCK(SM_SETTINGS_CMD_RUN_SETUP));
    sm_b_row_text(v, tourRow, @"sparkles", @"Setup tour", nil, SmSettingsInkSecondary, tourW + 12.0);
    sm_b_anchor(v, @"setup-tour", tourRow);

    NSRect quitRow = sm_b_row(v, SM_DS_DESC_ROW_H);
    CGFloat quitW = sm_b_row_buttons(v, quitRow, @"general.quit", @[ @"Quit" ], @[ @"" ], SmSettingsButtonDanger,
        SM_EMIT_BUTTON_BLOCK(SM_SETTINGS_CMD_QUIT));
    sm_b_row_text(v, quitRow, @"power", @"Quit Spaceman", @"Restores parked windows before quitting",
        SmSettingsInkSecondary, quitW + 12.0);
    sm_b_anchor(v, @"quit", quitRow);
    sm_b_end_card(v);
}

/* ------------------------------------------------------------------------- */
/* Layout                                                                    */
/* ------------------------------------------------------------------------- */

/* Slider reach: 32 pt between windows (oracle `SLIDER_MAX`) and 64 pt at screen edges;
 * `config.toml` takes more (48 between windows, 128 at an edge) and the rows show such
 * values as out of range. */
#define SM_LAYOUT_GAP_MAX 32
#define SM_LAYOUT_EDGE_GAP_MAX 64

typedef NS_ENUM(NSInteger, SmSpacingField) {
    SmSpacingInner = 0,
    SmSpacingEdges = 1,
    SmSpacingMaxWidth = 2,
    SmSpacingMaxHeight = 3,
    SmSpacingTop = 4,
    SmSpacingBottom = 5,
    SmSpacingLeft = 6,
    SmSpacingRight = 7,
};

typedef struct SmSpacingDraft {
    int32_t inner;
    int32_t top;
    int32_t bottom;
    int32_t left;
    int32_t right;
    int32_t max_w;
    int32_t max_h;
} SmSpacingDraft;

static void sm_spacing_apply(SmSpacingDraft *s, SmSpacingField field, int32_t value) {
    switch (field) {
        case SmSpacingInner:
            s->inner = value;
            break;
        case SmSpacingEdges:
            s->top = value;
            s->bottom = value;
            s->left = value;
            s->right = value;
            break;
        case SmSpacingMaxWidth:
            s->max_w = value;
            break;
        case SmSpacingMaxHeight:
            s->max_h = value;
            break;
        case SmSpacingTop:
            s->top = value;
            break;
        case SmSpacingBottom:
            s->bottom = value;
            break;
        case SmSpacingLeft:
            s->left = value;
            break;
        case SmSpacingRight:
            s->right = value;
            break;
    }
}

/* Model spacing with any in-flight slider drafts layered on (all edges, then single edges). */
static SmSpacingDraft sm_spacing_current(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    SmSpacingDraft s = { m.gapInner, m.gapTop, m.gapBottom, m.gapLeft, m.gapRight, m.maxWidth, m.maxHeight };
    static NSString *const keys[8] = {
        @"slider.gap.inner", @"slider.gap.edges", @"slider.gap.maxw", @"slider.gap.maxh",
        @"slider.gap.top", @"slider.gap.bottom", @"slider.gap.left", @"slider.gap.right",
    };
    for (NSInteger i = 0; i < 8; i++) {
        NSNumber *d = v.drafts[keys[i]];
        if (d != nil) {
            sm_spacing_apply(&s, (SmSpacingField)i, d.intValue);
        }
    }
    return s;
}

static BOOL sm_spacing_commit(SmSettingsPaneView *v, SmSpacingField field, int32_t value) {
    SmSpacingDraft s = sm_spacing_current(v);
    sm_spacing_apply(&s, field, value);
    SmBuf b;
    sm_settings_build_spacing(&b, s.inner, s.top, s.bottom, s.left, s.right, s.max_w, s.max_h);
    return sm_settings_buf_send(&b) ? YES : NO;
}

static SmSettingsCommitBlock sm_spacing_commit_block(SmSpacingField field) {
    return ^BOOL(SmSettingsPaneView *pv, int32_t value) {
        return sm_spacing_commit(pv, field, value);
    };
}

static SmSettingsSliderRange sm_gap_range(int32_t value, int32_t max_value, BOOL mixed) {
    SmSettingsSliderRange r = { value, 0, max_value, 1, 0, SmSettingsSliderPoints, mixed };
    return r;
}

static NSRect sm_rect_lerp(NSRect a, NSRect b, CGFloat t) {
    return NSMakeRect(
        a.origin.x + (b.origin.x - a.origin.x) * t, a.origin.y + (b.origin.y - a.origin.y) * t,
        a.size.width + (b.size.width - a.size.width) * t, a.size.height + (b.size.height - a.size.height) * t
    );
}

/* Maps a config gap onto the miniature: 0 touches, 8 pt reads as ~4 pt of air, 32 pt as
 * ~7.5 pt, and the curve saturates so huge `config.toml` values never swallow the screen. */
static CGFloat sm_mini_gap(int32_t gap, CGFloat scale) {
    if (gap <= 0) {
        return 0.0;
    }
    return (CGFloat)(8.0 * (1.0 - exp(-(double)gap / 11.5))) * scale;
}

/* Insets `usable` by the scaled edges, never collapsing below a sliver. */
static NSRect sm_mini_area(NSRect usable, SmSpacingDraft s, CGFloat scale) {
    CGFloat l = sm_mini_gap(s.left, scale);
    CGFloat r = sm_mini_gap(s.right, scale);
    CGFloat t = sm_mini_gap(s.top, scale);
    CGFloat b = sm_mini_gap(s.bottom, scale);
    CGFloat w = fmax(usable.size.width - l - r, 8.0);
    CGFloat h = fmax(usable.size.height - t - b, 8.0);
    return NSMakeRect(usable.origin.x + fmin(l, usable.size.width - w), usable.origin.y + fmin(t, usable.size.height - h), w, h);
}

static CGFloat sm_snap_half(CGFloat v) {
    return round(v * 2.0) / 2.0;
}

/* Soft light pool inside the current clip. */
static void sm_draw_light_pool(CGContextRef ctx, CGPoint center, CGFloat radius, SmDrawColor color) {
    const CGFloat comps[8] = { color.r, color.g, color.b, color.a, color.r, color.g, color.b, 0.0 };
    const CGFloat locs[2] = { 0.0, 1.0 };
    CGGradientRef gradient = CGGradientCreateWithColorComponents(sm_draw_srgb(), comps, locs, 2);
    if (gradient == NULL) {
        return;
    }
    CGContextDrawRadialGradient(ctx, gradient, center, 0.0, center, radius, 0);
    CGGradientRelease(gradient);
}

/* Height of the stand under a miniature display drawn at `k`. */
#define SM_MINI_STAND_H 10.0

/* Miniature desktop display: stand, dark glass bezel, wallpaper and a translucent menu bar.
 * `k` scales its details. Calls `draw_windows` clipped to the rounded desktop below the menu
 * bar so window shadows never spill onto the menu bar or bezel at gap 0. */
static void sm_draw_mini_display(
    CGContextRef ctx, NSRect bezel, CGFloat k, SmSettingsPalette pal, CGFloat scale,
    void (^draw_windows)(NSRect usable)
) {
    BOOL light = pal.is_light;
    CGFloat standH = SM_MINI_STAND_H * k;
    CGFloat footH = fmax(3.0 * k, 2.5);
    NSRect neck = NSMakeRect(NSMidX(bezel) - 17.0 * k, NSMaxY(bezel) - 1.0, 34.0 * k, standH);
    NSRect foot = NSMakeRect(NSMidX(bezel) - 32.0 * k, NSMaxY(bezel) + standH - footH, 64.0 * k, footH);
    sm_settings_shadow(ctx, foot, foot.size.height / 2.0, 2.0, 5.0, sm_draw_black(light ? 0.16 : 0.40), scale);
    sm_settings_gradient_round(ctx, neck, 0.0, sm_draw_rgb(light ? 0xA9A9B0 : 0x2C2C30, 1.0),
        sm_draw_rgb(light ? 0xCDCDD3 : 0x4A4A50, 1.0));
    sm_settings_gradient_round(ctx, foot, foot.size.height / 2.0, sm_draw_rgb(light ? 0xDEDEE3 : 0x66666D, 1.0),
        sm_draw_rgb(light ? 0xBDBDC4 : 0x45454A, 1.0));

    CGFloat radius = 9.0 * k;
    CGFloat inset = sm_snap_half(fmax(4.5 * k, 2.5));
    sm_settings_shadow(ctx, bezel, radius, 8.0, 20.0, sm_draw_black(light ? 0.16 : 0.34), scale);
    sm_settings_shadow(ctx, bezel, radius, 1.0, 3.0, sm_draw_black(light ? 0.16 : 0.30), scale);
    sm_settings_fill_round(ctx, bezel, radius, sm_draw_rgb(light ? 0x17171A : 0x09090B, 1.0));
    sm_settings_rim(ctx, bezel, radius, sm_draw_white(light ? 0.30 : 0.26), sm_draw_white(0.10));

    NSRect screen = NSInsetRect(bezel, inset, inset);
    CGFloat screenR = fmax(radius - inset, 2.0);
    CGFloat bar = sm_snap_half(fmax(6.5 * k, 4.0));
    CGPathRef path = sm_settings_create_round_path(screen, screenR);
    if (path != NULL) {
        CGFloat w = screen.size.width;
        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, path);
        CGContextClip(ctx);
        sm_settings_vertical_gradient(ctx, sm_draw_rgb(light ? 0x86B6F5 : 0x24376F, 1.0), sm_draw_rgb(light ? 0xCFE2FB : 0x0D1230, 1.0),
            NSMinY(screen), NSMaxY(screen));
        sm_draw_light_pool(ctx, CGPointMake(NSMinX(screen) + w * 0.12, NSMaxY(screen)), w * 0.62,
            light ? sm_draw_rgb(0xFFFFFF, 0.65) : sm_draw_rgb(0x2F7DFF, 0.50));
        sm_draw_light_pool(ctx, CGPointMake(NSMinX(screen) + w * 0.92, NSMinY(screen)), w * 0.58,
            light ? sm_draw_rgb(0xB79BF2, 0.55) : sm_draw_rgb(0x8E55E8, 0.42));
        /* Menu bar with a hint of its items. */
        sm_draw_set_fill(ctx, light ? sm_draw_white(0.42) : sm_draw_black(0.26));
        CGContextFillRect(ctx, CGRectMake(screen.origin.x, screen.origin.y, w, bar));
        SmDrawColor item = light ? sm_draw_black(0.42) : sm_draw_white(0.52);
        CGFloat itemH = fmax(1.5 * k, 1.0);
        CGFloat itemY = screen.origin.y + (bar - itemH) / 2.0;
        CGFloat x = screen.origin.x + 7.0 * k;
        const CGFloat left[4] = { 3.0, 8.0, 6.0, 7.0 };
        for (int i = 0; i < 4; i++) {
            sm_settings_fill_round(ctx, NSMakeRect(x, itemY, left[i] * k, itemH), itemH / 2.0, sm_settings_alpha(item, i < 2 ? 1.0 : 0.6));
            x += (left[i] + 3.5) * k;
        }
        x = NSMaxX(screen) - 7.0 * k;
        const CGFloat right[3] = { 11.0, 3.5, 3.5 };
        for (int i = 0; i < 3; i++) {
            x -= right[i] * k;
            sm_settings_fill_round(ctx, NSMakeRect(x, itemY, right[i] * k, itemH), itemH / 2.0, sm_settings_alpha(item, 0.6));
            x -= 3.0 * k;
        }
        if (draw_windows != nil) {
            NSRect usable = NSMakeRect(screen.origin.x, screen.origin.y + bar, screen.size.width,
                fmax(screen.size.height - bar, 0.0));
            CGContextClipToRect(ctx, NSRectToCGRect(usable));
            draw_windows(usable);
        }
        CGContextRestoreGState(ctx);
        CGPathRelease(path);
    }
    sm_settings_stroke_inside(ctx, screen, screenR, sm_settings_pixel(ctx), sm_draw_white(light ? 0.22 : 0.12));
}

/* Miniature window. A half-point inset keeps a visible seam when the gap is zero. */
static void sm_draw_mini_window(CGContextRef ctx, NSRect frame, BOOL focused, CGFloat k, SmSettingsPalette pal, CGFloat scale) {
    CGFloat x0 = sm_snap_half(NSMinX(frame)) + 0.5;
    CGFloat y0 = sm_snap_half(NSMinY(frame)) + 0.5;
    NSRect r = NSMakeRect(x0, y0, sm_snap_half(NSMaxX(frame)) - 0.5 - x0, sm_snap_half(NSMaxY(frame)) - 0.5 - y0);
    if (!(r.size.width > 2.0) || !(r.size.height > 2.0)) {
        return;
    }
    BOOL light = pal.is_light;
    CGFloat radius = fmin(4.5 * k, fmin(r.size.width, r.size.height) / 3.0);
    sm_settings_glow(ctx, r, radius, 1.5 * k, 5.0 * k, sm_draw_black(light ? 0.20 : 0.42), scale);
    SmDrawColor top;
    SmDrawColor bottom;
    if (focused) {
        top = light ? sm_draw_rgb(0xFFFFFF, 1.0) : sm_draw_rgb(0x444957, 1.0);
        bottom = light ? sm_draw_rgb(0xF3F6FB, 1.0) : sm_draw_rgb(0x323642, 1.0);
    } else {
        top = light ? sm_draw_rgb(0xFFFFFF, 0.74) : sm_draw_rgb(0x343A4E, 0.88);
        bottom = light ? sm_draw_rgb(0xFFFFFF, 0.60) : sm_draw_rgb(0x272C3E, 0.84);
    }
    sm_settings_gradient_round(ctx, r, radius, top, bottom);
    sm_settings_rim(ctx, r, radius, sm_draw_white(light ? 0.95 : 0.24), light ? sm_draw_black(0.08) : sm_draw_white(0.08));
    if (focused) {
        sm_settings_stroke_inside(ctx, r, radius, 1.0, sm_settings_alpha(pal.accent, light ? 0.85 : 0.90));
    }
    if (r.size.width < 24.0 * k || r.size.height < 16.0 * k) {
        return;
    }
    CGFloat d = 2.6 * k;
    CGFloat pad = 5.0 * k;
    SmDrawColor idle = light ? sm_draw_black(0.18) : sm_draw_white(0.22);
    const SmDrawColor lights[3] = { pal.traffic_close, pal.traffic_min, pal.traffic_zoom };
    for (int i = 0; i < 3; i++) {
        sm_settings_dot(ctx, r.origin.x + pad + d / 2.0 + 4.4 * k * (CGFloat)i, r.origin.y + pad + d / 2.0, d, focused ? lights[i] : idle);
    }
    /* Content hint: a heading and two paragraphs, as far as the window has room. */
    SmDrawColor ink = light ? sm_draw_black(focused ? 0.13 : 0.09) : sm_draw_white(focused ? 0.17 : 0.10);
    const CGFloat widths[8] = { 0.56, 0.80, 0.70, 0.42, 0.74, 0.82, 0.64, 0.36 };
    CGFloat floorY = NSMaxY(r) - fmax(pad, r.size.height * 0.2);
    CGFloat lineW = r.size.width - pad * 2.0;
    CGFloat y = r.origin.y + pad + d + 6.0 * k;
    for (int i = 0; i < 8 && y + 2.5 * k <= floorY; i++) {
        sm_settings_fill_round(ctx, NSMakeRect(r.origin.x + pad, y, lineW * widths[i], 2.5 * k), 1.25 * k, ink);
        y += (i == 0 ? 7.0 : (i == 3 ? 9.0 : 5.5)) * k;
    }
}

/* Centered "Name  detail" line under a miniature display. */
static void sm_draw_stage_caption(NSString *name, NSString *detail, NSRect box, SmSettingsPalette pal) {
    NSFont *nameFont = sm_settings_font(12.0, NSFontWeightMedium);
    NSFont *detailFont = sm_settings_tabular_font(12.0, NSFontWeightRegular);
    CGFloat nameW = ceil(sm_draw_text_width(name, nameFont));
    CGFloat detailW = ceil(sm_draw_text_width(detail, detailFont));
    CGFloat gap = detailW > 0.0 ? 7.0 : 0.0;
    CGFloat x = box.origin.x + fmax((box.size.width - nameW - gap - detailW) / 2.0, 0.0);
    sm_settings_text(name, nameFont, pal.label_primary, NSMakeRect(x, box.origin.y, nameW + 1.0, box.size.height), SmSettingsAlignLeft);
    x += nameW + gap;
    sm_settings_text(detail, detailFont, pal.label_secondary, NSMakeRect(x, box.origin.y, NSMaxX(box) - x + 1.0, box.size.height),
        SmSettingsAlignLeft);
}

static NSString *sm_gap_summary(SmSpacingDraft s) {
    if (s.top != s.bottom || s.top != s.left || s.top != s.right) {
        return [NSString stringWithFormat:@"%d pt between · uneven edges", s.inner];
    }
    if (s.inner == s.top) {
        return s.inner == 0 ? @"No gaps" : [NSString stringWithFormat:@"%d pt gaps", s.inner];
    }
    return [NSString stringWithFormat:@"%d pt between · %d pt edges", s.inner, s.top];
}

static NSString *sm_lone_summary(SmSpacingDraft s) {
    NSString *w = sm_settings_count((uint64_t)MAX(s.max_w, 0));
    NSString *h = sm_settings_count((uint64_t)MAX(s.max_h, 0));
    if (s.max_w > 0 && s.max_h > 0) {
        return [NSString stringWithFormat:@"%@ × %@ pt", w, h];
    }
    return s.max_w > 0 ? [NSString stringWithFormat:@"%@ pt wide", w] : [NSString stringWithFormat:@"%@ pt tall", h];
}

#define SM_STAGE_H         204.0
#define SM_STAGE_CAPTION_H 16.0

static void sm_build_layout_preview(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    SmSpacingDraft s = sm_spacing_current(v);
    BOOL lone = s.max_w > 0 || s.max_h > 0;
    NSInteger modeShown = (NSInteger)llround([v optimisticValueForKey:@"layout.mode" fallback:(double)m.layoutMode]);
    CGFloat modeTarget = modeShown == SM_SETTINGS_LAYOUT_COLUMNS ? 1.0 : 0.0;
    [v anim:@"layout.morph" target:modeTarget omega:SM_DS_OMEGA_THUMB];

    sm_b_begin_card(v, nil);
    NSRect row = sm_b_row(v, SM_STAGE_H);
    sm_b_end_card(v);
    sm_b_anchor(v, @"layout-preview", row);

    /* One 16:9 display, joined by a 21:9 ultrawide of the same height while a lone window
     * is limited; both shrink together when the column is narrow. */
    CGFloat bezelH = lone ? 122.0 : 132.0;
    CGFloat between = lone ? 26.0 : 0.0;
    CGFloat natural = bezelH * (16.0 / 9.0) + between + (lone ? bezelH * (21.0 / 9.0) : 0.0);
    CGFloat fit = fmin(1.0, (row.size.width - 40.0) / natural);
    bezelH = floor(bezelH * fit);
    between = floor(between * fit);
    CGFloat bezelW = floor(bezelH * (16.0 / 9.0));
    CGFloat wideW = lone ? floor(bezelH * (21.0 / 9.0)) : 0.0;
    CGFloat k = bezelH / 140.0;
    CGFloat groupH = bezelH + SM_MINI_STAND_H * k + 12.0 + SM_STAGE_CAPTION_H;
    CGFloat x0 = floor(NSMidX(row) - (bezelW + between + wideW) / 2.0);
    CGFloat y0 = floor(NSMidY(row) - groupH / 2.0) + 1.0;
    NSRect bezel = NSMakeRect(x0, y0, bezelW, bezelH);
    NSRect wide = NSMakeRect(NSMaxX(bezel) + between, y0, wideW, bezelH);
    CGFloat captionY = y0 + groupH - SM_STAGE_CAPTION_H;
    /* A single display's caption may run wider than the display itself. */
    CGFloat spill = lone ? between / 2.0 - 3.0 : 80.0;
    NSString *layoutName = modeShown == SM_SETTINGS_LAYOUT_COLUMNS ? @"Columns" : @"Dwindle";

    [v addNode:row draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        CGFloat scale = pv.shadowScale;
        CGFloat t = fmin(fmax([pv anim:@"layout.morph" target:modeTarget omega:SM_DS_OMEGA_THUMB], 0.0), 1.0);
        sm_draw_mini_display(ctx, bezel, k, pal, scale, ^(NSRect usable) {
            NSRect area = sm_mini_area(usable, s, k);
            CGFloat g = fmin(sm_mini_gap(s.inner, k), fmin(area.size.width, area.size.height) / 4.0);
            CGFloat halfW = (area.size.width - g) / 2.0;
            CGFloat halfH = (area.size.height - g) / 2.0;
            NSRect d0 = NSMakeRect(area.origin.x, area.origin.y, halfW, area.size.height);
            NSRect d1 = NSMakeRect(area.origin.x + halfW + g, area.origin.y, halfW, halfH);
            NSRect d2 = NSMakeRect(area.origin.x + halfW + g, area.origin.y + halfH + g, halfW, halfH);
            CGFloat colW = (area.size.width - g * 2.0) / 3.0;
            NSRect c0 = NSMakeRect(area.origin.x, area.origin.y, colW, area.size.height);
            NSRect c1 = NSMakeRect(area.origin.x + colW + g, area.origin.y, colW, area.size.height);
            NSRect c2 = NSMakeRect(area.origin.x + (colW + g) * 2.0, area.origin.y, colW, area.size.height);
            sm_draw_mini_window(ctx, sm_rect_lerp(d1, c1, t), NO, k, pal, scale);
            sm_draw_mini_window(ctx, sm_rect_lerp(d2, c2, t), NO, k, pal, scale);
            sm_draw_mini_window(ctx, sm_rect_lerp(d0, c0, t), YES, k, pal, scale);
        });
        sm_draw_stage_caption(layoutName, sm_gap_summary(s),
            NSMakeRect(bezel.origin.x - spill, captionY, bezel.size.width + spill * 2.0, SM_STAGE_CAPTION_H), pal);
        if (!lone) {
            return;
        }
        sm_draw_mini_display(ctx, wide, k, pal, scale, ^(NSRect wideUsable) {
            NSRect wideArea = sm_mini_area(wideUsable, s, k);
            /* A 3440 x 1440 ultrawide. */
            CGFloat unit = wideUsable.size.width / 3440.0;
            CGFloat w = s.max_w > 0 ? fmin((CGFloat)s.max_w * unit, wideArea.size.width) : wideArea.size.width;
            CGFloat h = s.max_h > 0 ? fmin((CGFloat)s.max_h * unit, wideArea.size.height) : wideArea.size.height;
            sm_draw_mini_window(ctx, NSMakeRect(NSMidX(wideArea) - w / 2.0, NSMidY(wideArea) - h / 2.0, w, h), YES, k, pal, scale);
        });
        sm_draw_stage_caption(@"Lone window", sm_lone_summary(s),
            NSMakeRect(wide.origin.x - spill, captionY, wide.size.width + spill * 2.0, SM_STAGE_CAPTION_H), pal);
    }];
}

/* Inline disclosure chevron after the "Screen edges" title. */
static void sm_build_edges_disclosure(SmSettingsPaneView *v, NSRect row, BOOL hasSubtitle, BOOL open) {
    CGFloat textX = row.origin.x + SM_DS_ROW_PX + SM_DS_ROW_ICON_W;
    CGFloat titleW = sm_draw_text_width(@"Screen edges", sm_settings_font(13.0, NSFontWeightMedium));
    CGFloat cy = hasSubtitle ? row.origin.y + (row.size.height - SM_DS_TEXT_H + SM_DS_TITLE_H) / 2.0 : NSMidY(row);
    NSRect chevron = NSMakeRect(textX + titleW + 3.0, cy - 9.0, 18.0, 18.0);
    NSString *key = @"layout.edges.disclose";
    NSString *springKey = @"chev.layout.edges";
    CGFloat target = open ? 1.0 : 0.0;
    [v anim:springKey target:target omega:SM_DS_OMEGA_DISCLOSE];
    [v addNode:chevron draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        SmSettingsInteract fx = [pv interact:key];
        sm_settings_fill_round(ctx, chevron, 5.0, sm_settings_wash(pal, fx));
        CGFloat t = [pv anim:springKey target:target omega:SM_DS_OMEGA_DISCLOSE];
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, NSMidX(chevron), NSMidY(chevron));
        CGContextRotateCTM(ctx, M_PI_2 * fmin(fmax(t, 0.0), 1.0));
        sm_settings_symbol(ctx, @"chevron.right", NSMakeRect(-5.0, -5.0, 10.0, 10.0), 9.0, NSFontWeightSemibold,
            fx == SmSettingsInteractIdle ? pal.label_tertiary : pal.label_primary);
        CGContextRestoreGState(ctx);
    }];
    NSRect hitRect = NSMakeRect(textX - 2.0, cy - 11.0, NSMaxX(chevron) - textX + 4.0, 22.0);
    SmSettingsHit *hit = [v addHit:hitRect key:key click:^(SmSettingsPaneView *pv) {
        pv.disclosures[@"layout.edges"] = @(!open);
        [pv rebuildLayout];
    }];
    hit.tooltip = open ? @"Hide the separate edges" : @"Customize each edge separately";
}

static BOOL sm_slider_out_of_range(SmSettingsSliderRange range) {
    return !range.mixed && (range.value > range.max_value || range.value < range.min_value);
}

/* A slider row is taller only while it has a second line to show. */
static CGFloat sm_slider_row_h(SmSettingsSliderRange range, NSString *detail) {
    return detail.length > 0 || sm_slider_out_of_range(range) ? SM_DS_DESC_ROW_H : SM_DS_ROW_H;
}

static void sm_settings_build_layout(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    sm_build_layout_preview(v);

    sm_b_begin_card(v, @"Arrangement");
    NSInteger modeShown = (NSInteger)llround([v optimisticValueForKey:@"layout.mode" fallback:(double)m.layoutMode]);
    NSString *modeSub = modeShown == SM_SETTINGS_LAYOUT_COLUMNS ? @"Windows share the width in equal columns"
                                                                : @"Each new window splits the focused one";
    NSArray<NSString *> *modeLabels = @[ @"Dwindle", @"Columns" ];
    NSRect modeRow = sm_b_row(v, SM_DS_DESC_ROW_H);
    sm_b_row_text(v, modeRow, @"rectangle.3.group", @"Tiling layout", modeSub, SmSettingsInkSecondary,
        sm_settings_segmented_w(modeLabels, SmSettingsSegmentRegular) + 12.0);
    sm_b_segmented(v, modeRow, @"layout.mode", modeLabels, (NSInteger)m.layoutMode,
        SM_EMIT_INDEX_BLOCK(SM_SETTINGS_CMD_SET_LAYOUT));
    sm_b_anchor(v, @"layout", modeRow);
    sm_b_end_card(v);

    sm_b_begin_card(v, @"Window gaps");
    SmSettingsSliderRange innerRange = sm_gap_range(m.gapInner, SM_LAYOUT_GAP_MAX, NO);
    NSRect innerRow = sm_b_row(v, sm_slider_row_h(innerRange, nil));
    sm_b_slider_row(v, innerRow, @"gap.inner", @"rectangle.split.2x1", @"Between windows", nil,
        innerRange, sm_spacing_commit_block(SmSpacingInner));
    sm_b_anchor(v, @"gaps", innerRow);

    BOOL uniform = m.gapTop == m.gapBottom && m.gapTop == m.gapLeft && m.gapTop == m.gapRight;
    NSNumber *choice = v.disclosures[@"layout.edges"];
    BOOL open = choice != nil ? choice.boolValue : !uniform;
    NSString *edgeDetail = uniform ? nil
        : [NSString stringWithFormat:@"Top %d · Bottom %d · Left %d · Right %d", m.gapTop, m.gapBottom, m.gapLeft, m.gapRight];
    SmSettingsSliderRange edgeRange = sm_gap_range(m.gapTop, SM_LAYOUT_EDGE_GAP_MAX, !uniform);
    BOOL edgeOutOfRange = v.drafts[@"slider.gap.edges"] == nil && sm_slider_out_of_range(edgeRange);
    NSRect edgeRow = sm_b_row(v, sm_slider_row_h(edgeRange, edgeDetail));
    sm_b_slider_row(v, edgeRow, @"gap.edges", @"rectangle.dashed", @"Screen edges", edgeDetail,
        edgeRange, sm_spacing_commit_block(SmSpacingEdges));
    sm_build_edges_disclosure(v, edgeRow, edgeDetail != nil || edgeOutOfRange, open);
    sm_b_anchor(v, @"gaps-edges", edgeRow);

    const int32_t values[4] = { m.gapTop, m.gapBottom, m.gapLeft, m.gapRight };
    CGFloat heights[4];
    CGFloat blockH = 0.0;
    for (NSUInteger i = 0; i < 4; i++) {
        heights[i] = sm_slider_row_h(sm_gap_range(values[i], SM_LAYOUT_EDGE_GAP_MAX, NO), nil);
        blockH += heights[i];
    }
    NSRect block = sm_b_disclose_begin(v, @"dis.layout.edges", open, blockH);
    if (!NSIsEmptyRect(block)) {
        NSArray<NSString *> *keys = @[ @"gap.top", @"gap.bottom", @"gap.left", @"gap.right" ];
        NSArray<NSString *> *titles = @[ @"Top", @"Bottom", @"Left", @"Right" ];
        NSArray<NSString *> *symbols = @[ @"arrow.up.to.line", @"arrow.down.to.line", @"arrow.left.to.line", @"arrow.right.to.line" ];
        const SmSpacingField fields[4] = { SmSpacingTop, SmSpacingBottom, SmSpacingLeft, SmSpacingRight };
        CGFloat y = block.origin.y;
        CGFloat inset = v.separatorInset;
        for (NSUInteger i = 0; i < 4; i++) {
            NSRect er = NSMakeRect(block.origin.x, y, block.size.width, heights[i]);
            if (i > 0) {
                [v addNode:NSMakeRect(er.origin.x, er.origin.y - 1.0, er.size.width, 2.0) draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
                    sm_settings_hairline(ctx, er.origin.x + inset, er.origin.y, er.size.width - inset - SM_DS_ROW_PX, pv.pal.row_sep);
                }];
            }
            sm_b_slider_row(v, er, keys[i], symbols[i], titles[i], nil,
                sm_gap_range(values[i], SM_LAYOUT_EDGE_GAP_MAX, NO),
                sm_spacing_commit_block(fields[i]));
            y += heights[i];
        }
    }
    sm_b_disclose_end(v);
    sm_b_end_card(v);

    sm_b_begin_card(v, @"Lone window");
    SmSettingsSliderRange widthRange = { m.maxWidth, 0, 3840, 20, 0, SmSettingsSliderPointsOrOff, NO };
    NSRect wRow = sm_b_row(v, sm_slider_row_h(widthRange, nil));
    sm_b_slider_row(v, wRow, @"gap.maxw", @"arrow.left.and.right", @"Maximum width", nil, widthRange,
        sm_spacing_commit_block(SmSpacingMaxWidth));
    sm_b_anchor(v, @"max-width", wRow);
    SmSettingsSliderRange heightRange = { m.maxHeight, 0, 2400, 20, 0, SmSettingsSliderPointsOrOff, NO };
    NSRect hRow = sm_b_row(v, sm_slider_row_h(heightRange, nil));
    sm_b_slider_row(v, hRow, @"gap.maxh", @"arrow.up.and.down", @"Maximum height", nil, heightRange,
        sm_spacing_commit_block(SmSpacingMaxHeight));
    sm_b_anchor(v, @"single-window-height", hRow);
    sm_b_end_card(v);
    sm_b_note(v, @"A window alone on a wide display centers within these limits.", SmSettingsInkTertiary);
}

/* ------------------------------------------------------------------------- */
/* Workspaces                                                                */
/* ------------------------------------------------------------------------- */

static NSString *sm_workspace_title(SmSettingsWorkspace *ws) {
    return [NSString stringWithFormat:@"Workspace %@", ws.label];
}

static NSString *sm_display_name(SmSettingsDisplay *d) {
    if (d.title.length > 0) {
        return d.title;
    }
    return d.label.length > 0 ? d.label : d.selector;
}

static NSString *sm_display_caption(SmSettingsDisplay *d) {
    return d.caption.length > 0 ? d.caption : (d.connected ? nil : @"Not connected");
}

static NSString *sm_display_short(SmSettingsDisplay *d) {
    return d.label.length > 0 ? d.label : sm_display_name(d);
}

static BOOL sm_emit_workspace_monitor(uint8_t raw, NSString *selector) {
    SmBuf b;
    sm_settings_build_u8_str(&b, (uint8_t)SM_SETTINGS_CMD_SET_WORKSPACE_MONITOR, raw, selector);
    return sm_settings_buf_send(&b) ? YES : NO;
}

static void sm_workspace_launch_menu(SmSettingsPaneView *v, SmSettingsWorkspace *ws, NSRect anchor) {
    SmSettingsModel *m = v.model;
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Open on switch"];
    [menu addItem:sm_settings_menu_header([NSString stringWithFormat:@"Open on %@", sm_workspace_title(ws)])];
    NSMutableArray<NSString *> *bundles = [[NSMutableArray alloc] init];
    NSMutableSet<NSString *> *seen = [[NSMutableSet alloc] init];
    void (^add)(NSString *) = ^(NSString *bundle) {
        NSData *utf8 = bundle.length > 0 ? [bundle dataUsingEncoding:NSUTF8StringEncoding] : nil;
        if (utf8 == nil || !sm_valid_bundle_id((const uint8_t *)utf8.bytes, (uint64_t)utf8.length)) {
            return;
        }
        NSString *folded = bundle.lowercaseString;
        if (![seen containsObject:folded]) {
            [seen addObject:folded];
            [bundles addObject:bundle];
        }
    };
    /* Preserve insertion order: current launches, routed rules in file order, then running apps. */
    for (NSString *b in ws.launches) {
        add(b);
    }
    for (SmSettingsRule *rule in m.rules) {
        if (rule.workspace == ws.raw) {
            add(rule.bundleId);
        }
    }
    for (NSRunningApplication *app in [v runningRegularApps]) {
        add(app.bundleIdentifier);
    }
    NSMutableSet<NSString *> *launching = [[NSMutableSet alloc] init];
    for (NSString *b in ws.launches) {
        [launching addObject:b.lowercaseString];
    }
    uint8_t raw = ws.raw;
    for (NSString *bundle in bundles) {
        NSString *bid = [bundle copy];
        NSMenuItem *item = sm_settings_menu_item(sm_settings_app_name(bid), ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            SmBuf b;
            sm_settings_build_toggle_ws_launch(&b, raw, bid);
            (void)sm_settings_buf_send(&b);
        }, v);
        item.image = sm_settings_menu_icon(bid);
        item.state = [launching containsObject:bid.lowercaseString] ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:item];
    }
    if (bundles.count == 0) {
        [menu addItem:sm_settings_menu_header(@"No apps running")];
    }
    if (ws.launches.count > 0) {
        [menu addItem:[NSMenuItem separatorItem]];
        [menu addItem:sm_settings_menu_item(@"Clear all", ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            SmBuf b;
            sm_settings_build_toggle_ws_launch(&b, raw, nil);
            (void)sm_settings_buf_send(&b);
        }, v)];
    }
    [v popUpMenu:menu inRect:anchor];
}

static void sm_workspace_display_menu(
    SmSettingsPaneView *v, SmSettingsWorkspace *ws, NSArray<SmSettingsDisplay *> *choices, NSRect anchor
) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Display"];
    [menu addItem:sm_settings_menu_header([NSString stringWithFormat:@"Show %@ on", sm_workspace_title(ws)])];
    uint8_t raw = ws.raw;
    for (SmSettingsDisplay *d in choices) {
        NSString *selector = [d.selector copy];
        NSString *title = d.connected ? sm_display_name(d) : [NSString stringWithFormat:@"%@ (not connected)", sm_display_name(d)];
        NSMenuItem *item = sm_settings_menu_item(title, ^(SmSettingsPaneView *pv) {
            SM_SETTINGS_UNUSED(pv);
            (void)sm_emit_workspace_monitor(raw, selector);
        }, v);
        item.state = [d.selector isEqualToString:ws.assignedSelector] ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:item];
    }
    [v popUpMenu:menu inRect:anchor];
}

#define SM_WS_ROW_H    42.0
#define SM_WS_BADGE    24.0
#define SM_WS_LEAD     (SM_DS_ROW_PX + SM_WS_BADGE + 12.0)
/* Launch apps share one column just past the longest usual title ("Workspace 10"). */
#define SM_WS_APPS_X   (SM_WS_LEAD + 98.0)
#define SM_WS_ICON     18.0
#define SM_WS_ICON_GAP 4.0

/* "Opens Mail", or just the names when there are several. */
static NSString *sm_launch_names(NSArray<NSString *> *launches) {
    if (launches.count == 1) {
        return [@"Opens " stringByAppendingString:sm_settings_app_name(launches[0])];
    }
    NSMutableArray<NSString *> *names = [[NSMutableArray alloc] init];
    for (NSString *bundle in launches) {
        [names addObject:sm_settings_app_name(bundle)];
    }
    return [names componentsJoinedByString:@", "];
}

/* Workspace number in a small squircle; the active one glows in the accent. */
static void sm_draw_workspace_badge(CGContextRef ctx, NSRect badge, NSString *label, BOOL active, SmSettingsPalette pal) {
    CGFloat radius = 7.0;
    if (active) {
        SmDrawColor wash = sm_settings_alpha(pal.accent, pal.is_light ? 0.13 : 0.24);
        sm_settings_gradient_round(ctx, badge, radius, wash, sm_settings_alpha(wash, 0.75));
        sm_settings_rim(ctx, badge, radius, sm_settings_alpha(pal.accent_ink, 0.55), sm_settings_alpha(pal.accent_ink, 0.25));
    } else {
        sm_settings_fill_round(ctx, badge, radius, pal.tonal);
        sm_settings_rim(ctx, badge, radius, pal.card_rim_top, pal.card_rim_bottom);
    }
    sm_settings_text_ink_centered(ctx, label, sm_settings_tabular_font(label.length > 1 ? 11.0 : 12.0, NSFontWeightSemibold),
        active ? pal.accent_ink : sm_draw_mix(pal.label_secondary, pal.label_primary, 0.6), NSMakePoint(NSMidX(badge), NSMidY(badge)));
}

/* Shared popup width for a set of display choices (0 when unused), keeping sibling hint/launch
 * columns aligned. `extra_label` adds a fallback label such as "Choose display" when needed. */
static CGFloat sm_workspace_popup_w(NSArray<SmSettingsDisplay *> *choices, NSString *extra_label) {
    CGFloat maxW = extra_label.length > 0 ? sm_settings_popup_w(extra_label) : 0.0;
    for (SmSettingsDisplay *d in choices) {
        maxW = fmax(maxW, sm_settings_popup_w(sm_display_short(d)));
    }
    return fmin(maxW, 170.0);
}

/* Display picker at the row's trailing edge, at rest until the row is hovered. Returns its width. */
static CGFloat sm_build_workspace_picker(
    SmSettingsPaneView *v, SmSettingsWorkspace *ws, NSArray<SmSettingsDisplay *> *choices, NSRect row, BOOL orphan,
    CGFloat popup_w
) {
    NSMutableArray<NSString *> *labels = [[NSMutableArray alloc] init];
    NSInteger selected = -1;
    for (NSUInteger i = 0; i < choices.count; i++) {
        [labels addObject:sm_display_short(choices[i])];
        if ([choices[i].selector isEqualToString:ws.assignedSelector]) {
            selected = (NSInteger)i;
        }
    }
    NSArray<SmSettingsDisplay *> *targets = [choices copy];
    NSString *key = [NSString stringWithFormat:@"ws.%u.display", ws.raw];
    CGFloat segW = sm_settings_segmented_w(labels, SmSettingsSegmentQuiet);
    if (choices.count == 2 && segW <= row.size.width * 0.40) {
        uint8_t raw = ws.raw;
        sm_b_segmented_in(v, sm_b_trailing(row, segW, SM_DS_SEG_QUIET_H), row, key, labels, SmSettingsSegmentQuiet, selected,
            ^BOOL(SmSettingsPaneView *pv, NSInteger index) {
                SM_SETTINGS_UNUSED(pv);
                if (index < 0 || (NSUInteger)index >= targets.count) {
                    return NO;
                }
                return sm_emit_workspace_monitor(raw, targets[(NSUInteger)index].selector);
            });
        return segW;
    }
    NSString *label = selected >= 0 ? labels[(NSUInteger)selected] : @"Choose display";
    CGFloat w = popup_w;
    NSRect pop = sm_b_trailing(row, w, SM_DS_BUTTON_H);
    [v trackLiftRow:key row:row];
    [v addNode:pop draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        CGFloat lift = [pv rowLift:key row:row forced:orphan];
        sm_settings_draw_popup(ctx, pop, label, sm_draw_mix(pal.label_secondary, pal.label_primary, lift), [pv interact:key],
            lift, pal, pv.shadowScale);
    }];
    [v addHit:NSInsetRect(pop, -2.0, -3.0) key:key click:^(SmSettingsPaneView *pv) {
        sm_workspace_display_menu(pv, ws, targets, pop);
    }];
    return w;
}

static NSFont *sm_workspace_hint_font(void) {
    return sm_settings_tabular_font(11.5, NSFontWeightRegular);
}

/* Widest shortcut hint, capped so a long custom chord cannot squeeze narrow rows. */
static CGFloat sm_workspace_hint_w(NSArray<SmSettingsWorkspace *> *workspaces) {
    CGFloat w = 0.0;
    for (SmSettingsWorkspace *ws in workspaces) {
        if (ws.switchHint.length > 0) {
            w = fmax(w, ceil(sm_draw_text_width(ws.switchHint, sm_workspace_hint_font())));
        }
    }
    return fmin(w, 64.0);
}

/* One workspace row. `choices` are the displays it can move to (empty hides the picker);
 * `orphan` marks a workspace whose display is unknown to macOS right now. */
static void sm_build_workspace_row(
    SmSettingsPaneView *v, SmSettingsWorkspace *ws, NSArray<SmSettingsDisplay *> *choices, BOOL orphan,
    CGFloat popup_w, CGFloat hint_w
) {
    v.separatorInset = SM_WS_LEAD;
    NSRect row = sm_b_row(v, SM_WS_ROW_H);
    NSString *key = [NSString stringWithFormat:@"ws.%u", ws.raw];
    sm_b_anchor(v, key, row);
    /* Row first: the controls added below hit (and draw) above it. */
    NSString *rowKey = [key stringByAppendingString:@".row"];
    [v addHit:row key:rowKey click:nil];

    CGFloat right = NSMaxX(row) - SM_DS_ROW_PX;
    if (choices.count > 1 || (orphan && choices.count > 0)) {
        right -= sm_build_workspace_picker(v, ws, choices, row, orphan, popup_w) + 14.0;
    }

    if (hint_w > 0.0) {
        NSString *hint = ws.switchHint;
        NSRect box = NSMakeRect(right - hint_w, row.origin.y, hint_w, row.size.height);
        [v addNode:box draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
            SM_SETTINGS_UNUSED(ctx);
            sm_settings_text(hint, sm_workspace_hint_font(), pv.pal.label_tertiary, box, SmSettingsAlignRight);
        }];
        right -= hint_w + 8.0;
    }

    BOOL hasLaunch = ws.launches.count > 0;
    NSRect launch = NSMakeRect(right - 24.0, NSMidY(row) - 12.0, 24.0, 24.0);
    NSString *launchKey = [key stringByAppendingString:@".launch"];
    SmSettingsActionBlock openMenu = ^(SmSettingsPaneView *pv) {
        sm_workspace_launch_menu(pv, ws, launch);
    };
    right -= 24.0 + 6.0;

    /* Badge, title, then the launch apps (or why the workspace has no display) in one column. */
    CGFloat titleX = row.origin.x + SM_WS_LEAD;
    CGFloat appsX = row.origin.x + SM_WS_APPS_X;
    CGFloat appsW = fmax(right - appsX, 0.0);
    NSArray<NSString *> *launches = orphan ? @[] : [ws.launches copy];
    NSUInteger room = (NSUInteger)floor((appsW + SM_WS_ICON_GAP) / (SM_WS_ICON + SM_WS_ICON_GAP));
    NSUInteger icons = MIN(MIN(launches.count, (NSUInteger)4), room);
    NSString *note = nil;
    if (orphan) {
        note = [NSString stringWithFormat:@"Assigned to %@", ws.assignedSelector.length > 0 ? ws.assignedSelector : @"a display"];
    } else if (hasLaunch) {
        note = sm_launch_names(launches);
    }
    NSFont *noteFont = sm_settings_font(12.0, NSFontWeightRegular);
    NSFont *overflowFont = sm_settings_tabular_font(11.0, NSFontWeightMedium);
    CGFloat noteX = appsX + (CGFloat)icons * (SM_WS_ICON + SM_WS_ICON_GAP) + (icons > 0 ? 3.0 : 0.0);
    BOOL showNote = note.length > 0 && right - noteX >= 28.0;
    NSString *overflow = nil;
    CGFloat overflowX = appsX;
    if (!orphan && hasLaunch && !showNote && icons < launches.count) {
        while (icons > 0) {
            NSString *cand = [NSString stringWithFormat:@"+%lu", (unsigned long)(launches.count - icons)];
            CGFloat cx = appsX + (CGFloat)icons * (SM_WS_ICON + SM_WS_ICON_GAP);
            if (cx + ceil(sm_draw_text_width(cand, overflowFont)) <= right) {
                overflow = cand;
                overflowX = cx;
                break;
            }
            icons--;
        }
    }
    CGFloat drawnEndX = appsX;
    if (icons > 0) {
        drawnEndX = appsX + (CGFloat)icons * (SM_WS_ICON + SM_WS_ICON_GAP) - SM_WS_ICON_GAP;
    }
    if (showNote) {
        drawnEndX = fmin(noteX + ceil(sm_draw_text_width(note, noteFont)), right);
    } else if (overflow != nil) {
        drawnEndX = fmin(overflowX + ceil(sm_draw_text_width(overflow, overflowFont)), right);
    }
    BOOL showApps = hasLaunch && !orphan && drawnEndX > appsX;
    BOOL launchHidden = hasLaunch && !showApps;
    BOOL orphanBadge = orphan && !showNote;
    if (orphanBadge && right > row.origin.x) {
        SmSettingsHit *warnHit = [v addHit:NSMakeRect(row.origin.x, row.origin.y, right - row.origin.x, row.size.height)
                                       key:[key stringByAppendingString:@".warn"] click:nil];
        warnHit.tooltip = note;
    }
    NSRect appsHit = showApps
        ? NSMakeRect(appsX - 3.0, row.origin.y + 6.0, fmin(drawnEndX + 3.0, right) - (appsX - 3.0), row.size.height - 12.0)
        : NSZeroRect;
    NSString *appsKey = [key stringByAppendingString:@".apps"];

    [v addNode:launch draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        SmSettingsInteract fx = [pv interact:launchKey];
        sm_settings_fill_round(ctx, launch, SM_DS_R_CONTROL, sm_settings_wash(pal, fx));
        SmDrawColor ink = (launchHidden || [pv pointerIn:row]) ? pal.label_secondary : sm_settings_alpha(pal.label_tertiary, 0.6);
        sm_settings_symbol(ctx, launchHidden ? @"app.badge.checkmark" : @"plus.app", NSInsetRect(launch, 4.0, 4.0), 12.5,
            NSFontWeightRegular, fx == SmSettingsInteractIdle ? ink : pal.label_primary);
    }];

    NSString *label = ws.label;
    NSString *title = sm_workspace_title(ws);
    BOOL active = ws.isActive;
    CGFloat titleEnd = (showApps || showNote) ? fmin(appsX - 8.0, right) : right;
    NSRect warnRect = NSZeroRect;
    if (orphanBadge && right - titleX >= 14.0) {
        CGFloat wx = appsW >= 14.0 ? appsX : right - 14.0;
        warnRect = NSMakeRect(wx, NSMidY(row) - 7.0, 14.0, 14.0);
        titleEnd = fmin(titleEnd, wx - 6.0);
    }
    CGFloat titleW = fmax(titleEnd - titleX, 0.0);
    [v addNode:row draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        sm_draw_workspace_badge(ctx, NSMakeRect(row.origin.x + SM_DS_ROW_PX, NSMidY(row) - SM_WS_BADGE / 2.0, SM_WS_BADGE,
            SM_WS_BADGE), label, active, pal);
        sm_settings_text(title, sm_settings_font(13.0, NSFontWeightMedium), pal.label_primary,
            NSMakeRect(titleX, row.origin.y, titleW, row.size.height), SmSettingsAlignLeft);
        if (showApps) {
            sm_settings_fill_round(ctx, appsHit, SM_DS_R_CONTROL - 1.0, sm_settings_wash(pal, [pv interact:appsKey]));
        }
        CGFloat x = appsX;
        for (NSUInteger i = 0; i < icons; i++) {
            sm_settings_draw_bundle_icon(ctx, launches[i], NSMakeRect(x, NSMidY(row) - SM_WS_ICON / 2.0, SM_WS_ICON, SM_WS_ICON), pal, 1.0);
            x += SM_WS_ICON + SM_WS_ICON_GAP;
        }
        if (showNote) {
            sm_settings_text(note, noteFont, orphan ? pal.warning : pal.label_secondary,
                NSMakeRect(noteX, row.origin.y, right - noteX, row.size.height), SmSettingsAlignLeft);
        } else if (overflow != nil) {
            sm_settings_text(overflow, overflowFont, pal.label_secondary,
                NSMakeRect(overflowX, row.origin.y, right - overflowX, row.size.height), SmSettingsAlignLeft);
        } else if (!NSIsEmptyRect(warnRect)) {
            sm_settings_symbol(ctx, @"exclamationmark.triangle", warnRect, 11.5, NSFontWeightMedium, pal.warning);
        }
    }];
    if (showApps) {
        SmSettingsHit *apps = [v addHit:appsHit key:appsKey click:openMenu];
        apps.tooltip = @"Change the apps that open here";
    }
    SmSettingsHit *launchHit = [v addHit:launch key:launchKey click:openMenu];
    launchHit.tooltip = hasLaunch ? @"Change the apps that open here" : @"Open apps when switching to this workspace";
}

static void sm_build_empty_row(SmSettingsPaneView *v, NSString *symbol, NSString *text) {
    NSRect row = sm_b_row(v, SM_DS_ROW_H);
    sm_b_row_text(v, row, symbol, text, nil, SmSettingsInkTertiary, 0.0);
}

static NSString *sm_per_display_subtitle(SmSettingsDisplay *d, NSString *title) {
    if (d.caption.length > 0 && ![d.caption isEqualToString:title]) {
        return d.caption;
    }
    return nil;
}

static void sm_settings_build_workspaces(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    sm_b_begin_card(v, nil);
    BOOL perDisplay = [m hasFlag0:SM_SETTINGS_F0_PER_DISPLAY_WS];
    NSRect pdRow = sm_b_row(v, SM_DS_DESC_ROW_H);
    sm_b_switch_row(v, pdRow, @"ws.perdisplay", @"display.2", @"Separate workspaces per display",
        perDisplay ? @"Each connected display gets its own 1\u201310" : @"One shared set of workspaces 1\u201310 across displays",
        SmSettingsInkSecondary, perDisplay, ^BOOL(SmSettingsPaneView *pv, BOOL next) {
            SM_SETTINGS_UNUSED(pv);
            return sm_settings_emit_u8((uint8_t)SM_SETTINGS_CMD_SET_PER_DISPLAY_WS, next ? 1u : 0u) ? YES : NO;
        });
    sm_b_anchor(v, @"per-display-workspaces", pdRow);
    sm_b_end_card(v);

    if (m.workspaces.count == 0) {
        sm_b_begin_card(v, @"Workspaces");
        sm_build_empty_row(v, @"square.dashed", @"No workspaces yet");
        sm_b_end_card(v);
        return;
    }

    CGFloat hintW = sm_workspace_hint_w(m.workspaces);
    if (perDisplay) {
        /* Every display runs its own 1-10: list connected displays, then launches; named workspaces stay shared. */
        NSMutableArray<SmSettingsDisplay *> *shownDisplays = [[NSMutableArray alloc] init];
        for (SmSettingsDisplay *d in m.displays) {
            if (d.connected) {
                [shownDisplays addObject:d];
            }
        }
        if (shownDisplays.count == 0) {
            [shownDisplays addObjectsFromArray:m.displays];
        }
        {
            CGFloat top = sm_b_begin_card(v, @"Connected displays");
            CGFloat anchorH = SM_DS_ROW_H;
            if (shownDisplays.count == 0) {
                sm_build_empty_row(v, @"display", @"No displays connected");
            } else {
                NSString *range = @"Workspaces 1\u201310";
                NSFont *rangeFont = sm_settings_font(12.0, NSFontWeightRegular);
                CGFloat rangeW = ceil(sm_draw_text_width(range, rangeFont));
                for (NSUInteger i = 0; i < shownDisplays.count; i++) {
                    SmSettingsDisplay *d = shownDisplays[i];
                    NSString *dTitle = sm_display_name(d);
                    NSString *subtitle = sm_per_display_subtitle(d, dTitle);
                    CGFloat rowH = subtitle.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H;
                    if (i == 0) {
                        anchorH = rowH;
                    }
                    NSRect row = sm_b_row(v, rowH);
                    sm_b_row_text(v, row, d.isBuiltin ? @"laptopcomputer" : @"display", dTitle, subtitle,
                        SmSettingsInkSecondary, rangeW + 12.0);
                    NSRect rangeBox = NSMakeRect(NSMaxX(row) - SM_DS_ROW_PX - rangeW, row.origin.y, rangeW, row.size.height);
                    [v addNode:rangeBox draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
                        SM_SETTINGS_UNUSED(ctx);
                        sm_settings_text(range, rangeFont, pv.pal.label_secondary, rangeBox, SmSettingsAlignRight);
                    }];
                }
            }
            sm_b_anchor(v, @"displays", NSMakeRect(v.columnX, top, v.columnW, anchorH));
            sm_b_anchor(v, @"monitors", NSMakeRect(v.columnX, top, v.columnW, anchorH));
            sm_b_end_card(v);
        }

        NSMutableArray<SmSettingsWorkspace *> *numbered = [[NSMutableArray alloc] init];
        NSMutableArray<SmSettingsWorkspace *> *named = [[NSMutableArray alloc] init];
        for (SmSettingsWorkspace *ws in m.workspaces) {
            [(ws.isNamed ? named : numbered) addObject:ws];
        }
        if (numbered.count > 0) {
            NSString *title = @"Workspaces 1\u201310";
            CGFloat top = sm_b_begin_card(v, title);
            sm_b_section_caption(v, top, title, @"Launch when closed");
            for (SmSettingsWorkspace *ws in numbered) {
                sm_build_workspace_row(v, ws, @[], NO, 0.0, hintW);
            }
            sm_b_end_card(v);
        }
        if (named.count > 0) {
            BOOL anyOrphan = NO;
            for (SmSettingsWorkspace *ws in named) {
                if ([m displayForSelector:ws.assignedSelector] == nil) {
                    anyOrphan = YES;
                    break;
                }
            }
            NSString *title = @"Named workspaces";
            CGFloat top = sm_b_begin_card(v, title);
            sm_b_section_caption(v, top, title, @"Shared across displays");
            CGFloat namedPopupW = sm_workspace_popup_w(m.displays, anyOrphan ? @"Choose display" : nil);
            for (SmSettingsWorkspace *ws in named) {
                sm_build_workspace_row(v, ws, m.displays, [m displayForSelector:ws.assignedSelector] == nil, namedPopupW, hintW);
            }
            sm_b_end_card(v);
        }
        return;
    }

    /* Shared 1-10 assigned across displays: one card per display (connected ones even when
     * empty, disconnected ones only while they hold workspaces). */
    BOOL anchoredDisplays = NO;
    NSMutableArray<SmSettingsWorkspace *> *orphans = [[NSMutableArray alloc] init];
    for (SmSettingsWorkspace *ws in m.workspaces) {
        if ([m displayForSelector:ws.assignedSelector] == nil) {
            [orphans addObject:ws];
        }
    }
    BOOL hasOrphans = orphans.count > 0;
    CGFloat sharedPopupW = sm_workspace_popup_w(m.displays, hasOrphans ? @"Choose display" : nil);
    for (SmSettingsDisplay *d in m.displays) {
        NSMutableArray<SmSettingsWorkspace *> *list = [[NSMutableArray alloc] init];
        for (SmSettingsWorkspace *ws in m.workspaces) {
            if ([ws.assignedSelector isEqualToString:d.selector]) {
                [list addObject:ws];
            }
        }
        if (list.count == 0 && !d.connected) {
            continue;
        }
        NSString *title = sm_display_name(d);
        CGFloat top = sm_b_begin_card(v, title);
        if (!anchoredDisplays) {
            CGFloat anchorH = list.count > 0 ? SM_WS_ROW_H : SM_DS_ROW_H;
            sm_b_anchor(v, @"displays", NSMakeRect(v.columnX, top, v.columnW, anchorH));
            sm_b_anchor(v, @"monitors", NSMakeRect(v.columnX, top, v.columnW, anchorH));
            anchoredDisplays = YES;
        }
        sm_b_section_caption(v, top, title, sm_display_caption(d));
        if (list.count == 0) {
            sm_build_empty_row(v, @"rectangle.dashed", @"No workspaces assigned");
        }
        for (SmSettingsWorkspace *ws in list) {
            sm_build_workspace_row(v, ws, m.displays, NO, sharedPopupW, hintW);
        }
        sm_b_end_card(v);
    }

    if (hasOrphans) {
        sm_b_begin_card(v, @"Disconnected displays");
        for (SmSettingsWorkspace *ws in orphans) {
            sm_build_workspace_row(v, ws, m.displays, YES, sharedPopupW, hintW);
        }
        sm_b_end_card(v);
        sm_b_note(v, @"These workspaces return to their display when it reconnects.", SmSettingsInkTertiary);
    }
}

/* ------------------------------------------------------------------------- */
/* Activity                                                                  */
/* ------------------------------------------------------------------------- */

static uint64_t sm_live_footprint_bytes(void) {
    struct rusage_info_v4 info;
    memset(&info, 0, sizeof(info));
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&info) != 0) {
        return 0;
    }
    return (uint64_t)info.ri_phys_footprint;
}

static uint32_t sm_live_fd_count(void) {
    int bytes = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, NULL, 0);
    if (bytes <= 0) {
        return 0;
    }
    size_t cap = (size_t)bytes + sizeof(struct proc_fdinfo) * 16u;
    if (cap > (size_t)INT_MAX) {
        cap = (size_t)INT_MAX - ((size_t)INT_MAX % sizeof(struct proc_fdinfo));
    }
    struct proc_fdinfo *fds = (struct proc_fdinfo *)malloc(cap);
    if (fds == NULL) {
        /* The size probe reports table capacity, not open descriptors: show nothing. */
        return 0;
    }
    int used = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, fds, (int)cap);
    free(fds);
    if (used <= 0) {
        return 0;
    }
    return (uint32_t)((size_t)used / sizeof(struct proc_fdinfo));
}

static NSString *sm_format_bytes(uint64_t bytes) {
    double mb = (double)bytes / (1024.0 * 1024.0);
    if (mb >= 1024.0) {
        return [NSString stringWithFormat:@"%.1f GB", mb / 1024.0];
    }
    return [NSString stringWithFormat:@"%.0f MB", mb];
}

static void sm_settings_build_activity(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    SmSettingsActivity *a = m.activity;
    if (a == nil || ![m hasFlag1:SM_SETTINGS_F1_ACTIVITY_LOADED]) {
        CGFloat top = sm_b_begin_card(v, @"Health");
        sm_b_anchor(v, @"doctor", NSMakeRect(v.columnX, top, v.columnW, SM_DS_ROW_H));
        NSRect row = sm_b_row(v, SM_DS_ROW_H);
        sm_b_row_text(v, row, @"clock.arrow.circlepath", @"Loading activity…", nil, SmSettingsInkSecondary, 0.0);
        sm_b_end_card(v);
        return;
    }
    if (a.readError.length > 0) {
        sm_b_banner(v, SmSettingsInkWarning, @"exclamationmark.triangle", @"Couldn't read the whole journal", a.readError,
            nil, nil, nil);
    }

    /* Previews stay deterministic: only the snapshot's own numbers, never this process's. */
    uint64_t footprint = a.previewRssBytes != 0 ? a.previewRssBytes : (v.previewMode ? 0 : sm_live_footprint_bytes());
    uint32_t fds = a.previewFdCount != 0 ? a.previewFdCount : (v.previewMode ? 0 : sm_live_fd_count());

    BOOL automatic = [m hasFlag0:SM_SETTINGS_F0_AUTOMATIC];
    BOOL trusted = [m hasFlag0:SM_SETTINGS_F0_ACCESSIBILITY];
    NSString *runtimeDesc = nil;
    uint8_t runtimeTone = SM_SETTINGS_TONE_NEUTRAL;
    if (automatic) {
        if (m.activeWorkspaces.count == 0) {
            runtimeDesc = @"Automatic tiling active";
        } else {
            NSMutableArray<NSString *> *wsLabels = [[NSMutableArray alloc] initWithCapacity:m.activeWorkspaces.count];
            for (NSNumber *n in m.activeWorkspaces) {
                [wsLabels addObject:[m labelForWorkspace:(uint8_t)n.unsignedIntValue]];
            }
            runtimeDesc = [NSString stringWithFormat:@"Automatic tiling · %@ %@",
                wsLabels.count == 1 ? @"Workspace" : @"Workspaces",
                [wsLabels componentsJoinedByString:@" · "]];
        }
        runtimeTone = SM_SETTINGS_TONE_OK;
    } else if (!trusted) {
        NSString *list = m.permissionListName.length > 0 ? m.permissionListName : @"Accessibility";
        runtimeDesc = [NSString stringWithFormat:@"Paused · %@ permission required", list];
        runtimeTone = SM_SETTINGS_TONE_WARNING;
    } else {
        runtimeDesc = @"Paused · Parked windows restored";
    }

    CGFloat top = sm_b_begin_card(v, @"Health");
    v.separatorInset = SM_DS_ROW_PX;
    NSRect runtimeRow = sm_b_row(v, SM_DS_DESC_ROW_H);
    NSRect runtimeDot = sm_b_trailing(runtimeRow, SM_DS_DOT + 6.0, SM_DS_DOT + 6.0);
    sm_b_row_text(v, runtimeRow, @"rectangle.split.3x1", @"Runtime", runtimeDesc,
        SmSettingsInkSecondary, runtimeDot.size.width + 12.0);
    [v addNode:runtimeDot draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        SmDrawColor dot = pal.label_tertiary;
        if (runtimeTone == SM_SETTINGS_TONE_OK) {
            dot = pal.status_ok;
        } else if (runtimeTone == SM_SETTINGS_TONE_WARNING) {
            dot = pal.warning;
        }
        sm_settings_dot(ctx, NSMidX(runtimeDot), NSMidY(runtimeDot), SM_DS_DOT + 6.0, sm_settings_alpha(dot, 0.18));
        sm_settings_dot(ctx, NSMidX(runtimeDot), NSMidY(runtimeDot), SM_DS_DOT, dot);
    }];
    sm_b_anchor(v, @"runtime", runtimeRow);
    NSRect grid = sm_b_row(v, 136.0);
    sm_b_anchor(v, @"doctor", grid);
    NSArray<NSString *> *values = @[
        sm_settings_count(a.restores), sm_settings_count(a.recalled), sm_settings_count(a.wrongPlacements),
        sm_settings_count(a.openAnomalies), sm_settings_count(a.starts), sm_settings_count(a.totalEvents),
        footprint > 0 ? sm_format_bytes(footprint) : @"\u2013", fds > 0 ? sm_settings_count(fds) : @"\u2013",
    ];
    NSArray<NSString *> *labels = @[
        @"Restores", @"Recalled", @"Wrong placements", @"Open anomalies", @"Starts", @"Events", @"Memory", @"Open files",
    ];
    NSString *restoreNote = a.restoreFailures > 0 ? [NSString stringWithFormat:@"%@ failed", sm_settings_count(a.restoreFailures)] : @"";
    NSString *anomalyNote = a.anomalyCount > 0 ? [NSString stringWithFormat:@"%@ total", sm_settings_count(a.anomalyCount)] : @"";
    BOOL wrong = a.wrongPlacements > 0;
    BOOL open = a.openAnomalies > 0;
    [v addNode:grid draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SmSettingsPalette pal = pv.pal;
        CGFloat cw = grid.size.width / 4.0;
        CGFloat ch = grid.size.height / 2.0;
        sm_settings_hairline(ctx, grid.origin.x + SM_DS_ROW_PX, grid.origin.y + ch, grid.size.width - SM_DS_ROW_PX * 2.0, pal.row_sep);
        for (NSUInteger c = 1; c < 4; c++) {
            for (NSUInteger r = 0; r < 2; r++) {
                sm_settings_vline(ctx, grid.origin.x + cw * (CGFloat)c, grid.origin.y + ch * (CGFloat)r + 14.0, ch - 28.0, pal.row_sep);
            }
        }
        NSFont *valueFont = sm_settings_tabular_font(21.0, NSFontWeightSemibold);
        NSFont *labelFont = sm_settings_font(11.5, NSFontWeightRegular);
        for (NSUInteger i = 0; i < 8; i++) {
            NSRect cell = NSMakeRect(grid.origin.x + cw * (CGFloat)(i % 4u), grid.origin.y + ch * (CGFloat)(i / 4u), cw, ch);
            SmDrawColor ink = pal.label_primary;
            if (i == 2 && wrong) {
                ink = pal.warning;
            } else if (i == 3 && open) {
                ink = pal.danger;
            }
            CGFloat x = cell.origin.x + SM_DS_ROW_PX;
            CGFloat rightPad = (i % 4u) == 3u ? SM_DS_ROW_PX : 6.0;
            CGFloat w = cell.size.width - SM_DS_ROW_PX - rightPad;
            NSString *value = values[i];
            CGFloat vw = ceil(sm_draw_text_width(value, valueFont));
            /* Failures and totals sit beside their number, on its baseline. */
            NSString *note = i == 0 ? restoreNote : (i == 3 ? anomalyNote : @"");
            CGFloat noteW = w - vw - 6.0;
            BOOL showNote = note.length > 0 && noteW >= 28.0;
            BOOL foldFailure = i == 0 && note.length > 0 && !showNote;
            NSString *cellLabel = foldFailure ? [NSString stringWithFormat:@"%@ · %@", labels[i], note] : labels[i];
            sm_settings_text(value, valueFont, ink, NSMakeRect(x, cell.origin.y + 11.0, w, 26.0), SmSettingsAlignLeft);
            sm_settings_text(cellLabel, labelFont, foldFailure ? pal.danger : pal.label_secondary,
                NSMakeRect(x, cell.origin.y + 39.0, w, 16.0), SmSettingsAlignLeft);
            if (showNote) {
                sm_settings_text(note, labelFont, i == 0 ? pal.danger : pal.label_tertiary,
                    NSMakeRect(x + vw + 6.0, cell.origin.y + 15.5, noteW, 24.0), SmSettingsAlignLeft);
            }
        }
    }];
    if (a.topAnomalyLabel.length > 0) {
        NSRect row = sm_b_row(v, SM_DS_ROW_H);
        NSString *count = [NSString stringWithFormat:@"×%@", sm_settings_count(a.topAnomalyCount)];
        NSRect badge = sm_b_trailing(row, sm_settings_badge_w(nil, count), SM_DS_BADGE_H);
        sm_b_row_text(v, row, @"exclamationmark.bubble", [NSString stringWithFormat:@"Most frequent: %@", a.topAnomalyLabel],
            nil, SmSettingsInkSecondary, badge.size.width + 12.0);
        [v addNode:badge draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
            SmSettingsPalette pal = pv.pal;
            sm_settings_draw_badge(ctx, badge, nil, count, pal.label_secondary, pal.tonal, sm_settings_alpha(pal.row_sep, 0.0));
        }];
        v.separatorInset = SM_DS_ROW_PX;
    }
    sm_b_end_card(v);

    /* The window the numbers cover, beside the title; Refresh ends flush with the column. */
    CGFloat spanX = v.columnX + ceil(sm_draw_text_width(@"Health", sm_settings_section_font())) + 8.0;
    NSRect span = NSMakeRect(spanX, top - SM_DS_SECTION_DY - 9.0, 160.0, 18.0);
    [v addNode:span draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
        SM_SETTINGS_UNUSED(ctx);
        sm_settings_text(@"Last 24 hours", sm_settings_font(11.5, NSFontWeightRegular), pv.pal.label_tertiary, span, SmSettingsAlignLeft);
    }];
    CGFloat rw = sm_settings_button_w(@"arrow.clockwise", @"Refresh");
    NSRect refresh = NSMakeRect(v.columnX + v.columnW - rw + SM_DS_BUTTON_PAD, top - SM_DS_SECTION_DY - SM_DS_BUTTON_H / 2.0, rw, SM_DS_BUTTON_H);
    sm_b_button(v, refresh, @"activity.refresh", @"arrow.clockwise", @"Refresh", SmSettingsButtonQuiet,
        SM_EMIT_BLOCK(SM_SETTINGS_CMD_REFRESH_ACTIVITY));

    /* Recent activity */
    sm_b_begin_card(v, @"Recent activity");
    if (a.recent.count == 0) {
        NSRect row = sm_b_row(v, SM_DS_ROW_H);
        sm_b_row_text(v, row, @"checkmark.circle", @"Nothing notable recently", nil, SmSettingsInkSecondary, 0.0);
        sm_b_anchor(v, @"activity-recent", row);
    }
    BOOL anchoredRecent = NO;
    for (SmSettingsActivityItem *item in a.recent) {
        NSRect row = sm_b_row(v, item.detail.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
        if (!anchoredRecent) {
            sm_b_anchor(v, @"activity-recent", row);
            anchoredRecent = YES;
        }
        NSString *title = item.title;
        NSString *detail = item.detail;
        NSString *age = item.age;
        uint8_t tone = item.tone;
        [v addNode:row draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
            SmSettingsPalette pal = pv.pal;
            SmDrawColor dot = pal.label_tertiary;
            if (tone == SM_SETTINGS_TONE_OK) {
                dot = pal.status_ok;
            } else if (tone == SM_SETTINGS_TONE_WARNING) {
                dot = pal.warning;
            }
            CGFloat dx = row.origin.x + SM_DS_ROW_PX + 8.0;
            sm_settings_dot(ctx, dx, NSMidY(row), SM_DS_DOT + 6.0, sm_settings_alpha(dot, 0.18));
            sm_settings_dot(ctx, dx, NSMidY(row), SM_DS_DOT, dot);
            NSFont *ageFont = sm_settings_tabular_font(11.5, NSFontWeightRegular);
            CGFloat ageW = fmin(ceil(sm_draw_text_width(age, ageFont)), 110.0);
            sm_settings_text(age, ageFont, pal.label_tertiary,
                NSMakeRect(NSMaxX(row) - SM_DS_ROW_PX - ageW, row.origin.y, ageW, row.size.height), SmSettingsAlignRight);
            CGFloat x = row.origin.x + SM_DS_ROW_PX + SM_DS_ROW_ICON_W;
            sm_settings_text_block(row, x, NSMaxX(row) - SM_DS_ROW_PX - ageW - 12.0 - x, title, NSFontWeightMedium, pal.label_primary,
                detail, pal.label_secondary);
        }];
    }
    sm_b_end_card(v);

    /* Diagnostics */
    sm_b_begin_card(v, @"Diagnostics");
    NSRect journal = sm_b_row(v, SM_DS_DESC_ROW_H);
    CGFloat jw = sm_b_row_buttons(v, journal, @"activity.journal", @[ @"Show in Finder" ], @[ @"" ],
        SmSettingsButtonStandard, SM_EMIT_BUTTON_BLOCK(SM_SETTINGS_CMD_REVEAL_JOURNAL));
    sm_b_row_text(v, journal, @"list.bullet.rectangle", @"Journal",
        m.journalDisplayPath.length > 0 ? m.journalDisplayPath : @"journal.jsonl", SmSettingsInkSecondary, jw + 12.0);
    sm_b_anchor(v, @"journal", journal);
    if (automatic) {
        NSRect snap = sm_b_row(v, SM_DS_DESC_ROW_H);
        CGFloat sw = sm_b_row_buttons(v, snap, @"activity.snapshot", @[ @"Save snapshot" ], @[ @"" ],
            SmSettingsButtonStandard, SM_EMIT_BUTTON_BLOCK(SM_SETTINGS_CMD_SAVE_SNAPSHOT));
        NSString *snapSub = a.lastSnapshotAge.length > 0 ? [NSString stringWithFormat:@"Last saved %@", a.lastSnapshotAge]
                                                         : @"Not saved yet";
        sm_b_row_text(v, snap, @"camera.viewfinder", @"Diagnostic snapshot", snapSub, SmSettingsInkSecondary, sw + 12.0);
        sm_b_anchor(v, @"snapshot", snap);
    }
    sm_b_end_card(v);
}

/* ------------------------------------------------------------------------- */
/* Labs                                                                      */
/* ------------------------------------------------------------------------- */

static void sm_settings_build_labs(SmSettingsPaneView *v) {
    SmSettingsModel *m = v.model;
    NSMutableArray<NSString *> *groups = [[NSMutableArray alloc] init];
    NSMutableDictionary<NSString *, NSMutableArray<SmSettingsLab *> *> *byGroup = [[NSMutableDictionary alloc] init];
    NSMutableArray<SmSettingsLab *> *deferred = [[NSMutableArray alloc] init];
    for (SmSettingsLab *lab in m.labs) {
        if (!lab.supported) {
            [deferred addObject:lab];
            continue;
        }
        NSString *group = lab.group.length > 0 ? lab.group : @"Experiments";
        NSMutableArray<SmSettingsLab *> *list = byGroup[group];
        if (list == nil) {
            list = [[NSMutableArray alloc] init];
            byGroup[group] = list;
            [groups addObject:group];
        }
        [list addObject:lab];
    }
    for (NSString *group in groups) {
        sm_b_begin_card(v, group);
        v.separatorInset = SM_DS_ROW_PX;
        for (SmSettingsLab *lab in byGroup[group]) {
            NSRect row = sm_b_row(v, lab.subtitle.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
            NSString *labKey = [lab.key copy];
            sm_b_switch_row(v, row, [@"lab." stringByAppendingString:labKey], nil, lab.title, lab.subtitle,
                SmSettingsInkSecondary, lab.enabled, ^BOOL(SmSettingsPaneView *pv, BOOL next) {
                    SM_SETTINGS_UNUSED(pv);
                    SmBuf b;
                    sm_settings_build_str_u8(&b, (uint8_t)SM_SETTINGS_CMD_SET_LAB, labKey, next ? 1u : 0u);
                    return sm_settings_buf_send(&b) ? YES : NO;
                });
            sm_b_anchor(v, lab.slug.length > 0 ? lab.slug : labKey, row);
        }
        sm_b_end_card(v);
    }
    if (deferred.count > 0) {
        sm_b_begin_card(v, @"Not in this build");
        v.separatorInset = SM_DS_ROW_PX;
        for (SmSettingsLab *lab in deferred) {
            NSRect row = sm_b_row(v, lab.subtitle.length > 0 ? SM_DS_DESC_ROW_H : SM_DS_ROW_H);
            BOOL enabled = lab.enabled;
            NSString *pill = enabled ? @"On in config · deferred" : @"Deferred";
            NSRect badge = sm_b_trailing(row, sm_settings_badge_w(nil, pill), SM_DS_BADGE_H);
            NSString *title = lab.title;
            NSString *subtitle = lab.subtitle;
            [v addNode:row draw:^(SmSettingsPaneView *pv, CGContextRef ctx) {
                SmSettingsPalette pal = pv.pal;
                CGFloat x = row.origin.x + SM_DS_ROW_PX;
                sm_settings_text_block(row, x, badge.origin.x - 12.0 - x, title, NSFontWeightMedium,
                    sm_draw_mix(pal.label_secondary, pal.label_primary, 0.25), subtitle, pal.label_tertiary);
                SmDrawColor clear = sm_settings_alpha(pal.row_sep, 0.0);
                sm_settings_draw_badge(ctx, badge, nil, pill, enabled ? pal.warning : pal.label_secondary,
                    enabled ? pal.warning_surface : pal.tonal, enabled ? pal.warning_border : clear);
            }];
            sm_b_anchor(v, lab.slug.length > 0 ? lab.slug : lab.key, row);
        }
        sm_b_end_card(v);
    }
    if (m.labs.count == 0) {
        sm_b_begin_card(v, @"Experiments");
        NSRect row = sm_b_row(v, SM_DS_ROW_H);
        sm_b_row_text(v, row, @"flask", @"No experiments in this build", nil, SmSettingsInkSecondary, 0.0);
        sm_b_end_card(v);
    }
}
