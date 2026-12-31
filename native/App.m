#import "Snips.h"

void request_capture(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [app() begin];
    });
}

void run_app(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) Snips *delegate = [Snips new];
        NSApp.delegate = delegate;
        [NSApp run];
    }
}

@implementation Snips
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.panels = [NSMutableArray array];
    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSImage *icon = [NSImage imageWithSize:NSMakeSize(18, 18)
                                   flipped:NO
                            drawingHandler:^BOOL(NSRect r) {
                                (void)r;
                                [NSColor.blackColor setStroke];
                                NSBezierPath *path = [NSBezierPath bezierPath];
                                path.lineWidth = 1.65;
                                path.lineCapStyle = NSLineCapStyleRound;
                                for (int x = -1; x <= 1; x += 2)
                                    for (int y = -1; y <= 1; y += 2) {
                                        [path moveToPoint:NSMakePoint(9 + x * 3, 9 + y * 6)];
                                        [path curveToPoint:NSMakePoint(9 + x * 7, 9 + y * 2)
                                             controlPoint1:NSMakePoint(9 + x * 7, 9 + y * 6)
                                             controlPoint2:NSMakePoint(9 + x * 7, 9 + y * 6)];
                                    }
                                [path appendBezierPathWithOvalInRect:NSMakeRect(6.6, 6.6, 4.8, 4.8)];
                                [path stroke];
                                return YES;
                            }];
    icon.template = YES;
    self.status.button.image = icon;
    loadLanguage();
    [self rebuildMenu];
    if (!CGPreflightScreenCaptureAccess() && ![prefs() boolForKey:@"offeredScreenAccessV2"]) {
        [prefs() setBool:YES forKey:@"offeredScreenAccessV2"];
        [self guidePermission];
    }
    [self configure];
}
- (void)rebuildMenu {
    self.status.button.toolTip = L(@"Neat Snips", @"只截图");
    NSMenu *menu = [NSMenu new];
    self.start = [menu addItemWithTitle:L(@"Take Screenshot", @"开始截图")
                                 action:@selector(begin)
                          keyEquivalent:@""];
    self.start.target = self;
    [menu addItemWithTitle:L(@"Settings…", @"设置…") action:@selector(settings) keyEquivalent:@","].target =
        self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:L(@"Quit Neat Snips", @"退出只截图")
                    action:@selector(terminate:)
             keyEquivalent:@"q"];
    self.status.menu = menu;
}
- (NSRect)selection {
    return snapshot().selection;
}
- (void)applicationDidChangeScreenParameters:(NSNotification *)note {
    if (self.busy)
        [self finish];
}
- (void)applicationDidResignActive:(NSNotification *)note {
    if (self.panels.count && !self.presenting)
        [self finish];
}
- (void)finish {
    self.generation++;
    self.pending = nil;
    self.busy = NO;
    for (Panel *p in self.panels)
        [p orderOut:nil];
    [self.panels removeAllObjects];
    [self endText:NO];
    [self.toolbar removeFromSuperview];
    self.toolbar = nil;
    self.mosaicPreview = nil;
    self.savedRevision = nil;
    self.tool = 0;
    self.choosingColor = NO;
    reset_editor();
    [NSCursor.arrowCursor set];
    if (self.previous && NSApp.active)
        [self.previous activateWithOptions:0];
    self.previous = nil;
}
- (void)refresh {
    self.mosaicPreview = nil;
    [self layoutTools];
    for (Panel *p in self.panels)
        p.contentView.needsDisplay = YES;
}
- (void)fail:(NSString *)detail {
    self.presenting = YES;
    [self finish];
    alert(L(@"Could not capture the screen", @"无法截图"), detail, @[ L(@"OK", @"好") ]);
    self.presenting = NO;
}
- (void)openPrivacySettings {
    [NSWorkspace.sharedWorkspace
        openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?"
                                     @"Privacy_ScreenCapture"]];
}
- (BOOL)guidePermission {
    self.presenting = YES;
    [NSApp activate];
    NSString *instructions =
        L(@"Enable Neat Snips in Privacy & Security → Screen & System Audio Recording. "
          @"Quit and reopen the app if prompted. Your screen is read only when you take a screenshot.",
          @"在「隐私与安全性 → 屏幕与系统音频录制」中允许 Neat "
          @"Snips，按提示退出并重新打开。只在你主动截图时读取屏幕。");
    if ([prefs() boolForKey:@"offeredScreenAccess"] || [prefs() boolForKey:@"requestedScreenAccessV2"]) {
        instructions = [instructions
            stringByAppendingString:L(@"\n\nAlready enabled after an update? Remove Neat Snips from the "
                                      @"list, add the copy in Applications, then reopen it.",
                                      @"\n\n更新后开关已打开却无法截图？从列表移除 Neat "
                                      @"Snips，再添加「应用程序」中的副本，重新打开应用。")];
    }
    NSInteger choice =
        alert(L(@"Allow Neat Snips to capture your screen", @"允许只截图读取屏幕"), instructions,
              @[ L(@"Open System Settings", @"前往系统设置"), L(@"Not Now", @"稍后") ]);
    BOOL ready = NO;
    if (choice == 0) {
        [prefs() setBool:YES forKey:@"requestedScreenAccessV2"];
        ready = CGRequestScreenCaptureAccess() || CGPreflightScreenCaptureAccess();
        if (!ready) {
            if (!self.registered && !self.busy && !self.preferences)
                self.pendingConflict = YES;
            [self openPrivacySettings];
        }
    }
    self.presenting = NO;
    return ready;
}
- (void)begin {
    if (self.busy || self.presenting || self.recording)
        return;
    self.previous = NSWorkspace.sharedWorkspace.frontmostApplication;
    self.busy = YES;
    NSUInteger token = ++self.generation;
    if (!CGPreflightScreenCaptureAccess() && ![self guidePermission]) {
        [self finish];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 180 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (token != self.generation)
            return;
        [SCShareableContent
            getShareableContentExcludingDesktopWindows:NO
                                   onScreenWindowsOnly:YES
                                     completionHandler:^(SCShareableContent *content, NSError *error) {
                                         dispatch_async(dispatch_get_main_queue(), ^{
                                             if (token != self.generation)
                                                 return;
                                             if (!content) {
                                                 [self fail:error.localizedDescription
                                                                ?: L(@"Cannot access displays.",
                                                                     @"无法读取显示器。")];
                                                 return;
                                             }
                                             [self capture:content token:token];
                                         });
                                     }];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (token == self.generation && !self.panels.count)
            [self fail:L(@"Capture timed out. Try again.", @"截图超时，请重试。")];
    });
}
- (void)capture:(SCShareableContent *)content token:(NSUInteger)token {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    self.pending = [NSMutableArray array];
    for (NSScreen *screen in screens) {
        CGDirectDisplayID displayID = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
        SCDisplay *display = nil;
        for (SCDisplay *d in content.displays)
            if (d.displayID == displayID)
                display = d;
        if (!display) {
            [self fail:L(@"Displays changed. Try again.", @"显示器已变化，请重试。")];
            return;
        }
        SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];

        SCStreamConfiguration *config = [SCStreamConfiguration new];
        config.showsCursor = NO;
        NSRect rect = screen.frame;
        config.width = lround(rect.size.width * screen.backingScaleFactor);
        config.height = lround(rect.size.height * screen.backingScaleFactor);
        [SCScreenshotManager
            captureImageWithFilter:filter
                     configuration:config
                 completionHandler:^(CGImageRef image, NSError *error) {
                     id pixels = (__bridge id)image;
                     dispatch_async(dispatch_get_main_queue(), ^{
                         if (token != self.generation)
                             return;
                         if (!pixels) {
                             [self fail:error.localizedDescription
                                            ?: L(@"No image was captured. Try again.",
                                                 @"没有获得画面，请重试。")];
                             return;
                         }
                         Surface *view = [[Surface alloc]
                             initWithFrame:NSMakeRect(0, 0, rect.size.width, rect.size.height)];
                         view.desktop = rect;
                         view.pixels = pixels;
                         [self.pending addObject:view];
                         if (self.pending.count == screens.count) {
                             [self show:self.pending];
                             self.pending = nil;
                         }
                     });
                 }];
    }
}
- (void)show:(NSArray<Surface *> *)frames {
    [NSApp activate];
    for (Surface *view in frames) {
        Panel *p = [[Panel alloc]
            initWithContentRect:view.desktop
                      styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                        backing:NSBackingStoreBuffered
                          defer:NO];
        p.level = NSScreenSaverWindowLevel;
        p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorFullScreenAuxiliary |
                               NSWindowCollectionBehaviorStationary;
        p.hasShadow = NO;
        p.hidesOnDeactivate = NO;
        p.releasedWhenClosed = NO;
        p.contentView = view;
        [self.panels addObject:p];
        [p orderFrontRegardless];
        [p makeFirstResponder:view];
    }
    [self.panels.firstObject makeKeyWindow];
    [NSCursor.crosshairCursor set];
}
@end
