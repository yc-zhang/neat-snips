#import "Snips.h"
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static CGFloat density(Surface *v) {
    return CGImageGetWidth((__bridge CGImageRef)v.pixels) / v.desktop.size.width;
}

@implementation Snips (Output)
- (CGFloat)scale {
    CGFloat scale = 0;
    for (Panel *p in self.panels) {
        Surface *v = (Surface *)p.contentView;
        if (NSIntersectsRect(self.selection, v.desktop))
            scale = MAX(scale, density(v));
    }
    return scale;
}

- (CGImageRef)render {
    NSRect r = self.selection;
    CGFloat scale = self.scale;
    size_t width = lround(r.size.width * scale), height = lround(r.size.height * scale);
    if (!width || !height || width > 120000000 / height)
        return NULL;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c =
        CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                              (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!c)
        return NULL;
    CGContextClearRect(c, CGRectMake(0, 0, width, height));
    for (Panel *p in self.panels) {
        Surface *v = (Surface *)p.contentView;
        Tile tile = plan_tile(r, v.desktop, density(v), scale);
        if (CGRectIsEmpty(tile.destination))
            continue;
        CGImageRef part = CGImageCreateWithImageInRect((__bridge CGImageRef)v.pixels, tile.source);
        if (!part) {
            CGContextRelease(c);
            return NULL;
        }
        CGContextDrawImage(c, tile.destination, part);
        CGContextAddRect(c, tile.destination);
        CGImageRelease(part);
    }
    // Keep gaps in staggered display layouts transparent, even under annotations.
    CGContextClip(c);
    CGContextScaleCTM(c, scale, scale);
    CGContextTranslateCTM(c, -r.origin.x, -r.origin.y);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    BOOL success = draw_marks(c);
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef result = success ? CGBitmapContextCreateImage(c) : NULL;
    CGContextRelease(c);
    return result;
}

- (NSData *)png {
    CGImageRef result = [self render];
    if (!result)
        return nil;
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef sink =
        CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, CFSTR("public.png"), 1, NULL);
    BOOL ok = NO;
    if (sink) {
        CGImageDestinationAddImage(sink, result, NULL);
        ok = CGImageDestinationFinalize(sink);
        CFRelease(sink);
    }
    CGImageRelease(result);
    return ok ? data : nil;
}
- (NSString *)filename {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyyMMdd-HHmmss";
    return [L(@"Neat Snips-", @"只截图-") stringByAppendingString:[formatter stringFromDate:NSDate.date]];
}
- (NSURL *)savePanel {
    NSSavePanel *dialog = [NSSavePanel savePanel];
    dialog.nameFieldStringValue = [[self filename] stringByAppendingString:@".png"];
    dialog.allowedContentTypes = @[ UTTypePNG ];
    dialog.canCreateDirectories = YES;
    dialog.level = NSScreenSaverWindowLevel + 2;
    NSString *directory = [prefs() stringForKey:@"folder"];
    if (directory)
        dialog.directoryURL = [NSURL fileURLWithPath:directory isDirectory:YES];
    return dialog.runModal == NSModalResponseOK ? dialog.URL : nil;
}
- (NSPasteboard *)pasteboard {
    return NSPasteboard.generalPasteboard;
}
- (BOOL)copyPNG:(NSData *)png {
    NSPasteboard *board = [self pasteboard];
    [board clearContents];
    return [board setData:png forType:NSPasteboardTypePNG];
}
- (NSInteger)copyFailure:(BOOL)saved {
    return alert(
        L(@"Could not copy to the clipboard", @"未能复制到剪贴板"),
        saved ? L(@"The PNG is saved. Retrying will only copy the image.", @"PNG 已保存，重试只会复制图片。")
              : L(@"Try copying again or save the PNG instead.", @"可重试复制，或改为另存 PNG。"),
        @[ L(@"Retry", @"重试"), L(@"Save As…", @"另存为…"), L(@"Back to Editing", @"返回编辑") ]);
}
- (void)output:(Destination)mode {
    if (self.presenting || NSIsEmptyRect(self.selection) || snapshot().dragging)
        return;
    self.presenting = YES;
    NSUInteger token = self.generation;
    [self deliver:mode token:token];
    self.presenting = NO;
    if (token == self.generation) {
        [self.panels.firstObject makeKeyWindow];
        [self refresh];
    }
}
- (void)deliver:(Destination)mode token:(NSUInteger)token {
    if (mode == UseDefaults)
        mode = [prefs() integerForKey:@"mode"];
    NSData *png = [self png];
    if (!png) {
        alert(L(@"Could not create the screenshot", @"无法生成截图"),
              L(@"Choose a smaller area and try again.", @"请缩小选区后重试。"),
              @[ L(@"Back to Editing", @"返回编辑") ]);
        return;
    }
    NSNumber *revision = @(snapshot().revision);
    while (token == self.generation) {
        if (mode == SaveAs || mode == File || (mode == Both && ![self.savedRevision isEqual:revision])) {
            int result;
            if (mode == SaveAs) {
                NSURL *url = [self savePanel];
                if (!url || token != self.generation)
                    return;
                result = save_png(url.fileSystemRepresentation, NULL, png.bytes, png.length);
            } else {
                NSString *path = [prefs() stringForKey:@"folder"];
                result = path ? save_png(path.fileSystemRepresentation, [self filename].UTF8String, png.bytes,
                                         png.length)
                              : 2;
            }
            if (result) {
                NSInteger answer =
                    alert(L(@"Could not save the PNG", @"未能保存 PNG"),
                          result == 1 ? L(@"This filename already exists. Choose another name.",
                                          @"已有同名文件，请换一个文件名。")
                                      : L(@"Check the folder, write permissions and free space.",
                                          @"请检查文件夹是否可用、写入权限和磁盘空间。"),
                          @[
                              L(@"Retry", @"重试"), L(@"Change Folder", @"换目录"),
                              L(@"Copy Only", @"仅复制"), L(@"Back to Editing", @"返回编辑")
                          ]);
                if (token != self.generation || answer == 3)
                    return;
                if (answer == 1 && mode != SaveAs && ![self chooseFolder])
                    return;
                if (answer == 2)
                    mode = Clipboard;
                continue;
            }
            self.savedRevision = revision;
        }
        if ((mode == Clipboard || mode == Both) && ![self copyPNG:png]) {
            NSInteger answer = [self copyFailure:[self.savedRevision isEqual:revision]];
            if (answer == 2)
                return;
            if (answer == 1)
                mode = SaveAs;
            continue;
        }
        [self finish];
        return;
    }
}
@end
