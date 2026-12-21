// Glassy v2.1.0 - macOS backend (Cocoa + CoreGraphics, Objective-C, ARC)
//
// Same lens, hotkeys and settings as the Windows build.
//
//   Ctrl+Alt+Z (Control+Option+Z)   toggle the lens on/off
//   Wheel while the lens is on      zoom (1.25x - 20x)
//   Shift + wheel while the lens is on   lens size (150 - 900 px)
//   Menu bar icon (magnifier)       toggle, lens size, zoom, options, quit
//
// Settings: ~/.config/glassy/settings.conf (same format as the Linux build)
//
// Permissions (System Settings > Privacy & Security):
//   - Screen Recording: needed to capture the screen under the lens.
//   - Accessibility:    needed to read the mouse wheel while the lens is on.
// macOS asks for both on first launch.
//
// Build: ./build-macos.sh (needs Xcode command line tools: clang, Cocoa/Carbon/CoreGraphics)
//
// License: MIT

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ApplicationServices/ApplicationServices.h>
#include "glass.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

#define APP_VERSION "2.1.0"

// ====================== Settings ======================================
typedef struct {
    int size;
    int zoomQ;
    int ctrlOnly;
    int showInCapture;
} Config;

static Config g_cfg = { LENS_DEF, ZOOM_DEF_Q, 0, 0 };
static int g_active;
static int g_cfgDirty;

static NSString *settings_path(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".config/glassy/settings.conf"];
}

static void load_settings(void) {
    NSString *text = [NSString stringWithContentsOfFile:settings_path() encoding:NSUTF8StringEncoding error:nil];
    if (!text) return;                                          // first run: keep defaults
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *kv = [line componentsSeparatedByString:@"="];
        if (kv.count != 2) continue;
        NSString *k = kv[0];
        long v = [kv[1] longLongValue];
        if ([k isEqualToString:@"size"]) g_cfg.size = (int)glass_clamp(v, LENS_MIN, LENS_MAX);
        else if ([k isEqualToString:@"zoom"]) g_cfg.zoomQ = (int)glass_clamp(v, ZOOM_MIN_Q, ZOOM_MAX_Q);
        else if ([k isEqualToString:@"ctrl_only"]) g_cfg.ctrlOnly = v ? 1 : 0;
        else if ([k isEqualToString:@"show_in_capture"]) g_cfg.showInCapture = v ? 1 : 0;
    }
}

static void save_settings(void) {
    NSString *dir = [settings_path() stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *text = [NSString stringWithFormat:@"size=%d\nzoom=%d\nctrl_only=%d\nshow_in_capture=%d\n", g_cfg.size, g_cfg.zoomQ, g_cfg.ctrlOnly, g_cfg.showInCapture];
    [text writeToFile:settings_path() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    g_cfgDirty = 0;
}

// ====================== Screen capture ================================
// Our lens window has sharingType = NSWindowSharingNone, so CGWindowListCreateImage
// never includes it: the lens can not capture itself (no lens inside lens).
// If the user turned on "Show the lens in screenshots and streams", the lens shares its
// content with other captures, but is hidden again for the moment of our own capture.
static CGImageRef capture_region(NSWindow *win, int x, int y, int w, int h) {
    CGRect r = CGRectMake(x, y, w, h);
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (g_cfg.showInCapture) win.sharingType = NSWindowSharingNone;
    CGImageRef img = CGWindowListCreateImage(r, kCGWindowListOptionOnScreenOnly, kCGNullWindowID, kCGWindowImageDefault);
    if (g_cfg.showInCapture) win.sharingType = NSWindowSharingReadOnly;
#pragma clang diagnostic pop
    return img;
}

// ====================== Wheel event tap ===============================
static CFMachPortRef g_tap;

static CGEventRef event_tap_cb(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *ctx) {
    (void)proxy; (void)ctx;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (g_tap) CGEventTapEnable(g_tap, true);
        return event;
    }
    if (type != kCGEventScrollWheel || !g_active) return event;
    CGEventFlags fl = CGEventGetFlags(event);
    if (g_cfg.ctrlOnly && !(fl & kCGEventFlagMaskControl)) return event;   // no Ctrl: let the wheel scroll

    // fixed point 16.16 delta; a normal wheel notch is 1.0, trackpads send smooth fractions
    double d = (double)CGEventGetIntegerValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1) / 65536.0;
    if (fabs(d) < 0.01) return event;
    double steps = d > 3.0 ? 3.0 : (d < -3.0 ? -3.0 : d);
    if (fl & kCGEventFlagMaskShift) {
        int mult = (int)fmax(1.0, fmin(3.0, fabs(steps)));
        g_cfg.size = (int)glass_clamp(g_cfg.size + (steps > 0 ? LENS_STEP * mult : -LENS_STEP * mult), LENS_MIN, LENS_MAX);
    } else {
        double z = (g_cfg.zoomQ / 1000.0) * pow(1.15, steps);
        g_cfg.zoomQ = (int)glass_clamp((long)(z * 1000.0 + 0.5), ZOOM_MIN_Q, ZOOM_MAX_Q);
    }
    g_cfgDirty = 1;
    return NULL;                                                // swallow the wheel event
}

