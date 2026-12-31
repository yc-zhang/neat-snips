#import <AppKit/AppKit.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

bool bind_key(uint8_t key, uint32_t mods);
typedef struct {
    CGPoint from, to;
    uint32_t kind, color;
    const char *title;
} Mark;
typedef struct {
    CGRect selection;
    size_t count;
    uint64_t revision;
    bool dragging;
} Snapshot;
Snapshot snapshot(void);
void reset_editor(void);
uint32_t start_drag(CGPoint point, uint32_t tool, uint32_t color, bool twice);
void update_drag(CGPoint point, bool end);
void undo_mark(void);
Mark mark_at(size_t index);
void add_text(CGPoint p, uint32_t color, const char *text);
void draw_marks(void);
typedef NS_ENUM(NSInteger, Destination) { UseDefaults = -1, Clipboard, File, Both, SaveAs };
static inline NSUserDefaults *prefs(void) { return NSUserDefaults.standardUserDefaults; }

@interface Surface : NSView
@property NSRect desktop;
@property (strong) id pixels;
@end

@interface Panel : NSPanel
@end

@interface Snips : NSObject <NSApplicationDelegate>
@property (strong) NSStatusItem *status;
@property (strong) NSMenuItem *start;
@property (strong) NSRunningApplication *previous;
@property (strong) NSMutableArray<Panel *> *panels;
@property (strong) NSMutableArray<Surface *> *pending;
@property NSUInteger generation;
@property BOOL busy;
@property (readonly) NSRect selection;
@property NSInteger tool;
@property NSInteger color;
@property (strong) NSView *toolbar;
@property (strong) NSTextView *editor;
@property NSPoint insertion;
@property BOOL choosingColor;
@property BOOL presenting;
@property (strong) NSNumber *savedRevision;
@property (strong) NSWindow *preferences;
@property (strong) NSButton *shortcut;
@property (strong) NSPopUpButton *mode;
@property (strong) NSButton *folder;
@property BOOL recording;
@property BOOL registered;
- (void)begin;
- (void)finish;
- (void)refresh;

@end

static inline Snips *app(void) { return (Snips *)NSApp.delegate; }
static inline NSInteger alert(NSString *message, NSString *detail, NSArray<NSString *> *buttons) {
    NSAlert *box = [NSAlert new];
    box.messageText = message;
    box.informativeText = detail;
    for (NSString *title in buttons)
        [box addButtonWithTitle:title];
    box.window.level = NSScreenSaverWindowLevel + 3;
    return box.runModal - NSAlertFirstButtonReturn;
}

typedef struct {
    CGRect source, destination;
} Tile;
Tile plan_tile(CGRect selection, CGRect screen, double sourceScale, double outputScale);
@interface Snips (Preferences)
- (void)settings;
- (void)configure;
- (NSURL *)chooseFolder;
@end
@interface Snips (Editing) <NSTextViewDelegate>
- (void)layoutTools;
- (void)editAt:(NSPoint)point on:(Surface *)surface;
- (void)endText:(BOOL)commit;
@end

@interface Snips (Output)
- (BOOL)copyPNG:(NSData *)png;
- (NSInteger)copyFailure:(BOOL)saved;
- (void)output:(Destination)mode;
- (CGFloat)scale;
- (CGImageRef)render CF_RETURNS_RETAINED;
@end
int save_png(const char *path, const char *stem, const uint8_t *bytes, size_t len);
