#!/usr/bin/env python3
"""fit-windows: keep normal X11 windows inside the workarea on headless xrdp sessions.

Polls _NET_CLIENT_LIST every 2s; any viewable, non-maximized, non-override-redirect
window whose outer geometry (incl. WM frame extents) extends outside _NET_WORKAREA
is moved/resized to fit. This makes RandR/dynres size changes (desktop 1920x1200 <->
laptop 1600x900) self-healing for apps with saved oversized window bounds:
the WM clamp already handles maximized windows, this handles restored/normal ones.

Dry run:  fit-windows.py --dry-run
"""
import ctypes
import faulthandler
import fcntl
import os
import sys
import time
from datetime import datetime

faulthandler.enable()
DEBUG = bool(os.environ.get("FIT_DEBUG"))
DRY = "--dry-run" in sys.argv
LOGDIR = os.path.expanduser("~/.local/share/xrdp-fit")
os.makedirs(LOGDIR, exist_ok=True)
LOG = os.path.join(LOGDIR, "fit.log")

if not DRY:
    pidf = open(os.path.join(LOGDIR, "fit.pid"), "w")
    try:
        fcntl.flock(pidf, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("fit-windows: another instance holds the lock, exiting")
        sys.exit(0)


def log(msg):
    line = f"{datetime.now().isoformat(timespec='seconds')} {msg}"
    print(line, flush=True)
    if not DRY:
        with open(LOG, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")


_lib = ctypes.CDLL("libX11.so.6")


class _XNS:
    pass


x11 = _XNS()


def _fn(name, restype, argtypes):
    """Bind a libX11 function ONCE and store it on the namespace.

    Accessing CDLL attributes repeatedly can yield fresh _FuncPtr objects
    without the configured restype in this Python/ctypes version, silently
    truncating pointer returns (e.g. Display*) to 32 bits -> segfaults.
    """
    f = getattr(_lib, name)
    f.restype = restype
    f.argtypes = argtypes
    setattr(x11, name, f)
    return f


_cu = ctypes.c_ulong
_fn("XOpenDisplay", _cu, [ctypes.c_char_p])
_fn("XDefaultRootWindow", _cu, [_cu])
_fn("XInternAtom", _cu, [_cu, ctypes.c_char_p, ctypes.c_bool])
_fn("XGetWindowProperty", ctypes.c_int, [
    _cu, _cu, _cu, ctypes.c_long,
    ctypes.c_long, ctypes.c_bool, _cu,
    ctypes.POINTER(_cu), ctypes.POINTER(ctypes.c_int),
    ctypes.POINTER(_cu), ctypes.POINTER(_cu),
    ctypes.POINTER(ctypes.POINTER(_cu)),
])
_fn("XFree", None, [_cu])


def xfree(ptr):
    x11.XFree(ctypes.cast(ptr, ctypes.c_void_p).value)
_fn("XMoveResizeWindow", None, [_cu, _cu, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint])
_fn("XSync", None, [_cu, ctypes.c_bool])
_fn("XFetchName", ctypes.c_int, [_cu, _cu, ctypes.POINTER(ctypes.c_char_p)])
# Geometry via XGetWindowAttributes (XGetGeometry segfaults via ctypes here).
class _XWA(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_int), ("y", ctypes.c_int),
        ("width", ctypes.c_int), ("height", ctypes.c_int),
        ("border_width", ctypes.c_int), ("depth", ctypes.c_int),
        ("visual", ctypes.c_void_p), ("root", _cu),
        ("clazz", ctypes.c_int), ("bit_gravity", ctypes.c_int),
        ("win_gravity", ctypes.c_int), ("backing_store", ctypes.c_int),
        ("backing_pixel", _cu), ("save_under", _cu),
        ("colormap", _cu), ("all_event_masks", ctypes.c_long),
        ("your_event_mask", ctypes.c_long), ("do_not_propagate_event", ctypes.c_long),
        ("override_redirect", ctypes.c_bool), ("screen", ctypes.c_void_p),
    ]


_fn("XGetWindowAttributes", ctypes.c_int, [_cu, _cu, ctypes.POINTER(_XWA)])
_fn("XInitThreads", ctypes.c_int, [])
# Swallow X errors (windows destroyed mid-enumeration etc.)
ERRFUNC = ctypes.CFUNCTYPE(ctypes.c_int, _cu, _cu)


def _err(dpy_, ev):
    return 0


_err_cb = ERRFUNC(_err)
_fn("XSetErrorHandler", ERRFUNC, [ERRFUNC])
x11.XSetErrorHandler(_err_cb)
x11.XInitThreads()
dpy = x11.XOpenDisplay(None)
if not dpy:
    sys.exit("fit-windows: cannot open display (DISPLAY=%r)" % os.environ.get("DISPLAY"))
root = x11.XDefaultRootWindow(dpy)

A_CLIENT_LIST = x11.XInternAtom(dpy, b"_NET_CLIENT_LIST", False)
A_WORKAREA = x11.XInternAtom(dpy, b"_NET_WORKAREA", False)
A_EXTENTS = x11.XInternAtom(dpy, b"_NET_FRAME_EXTENTS", False)
A_STATE = x11.XInternAtom(dpy, b"_NET_WM_STATE", False)
A_WM_STATE = x11.XInternAtom(dpy, b"WM_STATE", False)
A_MAXH = x11.XInternAtom(dpy, b"_NET_WM_STATE_MAXIMIZED_HORZ", False)
A_MAXV = x11.XInternAtom(dpy, b"_NET_WM_STATE_MAXIMIZED_VERT", False)
ANY = 0


def get_cardinals(win, atom, max_items=64):
    actual = ctypes.c_ulong(0)
    fmt = ctypes.c_int(0)
    nitems = ctypes.c_ulong(0)
    after = ctypes.c_ulong(0)
    data = ctypes.POINTER(ctypes.c_ulong)()
    rc = x11.XGetWindowProperty(dpy, win, atom, 0, max_items, False, ANY,
                                ctypes.byref(actual), ctypes.byref(fmt),
                                ctypes.byref(nitems), ctypes.byref(after), ctypes.byref(data))
    if rc != 0 or fmt.value == 0 or nitems.value == 0:
        if data:
            xfree(data)
        return []
    vals = [data[i] for i in range(min(nitems.value, max_items))]
    xfree(data)
    return vals


def geom(win):
    """(x, y, w, h, border_width) or None, via XGetWindowAttributes."""
    a = _XWA()
    if x11.XGetWindowAttributes(dpy, win, ctypes.byref(a)) == 0:
        return None
    return a.x, a.y, a.width, a.height, a.border_width


def win_name(win):
    name = ctypes.c_char_p()
    if x11.XFetchName(dpy, win, ctypes.byref(name)) and name.value:
        s = name.value.decode("utf-8", "replace")
        xfree(name)  # XFetchName result is freed with XFree, not XFreeStringList
        return s
    return ""


_fn("XQueryTree", ctypes.c_int, [
    ctypes.c_ulong, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong),
    ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.POINTER(ctypes.c_ulong)),
    ctypes.POINTER(ctypes.c_uint),
])
_UTF8 = x11.XInternAtom(dpy, b"UTF8_STRING", False)
A_WM_NAME = x11.XInternAtom(dpy, b"_NET_WM_NAME", False)
SKIP_NAME_PREFIXES = ("xfce4-panel", "xfdesktop", "Desktop")
log(f"start dry={DRY} root={root:#x} workarea={get_cardinals(root, A_WORKAREA, 4)}")


