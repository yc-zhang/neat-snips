#ifdef SNIPS_TEST
#import "Snips.h"
#include <assert.h>

@interface Snips (TestUI)
- (void)buildSettings;
- (void)updateSettings;
- (void)toolClick:(NSButton *)sender;
@end

@interface TestApp : Snips
@property (strong) NSPasteboard *testBoard;
@property BOOL failNextCopy;
@property NSUInteger retries;
@end
@implementation TestApp
- (NSPasteboard *)pasteboard {
    return self.testBoard;
}
- (BOOL)copyPNG:(NSData *)png {
    if (self.failNextCopy) {
        self.failNextCopy = NO;
        return NO;
    }
    return [super copyPNG:png];
}
- (NSInteger)copyFailure:(BOOL)saved {
    assert(saved);
    self.retries++;
    return 0;
}
- (NSString *)filename {
    return @"只截图-20261231-101530";
}
- (NSURL *)savePanel {
    return nil;
}
@end

static Surface *fixture(TestApp *test, NSRect frame, int scale, NSColor *color) {
    NSRect bounds = NSMakeRect(0, 0, frame.size.width, frame.size.height);
    Panel *p = [[Panel alloc] initWithContentRect:bounds
                                        styleMask:NSWindowStyleMaskBorderless
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    p.releasedWhenClosed = NO;
    Surface *v = [[Surface alloc] initWithFrame:bounds];
    v.desktop = frame;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(NULL, bounds.size.width * scale, bounds.size.height * scale, 8, 0,
                                           space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(c, scale, scale);
    CGContextSetFillColorWithColor(c, color.CGColor);
    CGContextFillRect(c, bounds);
    CGContextSetRGBFillColor(c, 1, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, bounds.size.width, 10));
    v.pixels = CFBridgingRelease(CGBitmapContextCreateImage(c));
    CGContextRelease(c);
    p.contentView = v;
    [test.panels addObject:p];
    return v;
}

static void drag(NSPoint a, NSPoint b, int tool) {
    start_drag(a, tool, 0, 3, false, -1);
    update_drag(b, true, false);
}

static void checkLanguages(TestApp *test) {
    assert(!useChinese(0, @"en-CN") && useChinese(0, @"zh-Hans-CN"));
    assert(useChinese(0, @"zh-Hant-HK") && !useChinese(0, @"fr-FR"));
    assert(!useChinese(1, @"zh-CN") && useChinese(2, @"en-US"));
    test.preferences = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 438, 280)
                                                   styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    for (int language = 1; language <= 2; language++) {
        [prefs() setVolatileDomain:@{
            @"language" : @(language),
            @"mode" : @(language == 1 ? 0 : 2),
            @"key" : @"A",
            @"flags" : @5,
            @"folder" : @"/tmp/Neat Snips"
        }
                           forName:NSArgumentDomain];
        loadLanguage();
        [test rebuildMenu];
        [test buildSettings];
        [test updateSettings];
        assert([test.start.title isEqual:language == 1 ? @"Take Screenshot" : @"开始截图"]);
        assert(test.folder.hidden == (language == 1));
        NSView *body = test.preferences.contentView;
        for (NSView *view in body.subviews)
            if (!view.hidden)
                assert(NSContainsRect(body.bounds, view.frame));
        if (getenv("SNIPS_PREVIEW")) {
            NSBitmapImageRep *rep = [body bitmapImageRepForCachingDisplayInRect:body.bounds];
            [body cacheDisplayInRect:body.bounds toBitmapImageRep:rep];
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
            [test.preferences.backgroundColor setFill];
            NSRectFillUsingOperation(body.bounds, NSCompositingOperationDestinationOver);
            [NSGraphicsContext restoreGraphicsState];
            [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                writeToFile:[NSString stringWithFormat:@"target/settings-%d.png", language]
                 atomically:YES];
        }
        [prefs() removeVolatileDomainForName:NSArgumentDomain];
    }
    test.preferences = nil;
    loadLanguage();
}
static void checkMosaic(TestApp *test, NSString *dir) {
    fixture(test, NSMakeRect(-400, 0, 400, 300), 1, NSColor.blueColor);
    Surface *right = fixture(test, NSMakeRect(0, 0, 600, 420), 2, NSColor.greenColor);
    drag(NSMakePoint(-100, 0), NSMakePoint(550, 350), 0);
    [test refresh];
    NSButton *button = (NSButton *)[test.toolbar viewWithTag:Mosaic];
    assert(button.image);
    [test toolClick:button];
    assert(test.tool == Mosaic && ![test.toolbar viewWithTag:4]);
    for (NSInteger tag = 30; tag <= 32; tag++)
        assert([test.toolbar viewWithTag:tag]);
    // A 48 pt patch starting 9 pt before the seam. The first cell
    // includes 0, 3 or 15 pt of the green display, depending on grain.
    start_drag(NSMakePoint(39, 136), Mosaic, 0, 6, false, -1);
    update_drag(NSMakePoint(-9, 40), true, false);
    test.tool = 0;
    for (int level = 0; level < 3; level++) {
        edit_mark(ResizeMark, 6 << level);
        [test refresh];
        CGImageRef result = [test render];
        assert(result);
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:result];
        CGImageRelease(result);
        CGFloat green = (CGFloat[]){0, .25, .625}[level];
        assert(fabs([rep colorAtX:184 y:500].greenComponent - green) < .03);
        assert([rep colorAtX:181 y:500].blueComponent > .95);
        assert([rep colorAtX:184 y:427].blueComponent > .95);
        assert([rep colorAtX:184 y:620].blueComponent > .95);
    }
    // Clip to the lower capture edge, and pixelate a previous annotation.
    drag(NSMakePoint(60, 10), NSMakePoint(240, 100), 1);
    start_drag(NSMakePoint(100, 24), Mosaic, 0, 24, false, -1);
    update_drag(NSMakePoint(196, -8), true, false);
    [test refresh];
    NSBitmapImageRep *view = [right bitmapImageRepForCachingDisplayInRect:right.bounds];
    [right cacheDisplayInRect:right.bounds toBitmapImageRep:view];
    assert(test.mosaicPreview);
    NSBitmapImageRep *preview =
        [[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)test.mosaicPreview];
    if (getenv("SNIPS_PREVIEW"))
        [[view representationUsingType:NSBitmapImageFileTypePNG
                            properties:@{}] writeToFile:@"target/mosaic.png" atomically:YES];
    [test output:Both];
    assert(!test.mosaicPreview);
    NSData *bytes = [test.testBoard dataForType:NSPasteboardTypePNG];
    NSString *path = [dir stringByAppendingPathComponent:[test.filename stringByAppendingString:@".png"]];
    assert([bytes isEqual:[NSData dataWithContentsOfFile:path]]);
    NSBitmapImageRep *png = [[NSBitmapImageRep alloc] initWithData:bytes];
    for (int y = 652; y < 700; y++) {
        CGFloat red = [png colorAtX:440 y:y].redComponent;
        assert(red > .45 && red < .55);
        assert(fabs([preview colorAtX:440 y:y].redComponent - red) < .01);
    }
    assert([png colorAtX:399 y:699].redComponent > .95);
    assert([png colorAtX:592 y:652].redComponent < .05);
}
void integration_test(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        TestApp *test = [TestApp new];
        NSApp.delegate = test;
        checkLanguages(test);
        test.testBoard = [NSPasteboard pasteboardWithUniqueName];
        test.panels = [NSMutableArray array];
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSFileManager *fm = NSFileManager.defaultManager;
        assert([fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:nil]);
        [prefs() setVolatileDomain:@{@"folder" : dir} forName:NSArgumentDomain];
        [test.testBoard setString:@"保留这段文字" forType:NSPasteboardTypeString];
        for (int i = 0; i < 4; i++) {
            test.busy = YES;
            fixture(test, NSMakeRect(-400, 0, 400, 300), 1, NSColor.blueColor);
            Surface *right = fixture(test, NSMakeRect(0, 0, 600, 420), 2, NSColor.greenColor);
            drag(NSMakePoint(100, 100), NSMakePoint(-100, 0), 0);
            drag(NSMakePoint(-40, 20), NSMakePoint(40, 80), 1);
            [test refresh];
            assert(test.toolbar.subviews.count >= 9);
            if (i == 0) {
                [test output:SaveAs];
                assert(test.panels.count == 2 && snapshot().count == 1);
                [test finish];
                assert([[test.testBoard stringForType:NSPasteboardTypeString] isEqual:@"保留这段文字"]);
                assert([fm contentsOfDirectoryAtPath:dir error:nil].count == 0);
                continue;
            }
            if (i == 1) {
                [test output:Clipboard];
                NSData *png = [test.testBoard dataForType:NSPasteboardTypePNG];
                NSBitmapImageRep *im = [[NSBitmapImageRep alloc] initWithData:png];
                assert(im.pixelsWide == 400 && im.pixelsHigh == 200);
                assert([im colorAtX:0 y:0].blueComponent > .95);
                assert([im colorAtX:399 y:0].greenComponent > .95);
                assert([im colorAtX:3 y:195].redComponent > .95);
                for (int x = 122; x < 278; x++) {
                    NSColor *red = [im colorAtX:x y:40];
                    assert(red.redComponent > .95 && red.greenComponent < .35);
                }
                assert([fm contentsOfDirectoryAtPath:dir error:nil].count == 0);
                [test.testBoard clearContents];
                continue;
            }
            [test editAt:NSMakePoint(8, 65) on:right];
            test.editor.string = @"看这里";
            [test textView:test.editor doCommandBySelector:@selector(insertNewline:)];
            assert(!test.editor && snapshot().count == 2 && test.panels.count == 2);
            test.failNextCopy = (i == 3);
            [test output:i == 2 ? File : Both];
            assert(!test.panels.count && !snapshot().count);
            assert([fm contentsOfDirectoryAtPath:dir error:nil].count == (NSUInteger)i - 1);
            NSData *copied = [test.testBoard dataForType:NSPasteboardTypePNG];
            if (i == 2)
                assert(!copied);
            else
                assert([copied
                    isEqual:[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:
                                                                    @"只截图-20261231-101530-1.png"]]]);
        }
        assert(test.retries == 1);
        fixture(test, NSMakeRect(-400, 0, 380, 300), 1, NSColor.blueColor);
        Surface *right = fixture(test, NSMakeRect(0, 0, 600, 420), 2, NSColor.greenColor);
        drag(NSMakePoint(-80, 20), NSMakePoint(490, 340), 0);
        drag(NSMakePoint(-40, 80), NSMakePoint(400, 290), 1);
        drag(NSMakePoint(100, 100), NSMakePoint(230, 210), 2);
        [test editAt:NSMakePoint(200, 265) on:right];
        test.editor.string = @"取消";
        [test textView:test.editor doCommandBySelector:@selector(cancelOperation:)];
        assert(!test.editor && snapshot().count == 2);
        add_text(NSMakePoint(200, 260), 0, 20, "看这里", false);
        [test refresh];
        if (getenv("SNIPS_PREVIEW")) {
            NSBitmapImageRep *rep = [right bitmapImageRepForCachingDisplayInRect:right.bounds];
            [right cacheDisplayInRect:right.bounds toBitmapImageRep:rep];
            [[rep representationUsingType:NSBitmapImageFileTypePNG
                               properties:@{}] writeToFile:@"target/preview.png" atomically:YES];
        }
        NSPoint hit = NSMakePoint(225, 245);
        assert(textAt(hit) == 2);
        assert(start_drag(hit, 0, 0, 3, true, textAt(hit)) == 3);
        [test editAt:hit on:right];
        assert([test.editor.string isEqual:@"看这里"]);
        test.editor.string = @"New label";
        [test textView:test.editor doCommandBySelector:@selector(insertNewline:)];
        assert(snapshot().count == 3 && strcmp(mark_at(2).title, "New label") == 0);
        [test editAt:hit on:right];
        test.editor.string = @"Discard";
        [test textView:test.editor doCommandBySelector:@selector(cancelOperation:)];
        assert(strcmp(mark_at(2).title, "New label") == 0);
        undo_mark();
        assert(strcmp(mark_at(2).title, "看这里") == 0);
        start_drag(NSMakePoint(-50, 40), Mosaic, 0, 24, false, -1);
        update_drag(NSMakePoint(50, 340), true, false);
        [test output:Clipboard];
        NSBitmapImageRep *gap =
            [[NSBitmapImageRep alloc] initWithData:[test.testBoard dataForType:NSPasteboardTypePNG]];
        assert([gap colorAtX:140 y:100].alphaComponent == 0);
        assert([gap colorAtX:140 y:520].alphaComponent == 0);
        NSString *mosaicDir = [dir stringByAppendingPathComponent:@"mosaic"];
        assert([fm createDirectoryAtPath:mosaicDir withIntermediateDirectories:NO attributes:nil error:nil]);
        [prefs() removeVolatileDomainForName:NSArgumentDomain];
        [prefs() setVolatileDomain:@{@"folder" : mosaicDir, @"language" : @1} forName:NSArgumentDomain];
        loadLanguage();
        checkMosaic(test, mosaicDir);
        [test.testBoard releaseGlobally];
        [fm removeItemAtPath:dir error:nil];
        puts("AppKit OK: languages, edit/undo text, cancel, save dialog cancel, 400x200 PNG, seam, "
             "orientation, text, three mosaic levels, clipboard, file, "
             "both");
        if (!bind_key('A', 5)) {
            assert(bind_key('9', 15));
            assert(!bind_key('A', 5));
            assert(bind_key('9', 15));
            puts("Conflict on default key: previous binding retained");
        }
        printf("Displays: %lu. Preflight: %s. Control+Command+A: %s.\n",
               (unsigned long)NSScreen.screens.count,
               CGPreflightScreenCaptureAccess() ? "allowed" : "not granted",
               bind_key('A', 5) ? "available" : "unavailable");
    }
}
// Explicit, opt-in hardware test. Never request permission, persist pixels or open overlays.
@interface DisplayProbe : Snips
@end
@implementation DisplayProbe
- (void)fail:(NSString *)detail {
    fprintf(stderr, "Display check failed: %s\n", detail.UTF8String);
    exit(1);
}
- (void)show:(NSArray<Surface *> *)frames {
    for (Surface *v in frames) {
        CGImageRef image = (__bridge CGImageRef)v.pixels;
        printf("%.0f x %.0f pt -> %zu x %zu px\n", v.desktop.size.width, v.desktop.size.height,
               CGImageGetWidth(image), CGImageGetHeight(image));
    }
    exit(0);
}
@end
void check_displays(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (!CGPreflightScreenCaptureAccess()) {
            puts("Not authorized");
            exit(2);
        }
        DisplayProbe *probe = [DisplayProbe new];
        [probe begin];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:12]];
        exit(1);
    }
}
#endif
