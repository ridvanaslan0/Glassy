// Glassy v2.2.0 - Linux (X11) backend
//
// Same lens, hotkeys and settings as the Windows build, written in plain C against Xlib.
//
//   Ctrl+Alt+Z              toggle the lens on/off
//   Wheel while the lens is on        zoom (1.25x - 20x)
//   Shift + wheel while the lens is on  lens size (150 - 900 px)
//   Ctrl+C / SIGTERM        quit
//
// Settings: ~/.config/glassy/settings.conf (or $XDG_CONFIG_HOME/glassy/settings.conf)
//   size=400          lens diameter in px
//   zoom=2500         zoom level x1000 (2500 = 2.5x)
//   ctrl_only=0       1 = zoom with the wheel only while Ctrl is held, let the wheel scroll otherwise
//   exclude_capture=1 1 = hide the lens for a moment while each frame is captured, so the lens
//                       never shows itself inside itself (needed on X11, where windows have no
//                       "exclude from capture" flag). Set to 0 if the lens flickers with your
//                       compositor and you prefer a lens-inside-lens picture.
//
// Requirements: libX11, libXext, libXi (XInput2), libm. Build: ./build-linux.sh
//
// Differences from Windows, by X11 design:
//   - The wheel cannot be swallowed globally without breaking scrolling in other apps, so the
//     wheel still scrolls the window under the cursor while it zooms the lens. Use ctrl_only=1
//     if you want the wheel to scroll normally unless Ctrl is held.
//   - There is no tray icon. Start it from a terminal or an autostart entry:
//     run `glassy &`, toggle with Ctrl+Alt+Z, quit with `pkill glassy`.
//   - The soft glass edge needs a compositing manager (mutter, kwin, picom, xfwm4 with compositing).
//     Without one the lens is drawn with a hard circular edge.
//   - XWayland: on Wayland desktops the lens window works under XWayland, but the wheel and the
//     hotkey only work while an X11 window has focus. A native Wayland backend is not included.
//
// License: MIT

#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/XKBlib.h>
#include <X11/keysym.h>
#include <X11/extensions/shape.h>
#include <X11/extensions/XInput2.h>
#include <errno.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "glass.h"

#define APP_VERSION "2.2.0"

static volatile sig_atomic_t g_quit;

static void on_signal(int sig) { (void)sig; g_quit = 1; }

static long long now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

// ====================== Settings (settings.conf) =====================
typedef struct {
    int size;
    int zoomQ;
    int ctrlOnly;
    int excludeCapture;
} Settings;

static Settings g_cfg = { LENS_DEF, ZOOM_DEF_Q, 0, 1 };
static int g_cfgDirty;

static void config_dir(char *out, size_t n) {
    const char *xdg = getenv("XDG_CONFIG_HOME");
    if (xdg && *xdg) snprintf(out, n, "%s/glassy", xdg);
    else {
        const char *home = getenv("HOME");
        snprintf(out, n, "%s/.config/glassy", home && *home ? home : ".");
    }
}

static void mkdir_p(const char *path) {
    char tmp[1024];
    snprintf(tmp, sizeof(tmp), "%s", path);
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') { *p = 0; mkdir(tmp, 0755); *p = '/'; }
    }
    mkdir(tmp, 0755);
}

static void settings_path(char *out, size_t n) {
    char dir[1024];
    config_dir(dir, sizeof(dir));
    snprintf(out, n, "%s/settings.conf", dir);
}

static void load_settings(void) {
    char path[1200];
    settings_path(path, sizeof(path));
    FILE *f = fopen(path, "r");
    if (!f) return;                                             // first run: keep defaults
    char line[256];
    while (fgets(line, sizeof(line), f)) {
        char *eq = strchr(line, '=');
        if (!eq) continue;
        *eq = 0;
        long v = strtol(eq + 1, NULL, 10);
        if (!strcmp(line, "size")) g_cfg.size = (int)glass_clamp(v, LENS_MIN, LENS_MAX);
        else if (!strcmp(line, "zoom")) g_cfg.zoomQ = (int)glass_clamp(v, ZOOM_MIN_Q, ZOOM_MAX_Q);
        else if (!strcmp(line, "ctrl_only")) g_cfg.ctrlOnly = v ? 1 : 0;
        else if (!strcmp(line, "exclude_capture")) g_cfg.excludeCapture = v ? 1 : 0;
    }
    fclose(f);
}

