#import "Snips.h"

static NSString *chord(NSString *key, NSInteger flags) {
    return [NSString stringWithFormat:@"%@%@%@%@%@", flags & 1 ? @"⌃" : @"", flags & 2 ? @"⌥" : @"",
                                      flags & 8 ? @"⇧" : @"", flags & 4 ? @"⌘" : @"", key];
}

@interface Snips (Recorder)
- (void)recordKey:(NSEvent *)event;
- (void)updateSettings;
@end

@interface SettingsWindow : NSWindow
@end
@implementation SettingsWindow
- (void)sendEvent:(NSEvent *)event {
    if (app().recording && event.type == NSEventTypeKeyDown) {
        [app() recordKey:event];
        return;
    }
    [super sendEvent:event];
}
- (void)resignKeyWindow {
    [super resignKeyWindow];
    app().recording = NO;
    [app() updateSettings];
}
@end

@implementation Snips (Preferences)
- (void)configure {
    [prefs() registerDefaults:@{@"key" : @"A", @"flags" : @5, @"mode" : @0, @"color" : @0}];
    self.color = [prefs() integerForKey:@"color"];
    NSString *key = [prefs() stringForKey:@"key"];
    NSInteger flags = [prefs() integerForKey:@"flags"];
    if (self.pendingConflict && !bind_key((uint8_t)[key characterAtIndex:0], (uint32_t)flags)) {
        [self updateSettings];
        return;
    }
    self.pendingConflict = NO;
    [self applyKey:key flags:flags];
}
- (void)applyKey:(NSString *)key flags:(NSInteger)flags {
    self.recording = NO;
    self.pendingConflict = NO;
    while (!bind_key((uint8_t)[key characterAtIndex:0], (uint32_t)flags)) {
        [self updateSettings];
        self.presenting = YES;
        [NSApp activate];
        NSInteger answer =
            alert([chord(key, flags) stringByAppendingString:L(@" is already in use.", @" 已被占用。")],
                  L(@"Change the shortcut in WeChat or another app and retry, or choose a different shortcut "
                    @"for Neat Snips.",
                    @"可以在微信等应用中更改原快捷键后重试，或为只截图换一个快捷键。"),
                  @[ L(@"Retry", @"重试"), L(@"Change Shortcut", @"更改快捷键"), L(@"Not Now", @"稍后") ]);
        self.presenting = NO;
        if (answer == 0)
            continue;
        if (answer == 1) {
            [self settings];
            [self record:nil];
        }
        return;
    }
    self.registered = YES;
    [prefs() setObject:key forKey:@"key"];
    [prefs() setInteger:flags forKey:@"flags"];
    [self updateSettings];
}
- (void)updateSettings {
    NSString *label = chord([prefs() stringForKey:@"key"], [prefs() integerForKey:@"flags"]);
    self.start.title = self.registered
                           ? [L(@"Take Screenshot    ", @"开始截图    ") stringByAppendingString:label]
                           : L(@"Take Screenshot", @"开始截图");
    self.shortcut.title = self.recording ? L(@"Press keys…", @"按下组合键…")
                          : self.registered
                              ? label
                              : [label stringByAppendingString:L(@" (inactive)", @"（未启用）")];
    NSInteger mode = [prefs() integerForKey:@"mode"];
    [self.mode selectItemAtIndex:mode];
    self.folder.hidden = mode == Clipboard;
    NSString *folder = [prefs() stringForKey:@"folder"];
    self.folder.title =
        folder ? [NSString stringWithFormat:L(@"Save to %@…", @"保存到 %@…"), folder.lastPathComponent]
               : L(@"Choose Folder…", @"选择保存文件夹…");
    self.folder.toolTip = folder;
    if (self.privacy) {
        BOOL needsAccess = !CGPreflightScreenCaptureAccess();
        self.privacy.title = needsAccess ? L(@"Open Privacy & Security…", @"前往隐私与安全性…")
                                         : L(@"✓  Screen access granted", @"✓  已允许读取屏幕");
    }
    if (self.preferences) {
        NSRect f = self.preferences.frame;
        CGFloat h =
            [self.preferences frameRectForContentRect:NSMakeRect(0, 0, 438, mode == Clipboard ? 236 : 280)]
                .size.height;
        f.origin.y += f.size.height - h;
        f.size.height = h;
        [self.preferences setFrame:f display:YES];
    }
}
- (void)record:(id)sender {
    self.recording = !self.recording;
    [self updateSettings];
}
- (void)recordKey:(NSEvent *)event {
    if (event.keyCode == 53) {
        self.recording = NO;
        [self updateSettings];
        return;
    }
    // Carbon registers hardware positions. Map the ANSI positions explicitly so
    // Option symbols and active Chinese input methods don't change the binding.
    static const char keys[] = "ASDFHGZXCV BQWERYT123465=97-80]OU[IP LJ'K;\\,/NM.";
    char key = event.keyCode < sizeof(keys) - 1 ? keys[event.keyCode] : 0;
    NSEventModifierFlags f = event.modifierFlags;
    NSInteger flags = (f & NSEventModifierFlagControl ? 1 : 0) | (f & NSEventModifierFlagOption ? 2 : 0) |
                      (f & NSEventModifierFlagCommand ? 4 : 0) | (f & NSEventModifierFlagShift ? 8 : 0);
    if (!(flags & 7) || !(isupper(key) || isdigit(key))) {
        NSBeep();
        self.shortcut.title = L(@"⌃ / ⌥ / ⌘ + A–Z / 0–9", @"⌃ / ⌥ / ⌘ + 字母或数字");
        return;
    }
    [self applyKey:[NSString stringWithFormat:@"%c", key] flags:flags];
}
- (void)restore:(id)sender {
    [self applyKey:@"A" flags:5];
}
- (NSURL *)chooseFolder {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = YES;
    panel.canCreateDirectories = YES;
    panel.allowsMultipleSelection = NO;
    panel.prompt = L(@"Choose Folder", @"选择文件夹");
    panel.message = L(@"Choose a folder for PNG screenshots.", @"选择 PNG 截图的保存位置");
    panel.level = NSScreenSaverWindowLevel + 2;
    BOOL wasPresenting = self.presenting;
    self.presenting = YES;
    NSInteger response = [panel runModal];
    self.presenting = wasPresenting;
    if (response != NSModalResponseOK)
        return nil;
    [prefs() setObject:panel.URL.path forKey:@"folder"];
    [self updateSettings];
    return panel.URL;
}
- (void)changeFolder:(id)sender {
    [self chooseFolder];
}
- (void)changeMode:(NSPopUpButton *)sender {
    NSInteger mode = sender.indexOfSelectedItem;
    if (mode == Clipboard || [prefs() stringForKey:@"folder"] || [self chooseFolder])
        [prefs() setInteger:mode forKey:@"mode"];
    [self updateSettings];
}
- (void)applicationDidBecomeActive:(NSNotification *)notification {
    if (self.pendingConflict && !self.presenting && !self.busy) {
        self.pendingConflict = NO;
        [self configure];
    }
    if (self.preferences.visible)
        [self updateSettings];
}
- (void)privacyClick:(id)sender {
    if (CGPreflightScreenCaptureAccess())
        [self openPrivacySettings];
    else
        [self guidePermission];
    [self updateSettings];
}
- (void)languageClick:(NSPopUpButton *)sender {
    [prefs() setInteger:sender.indexOfSelectedItem forKey:@"language"];
    self.recording = NO;
    loadLanguage();
    [self rebuildMenu];
    [self buildSettings];
    [self updateSettings];
}
- (void)buildSettings {
    self.preferences.title = L(@"Neat Snips Settings", @"只截图设置");
    NSView *body = [[NSView alloc] initWithFrame:self.preferences.contentView.bounds];
    self.preferences.contentView = body;
    NSArray *titles = @[
        L(@"Language", @"界面语言"), L(@"Shortcut", @"截图快捷键"), L(@"Screen access", @"屏幕权限"),
        L(@"After capture", @"完成后")
    ];
    CGFloat tops[] = {20, 65, 143, 187};
    for (NSUInteger i = 0; i < titles.count; i++) {
        NSTextField *label = [NSTextField labelWithString:titles[i]];
        label.frame = NSMakeRect(24, NSHeight(body.frame) - tops[i] - 26, 107, 20);
        label.autoresizingMask = NSViewMinYMargin;
        [body addSubview:label];
    }
    NSPopUpButton *languages = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [languages addItemsWithTitles:@[ L(@"System Default", @"跟随系统"), @"English", @"简体中文" ]];
    [languages selectItemAtIndex:[prefs() integerForKey:@"language"]];
    languages.target = self;
    languages.action = @selector(languageClick:);
    self.shortcut = [NSButton buttonWithTitle:@"" target:self action:@selector(record:)];
    NSButton *restore = [NSButton buttonWithTitle:L(@"Reset", @"恢复默认")
                                           target:self
                                           action:@selector(restore:)];
    NSTextField *hint = [NSTextField labelWithString:L(@"Use ⌃, ⌥ or ⌘ with a letter or number. Esc cancels.",
                                                       @"按 ⌃、⌥ 或 ⌘ 加字母或数字，Esc 取消。")];
    hint.font = [NSFont systemFontOfSize:11];
    hint.textColor = NSColor.secondaryLabelColor;
    self.mode = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.mode addItemsWithTitles:@[
        L(@"Copy to Clipboard", @"只复制到剪贴板"), L(@"Save PNG", @"只存 PNG"),
        L(@"Copy and Save PNG", @"复制并存 PNG")
    ]];
    self.mode.target = self;
    self.mode.action = @selector(changeMode:);
    self.folder = [NSButton buttonWithTitle:@"" target:self action:@selector(changeFolder:)];
    self.folder.cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
    self.privacy = [NSButton buttonWithTitle:@"" target:self action:@selector(privacyClick:)];
    CGFloat h = NSHeight(body.frame);
    languages.frame = NSMakeRect(132, h - 52, 284, 32);
    self.shortcut.frame = NSMakeRect(132, h - 97, 188, 32);
    restore.frame = NSMakeRect(322, h - 97, 94, 32);
    hint.frame = NSMakeRect(136, h - 122, 291, 20);
    self.mode.frame = NSMakeRect(132, h - 219, 284, 32);
    self.privacy.frame = NSMakeRect(132, h - 175, 284, 32);
    self.folder.frame = NSMakeRect(132, h - 263, 284, 32);
    for (NSView *v in @[ languages, self.shortcut, restore, hint, self.mode, self.privacy, self.folder ]) {
        v.autoresizingMask = NSViewMinYMargin;
        [body addSubview:v];
    }
}
- (void)settings {
    if (self.busy)
        return;
    self.pendingConflict = NO;
    if (!self.preferences) {
        self.preferences =
            [[SettingsWindow alloc] initWithContentRect:NSMakeRect(0, 0, 438, 280)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
        self.preferences.releasedWhenClosed = NO;
        [self.preferences center];
        [self buildSettings];
    }
    [self updateSettings];
    [NSApp activate];
    [self.preferences makeKeyAndOrderFront:nil];
}
@end
