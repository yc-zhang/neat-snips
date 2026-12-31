// Render the menu bar viewfinder at each AppKit icon size.
#import <AppKit/AppKit.h>
int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc != 2)
            return 2;
        for (int s = 16; s <= 512; s *= 2) {
            if (s == 64)
                continue;
            for (int scale = 1; scale <= 2; scale++) {
                int n = s * scale;
                NSBitmapImageRep *image =
                    [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                            pixelsWide:n
                                                            pixelsHigh:n
                                                         bitsPerSample:8
                                                       samplesPerPixel:4
                                                              hasAlpha:YES
                                                              isPlanar:NO
                                                        colorSpaceName:NSCalibratedRGBColorSpace
                                                           bytesPerRow:0
                                                          bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                NSGraphicsContext.currentContext =
                    [NSGraphicsContext graphicsContextWithBitmapImageRep:image];
                CGContextRef c = NSGraphicsContext.currentContext.CGContext;
                CGContextScaleCTM(c, n / 1024., n / 1024.);
                NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(96, 96, 832, 832)
                                                                     xRadius:188
                                                                     yRadius:188];
                NSColor *deep = [NSColor colorWithSRGBRed:.02 green:.37 blue:.37 alpha:1];
                NSColor *mint = [NSColor colorWithSRGBRed:.12 green:.84 blue:.66 alpha:1];
                CGContextSaveGState(c);
                CGContextSetShadowWithColor(c, CGSizeMake(0, -13), 24,
                                            [NSColor colorWithWhite:0 alpha:.31].CGColor);
                [deep setFill];
                [tile fill];
                CGContextRestoreGState(c);
                [[[NSGradient alloc] initWithStartingColor:mint endingColor:deep] drawInBezierPath:tile
                                                                                             angle:-65];
                [NSColor.whiteColor set];
                NSBezierPath *path = [NSBezierPath bezierPath];
                path.lineWidth = 64;
                path.lineCapStyle = NSLineCapStyleRound;
                for (int x = -1; x <= 1; x += 2)
                    for (int y = -1; y <= 1; y += 2) {
                        [path moveToPoint:NSMakePoint(512 + x * 108, 512 + y * 213)];
                        [path curveToPoint:NSMakePoint(512 + x * 256, 512 + y * 65)
                             controlPoint1:NSMakePoint(512 + x * 249, 512 + y * 213)
                             controlPoint2:NSMakePoint(512 + x * 256, 512 + y * 206)];
                    }
                [path stroke];
                [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(422, 422, 180, 180)] fill];
                [NSGraphicsContext restoreGraphicsState];
                NSString *pathName = [NSString
                    stringWithFormat:@"%s/icon_%dx%d%@.png", argv[1], s, s, scale == 1 ? @"" : @"@2x"];
                if (![[image representationUsingType:NSBitmapImageFileTypePNG
                                          properties:@{}] writeToFile:pathName atomically:YES])
                    return 1;
            }
        }
    }
    return 0;
}