// ====================== Lens view =====================================
@interface LensView : NSView
@property (nonatomic, assign) CGImageRef image;
@end

@implementation LensView
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    if (self.image) CGContextDrawImage(ctx, self.bounds, self.image);
    else CGContextClearRect(ctx, self.bounds);
}
- (void)dealloc {
    if (_image) CGImageRelease(_image);
}
@end

// ====================== App delegate =================================
@interface AppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@end

static id g_delegate;

static OSStatus hotkey_handler(EventHandlerCallRef next, EventRef ev, void *ud) {
    (void)next;
    EventHotKeyID id;
    GetEventParameter(ev, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(id), NULL, &id);
    if (id.signature == 'Glss') {
        AppDelegate *d = (__bridge AppDelegate *)ud;
        [d performSelectorOnMainThread:@selector(toggleLens:) withObject:nil waitUntilDone:NO];
    }
    return noErr;
}

static const int kPresets[4] = { 250, 400, 600, 800 };
static const int kZoomPresets[6] = { 1500, 2000, 2500, 4000, 8000, 16000 };

@implementation AppDelegate {
    NSWindow *_lensWin;
    LensView *_lensView;
    NSStatusItem *_statusItem;
    NSMenu *_menu;
    NSTimer *_timer;
    EventHotKeyRef _hotKey;

    // rendering state
    Glass _glass;
    uint32_t *_src, *_prev, *_out;
    CGColorSpaceRef _cs;
    int _cur, _dirty;
    int _kx, _ky, _ksz, _kzq, _ksc;

    NSMenuItem *_toggleItem;
    NSMenuItem *_sizeItems[4];
    NSMenuItem *_zoomItems[6];
    NSMenuItem *_ctrlItem;
    NSMenuItem *_capItem;
    NSMenuItem *_loginItem;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { (void)sender; return NO; }

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    (void)note;
    load_settings();
    _src = (uint32_t *)calloc((size_t)MAXSRC * MAXSRC, 4);
    _prev = (uint32_t *)calloc((size_t)MAXSRC * MAXSRC, 4);
    _cs = CGColorSpaceCreateDeviceRGB();
    _kx = _ky = -999999;

    // --- lens window: borderless, transparent, click-through, above everything, on all Spaces
    _lensWin = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, g_cfg.size, g_cfg.size)
                                           styleMask:NSWindowStyleMaskBorderless
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
    _lensWin.opaque = NO;
    _lensWin.backgroundColor = [NSColor clearColor];
    _lensWin.hasShadow = NO;
    _lensWin.ignoresMouseEvents = YES;
    _lensWin.level = NSScreenSaverWindowLevel;
    _lensWin.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                  NSWindowCollectionBehaviorStationary |
                                  NSWindowCollectionBehaviorIgnoresCycle |
                                  NSWindowCollectionBehaviorFullScreenAuxiliary;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _lensWin.sharingType = g_cfg.showInCapture ? NSWindowSharingReadOnly : NSWindowSharingNone;
