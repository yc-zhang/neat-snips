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
    [self applyKey:[prefs() stringForKey:@"key"] flags:[prefs() integerForKey:@"flags"]];
}
- (void)applyKey:(NSString *)key flags:(NSInteger)flags {
    self.recording = NO;
    while (!bind_key((uint8_t)[key characterAtIndex:0], (uint32_t)flags)) {
        [self updateSettings];
        self.presenting = YES;
        [NSApp activate];
        NSInteger answer = alert([chord(key, flags) stringByAppendingString:@" 已被占用。"],
                                 @"可以在微信等应用中更改原快捷键后重试，或为只截图换一个快捷键。",
                                 @[ @"重试", @"更改快捷键", @"稍后" ]);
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
    self.start.title = self.registered ? [@"开始截图    " stringByAppendingString:label] : @"开始截图";
    self.shortcut.title = self.recording    ? @"按下组合键…"
                          : self.registered ? label
                                            : [label stringByAppendingString:@"（未启用）"];
    NSInteger mode = [prefs() integerForKey:@"mode"];
    [self.mode selectItemAtIndex:mode];
    self.folder.hidden = mode == Clipboard;
    NSString *folder = [prefs() stringForKey:@"folder"];
    self.folder.title =
        folder ? [NSString stringWithFormat:@"保存到 %@…", folder.lastPathComponent] : @"选择保存文件夹…";
    self.folder.toolTip = folder;
    if (self.preferences) {
        NSRect f = self.preferences.frame;
        CGFloat h =
            [self.preferences frameRectForContentRect:NSMakeRect(0, 0, 380, mode == Clipboard ? 148 : 190)]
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
        self.shortcut.title = @"⌃ / ⌥ / ⌘ + 字母或数字";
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
    panel.prompt = @"选择文件夹";
    panel.message = @"选择 PNG 截图的保存位置";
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
- (void)settings {
    if (self.busy)
        return;
    if (!self.preferences) {
        self.preferences =
            [[SettingsWindow alloc] initWithContentRect:NSMakeRect(0, 0, 380, 190)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
        self.preferences.title = @"只截图设置";
        self.preferences.releasedWhenClosed = NO;
        [self.preferences center];
        NSView *body = self.preferences.contentView;
        NSTextField *hotkey = [NSTextField labelWithString:@"截图快捷键"];
        NSTextField *hint =
            [NSTextField labelWithString:@"点击录制，按 Esc 取消。可用 ⌃、⌥、⌘ 搭配字母或数字。"];
        hint.font = [NSFont systemFontOfSize:11];
        hint.textColor = NSColor.secondaryLabelColor;
        NSTextField *output = [NSTextField labelWithString:@"完成后"];
        self.shortcut = [NSButton buttonWithTitle:@"录制" target:self action:@selector(record:)];
        NSButton *restore = [NSButton buttonWithTitle:@"恢复默认" target:self action:@selector(restore:)];
        self.mode = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [self.mode addItemsWithTitles:@[ @"只复制到剪贴板", @"只存 PNG", @"复制并存 PNG" ]];
        self.mode.target = self;
        self.mode.action = @selector(changeMode:);
        self.folder = [NSButton buttonWithTitle:@"选择保存文件夹…"
                                         target:self
                                         action:@selector(changeFolder:)];
        self.folder.cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
        hotkey.frame = NSMakeRect(22, 144, 85, 22);
        self.shortcut.frame = NSMakeRect(108, 141, 153, 32);
        restore.frame = NSMakeRect(265, 141, 96, 32);
        hint.frame = NSMakeRect(22, 113, 343, 20);
        output.frame = NSMakeRect(22, 69, 80, 22);
        self.mode.frame = NSMakeRect(108, 66, 253, 32);
        self.folder.frame = NSMakeRect(108, 22, 253, 32);
        for (NSView *v in @[ hotkey, self.shortcut, restore, hint, output, self.mode, self.folder ]) {
            v.autoresizingMask = NSViewMinYMargin;
            [body addSubview:v];
        }
    }
    [self updateSettings];
    [NSApp activate];
    [self.preferences makeKeyAndOrderFront:nil];
}
@end
