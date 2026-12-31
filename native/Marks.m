#import "Snips.h"
NSColor *ink(NSUInteger index) {
    static const int colors[] = {0xFF3838, 0xFFCE24, 0x1684FF, 0x24CD65, 0xFFFFFF, 0x121212};
    int rgb = colors[index % 6];
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.
                               green:((rgb >> 8) & 255) / 255.
                                blue:(rgb & 255) / 255.
                               alpha:1];
}

NSFont *labelFont(CGFloat size) { return [NSFont systemFontOfSize:size weight:NSFontWeightSemibold]; }
static NSDictionary *attributes(Mark m) {
    return @{NSFontAttributeName : labelFont(m.size), NSForegroundColorAttributeName : ink(m.color)};
}
static NSRect boundsOfMark(Mark m) {
    if (m.kind == 3) {
        NSSize size = [[NSString stringWithUTF8String:m.title] sizeWithAttributes:attributes(m)];
        return NSMakeRect(m.from.x, m.from.y - size.height, size.width, size.height);
    }
    return NSMakeRect(MIN(m.from.x, m.to.x), MIN(m.from.y, m.to.y), fabs(m.to.x - m.from.x),
                      fabs(m.to.y - m.from.y));
}
NSInteger textAt(NSPoint p) {
    for (NSInteger i = (NSInteger)snapshot().count - 1; i >= 0; i--) {
        Mark m = mark_at(i);
        if (m.kind == Mosaic && NSPointInRect(p, boundsOfMark(m)))
            return -1;
        if (m.kind == 3 && NSPointInRect(p, NSInsetRect(boundsOfMark(m), -3, -3)))
            return i;
    }
    return -1;
}
// Draw one silhouette in local coordinates. +X points from the mouse-down
// position to the release point, so the tip stays on the cursor in all quadrants.
static void drawArrow(Mark m) {
    CGFloat dx = m.to.x - m.from.x, dy = m.to.y - m.from.y;
    CGFloat length = hypot(dx, dy);
    if (length < 1)
        return;
    CGFloat w = MIN(m.size, length * .16);
    CGFloat head = MIN(length * .44, MAX(9, w * 4.8 + length * .024));
    CGFloat neck = length - .78 * head;
    CGFloat half = head * .40;
    NSBezierPath *shape = [NSBezierPath bezierPath];
    [shape moveToPoint:NSMakePoint(0, w * .30)];
    [shape lineToPoint:NSMakePoint(neck, w * .74)];
    [shape lineToPoint:NSMakePoint(length - head, half)];
    [shape lineToPoint:NSMakePoint(length, 0)];
    [shape lineToPoint:NSMakePoint(length - head, -half)];
    [shape lineToPoint:NSMakePoint(neck, -w * .74)];
    [shape lineToPoint:NSMakePoint(0, -w * .30)];
    [shape curveToPoint:NSMakePoint(0, w * .30)
          controlPoint1:NSMakePoint(-w * .38, -w * .30)
          controlPoint2:NSMakePoint(-w * .38, w * .30)];
    [shape closePath];
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:m.from.x yBy:m.from.y];
    [t rotateByRadians:atan2(dy, dx)];
    [shape transformUsingAffineTransform:t];
    [shape fill];
}
// Work in the composed RGBA bitmap, in annotation order. A block can straddle
// displays, and overlapping mosaics only sample previously composited pixels.
static BOOL pixelate(CGContextRef c, Mark mark) {
    if (!c)
        return NO;
    size_t width = CGBitmapContextGetWidth(c), height = CGBitmapContextGetHeight(c);
    // Device coordinates already use the bitmap's top-left origin.
    CGRect rect = CGContextConvertRectToDeviceSpace(c, boundsOfMark(mark));
    rect = CGRectIntersection(CGRectIntegral(rect), CGRectMake(0, 0, width, height));
    if (CGRectIsEmpty(rect))
        return YES;
    CGContextFlush(c);
    uint8_t *data = CGBitmapContextGetData(c);
    if (!data)
        return NO;
    size_t stride = CGBitmapContextGetBytesPerRow(c);
    size_t left = CGRectGetMinX(rect), top = CGRectGetMinY(rect);
    size_t w = CGRectGetWidth(rect), h = CGRectGetHeight(rect);
    CGFloat step = MAX(1, CGContextConvertSizeToDeviceSpace(c, CGSizeMake(mark.size, 0)).width);
    // Distribute the remainder across cells so no thin, unfiltered strip is left at the edge.
    size_t cols = MAX(1, lround(w / step)), rows = MAX(1, lround(h / step));
    for (size_t j = 0; j < rows; j++) {
        size_t y0 = top + h * j / rows, y1 = top + h * (j + 1) / rows;
        for (size_t i = 0; i < cols; i++) {
            size_t x0 = left + w * i / cols, x1 = left + w * (i + 1) / cols;
            size_t r = 0, g = 0, b = 0, alpha = 0;
            for (size_t y = y0; y < y1; y++) {
                uint8_t *p = data + y * stride + x0 * 4;
                for (size_t x = x0; x < x1; x++, p += 4) {
                    r += p[0];
                    g += p[1];
                    b += p[2];
                    alpha += p[3];
                }
            }
            if (!alpha)
                continue;
            uint8_t red = r * 255 / alpha, green = g * 255 / alpha, blue = b * 255 / alpha;
            for (size_t y = y0; y < y1; y++) {
                uint8_t *p = data + y * stride + x0 * 4;
                for (size_t x = x0; x < x1; x++, p += 4) {
                    // Preserve transparent gaps in staggered multi-display captures.
                    p[0] = red * p[3] / 255;
                    p[1] = green * p[3] / 255;
                    p[2] = blue * p[3] / 255;
                }
            }
        }
    }
    return YES;
}
BOOL draw_marks(CGContextRef bitmap) {
    BOOL success = YES;
    Snapshot state = snapshot();
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(state.selection);
    for (NSInteger i = 0; i < (NSInteger)state.count; i++) {
        if (app().editor && app().replacing && i == state.selected)
            continue;
        Mark m = mark_at(i);
        if (m.kind == Mosaic) {
            if (!pixelate(bitmap, m)) {
                success = NO;
                break;
            }
            continue;
        }
        [ink(m.color) set];
        if (m.kind == 3) {
            [[NSString stringWithUTF8String:m.title] drawAtPoint:boundsOfMark(m).origin
                                                  withAttributes:attributes(m)];
        } else if (m.kind == 1) {
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:boundsOfMark(m)];
            path.lineJoinStyle = NSLineJoinStyleRound;
            path.lineWidth = m.size;
            [path stroke];
        } else
            drawArrow(m);
    }
    [NSGraphicsContext restoreGraphicsState];
    return success;
}
static void handle(NSPoint p) {
    NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - 4, p.y - 4, 8, 8)];
    [NSColor.whiteColor setFill];
    [dot fill];
    dot.lineWidth = 1.5;
    [dot stroke];
}
void drawHandles(void) {
    Snapshot s = snapshot();
    // Even on a solid background, show the exact extent while dragging a mosaic.
    NSInteger index = s.selected;
    if (s.dragging && index < 0 && app().tool == Mosaic)
        index = (NSInteger)s.count - 1;
    if (index < 0 || app().editor)
        return;
    Mark m = mark_at(index);
    if (s.dragging && m.kind != Mosaic)
        return;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSInsetRect(s.selection, -4, -4));
    [[NSColor colorWithSRGBRed:.02 green:.47 blue:.69 alpha:1] setStroke];
    if (m.kind == Mosaic) {
        NSBezierPath *outline = [NSBezierPath bezierPathWithRect:boundsOfMark(m)];
        [outline stroke];
        CGFloat dashes[] = {4, 4};
        [outline setLineDash:dashes count:2 phase:0];
        [NSColor.whiteColor setStroke];
        [outline stroke];
        [[NSColor colorWithSRGBRed:.02 green:.47 blue:.69 alpha:1] setStroke];
    }
    if (s.dragging) {
        [NSGraphicsContext restoreGraphicsState];
        return;
    }
    if (m.kind == 2) {
        handle(m.from);
        handle(m.to);
    } else if (m.kind == 1 || m.kind == Mosaic) {
        NSRect r = boundsOfMark(m);
        for (int x = 0; x < 3; x++)
            for (int y = 0; y < 3; y++)
                if (x != 1 || y != 1)
                    handle(NSMakePoint(NSMinX(r) + NSWidth(r) * x / 2, NSMinY(r) + NSHeight(r) * y / 2));
    } else {
        NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(boundsOfMark(m), -4, -3)
                                                                xRadius:3
                                                                yRadius:3];
        CGFloat dashes[] = {4, 2};
        [outline setLineDash:dashes count:2 phase:0];
        [outline stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
}