#pragma clang diagnostic pop
    _lensView = [[LensView alloc] initWithFrame:NSMakeRect(0, 0, g_cfg.size, g_cfg.size)];
    _lensWin.contentView = _lensView;

    // --- permissions (macOS prompts once)
    if (@available(macOS 10.15, *)) {
        if (!CGPreflightScreenCaptureAccess()) CGRequestScreenCaptureAccess();
    }

    // --- mouse wheel tap (needs Accessibility)
    CGEventMask mask = CGEventMaskBit(kCGEventScrollWheel);
    g_tap = CGEventTapCreate(kCGHIDEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask, event_tap_cb, NULL);
    if (g_tap) {
        CFRunLoopSourceRef src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, g_tap, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), src, kCFRunLoopCommonModes);
        CFRelease(src);
        CGEventTapEnable(g_tap, true);
    }

    // --- global hotkey Ctrl+Alt+Z (Carbon RegisterEventHotKey keeps working without a menu bar)
    EventTypeSpec et = { kEventClassKeyboard, kEventHotKeyPressed };
    InstallApplicationEventHandler(&hotkey_handler, 1, &et, (__bridge void *)self, NULL);
    EventHotKeyID hk = { 'Glss', 1 };
    RegisterEventHotKey(kVK_ANSI_Z, controlKey | optionKey, hk, GetApplicationEventTarget(), 0, &_hotKey);

    // --- menu bar icon
    _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    _statusItem.button.image = [self statusIcon];
    [self buildMenu];
    _statusItem.menu = _menu;

    // --- 60 fps render timer, fires also while a menu is open
    _timer = [NSTimer timerWithTimeInterval:1.0 / 60.0 target:self selector:@selector(renderTick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];

    if (!g_tap) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"Glassy needs Accessibility permission";
        a.informativeText = @"To zoom with the mouse wheel, open System Settings > Privacy & Security > Accessibility "
                            @"and turn on Glassy. The Ctrl+Alt+Z hotkey works without it.";
        [a addButtonWithTitle:@"OK"];
        [a runModal];
    }
}

- (void)applicationWillTerminate:(NSNotification *)note {
    (void)note;
    if (g_cfgDirty) save_settings();
    if (g_tap) CGEventTapEnable(g_tap, false);
    if (_hotKey) UnregisterEventHotKey(_hotKey);
}

- (NSImage *)statusIcon {
    NSImage *img = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:NO drawingHandler:^BOOL(NSRect r) {
        (void)r;
        [[NSColor blackColor] setStroke];
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(2, 5, 11, 11)];
        ring.lineWidth = 1.6;
        [ring stroke];
        NSBezierPath *handle = [NSBezierPath bezierPath];
        [handle moveToPoint:NSMakePoint(11.6, 5.4)];
        [handle lineToPoint:NSMakePoint(16, 1)];
        handle.lineWidth = 1.8;
        handle.lineCapStyle = NSLineCapStyleRound;
        [handle stroke];
        return YES;
    }];
    img.template = YES;
    return img;
}

// ====================== Lens rendering ================================
- (void)renderTick {
    if (!g_active || !_src) return;

    NSPoint ml = NSEvent.mouseLocation;                          // bottom-left, relative to the primary screen
    CGFloat H = NSMaxY([NSScreen screens].firstObject.frame);
    int mx = (int)lround(ml.x), my = (int)lround(H - ml.y);     // global top-left coordinates (CoreGraphics)

    int sz = g_cfg.size, zq = g_cfg.zoomQ;
    if (sz != _cur) {
        if (glass_build(&_glass, sz) != 0) return;
        free(_out);
        _out = (uint32_t *)malloc((size_t)sz * sz * 4);
        if (!_out) { free(_out); _out = NULL; _cur = 0; return; }
        _cur = sz;
        _dirty = 1;
    }

    double z = zq / 1000.0;
    int sw = (int)(sz / z + 0.5);
    if (sw < 1) sw = 1;
    int sc = (int)(sw * 1.5) + 4;                               // extra margin for edge refraction
    if (sc > MAXSRC) sc = MAXSRC;

    for (int y = 0; y < sc; y++) memset(_src + (size_t)y * MAXSRC, 0, (size_t)sc * 4);
    CGImageRef cap = capture_region(_lensWin, mx - sc / 2, my - sc / 2, sc, sc);
    if (cap) {
        CGContextRef cctx = CGBitmapContextCreate(_src, (size_t)sc, (size_t)sc, 8, (size_t)MAXSRC * 4, _cs,
                                                  kCGImageAlphaPremultipliedFirst | kCGImageByteOrder32Little);
        if (cctx) {
            CGContextSetInterpolationQuality(cctx, kCGInterpolationNone);
            CGContextDrawImage(cctx, CGRectMake(0, 0, sc, sc), cap);
            CGContextRelease(cctx);
        }
        CGImageRelease(cap);
    }

    // skip drawing if nothing changed (cursor, settings, screen content) -> ~0 CPU when idle
    int same = !_dirty && mx == _kx && my == _ky && sz == _ksz && zq == _kzq && sc == _ksc;
    if (same) {
        for (int y = 0; y < sc; y++)
            if (memcmp(_prev + (size_t)y * MAXSRC, _src + (size_t)y * MAXSRC, (size_t)sc * 4)) { same = 0; break; }
    }
    if (same) return;
    for (int y = 0; y < sc; y++)
        memcpy(_prev + (size_t)y * MAXSRC, _src + (size_t)y * MAXSRC, (size_t)sc * 4);
    _kx = mx; _ky = my; _ksz = sz; _kzq = zq; _ksc = sc; _dirty = 0;

    glass_render(&_glass, _src, MAXSRC, sc, sw, _out);

    CGContextRef octx = CGBitmapContextCreate(_out, (size_t)sz, (size_t)sz, 8, (size_t)sz * 4, _cs,
                                              kCGImageAlphaPremultipliedFirst | kCGImageByteOrder32Little);
    if (!octx) return;
    CGImageRef img = CGBitmapContextCreateImage(octx);
    CGContextRelease(octx);
    CGImageRef old = _lensView.image;
    _lensView.image = img;
    if (old) CGImageRelease(old);

    [_lensWin setFrame:NSMakeRect(mx - sz / 2.0, H - my - sz / 2.0, sz, sz) display:NO];
    [_lensView setNeedsDisplay:YES];
}