static void save_settings(void) {
    char dir[1024], path[1200];
    config_dir(dir, sizeof(dir));
    mkdir_p(dir);
    settings_path(path, sizeof(path));
    FILE *f = fopen(path, "w");
    if (!f) return;
    fprintf(f, "size=%d\nzoom=%d\nctrl_only=%d\nexclude_capture=%d\n",
            g_cfg.size, g_cfg.zoomQ, g_cfg.ctrlOnly, g_cfg.excludeCapture);
    fclose(f);
    g_cfgDirty = 0;
}

// ====================== Lens window (X11) =============================
static Display *g_dpy;
static Window g_root, g_lens;
static int g_sw, g_sh, g_depth;
static Visual *g_visual;
static Colormap g_cmap;
static GC g_gc;
static Pixmap g_mask;
static int g_maskSz;

static Glass g_glass;
static uint32_t *g_src, *g_prev, *g_out;
static XImage *g_outImg;
static int g_cur, g_dirty = 1;
static int g_kx = -999999, g_ky = -999999, g_ksz, g_kzq, g_ksc;
static int g_active;

static void build_mask(int sz) {
    if (g_mask) XFreePixmap(g_dpy, g_mask);
    g_mask = XCreatePixmap(g_dpy, g_root, (unsigned)sz, (unsigned)sz, 1);
    GC mgc = XCreateGC(g_dpy, g_mask, 0, NULL);
    XSetForeground(g_dpy, mgc, 0);
    XFillRectangle(g_dpy, g_mask, mgc, 0, 0, (unsigned)sz, (unsigned)sz);
    XSetForeground(g_dpy, mgc, 1);
    XFillArc(g_dpy, g_mask, mgc, 0, 0, (unsigned)sz, (unsigned)sz, 0, 360 * 64);
    XFreeGC(g_dpy, mgc);
    g_maskSz = sz;
}

// visible: round bounding shape (and an empty input shape = clicks pass through).
// hidden:  empty bounding shape, the window keeps its stacking position but is not visible
//          and not part of any screen capture.
static void lens_set_shapes(int visible) {
    if (visible) {
        XShapeCombineMask(g_dpy, g_lens, ShapeBounding, 0, 0, g_mask, ShapeSet);
        XShapeCombineRectangles(g_dpy, g_lens, ShapeInput, 0, 0, NULL, 0, ShapeSet, Unsorted);
    } else {
        XShapeCombineRectangles(g_dpy, g_lens, ShapeBounding, 0, 0, NULL, 0, ShapeSet, Unsorted);
    }
    XSync(g_dpy, False);
}

static void resize_outputs(int sz) {
    if (g_outImg) { g_outImg->data = NULL; XDestroyImage(g_outImg); g_outImg = NULL; }
    free(g_out);
    g_out = (uint32_t *)malloc((size_t)sz * sz * 4);
    if (!g_out) { g_out = (uint32_t *)calloc(1, 4); sz = 1; }
    g_outImg = XCreateImage(g_dpy, g_visual, (unsigned)g_depth, ZPixmap, 0, (char *)g_out,
                            (unsigned)sz, (unsigned)sz, 32, sz * 4);
}

// Captures the sc x sc screen area centered on (cx, cy) into g_src (stride MAXSRC).
// Off-screen parts stay black.
static void capture_screen(int cx, int cy, int sc) {
    memset(g_src, 0, (size_t)sc * MAXSRC * sizeof(uint32_t));
    int x0 = cx - sc / 2, y0 = cy - sc / 2;
    int rx = x0 < 0 ? 0 : x0, ry = y0 < 0 ? 0 : y0;
    int rx2 = x0 + sc > g_sw ? g_sw : x0 + sc;
    int ry2 = y0 + sc > g_sh ? g_sh : y0 + sc;
    if (rx2 <= rx || ry2 <= ry) return;
    XImage *img = XGetImage(g_dpy, g_root, rx, ry, (unsigned)(rx2 - rx), (unsigned)(ry2 - ry), AllPlanes, ZPixmap);
    if (!img) return;
    for (int y = ry; y < ry2; y++) {
        uint32_t *d = g_src + (size_t)(y - y0) * MAXSRC + (rx - x0);
        if (img->bits_per_pixel == 32) {
            const uint32_t *s = (const uint32_t *)(img->data + (size_t)(y - ry) * img->bytes_per_line);
            memcpy(d, s, (size_t)(rx2 - rx) * 4);
        } else {
            for (int x = rx; x < rx2; x++)
                d[x - rx] = (uint32_t)XGetPixel(img, x - rx, y - ry) & 0xFFFFFF;
        }
    }
    XDestroyImage(img);
}

