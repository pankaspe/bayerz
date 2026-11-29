//! The few Win32 calls a window needs, declared by hand (the standard library keeps almost
//! none of user32 or gdi32). x86-64 layouts.

const std = @import("std");
const windows = std.os.windows;

pub const HWND = windows.HWND;
pub const HINSTANCE = windows.HINSTANCE;
pub const HDC = windows.HDC;
pub const HCURSOR = windows.HCURSOR;
pub const HANDLE = windows.HANDLE;
pub const BOOL = c_int;
pub const WPARAM = usize;
pub const LPARAM = isize;
pub const LRESULT = isize;
pub const WNDPROC = *const fn (HWND, u32, WPARAM, LPARAM) callconv(.winapi) LRESULT;

pub const POINT = extern struct { x: i32, y: i32 };
pub const RECT = extern struct { left: i32, top: i32, right: i32, bottom: i32 };

pub const WNDCLASSEXW = extern struct {
    cbSize: u32 = @sizeOf(WNDCLASSEXW),
    style: u32,
    lpfnWndProc: WNDPROC,
    cbClsExtra: c_int = 0,
    cbWndExtra: c_int = 0,
    hInstance: ?HINSTANCE,
    hIcon: ?*anyopaque = null,
    hCursor: ?HCURSOR = null,
    hbrBackground: ?*anyopaque = null,
    lpszMenuName: ?[*:0]const u16 = null,
    lpszClassName: [*:0]const u16,
    hIconSm: ?*anyopaque = null,
};

pub const MSG = extern struct {
    hwnd: ?HWND,
    message: u32,
    wParam: WPARAM,
    lParam: LPARAM,
    time: u32,
    pt: POINT,
    lPrivate: u32,
};

pub const PAINTSTRUCT = extern struct {
    hdc: ?HDC,
    fErase: BOOL,
    rcPaint: RECT,
    fRestore: BOOL,
    fIncUpdate: BOOL,
    rgbReserved: [32]u8,
};

pub const BITMAPINFOHEADER = extern struct {
    biSize: u32 = @sizeOf(BITMAPINFOHEADER),
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16 = 1,
    biBitCount: u16,
    biCompression: u32 = 0, // BI_RGB
    biSizeImage: u32 = 0,
    biXPelsPerMeter: i32 = 0,
    biYPelsPerMeter: i32 = 0,
    biClrUsed: u32 = 0,
    biClrImportant: u32 = 0,
};

pub const TRACKMOUSEEVENT = extern struct {
    cbSize: u32 = @sizeOf(TRACKMOUSEEVENT),
    dwFlags: u32,
    hwndTrack: HWND,
    dwHoverTime: u32 = 0,
};

pub const MINMAXINFO = extern struct {
    ptReserved: POINT,
    ptMaxSize: POINT,
    ptMaxPosition: POINT,
    ptMinTrackSize: POINT,
    ptMaxTrackSize: POINT,
};

pub const CREATESTRUCTW = extern struct {
    lpCreateParams: ?*anyopaque,
    hInstance: ?HINSTANCE,
    hMenu: ?*anyopaque,
    hwndParent: ?HWND,
    cy: c_int,
    cx: c_int,
    y: c_int,
    x: c_int,
    style: i32,
    lpszName: ?[*:0]const u16,
    lpszClass: ?[*:0]const u16,
    dwExStyle: u32,
};

pub const WM_DESTROY = 0x0002;
pub const WM_SIZE = 0x0005;
pub const WM_SETFOCUS = 0x0007;
pub const WM_KILLFOCUS = 0x0008;
pub const WM_PAINT = 0x000f;
pub const WM_CLOSE = 0x0010;
pub const WM_ERASEBKGND = 0x0014;
pub const WM_SETCURSOR = 0x0020;
pub const WM_GETMINMAXINFO = 0x0024;
pub const WM_ACTIVATE = 0x0006;
pub const WM_NCCREATE = 0x0081;
pub const WM_NCCALCSIZE = 0x0083;
pub const WM_NCHITTEST = 0x0084;
pub const WM_NCMOUSEMOVE = 0x00a0;
pub const WM_NCLBUTTONDOWN = 0x00a1;
pub const WM_NCLBUTTONUP = 0x00a2;
pub const WM_NCLBUTTONDBLCLK = 0x00a3;
pub const WM_NCMOUSELEAVE = 0x02a2;
pub const WM_NCDESTROY = 0x0082;
pub const WM_KEYDOWN = 0x0100;
pub const WM_KEYUP = 0x0101;
pub const WM_CHAR = 0x0102;
pub const WM_SYSKEYDOWN = 0x0104;
pub const WM_SYSKEYUP = 0x0105;
pub const WM_SYSCHAR = 0x0106;
pub const WM_MOUSEMOVE = 0x0200;
pub const WM_LBUTTONDOWN = 0x0201;
pub const WM_LBUTTONUP = 0x0202;
pub const WM_RBUTTONDOWN = 0x0204;
pub const WM_RBUTTONUP = 0x0205;
pub const WM_MBUTTONDOWN = 0x0207;
pub const WM_MBUTTONUP = 0x0208;
pub const WM_MOUSEWHEEL = 0x020a;
pub const WM_XBUTTONDOWN = 0x020b;
pub const WM_XBUTTONUP = 0x020c;
pub const WM_MOUSEHWHEEL = 0x020e;
pub const WM_CAPTURECHANGED = 0x0215;
pub const WM_MOUSELEAVE = 0x02a3;
pub const WM_DPICHANGED = 0x02e0;

