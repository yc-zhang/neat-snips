// Finder places the actual app and Applications icons over this background.
#import <AppKit/AppKit.h>
static NSColor *rgb(int hex) {
    return [NSColor colorWithSRGBRed:(hex >> 16) / 255.
                               green:((hex >> 8) & 255) / 255.
                                blue:(hex & 255) / 255.
                               alpha:1];
}
static void center(NSString *text, CGFloat y, CGFloat size, CGFloat weight, int color) {
    NSDictionary *style = @{
        NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName : rgb(color)
    };
    NSSize dim = [text sizeWithAttributes:style];
    [text drawAtPoint:NSMakePoint(round((620 - dim.width) / 2), round(404 - y - dim.height / 2))
        withAttributes:style];
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2)
            return 1;
        for (int scale = 1; scale <= 2; scale++) {
            NSBitmapImageRep *rep =
                [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                        pixelsWide:620 * scale
                                                        pixelsHigh:404 * scale
                                                     bitsPerSample:8
                                                   samplesPerPixel:4
                                                          hasAlpha:YES
                                                          isPlanar:NO
                                                    colorSpaceName:NSCalibratedRGBColorSpace
                                                       bytesPerRow:0
                                                      bitsPerPixel:0];
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
            CGContextScaleCTM(NSGraphicsContext.currentContext.CGContext, scale, scale);
            [[[NSGradient alloc] initWithStartingColor:rgb(0xf8fcfb)
                                           endingColor:rgb(0xe0f4ee)] drawInRect:NSMakeRect(0, 0, 620, 404)
                                                                           angle:-80];
            center(@"Drag Neat Snips to Applications", 44, 25, NSFontWeightBold, 0x113b38);
            center(@"将左侧的「只截图」拖入右侧的「应用程序」文件夹", 79, 15, NSFontWeightMedium, 0x316761);
            NSBezierPath *arrow = [NSBezierPath bezierPath];
            arrow.lineWidth = 6;
            arrow.lineCapStyle = NSLineCapStyleRound;
            arrow.lineJoinStyle = NSLineJoinStyleRound;
            [arrow moveToPoint:NSMakePoint(267, 225)];
            [arrow lineToPoint:NSMakePoint(353, 225)];
            [arrow moveToPoint:NSMakePoint(335, 243)];
            [arrow lineToPoint:NSMakePoint(353, 225)];
            [arrow lineToPoint:NSMakePoint(335, 207)];
            [rgb(0x098578) setStroke];
            [arrow stroke];
            center(@"Open Neat Snips from Applications to get started.", 309, 14, NSFontWeightMedium,
                   0x235452);
            center(@"安装后，从「应用程序」打开只截图。", 333, 13, NSFontWeightRegular, 0x416e68);
            [NSGraphicsContext restoreGraphicsState];
            rep.size = NSMakeSize(620, 404);
            NSString *file =
                [NSString stringWithFormat:@"%s/install%@.png", argv[1], scale == 2 ? @"@2x" : @""];
            if (![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file
                                                                                         atomically:YES])
                return 1;
        }
    }
}