def parent_of(win):
    r = ctypes.c_ulong(0)
    p = ctypes.c_ulong(0)
    children = ctypes.POINTER(ctypes.c_ulong)()
    n = ctypes.c_uint(0)
    if x11.XQueryTree(dpy, win, ctypes.byref(r), ctypes.byref(p), ctypes.byref(children), ctypes.byref(n)) == 0:
        return root
    if children:
        xfree(children)
    return p.value


def utf8_name(win):
    # NOTE: XGetWindowProperty argtypes are declared with a c_ulong** out-pointer;
    # use that exact type here too (pointer-sized, same ABI) to avoid ctypes
    # conversion surprises corrupting the heap.
    actual = ctypes.c_ulong(0)
    fmt = ctypes.c_int(0)
    nitems = ctypes.c_ulong(0)
    after = ctypes.c_ulong(0)
    data = ctypes.POINTER(ctypes.c_ulong)()
    rc = x11.XGetWindowProperty(dpy, win, A_WM_NAME, 0, 256, False, _UTF8,
                                ctypes.byref(actual), ctypes.byref(fmt),
                                ctypes.byref(nitems), ctypes.byref(after), ctypes.byref(data))
    if rc != 0 or not data or nitems.value == 0 or fmt.value != 8:
        if data:
            xfree(data)
        return win_name(win)
    s = ctypes.string_at(ctypes.cast(data, ctypes.c_void_p).value, nitems.value).decode("utf-8", "replace")
    xfree(data)
    return s


