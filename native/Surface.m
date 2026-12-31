#import "Snips.h"

static NSColor *ink(NSUInteger index) {
    static const int colors[] = {0xFF3838, 0xFFCE24, 0x1684FF, 0x24CD65, 0xFFFFFF, 0x121212};
    int rgb = colors[index % 6];
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.
                               green:((rgb >> 8) & 255) / 255.
                                blue:(rgb & 255) / 255.
                               alpha:1];
}

static NSFont *labelFont(void) { return [NSFont systemFontOfSize:20 weight:NSFontWeightSemibold]; }

void draw_marks(void) {
    Snapshot state = snapshot();
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(state.selection);
    for (size_t i = 0; i < state.count; i++) {
        Mark m = mark_at(i);
        [ink(m.color) set];
        if (m.kind == 3) {
            NSString *title = [NSString stringWithUTF8String:m.title];
            NSDictionary *attrs =
                @{NSFontAttributeName : labelFont(), NSForegroundColorAttributeName : ink(m.color)};
            [title drawAtPoint:NSMakePoint(m.from.x, m.from.y - [title sizeWithAttributes:attrs].height)
                withAttributes:attrs];
            continue;
        }
        NSBezierPath *path = [NSBezierPath bezierPath];
        path.lineWidth = 3;
        path.lineJoinStyle = NSLineJoinStyleRound;
        path.lineCapStyle = NSLineCapStyleRound;
        CGFloat dx = m.to.x - m.from.x, dy = m.to.y - m.from.y;
        if (m.kind == 1) {
            [path appendBezierPathWithRect:NSMakeRect(MIN(m.from.x, m.to.x), MIN(m.from.y, m.to.y), fabs(dx),
                                                      fabs(dy))];
            [path stroke];
        } else {
            CGFloat length = hypot(dx, dy);
            if (length <= 0)
                continue;
            CGFloat head = MIN(15, length * 0.45);
            dx = dx / length * head;
            dy = dy / length * head;
            NSPoint base = NSMakePoint(m.to.x - dx, m.to.y - dy);
            [path moveToPoint:m.from];
            [path lineToPoint:NSMakePoint(base.x + dx * 0.2, base.y + dy * 0.2)];
            [path stroke];
            [path removeAllPoints];
            [path moveToPoint:m.to];
            [path lineToPoint:NSMakePoint(base.x + dy * .42, base.y - dx * .42)];
            [path lineToPoint:NSMakePoint(base.x - dy * .42, base.y + dx * .42)];
            [path closePath];
            [path fill];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
}

@implementation Panel
- (BOOL)canBecomeKeyWindow {
    return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (!(event.modifierFlags & NSEventModifierFlagCommand))
        return [super performKeyEquivalent:event];
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (app().editor) {
        NSTextView *text = app().editor;
        if ([key isEqual:@"c"])
            [text copy:nil];
        else if ([key isEqual:@"v"])
            [text pasteAsPlainText:nil];
        else if ([key isEqual:@"a"])
            [text selectAll:nil];
        else if ([key isEqual:@"x"])
            [text cut:nil];
        else if ([key isEqual:@"z"])
            [text.undoManager undo];
        else
            return [super performKeyEquivalent:event];
        return YES;
    }
    if ([key isEqual:@"c"])
        [app() output:Clipboard];
    else if ([key isEqual:@"s"])
        [app() output:SaveAs];
    else if ([key isEqual:@"z"]) {
        undo_mark();
        [app() refresh];
    } else
        return [super performKeyEquivalent:event];
    return YES;
}
@end

static NSRect safeArea(Surface *surface) {
    NSRect r = NSInsetRect(surface.desktop, 6, 6);
    r.size.height -= surface.window.screen.safeAreaInsets.top;
    return r;
}
static CGFloat fit(CGFloat value, CGFloat low, CGFloat high) { return MAX(low, MIN(value, high)); }

@implementation Surface
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor];
}
- (NSPoint)point:(NSEvent *)event {
    NSPoint p = [self.window convertPointToScreen:event.locationInWindow];
    return NSMakePoint(round(p.x), round(p.y));
}
- (void)mouseDown:(NSEvent *)event {
    [app() endText:YES];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self];
    app().choosingColor = NO;
    NSPoint p = [self point:event];
    uint32_t action = start_drag(p, (uint32_t)app().tool, (uint32_t)app().color, event.clickCount == 2);
    if (action == 3)
        [app() editAt:p on:self];
    else if (action == 4)
        [app() output:UseDefaults];
    else
        [app() refresh];
}
- (void)mouseDragged:(NSEvent *)event {
    update_drag([self point:event], false);
    [app() refresh];
}
- (void)mouseUp:(NSEvent *)event {
    if (!snapshot().dragging)
        return;
    update_drag([self point:event], true);
    [app() refresh];
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53)
        [app() finish];
    if (event.keyCode == 36 || event.keyCode == 76)
        [app() output:UseDefaults];
}
- (void)drawRect:(NSRect)dirty {
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextDrawImage(c, self.bounds, (__bridge CGImageRef)self.pixels);
    CGContextTranslateCTM(c, -NSMinX(self.desktop), -NSMinY(self.desktop));
    NSRect r = app().selection;
    [[NSColor.blackColor colorWithAlphaComponent:0.42] setFill];
    CGContextAddRect(c, self.desktop);
    CGContextAddRect(c, r);
    CGContextEOFillPath(c);
    if (!NSIntersectsRect(r, self.desktop))
        return;
    draw_marks();
    NSColor *accent = [NSColor colorWithSRGBRed:.12 green:.85 blue:.68 alpha:1];
    [accent setStroke];
    [NSBezierPath strokeRect:NSInsetRect(r, -0.5, -0.5)];
    if (!snapshot().dragging && !app().tool) {
        [NSColor.whiteColor setFill];
        for (int i = 0; i < 3; i++)
            for (int j = 0; j < 3; j++) {
                if (i == 1 && j == 1)
                    continue;
                NSRect knob = NSMakeRect(NSMinX(r) + r.size.width * i / 2 - 3,
                                         NSMinY(r) + r.size.height * j / 2 - 3, 6, 6);
                NSRectFill(knob);
                [NSBezierPath strokeRect:knob];
            }
    }
    CGFloat s = app().scale;
    NSString *size =
        [NSString stringWithFormat:@"%ld × %ld", lround(r.size.width * s), lround(r.size.height * s)];
    NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName : NSColor.whiteColor
    };
    NSRect safe = safeArea(self);
    CGFloat w = ceil([size sizeWithAttributes:attrs].width) + 16;
    CGFloat y = NSMaxY(r) + 9;
    if (y + 24 > NSMaxY(safe))
        y = MIN(NSMaxY(safe) - 24, NSMaxY(r) - 32);
    NSRect badge = NSMakeRect(fit(NSMinX(r), NSMinX(safe), NSMaxX(safe) - w), MAX(NSMinY(safe), y), w, 24);
    [[NSColor colorWithWhite:.08 alpha:.9] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:badge xRadius:6 yRadius:6] fill];
    [size drawAtPoint:NSMakePoint(badge.origin.x + 8, badge.origin.y + 5) withAttributes:attrs];
}
@end