pub const WS_OVERLAPPEDWINDOW: u32 = 0x00cf_0000;
pub const CS_HREDRAW = 0x0002;
pub const CS_VREDRAW = 0x0001;
pub const CW_USEDEFAULT: c_int = @bitCast(@as(u32, 0x8000_0000));
pub const GWLP_USERDATA: c_int = -21;
pub const SW_SHOW = 5;
pub const PM_REMOVE = 0x0001;
pub const QS_ALLINPUT = 0x04ff;
pub const MWMO_INPUTAVAILABLE = 0x0004;
pub const WAIT_FAILED: u32 = 0xffff_ffff;
pub const SIZE_MINIMIZED = 1;
pub const HTCLIENT = 1;
pub const HTCAPTION = 2;
pub const HTMAXBUTTON = 9;
pub const HTLEFT = 10;
pub const HTRIGHT = 11;
pub const HTTOP = 12;
pub const HTTOPLEFT = 13;
pub const HTTOPRIGHT = 14;
pub const HTBOTTOM = 15;
pub const HTBOTTOMLEFT = 16;
pub const HTBOTTOMRIGHT = 17;
pub const TME_LEAVE = 0x0002;
pub const TME_NONCLIENT = 0x0010;
pub const SW_MAXIMIZE = 3;
pub const SW_MINIMIZE = 6;
pub const SW_RESTORE = 9;
pub const SWP_FRAMECHANGED = 0x0020;
pub const WA_INACTIVE = 0;
pub const SM_CXFRAME = 32;
pub const SM_CYFRAME = 33;
pub const SM_CXPADDEDBORDER = 92;
pub const DWMWA_WINDOW_CORNER_PREFERENCE = 33;
/// Windows 11's small rounded corners: 4 pixels, as the UI's own.
pub const DWMWCP_ROUNDSMALL = 3;
pub const SWP_NOZORDER = 0x0004;
pub const SWP_NOMOVE = 0x0002;
pub const SWP_NOACTIVATE = 0x0010;
pub const MAPVK_VK_TO_CHAR = 2;
pub const CF_UNICODETEXT = 13;
pub const GMEM_MOVEABLE = 0x0002;
pub const DIB_RGB_COLORS = 0;
pub const SRCCOPY: u32 = 0x00cc_0020;
pub const ERROR_CLASS_ALREADY_EXISTS = 1410;
pub const XBUTTON1 = 1;
pub const VK_SHIFT = 0x10;
pub const VK_CONTROL = 0x11;
pub const VK_MENU = 0x12;
pub const VK_CAPITAL = 0x14;
pub const VK_SPACE = 0x20;
pub const VK_LWIN = 0x5b;
pub const VK_RWIN = 0x5c;
pub const VK_F4 = 0x73;
pub const VK_NUMLOCK = 0x90;
pub const VK_PACKET = 0xe7;
/// DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2.
pub const per_monitor_aware_v2: HANDLE = @ptrFromInt(@as(usize, @bitCast(@as(isize, -4))));