def scan():
    wa = get_cardinals(root, A_WORKAREA, 4)
    if len(wa) < 4:
        return
    wx, wy, ww, wh = wa[0], wa[1], wa[2], wa[3]
    for win in get_cardinals(root, A_CLIENT_LIST, 512):
        g = geom(win)
        if g is None:
            continue
        gx, gy, gw, gh, gbw = g
        if gw <= 10 or gh <= 10:
            continue
        if get_cardinals(win, A_WM_STATE, 2)[:1] == [3]:
            continue  # iconic
        ext = get_cardinals(win, A_EXTENTS, 4)
        el, er, et, eb = (ext + [0, 0, 0, 0])[:4]
        par = parent_of(win)
        if par != root:
            # Client is reparented into a WM frame: outer geometry is the frame's.
            fg = geom(par)
            if fg is None:
                continue
            ox, oy = fg[0], fg[1]
            ow = fg[2] + 2 * fg[4]
            oh = fg[3] + 2 * fg[4]
        else:
            ox, oy = gx - el, gy - et
            ow, oh = gw + el + er, gh + et + eb
        if DEBUG:
            print(f"dbg win={win:#x} outer=({ox},{oy} {ow}x{oh})", flush=True)
        if ow <= 10 or oh <= 10:
            continue
        if DEBUG:
            print(f"dbg win={win:#x} outer=({ox},{oy} {ow}x{oh})", flush=True)
        if ox >= wx and oy >= wy and ox + ow <= wx + ww and oy + oh <= wy + wh:
            continue
        state = get_cardinals(win, A_STATE, 16)
        if DEBUG:
            print(f"dbg win={win:#x} state={state} maxh={A_MAXH} maxv={A_MAXV}", flush=True)
        if A_MAXH in state and A_MAXV in state:
            continue  # maximized: WM maintains it
        name = utf8_name(win)
        if DEBUG:
            print(f"dbg win={win:#x} name={name!r}", flush=True)
        if name.startswith(SKIP_NAME_PREFIXES):
            continue
        nw = max(80, min(ow, ww))
        nh = max(60, min(oh, wh))
        nx = min(max(ox, wx), wx + ww - nw)
        ny = min(max(oy, wy), wy + wh - nh)
        cx, cy = nx + el, ny + et
        cw, ch = nw - el - er, nh - et - eb
        msg = (f"win {win:#x} '{name}' outer=({ox},{oy} {ow}x{oh}) -> ({nx},{ny} {nw}x{nh}) "
               f"workarea=({wx},{wy} {ww}x{wh})")
        if DRY:
            log("DRY " + msg)
        else:
            x11.XMoveResizeWindow(dpy, win, cx, cy, cw, ch)
            x11.XSync(dpy, False)
            log(msg)


while True:
    try:
        scan()
    except Exception as exc:  # keep the watcher alive
        log(f"error: {exc!r}")
    if DRY:
        break
    time.sleep(2)