static void render_frame(void) {
    Window rr, cr;
    int wx = 0, wy = 0, dummy = 0;
    unsigned int mask = 0;
    if (!XQueryPointer(g_dpy, g_root, &rr, &cr, &wx, &wy, &dummy, &dummy, &mask)) return;

    int sz = g_cfg.size, zq = g_cfg.zoomQ;
    if (sz != g_cur) {
        if (glass_build(&g_glass, sz) != 0) return;
        resize_outputs(sz);
        build_mask(sz);
        XResizeWindow(g_dpy, g_lens, (unsigned)sz, (unsigned)sz);
        g_cur = sz;
        g_dirty = 1;
    }

    double z = zq / 1000.0;
    int sw = (int)(sz / z + 0.5);
    if (sw < 1) sw = 1;
    int sc = (int)(sw * 1.5) + 4;                               // extra margin for edge refraction
    if (sc > MAXSRC) sc = MAXSRC;

    // X11 has no "exclude from screen capture" flag: hide the lens for the capture, then restore it.
    if (g_cfg.excludeCapture) {
        XShapeCombineRectangles(g_dpy, g_lens, ShapeBounding, 0, 0, NULL, 0, ShapeSet, Unsorted);
        XSync(g_dpy, False);
    }
    capture_screen(wx, wy, sc);
    if (g_cfg.excludeCapture)
        XShapeCombineMask(g_dpy, g_lens, ShapeBounding, 0, 0, g_mask, ShapeSet);

    // skip drawing if nothing changed (cursor, settings, screen content) -> ~0 CPU when idle
    int same = !g_dirty && wx == g_kx && wy == g_ky && sz == g_ksz && zq == g_kzq && sc == g_ksc;
    if (same) {
        for (int y = 0; y < sc; y++)
            if (memcmp(g_prev + (size_t)y * MAXSRC, g_src + (size_t)y * MAXSRC, (size_t)sc * 4)) { same = 0; break; }
    }
    if (same) { XFlush(g_dpy); return; }
    for (int y = 0; y < sc; y++)
        memcpy(g_prev + (size_t)y * MAXSRC, g_src + (size_t)y * MAXSRC, (size_t)sc * 4);
    g_kx = wx; g_ky = wy; g_ksz = sz; g_kzq = zq; g_ksc = sc; g_dirty = 0;

    glass_render(&g_glass, g_src, MAXSRC, sc, sw, g_out);

    XMoveWindow(g_dpy, g_lens, wx - sz / 2, wy - sz / 2);
    XPutImage(g_dpy, g_lens, g_gc, g_outImg, 0, 0, 0, 0, (unsigned)sz, (unsigned)sz);
    XFlush(g_dpy);
}

// ====================== Keyboard / wheel =============================
static KeyCode g_toggleKc;
static int g_hotHeld;
static int g_haveXi2;
static unsigned char g_xiMask[XIMaskLen(XI_LASTEVENT)];

static int key_down(KeySym ks) {
    char keys[32];
    XQueryKeymap(g_dpy, keys);
    KeyCode kc = XKeysymToKeycode(g_dpy, ks);
    if (!kc) return 0;
    return (keys[kc / 8] >> (kc % 8)) & 1;
}

static void on_wheel(int up) {
    int ctrl = key_down(XK_Control_L) || key_down(XK_Control_R);
    if (g_cfg.ctrlOnly && !ctrl) return;                        // no Ctrl: the wheel only scrolls
    int shift = key_down(XK_Shift_L) || key_down(XK_Shift_R);
    if (shift) {
        g_cfg.size = (int)glass_clamp(g_cfg.size + (up ? LENS_STEP : -LENS_STEP), LENS_MIN, LENS_MAX);
    } else {
        double z = (g_cfg.zoomQ / 1000.0) * pow(1.15, up ? 1.0 : -1.0);
        g_cfg.zoomQ = (int)glass_clamp((long)(z * 1000.0 + 0.5), ZOOM_MIN_Q, ZOOM_MAX_Q);
    }
    g_cfgDirty = 1;
}

static void set_active(int on) {
    if (g_active == on) return;
    g_active = on;
    if (on) {
        g_dirty = 1;
        lens_set_shapes(1);
    } else {
        lens_set_shapes(0);
        if (g_cfgDirty) save_settings();                        // persist size/zoom changed with the wheel
    }
}

static int g_grabErr;
static int grab_error_handler(Display *d, XErrorEvent *e) {
    (void)d;
    if (e->error_code == BadAccess) g_grabErr = 1;
    return 0;
}