pub extern "user32" fn RegisterClassExW(*const WNDCLASSEXW) callconv(.winapi) u16;
pub extern "user32" fn CreateWindowExW(ex_style: u32, class: [*:0]const u16, name: [*:0]const u16, style: u32, x: c_int, y: c_int, w: c_int, h: c_int, parent: ?HWND, menu: ?*anyopaque, instance: ?HINSTANCE, param: ?*anyopaque) callconv(.winapi) ?HWND;
pub extern "user32" fn DestroyWindow(HWND) callconv(.winapi) BOOL;
pub extern "user32" fn DefWindowProcW(HWND, u32, WPARAM, LPARAM) callconv(.winapi) LRESULT;
pub extern "user32" fn ShowWindow(HWND, c_int) callconv(.winapi) BOOL;
pub extern "user32" fn PeekMessageW(*MSG, ?HWND, u32, u32, u32) callconv(.winapi) BOOL;
pub extern "user32" fn TranslateMessage(*const MSG) callconv(.winapi) BOOL;
pub extern "user32" fn DispatchMessageW(*const MSG) callconv(.winapi) LRESULT;
pub extern "user32" fn SendMessageW(HWND, u32, WPARAM, LPARAM) callconv(.winapi) LRESULT;
pub extern "user32" fn MsgWaitForMultipleObjectsEx(count: u32, handles: ?[*]const HANDLE, ms: u32, wake_mask: u32, flags: u32) callconv(.winapi) u32;
pub extern "user32" fn SetWindowLongPtrW(HWND, c_int, isize) callconv(.winapi) isize;
pub extern "user32" fn GetWindowLongPtrW(HWND, c_int) callconv(.winapi) isize;
pub extern "user32" fn GetClientRect(HWND, *RECT) callconv(.winapi) BOOL;
pub extern "user32" fn ClientToScreen(HWND, *POINT) callconv(.winapi) BOOL;
pub extern "user32" fn ScreenToClient(HWND, *POINT) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowPos(HWND, ?HWND, x: c_int, y: c_int, w: c_int, h: c_int, flags: u32) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowTextW(HWND, [*:0]const u16) callconv(.winapi) BOOL;
pub extern "user32" fn GetDC(?HWND) callconv(.winapi) ?HDC;
pub extern "user32" fn ReleaseDC(?HWND, HDC) callconv(.winapi) c_int;
pub extern "user32" fn BeginPaint(HWND, *PAINTSTRUCT) callconv(.winapi) ?HDC;
pub extern "user32" fn EndPaint(HWND, *const PAINTSTRUCT) callconv(.winapi) BOOL;
pub extern "user32" fn LoadCursorW(?HINSTANCE, usize) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn SetCursor(?HCURSOR) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn TrackMouseEvent(*TRACKMOUSEEVENT) callconv(.winapi) BOOL;
pub extern "user32" fn SetCapture(HWND) callconv(.winapi) ?HWND;
pub extern "user32" fn ReleaseCapture() callconv(.winapi) BOOL;
pub extern "user32" fn GetKeyState(c_int) callconv(.winapi) i16;
pub extern "user32" fn MapVirtualKeyW(u32, u32) callconv(.winapi) u32;
pub extern "user32" fn GetDpiForWindow(HWND) callconv(.winapi) u32;
pub extern "user32" fn SetProcessDpiAwarenessContext(HANDLE) callconv(.winapi) BOOL;
pub extern "user32" fn AdjustWindowRectExForDpi(*RECT, style: u32, menu: BOOL, ex_style: u32, dpi: u32) callconv(.winapi) BOOL;
pub extern "user32" fn OpenClipboard(?HWND) callconv(.winapi) BOOL;
pub extern "user32" fn CloseClipboard() callconv(.winapi) BOOL;
pub extern "user32" fn EmptyClipboard() callconv(.winapi) BOOL;
pub extern "user32" fn SetClipboardData(u32, HANDLE) callconv(.winapi) ?HANDLE;
pub extern "user32" fn GetClipboardData(u32) callconv(.winapi) ?HANDLE;

pub extern "user32" fn IsZoomed(HWND) callconv(.winapi) BOOL;
pub extern "user32" fn GetSystemMetricsForDpi(index: c_int, dpi: u32) callconv(.winapi) c_int;

pub const NCCALCSIZE_PARAMS = extern struct {
    rgrc: [3]RECT,
    lppos: ?*anyopaque,
};

pub const MARGINS = extern struct { left: i32, right: i32, top: i32, bottom: i32 };

pub extern "dwmapi" fn DwmExtendFrameIntoClientArea(HWND, *const MARGINS) callconv(.winapi) i32;
pub extern "dwmapi" fn DwmSetWindowAttribute(HWND, attribute: u32, value: *const anyopaque, size: u32) callconv(.winapi) i32;

pub extern "gdi32" fn StretchDIBits(HDC, x: c_int, y: c_int, w: c_int, h: c_int, sx: c_int, sy: c_int, sw: c_int, sh: c_int, bits: *const anyopaque, info: *const BITMAPINFOHEADER, usage: u32, rop: u32) callconv(.winapi) c_int;

pub extern "kernel32" fn GetModuleHandleW(?[*:0]const u16) callconv(.winapi) ?HINSTANCE;
pub extern "kernel32" fn GetLastError() callconv(.winapi) u32;
pub extern "kernel32" fn CreateEventW(attrs: ?*anyopaque, manual_reset: BOOL, initial: BOOL, name: ?[*:0]const u16) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn SetEvent(HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn CloseHandle(HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn QueryPerformanceCounter(*i64) callconv(.winapi) BOOL;
pub extern "kernel32" fn QueryPerformanceFrequency(*i64) callconv(.winapi) BOOL;
pub extern "kernel32" fn GlobalAlloc(flags: u32, bytes: usize) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn GlobalFree(HANDLE) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn GlobalLock(HANDLE) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GlobalUnlock(HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn GlobalSize(HANDLE) callconv(.winapi) usize;
