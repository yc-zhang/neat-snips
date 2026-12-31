#import "Snips.h"

static const NSInteger mosaicSizes[] = {6, 12, 24};
static CGFloat sizeForTool(NSInteger kind) {
    if (kind == Mosaic) {
        NSInteger size = [prefs() integerForKey:@"mosaicSize"];
        return size == mosaicSizes[0] || size == mosaicSizes[2] ? size : mosaicSizes[1];
    }
    NSInteger stored = [prefs() integerForKey:kind == 3 ? @"fontSize" : @"lineWidth"];
    return kind == 3 ? (stored >= 10 && stored <= 96 ? stored : 20)
                     : (stored >= 1 && stored <= 16 ? stored : 3);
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
    BOOL writing = app().editor != nil;
    [app() endText:YES];
    if (writing) {
        [app() refresh];
        return;
    }
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self];
    app().choosingColor = NO;
    NSPoint p = [self point:event];
    uint32_t action = start_drag(p, (uint32_t)app().tool, (uint32_t)app().color, sizeForTool(app().tool),
                                 event.clickCount == 2, textAt(p));
    if (action == 3)
        [app() editAt:p on:self];
    else if (action == 4)
        [app() output:UseDefaults];
    else
        [app() refresh];
}
- (void)mouseDragged:(NSEvent *)event {
    update_drag([self point:event], false, (event.modifierFlags & NSEventModifierFlagShift) != 0);
    [app() refresh];
}
- (void)mouseUp:(NSEvent *)event {
    if (!snapshot().dragging)
        return;
    update_drag([self point:event], true, (event.modifierFlags & NSEventModifierFlagShift) != 0);
    if (snapshot().selected >= 0)
        app().tool = 0;
    [app() refresh];
}
- (void)keyDown:(NSEvent *)event {
    if (snapshot().selected >= 0) {
        CGFloat step = event.modifierFlags & NSEventModifierFlagShift ? 10 : 1;
        switch (event.keyCode) {
        case 51:
        case 117:
            edit_mark(DeleteMark, 0);
            break;
        case 123:
            edit_mark(NudgeX, -step);
            break;
        case 124:
            edit_mark(NudgeX, step);
            break;
        case 125:
            edit_mark(NudgeY, -step);
            break;
        case 126:
            edit_mark(NudgeY, step);
            break;
        default:
            break;
        }
        [app() refresh];
    }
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
    // Share one flattened preview across all displays for each edit. Ordinary
    // annotations stay on the fast vector path until a mosaic is present.
    BOOL mosaic = NO;
    size_t count = snapshot().count;
    for (size_t i = 0; i < count; i++) {
        if (mark_at(i).kind == Mosaic) {
            mosaic = YES;
            break;
        }
    }
    if (mosaic) {
        if (!app().mosaicPreview)
            app().mosaicPreview = CFBridgingRelease([app() render]);
        if (app().mosaicPreview)
            CGContextDrawImage(c, r, (__bridge CGImageRef)app().mosaicPreview);
        else {
            [NSColor.blackColor setFill];
            NSRectFill(r);
        }
    } else
        draw_marks(NULL);
    drawHandles();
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
    if (app().toolbar.superview == self) {
        NSRect tools = NSOffsetRect(app().toolbar.frame, NSMinX(self.desktop), NSMinY(self.desktop));
        if (NSIntersectsRect(badge, tools))
            badge.origin.y = NSMinY(tools) - NSHeight(badge) - 6;
    }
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
- (Mark)style {
    if (self.editor)
        return (Mark){.kind = 3, .size = self.editSize, .color = (uint32_t)self.editColor};
    NSInteger index = snapshot().selected;
    if (index >= 0)
        return mark_at(index);
    return (Mark){.kind = (uint32_t)self.tool, .size = sizeForTool(self.tool), .color = (uint32_t)self.color};
}
- (void)toolClick:(NSButton *)sender {
    NSInteger action = sender.tag;
    Mark style = self.style;
    self.choosingColor = action == 4 && !self.choosingColor;
    if (action >= 30 && action <= 32) {
        NSInteger size = mosaicSizes[action - 30];
        [prefs() setInteger:size forKey:@"mosaicSize"];
        edit_mark(ResizeMark, size);
    } else if (action >= 10 && action <= 15) {
        self.color = action - 10;
        [prefs() setInteger:self.color forKey:@"color"];
        if (self.editor) {
            self.editColor = self.color;
            self.editor.textColor = ink(self.color);
            self.editor.insertionPointColor = ink(self.color);
            self.editor.backgroundColor = [NSColor colorWithWhite:self.color == 5 ? 1 : 0 alpha:.25];
        } else
            edit_mark(Recolor, self.color);
    } else if (action == 20 || action == 21) {
        BOOL text = style.kind == 3;
        CGFloat size =
            fit(style.size + (action == 20 ? -1 : 1) * (text ? 2 : 1), text ? 10 : 1, text ? 96 : 16);
        [prefs() setInteger:(NSInteger)size forKey:text ? @"fontSize" : @"lineWidth"];
        if (self.editor) {
            self.editSize = size;
            self.editor.font = labelFont(size);
            NSRect f = self.editor.frame;
            CGFloat height = ceil(size * 1.6);
            f.origin.y = NSMaxY(f) - height;
            f.size.height = height;
            self.editor.frame = f;
        } else
            edit_mark(ResizeMark, size);
    } else if (action == 22)
        edit_mark(ReverseArrow, 0);
    else if (action == 23)
        edit_mark(DeleteMark, 0);
    else if (action == 24) {
        for (Panel *panel in self.panels) {
            Surface *v = (Surface *)panel.contentView;
            if (NSPointInRect(style.from, v.desktop)) {
                [panel makeKeyAndOrderFront:nil];
                [self editAt:style.from on:v];
                return;
            }
        }
    } else if (action == 5 && self.editor)
        [self.editor.undoManager undo];
    else if (action != 4) {
        [self endText:action != 7];
        if (action <= 3 || action == Mosaic) {
            deselect();
            self.tool = self.tool == action ? 0 : action;
        } else if (action == 5)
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
    }
    [self refresh];
}
- (void)layoutTools {
    [self.toolbar removeFromSuperview];
    self.toolbar = nil;
    NSRect r = self.selection;
    Snapshot state = snapshot();
    if (NSIsEmptyRect(r) || state.dragging)
        return;
    Surface *host = nil;
    for (Panel *panel in self.panels) {
        Surface *v = (Surface *)panel.contentView;
        if (!NSIntersectsRect(r, v.desktop))
            continue;
        if (!host || NSMaxX(v.desktop) > NSMaxX(host.desktop) ||
            (NSMaxX(v.desktop) == NSMaxX(host.desktop) && NSMinY(v.desktop) < NSMinY(host.desktop)))
            host = v;
    }
    if (!host)
        return;
    Mark style = self.style;
    BOOL selected = state.selected >= 0 && !self.editor;
    BOOL mosaic = style.kind == Mosaic;
    NSMutableArray *tags = [@[ @0, @1, @2, @3, @(Mosaic) ] mutableCopy];
    if (mosaic)
        [tags addObjectsFromArray:@[ @30, @31, @32 ]];
    else
        [tags addObject:@4];
    if (style.kind && !mosaic)
        [tags addObjectsFromArray:@[ @20, @25, @21 ]];
    if (selected && style.kind == 2)
        [tags addObject:@22];
    if (selected && style.kind == 3)
        [tags addObject:@24];
    if (selected)
        [tags addObject:@23];
    [tags addObjectsFromArray:@[ @5, @6, @7, @8 ]];
    NSRect safe = safeArea(host);
    NSFont *grainFont = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    CGFloat grainWidth = [L(@"Medium", @"中") sizeWithAttributes:@{NSFontAttributeName : grainFont}].width;
    CGFloat extra = mosaic ? MAX(0, ceil(grainWidth) + 12 - 34) : 0;
    CGFloat ideal = tags.count * 34 + 3 * extra;
    CGFloat w = MIN(ideal + 12, NSWidth(safe)), h = self.choosingColor ? 80 : 44;
    CGFloat x = fit(NSMaxX(r) - w, NSMinX(safe), NSMaxX(safe) - w);
    CGFloat y = NSMinY(r) - h - 10;
    if (y < NSMinY(safe))
        y = NSMaxY(r) + 10;
    if (y + h > NSMaxY(safe)) {
        y = NSMinY(safe);
        // When the selection fills the screen, leave room for the lower handles.
        if (selected && mosaic && MIN(style.from.y, style.to.y) < y + h + 8 &&
            MAX(style.from.y, style.to.y) < NSMaxY(safe) - h - 8)
            y = NSMaxY(safe) - h;
    }
    self.toolbar =
        [[Strip alloc] initWithFrame:NSMakeRect(x - NSMinX(host.desktop), y - NSMinY(host.desktop), w, h)];
    [host addSubview:self.toolbar];
    NSDictionary *icons = @{
        @0 : @"cursorarrow",
        @1 : @"rectangle",
        @2 : @"arrow.up.right",
        @3 : @"textformat",
        @(Mosaic) : @"square.grid.3x3.fill",
        @4 : @"circle.fill",
        @5 : @"arrow.uturn.backward",
        @6 : @"square.and.arrow.down",
        @7 : @"xmark",
        @8 : @"checkmark.circle.fill",
        @20 : @"minus",
        @21 : @"plus",
        @22 : @"arrow.left.arrow.right",
        @23 : @"trash",
        @24 : @"pencil"
    };
    NSDictionary *names = @{
        @0 : L(@"Select and move", @"选择与移动"),
        @1 : L(@"Rectangle", @"矩形"),
        @2 : L(@"Arrow · Shift to snap", @"箭头 · 按住 Shift 吸附角度"),
        @3 : L(@"Text · Double-click to edit", @"文字 · 双击已有文字可编辑"),
        @(Mosaic) : L(@"Mosaic · Drag to pixelate", @"马赛克 · 拖动框选打码区域"),
        @30 : L(@"Fine", @"细"),
        @31 : L(@"Medium", @"中"),
        @32 : L(@"Coarse", @"粗"),
        @4 : L(@"Color", @"颜色"),
        @5 : L(@"Undo ⌘Z", @"撤销 ⌘Z"),
        @6 : L(@"Save As ⌘S", @"另存为 ⌘S"),
        @7 : L(@"Cancel Esc", @"取消 Esc"),
        @8 : L(@"Done ↩", @"完成 ↩"),
        @20 : style.kind == 3 ? L(@"Smaller text", @"减小字号") : L(@"Thinner line", @"减小线宽"),
        @21 : style.kind == 3 ? L(@"Larger text", @"增大字号") : L(@"Thicker line", @"增大线宽"),
        @22 : L(@"Reverse arrow", @"反转箭头"),
        @23 : L(@"Delete selected annotation", @"删除所选标注"),
        @24 : L(@"Edit text", @"编辑文字")
    };
    NSArray *colors = @[
        L(@"Red", @"红色"), L(@"Yellow", @"黄色"), L(@"Blue", @"蓝色"), L(@"Green", @"绿色"),
        L(@"White", @"白色"), L(@"Black", @"黑色")
    ];
    NSUInteger count = tags.count;
    if (self.choosingColor)
        [tags addObjectsFromArray:@[ @10, @11, @12, @13, @14, @15 ]];
    CGFloat offset = 6;
    for (NSUInteger i = 0; i < tags.count; i++) {
        NSNumber *key = tags[i];
        NSInteger tag = key.integerValue;
        BOOL swatch = i >= count;
        BOOL grain = tag >= 30 && tag <= 32;
        BOOL activeGrain = grain && style.size == mosaicSizes[tag - 30];
        CGFloat unit = swatch ? (w - 12) / 6 : (w - 12) * (34 + (grain ? extra : 0)) / ideal;
        NSRect frame = NSMakeRect(swatch ? 6 + (i - count) * unit : offset, swatch ? 43 : 6, unit, 32);
        offset += unit;
        if (tag == 25) {
            NSTextField *number =
                [NSTextField labelWithString:[NSString stringWithFormat:@"%.0f", style.size]];
            number.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
            number.alignment = NSTextAlignmentCenter;
            number.textColor = NSColor.whiteColor;
            number.frame = NSInsetRect(frame, 0, 7);
            number.toolTip = style.kind == 3 ? L(@"Font size (pt)", @"字号（点）")
                                             : L(@"Stroke width (pt)", @"线宽（点）");
            [self.toolbar addSubview:number];
            continue;
        }
        NSString *label = swatch ? colors[tag - 10] : names[key];
        NSString *symbol =
            swatch ? (style.color == tag - 10 ? @"checkmark.circle.fill" : @"circle.fill") : icons[key];
        NSButton *b;
        if (grain) {
            b = [NSButton buttonWithTitle:label target:self action:@selector(toolClick:)];
            b.attributedTitle = [[NSAttributedString alloc]
                initWithString:label
                    attributes:@{
                        NSFontAttributeName : grainFont,
                        NSForegroundColorAttributeName : activeGrain ? NSColor.systemMintColor
                                                                     : NSColor.whiteColor
                    }];
            b.accessibilityValue = @(activeGrain);
        } else {
            NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
            b = [NSButton buttonWithImage:image target:self action:@selector(toolClick:)];
        }
        b.tag = tag;
        b.toolTip = label;
        b.bordered = NO;
        b.frame = frame;
        b.imageScaling = NSImageScaleProportionallyDown;
        b.contentTintColor = swatch     ? ink(tag - 10)
                             : tag == 4 ? ink(style.color)
                             : tag == 8 ? NSColor.systemMintColor
                                        : NSColor.whiteColor;
        b.refusesFirstResponder = YES;
        BOOL black = (swatch && tag == 15) || (tag == 4 && style.color == 5);
        if (activeGrain || tag == (self.editor ? 3 : self.tool) || (tag == 4 && self.choosingColor) ||
            black) {
            b.wantsLayer = YES;
            b.layer.cornerRadius = 6;
            b.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:black ? .4 : .19].CGColor;
        }
        if (tag == 5)
            b.enabled = state.canUndo || self.editor != nil;
        if (tag == 20)
            b.enabled = style.size > (style.kind == 3 ? 10 : 1);
        if (tag == 21)
            b.enabled = style.size < (style.kind == 3 ? 96 : 16);
        [self.toolbar addSubview:b];
    }
}
- (void)editAt:(NSPoint)p on:(Surface *)surface {
    NSInteger index = snapshot().selected;
    Mark mark = index >= 0 ? mark_at(index) : (Mark){0};
    self.replacing = mark.kind == 3;
    self.editSize = self.replacing ? mark.size : sizeForTool(3);
    self.editColor = self.replacing ? mark.color : self.color;
    NSRect box = NSIntersectionRect(self.selection, surface.desktop);
    CGFloat height = ceil(self.editSize * 1.6);
    if (self.replacing)
        p = mark.from;
    else {
        p.y = MIN(NSMaxY(box), MAX(p.y + height * .45, NSMinY(box) + height));
        p.x = MAX(NSMinX(box), MIN(p.x, NSMaxX(box) - MAX(32, self.editSize * 2)));
    }
    self.insertion = p;
    NSPoint displayed = NSMakePoint(MAX(NSMinX(box), p.x), MIN(NSMaxY(box), p.y));
    NSRect f =
        NSMakeRect(displayed.x - NSMinX(surface.desktop), displayed.y - NSMinY(surface.desktop) - height,
                   MAX(32, NSMaxX(box) - displayed.x), height);
    NSTextView *text = [[NSTextView alloc] initWithFrame:f];
    text.richText = NO;
    if (self.replacing)
        text.string = [NSString stringWithUTF8String:mark.title];
    text.allowsUndo = YES;
    text.font = labelFont(self.editSize);
    text.textColor = ink(self.editColor);
    text.insertionPointColor = text.textColor;
    text.textContainer.lineFragmentPadding = 0;
    text.textContainer.maximumNumberOfLines = 1;
    text.verticallyResizable = NO;
    text.backgroundColor = [NSColor colorWithWhite:self.editColor == 5 ? 1 : 0 alpha:.25];
    text.automaticSpellingCorrectionEnabled = NO;
    text.automaticTextReplacementEnabled = NO;
    text.delegate = self;
    self.editor = text;
    [surface addSubview:text];
    [self refresh];
    [surface.window makeFirstResponder:text];
    [text setSelectedRange:NSMakeRange(text.string.length, 0)];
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
    if (commit) {
        NSString *line =
            [[text.string componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
                componentsJoinedByString:@" "];
        add_text(self.insertion, (uint32_t)self.editColor, self.editSize, line.UTF8String, self.replacing);
    }
    [text.window makeFirstResponder:text.superview];
    [text removeFromSuperview];
    self.tool = 0;
    self.replacing = NO;
    self.choosingColor = NO;
}
@end