@interface Strip : NSView
@end
@implementation Strip
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.arrowCursor];
}
- (void)drawRect:(NSRect)dirty {
    [[NSColor colorWithWhite:.115 alpha:.98] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10] fill];
    [[NSColor colorWithWhite:1 alpha:.16] setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, .5, .5) xRadius:10 yRadius:10] stroke];
}
@end

@implementation Snips (Editing)
- (void)toolClick:(NSButton *)sender {
    [self endText:YES];
    NSInteger action = sender.tag;
    self.choosingColor = action == 4 && !self.choosingColor;
    if (action >= 10) {
        self.color = action - 10;
        [prefs() setInteger:self.color forKey:@"color"];
    } else if (action <= 3)
        self.tool = self.tool == action ? 0 : action;
    else if (action == 5)
        undo_mark();
    else if (action == 6) {
        [self output:SaveAs];
        return;
    } else if (action == 7) {
        [self finish];
        return;
    } else if (action == 8) {
        [self output:UseDefaults];
        return;
    }
    [self refresh];
}
- (void)layoutTools {
    [self.toolbar removeFromSuperview];
    self.toolbar = nil;
    NSRect r = self.selection;
    if (NSIsEmptyRect(r) || snapshot().dragging || self.editor)
        return;
    Surface *host = nil;
    for (Panel *p in self.panels) {
        Surface *v = (Surface *)p.contentView;
        if (!NSIntersectsRect(r, v.desktop))
            continue;
        if (!host || NSMaxX(v.desktop) > NSMaxX(host.desktop) ||
            (NSMaxX(v.desktop) == NSMaxX(host.desktop) && NSMinY(v.desktop) < NSMinY(host.desktop)))
            host = v;
    }
    if (!host)
        return;
    NSRect safe = safeArea(host);
    CGFloat w = MIN(316, safe.size.width), h = self.choosingColor ? 80 : 44;
    CGFloat x = fit(NSMaxX(r) - w, NSMinX(safe), NSMaxX(safe) - w);
    CGFloat y = NSMinY(r) - h - 10;
    if (y < NSMinY(safe))
        y = NSMaxY(r) + 10;
    if (y + h > NSMaxY(safe))
        y = NSMinY(safe);
    NSRect frame = NSMakeRect(x - NSMinX(host.desktop), y - NSMinY(host.desktop), w, h);
    self.toolbar = [[Strip alloc] initWithFrame:frame];
    [host addSubview:self.toolbar];
    NSArray *icons = @[
        @"cursorarrow", @"rectangle", @"arrow.up.right", @"textformat", @"circle.fill",
        @"arrow.uturn.backward", @"square.and.arrow.down", @"xmark", @"checkmark.circle.fill"
    ];
    NSArray *names = @[
        @"选择与移动", @"矩形", @"箭头", @"文字", @"颜色", @"撤销 ⌘Z", @"另存为 ⌘S", @"取消 Esc", @"完成 ↩"
    ];
    for (int i = 0; i < (self.choosingColor ? 16 : 9); i++) {
        if (i == 9)
            continue;
        BOOL swatch = i >= 10;
        NSString *label =
            swatch ? @[ @"红色", @"黄色", @"蓝色", @"绿色", @"白色", @"黑色" ][i - 10] : names[i];
        NSString *symbol =
            swatch ? (self.color == i - 10 ? @"checkmark.circle.fill" : @"circle.fill") : icons[i];
        NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
        NSButton *b = [NSButton buttonWithImage:image target:self action:@selector(toolClick:)];
        b.tag = i;
        b.toolTip = label;
        b.bordered = NO;
        CGFloat unit = (w - 10) / (swatch ? 6 : 9);
        b.frame = NSMakeRect(5 + (swatch ? i - 10 : i) * unit, swatch ? 43 : 6, unit, 32);
        b.imageScaling = NSImageScaleProportionallyDown;
        b.contentTintColor = swatch   ? ink(i - 10)
                             : i == 4 ? ink(self.color)
                             : i == 8 ? [NSColor systemMintColor]
                                      : NSColor.whiteColor;
        b.refusesFirstResponder = YES;
        if (i == self.tool || (i == 4 && self.choosingColor)) {
            b.wantsLayer = YES;
            b.layer.cornerRadius = 6;
            b.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:.19].CGColor;
        }
        if (i == 5)
            b.enabled = snapshot().count > 0;
        [self.toolbar addSubview:b];
    }
}
- (void)editAt:(NSPoint)p on:(Surface *)surface {
    NSRect box = NSIntersectionRect(self.selection, surface.desktop);
    p.y = MIN(NSMaxY(box), MAX(p.y + 13, NSMinY(box) + 26));
    p.x = MAX(NSMinX(box), MIN(p.x, NSMaxX(box) - 32));
    self.insertion = p;
    NSRect f = NSMakeRect(p.x - NSMinX(surface.desktop), p.y - NSMinY(surface.desktop) - 28,
                          MAX(32, NSMaxX(box) - p.x), 28);
    NSTextView *text = [[NSTextView alloc] initWithFrame:f];
    text.richText = NO;
    text.allowsUndo = YES;
    text.font = labelFont();
    text.textColor = ink(self.color);
    text.insertionPointColor = text.textColor;
    text.textContainer.lineFragmentPadding = 0;
    text.textContainer.maximumNumberOfLines = 1;
    text.verticallyResizable = NO;
    text.backgroundColor = [NSColor colorWithWhite:self.color == 5 ? 1 : 0 alpha:.25];
    text.automaticSpellingCorrectionEnabled = NO;
    text.automaticTextReplacementEnabled = NO;
    text.delegate = self;
    self.editor = text;
    [self refresh];
    [surface addSubview:text];
    [surface.window makeFirstResponder:text];
}
- (BOOL)textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (textView.hasMarkedText)
        return NO;
    if (command == @selector(insertNewline:) || command == @selector(cancelOperation:) ||
        command == @selector(insertLineBreak:)) {
        [self endText:command != @selector(cancelOperation:)];
        [self refresh];
        return YES;
    }
    return NO;
}
- (void)endText:(BOOL)commit {
    NSTextView *text = self.editor;
    if (!text)
        return;
    self.editor = nil;
    text.delegate = nil;
    if (commit && text.string.length) {
        NSString *line =
            [[text.string componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
                componentsJoinedByString:@" "];
        add_text(self.insertion, (uint32_t)self.color, line.UTF8String);
    }
    [text.window makeFirstResponder:text.superview];
    [text removeFromSuperview];
}
@end