static int grab_toggle_key(Display *dpy) {
    g_toggleKc = XKeysymToKeycode(dpy, XK_z);
    if (!g_toggleKc) return 0;
    g_grabErr = 0;
    XErrorHandler old = XSetErrorHandler(grab_error_handler);
    XGrabKey(dpy, g_toggleKc, ControlMask | Mod1Mask, g_root, True, GrabModeAsync, GrabModeAsync);
    XSync(dpy, False);
    // also grab with CapsLock / NumLock active so the hotkey works regardless of their state
    XGrabKey(dpy, g_toggleKc, ControlMask | Mod1Mask | LockMask, g_root, True, GrabModeAsync, GrabModeAsync);
    XGrabKey(dpy, g_toggleKc, ControlMask | Mod1Mask | Mod2Mask, g_root, True, GrabModeAsync, GrabModeAsync);
    XGrabKey(dpy, g_toggleKc, ControlMask | Mod1Mask | LockMask | Mod2Mask, g_root, True, GrabModeAsync, GrabModeAsync);
    XSync(dpy, False);
    XSetErrorHandler(old);
    return !g_grabErr;
}

static int g_xiOpcode;

static void handle_event(XEvent *ev) {
    if (ev->type == MappingNotify) {
        XRefreshKeyboardMapping(&ev->xmapping);
        return;
    }
    if (ev->type == KeyPress && ev->xkey.window == g_root) {
        unsigned state = ev->xkey.state & ~(LockMask | Mod2Mask);
        if (ev->xkey.keycode == g_toggleKc && state == (ControlMask | Mod1Mask)) {
            if (!g_hotHeld) { g_hotHeld = 1; set_active(!g_active); }
        }
        return;
    }
    if (ev->type == KeyRelease && ev->xkey.window == g_root) {
        if (ev->xkey.keycode == g_toggleKc) g_hotHeld = 0;
        return;
    }
    if (ev->type == GenericEvent && g_haveXi2 && ev->xcookie.extension == g_xiOpcode) {
        XGetEventData(g_dpy, &ev->xcookie);
        if (ev->xcookie.evtype == XI_RawButtonPress && g_active) {
            XIDeviceEvent *de = (XIDeviceEvent *)ev->xcookie.data;
            if (de->detail == 4) on_wheel(1);                  // wheel up
            else if (de->detail == 5) on_wheel(0);             // wheel down
        }
        XFreeEventData(g_dpy, &ev->xcookie);
    }
}