// ====================== Actions =======================================
- (void)toggleLens:(id)sender {
    (void)sender;
    g_active = !g_active;
    if (g_active) {
        _dirty = 1;
        [_lensWin orderFrontRegardless];
    } else {
        [_lensWin orderOut:nil];
        if (g_cfgDirty) save_settings();                        // persist size/zoom changed with the wheel
    }
    [self updateMenuState];
}

- (void)sizePreset:(id)sender {
    NSInteger i = [sender tag];
    if (i < 0 || i >= 4) return;
    g_cfg.size = kPresets[i];
    _dirty = 1;
    if (g_cfgDirty) save_settings();
    [self updateMenuState];
}

- (void)zoomPreset:(id)sender {
    NSInteger i = [sender tag];
    if (i < 0 || i >= 6) return;
    g_cfg.zoomQ = kZoomPresets[i];
    _dirty = 1;
    if (g_cfgDirty) save_settings();
    [self updateMenuState];
}

- (void)toggleCtrlOnly:(id)sender {
    (void)sender;
    g_cfg.ctrlOnly = !g_cfg.ctrlOnly;
    if (g_cfgDirty) save_settings();
    [self updateMenuState];
}

- (void)toggleShowInCapture:(id)sender {
    (void)sender;
    g_cfg.showInCapture = !g_cfg.showInCapture;
    save_settings();
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _lensWin.sharingType = g_cfg.showInCapture ? NSWindowSharingReadOnly : NSWindowSharingNone;
#pragma clang diagnostic pop
    _dirty = 1;
    [self updateMenuState];
}