int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
            printf("Glassy %s - round liquid glass screen magnifier (Linux/X11)\n\n"
                   "  Ctrl+Alt+Z            toggle the lens on/off\n"
                   "  Wheel while on        zoom (1.25x - 20x)\n"
                   "  Shift + wheel while on  lens size (150 - 900 px)\n"
                   "  Ctrl+C / SIGTERM      quit (or: pkill glassy)\n\n"
                   "Settings: ~/.config/glassy/settings.conf\n"
                   "  size=<150-900>  zoom=<1250-20000>  ctrl_only=<0|1>  exclude_capture=<0|1>\n", APP_VERSION);
            return 0;
        }
        if (!strcmp(argv[i], "--version") || !strcmp(argv[i], "-v")) {
            printf("Glassy %s\n", APP_VERSION);
            return 0;
        }
    }

    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);

    g_dpy = XOpenDisplay(NULL);
    if (!g_dpy) {
        fprintf(stderr, "Glassy: cannot open the X display. Is DISPLAY set?\n");
        return 1;
    }
    int shapeEv, shapeEr;
    if (!XShapeQueryExtension(g_dpy, &shapeEv, &shapeEr)) {
        fprintf(stderr, "Glassy: the X server has no XShape extension.\n");
        XCloseDisplay(g_dpy);
        return 1;
    }

    int screen = DefaultScreen(g_dpy);
    g_root = RootWindow(g_dpy, screen);
    g_sw = DisplayWidth(g_dpy, screen);
    g_sh = DisplayHeight(g_dpy, screen);

    // Prefer a 32-bit ARGB visual so the compositor can blend the soft glass edge.
    XVisualInfo vi;
    if (XMatchVisualInfo(g_dpy, screen, 32, TrueColor, &vi)) {
        g_visual = vi.visual;
        g_depth = vi.depth;
        g_cmap = XCreateColormap(g_dpy, g_root, g_visual, AllocNone);
    } else {
        g_visual = DefaultVisual(g_dpy, screen);
        g_depth = DefaultDepth(g_dpy, screen);
        g_cmap = DefaultColormap(g_dpy, screen);
    }

    load_settings();

    XSetWindowAttributes swa;
    memset(&swa, 0, sizeof(swa));
    swa.override_redirect = True;                               // no window manager decoration
    swa.background_pixel = 0;
    swa.border_pixel = 0;
    swa.colormap = g_cmap;
    swa.event_mask = KeyPressMask | KeyReleaseMask | StructureNotifyMask;
    g_lens = XCreateWindow(g_dpy, g_root, 0, 0, LENS_DEF, LENS_DEF, 0, g_depth, InputOutput, g_visual,
                           CWOverrideRedirect | CWBackPixel | CWBorderPixel | CWColormap | CWEventMask, &swa);
    if (!g_lens) {
        fprintf(stderr, "Glassy: cannot create the lens window.\n");
        XCloseDisplay(g_dpy);
        return 1;
    }
    XStoreName(g_dpy, g_lens, "Glassy Lens");
    g_gc = XCreateGC(g_dpy, g_lens, 0, NULL);

    g_src = (uint32_t *)calloc((size_t)MAXSRC * MAXSRC, 4);
    g_prev = (uint32_t *)calloc((size_t)MAXSRC * MAXSRC, 4);
    if (!g_src || !g_prev) {
        fprintf(stderr, "Glassy: out of memory.\n");
        XCloseDisplay(g_dpy);
        return 1;
    }
    if (glass_build(&g_glass, g_cfg.size) != 0) {
        fprintf(stderr, "Glassy: out of memory.\n");
        XCloseDisplay(g_dpy);
        return 1;
    }
    g_cur = g_cfg.size;
    resize_outputs(g_cur);
    build_mask(g_cur);
    XResizeWindow(g_dpy, g_lens, (unsigned)g_cur, (unsigned)g_cur);

    // The window stays mapped all the time; when the lens is off its bounding shape is empty.
    XSelectInput(g_dpy, g_root, KeyPressMask | KeyReleaseMask);
    Bool detectable = False;
    XkbSetDetectableAutoRepeat(g_dpy, True, &detectable);
    lens_set_shapes(0);
    XMapRaised(g_dpy, g_lens);

    if (grab_toggle_key(g_dpy))
        printf("Glassy %s is running. Press Ctrl+Alt+Z to toggle the lens. Ctrl+C to quit.\n", APP_VERSION);
    else
        fprintf(stderr, "Glassy: warning: Ctrl+Alt+Z is already grabbed by another program.\n");

    // XInput2 raw wheel events (work without stealing the wheel from other applications)
    int xiOp, xiEv, xiEr;
    if (XQueryExtension(g_dpy, "XInputExtension", &xiOp, &xiEv, &xiEr)) {
        int major = 2, minor = 0;
        if (XIQueryVersion(g_dpy, &major, &minor) == Success) {
            memset(g_xiMask, 0, sizeof(g_xiMask));
            XISetMask(g_xiMask, XI_RawButtonPress);
            XIEventMask em;
            em.deviceid = XIAllMasterDevices;
            em.mask_len = sizeof(g_xiMask);
            em.mask = g_xiMask;
            XISelectEvents(g_dpy, g_root, &em, 1);
            g_xiOpcode = xiOp;
            g_haveXi2 = 1;
        }
    }
    if (!g_haveXi2)
        fprintf(stderr, "Glassy: warning: XInput2 not available, the mouse wheel will not zoom.\n");
    XFlush(g_dpy);

    long long nextFrame = 0, lastRaise = 0;
    int fd = ConnectionNumber(g_dpy);
    while (!g_quit) {
        while (XPending(g_dpy)) {
            XEvent ev;
            XNextEvent(g_dpy, &ev);
            handle_event(&ev);
        }
        if (g_quit) break;

        long long now = now_ms();
        int timeoutMs = 500;
        if (g_active) {
            if (now >= nextFrame) {
                if (now - lastRaise > 500) {                    // keep the lens above other windows
                    XRaiseWindow(g_dpy, g_lens);
                    lastRaise = now;
                }
                render_frame();
                nextFrame = now + 15;                           // ~60 fps
            }
            timeoutMs = 15;
        }

        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(fd, &fds);
        struct timeval tv;
        tv.tv_sec = timeoutMs / 1000;
        tv.tv_usec = (timeoutMs % 1000) * 1000;
        int r = select(fd + 1, &fds, NULL, NULL, &tv);
        if (r < 0 && errno != EINTR) break;
    }

    if (g_cfgDirty) save_settings();
    if (g_outImg) { g_outImg->data = NULL; XDestroyImage(g_outImg); }
    free(g_out);
    free(g_src);
    free(g_prev);
    if (g_mask) XFreePixmap(g_dpy, g_mask);
    glass_free(&g_glass);
    XFreeGC(g_dpy, g_gc);
    XDestroyWindow(g_dpy, g_lens);
    XCloseDisplay(g_dpy);
    return 0;
}