// --- launch at login: a per-user LaunchAgent in ~/Library/LaunchAgents
- (NSString *)agentPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents/com.glassy.app.plist"];
}
- (BOOL)loginEnabled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self agentPath]];
}
- (void)toggleLogin:(id)sender {
    (void)sender;
    NSString *p = [self agentPath];
    if ([self loginEnabled]) {
        [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
    } else {
        [[NSFileManager defaultManager] createDirectoryAtPath:[p stringByDeletingLastPathComponent]
                                  withIntermediateDirectories:YES attributes:nil error:nil];
        NSDictionary *pl = @{ @"Label": @"com.glassy.app",
                              @"ProgramArguments": @[ NSBundle.mainBundle.executablePath ?: @"" ],
                              @"RunAtLoad": @YES };
        [pl writeToFile:p atomically:YES];
    }
    [self updateMenuState];
}

// ====================== Menu ==========================================
- (void)buildMenu {
    _menu = [[NSMenu alloc] init];
    _menu.delegate = self;
    _menu.autoenablesItems = NO;

    _toggleItem = [_menu addItemWithTitle:@"Turn lens on" action:@selector(toggleLens:) keyEquivalent:@""];
    _toggleItem.target = self;
    [_menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *sizeItem = [[NSMenuItem alloc] initWithTitle:@"Lens size" action:nil keyEquivalent:@""];
    NSMenu *sizeMenu = [[NSMenu alloc] initWithTitle:@"Lens size"];
    for (int i = 0; i < 4; i++) {
        NSString *title = [NSString stringWithFormat:@"%d px", kPresets[i]];
        NSMenuItem *it = [sizeMenu addItemWithTitle:title action:@selector(sizePreset:) keyEquivalent:@""];
        it.target = self;
        it.tag = i;
        _sizeItems[i] = it;
    }
    sizeItem.submenu = sizeMenu;
    [_menu addItem:sizeItem];

    NSMenuItem *zoomItem = [[NSMenuItem alloc] initWithTitle:@"Zoom level" action:nil keyEquivalent:@""];
    NSMenu *zoomMenu = [[NSMenu alloc] initWithTitle:@"Zoom level"];
    for (int i = 0; i < 6; i++) {
        int whole = kZoomPresets[i] / 1000, frac = (kZoomPresets[i] % 1000) / 100;
        NSString *title = frac ? [NSString stringWithFormat:@"%d.%dx", whole, frac]
                               : [NSString stringWithFormat:@"%dx", whole];
        NSMenuItem *it = [zoomMenu addItemWithTitle:title action:@selector(zoomPreset:) keyEquivalent:@""];
        it.target = self;
        it.tag = i;
        _zoomItems[i] = it;
    }
    zoomItem.submenu = zoomMenu;
    [_menu addItem:zoomItem];

    [_menu addItem:[NSMenuItem separatorItem]];

    _ctrlItem = [_menu addItemWithTitle:@"Zoom with the wheel only while Ctrl is held"
                                 action:@selector(toggleCtrlOnly:) keyEquivalent:@""];
    _ctrlItem.target = self;

    _capItem = [_menu addItemWithTitle:@"Show the lens in screenshots and streams"
                                action:@selector(toggleShowInCapture:) keyEquivalent:@""];
    _capItem.target = self;

    _loginItem = [_menu addItemWithTitle:@"Launch at Login" action:@selector(toggleLogin:) keyEquivalent:@""];
    _loginItem.target = self;

    [_menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quit = [_menu addItemWithTitle:@"Quit Glassy" action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;

    [self updateMenuState];
}

- (void)menuNeedsUpdate:(NSMenu *)menu { (void)menu; [self updateMenuState]; }

- (void)updateMenuState {
    if (!_menu) return;
    _toggleItem.title = g_active ? @"Turn lens off  (⌃⌥Z)" : @"Turn lens on  (⌃⌥Z)";
    for (int i = 0; i < 4; i++)
        _sizeItems[i].state = (g_cfg.size == kPresets[i]) ? NSControlStateValueOn : NSControlStateValueOff;
    for (int i = 0; i < 6; i++)
        _zoomItems[i].state = (g_cfg.zoomQ == kZoomPresets[i]) ? NSControlStateValueOn : NSControlStateValueOff;
    _ctrlItem.state = g_cfg.ctrlOnly ? NSControlStateValueOn : NSControlStateValueOff;
    _capItem.state = g_cfg.showInCapture ? NSControlStateValueOn : NSControlStateValueOff;
    _loginItem.state = [self loginEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)dealloc {
    if (_out) free(_out);
    if (_src) free(_src);
    if (_prev) free(_prev);
    if (_cs) CGColorSpaceRelease(_cs);
    glass_free(&_glass);
}
@end

// ====================== main ==========================================
int main(int argc, const char *argv[]) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
            printf("Glassy %s - round liquid glass screen magnifier (macOS)\n\n"
                   "  Ctrl+Alt+Z (Control+Option+Z)   toggle the lens on/off\n"
                   "  Wheel while the lens is on      zoom (1.25x - 20x)\n"
                   "  Shift + wheel while the lens is on   lens size (150 - 900 px)\n"
                   "  Menu bar icon                   lens size, zoom, options, quit\n\n"
                   "Settings: ~/.config/glassy/settings.conf\n"
                   "Permissions: Screen Recording and Accessibility (System Settings > Privacy & Security)\n", APP_VERSION);
            return 0;
        }
        if (!strcmp(argv[i], "--version") || !strcmp(argv[i], "-v")) {
            printf("Glassy %s\n", APP_VERSION);
            return 0;
        }
    }
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];   // no Dock icon
        AppDelegate *d = [[AppDelegate alloc] init];
        g_delegate = d;
        app.delegate = d;
        [app run];
    }
    return 0;
}
