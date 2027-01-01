//! Windows' own file dialog (`IFileOpenDialog`, the one Explorer's users know: quick access,
//! recent folders, network places), through COM declared by hand. `Show` is modal: it runs
//! its own message loop until the user closes it, so the window behind it keeps painting.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const windows = std.os.windows;
const chooser = @import("../chooser.zig");

const HRESULT = i32;
const GUID = windows.GUID;
const HWND = windows.HWND;

const S_OK: HRESULT = 0;
const S_FALSE: HRESULT = 1;
/// `HRESULT_FROM_WIN32(ERROR_CANCELLED)`: the user closed the dialog.
const cancelled_hr: HRESULT = @bitCast(@as(u32, 0x800704C7));
/// COM already set up on this thread in the other threading model: usable all the same.
const changed_mode: HRESULT = @bitCast(@as(u32, 0x80010106));

const COINIT_APARTMENTTHREADED = 0x2;
const COINIT_DISABLE_OLE1DDE = 0x4;
const CLSCTX_INPROC_SERVER = 0x1;
const FOS_PICKFOLDERS = 0x20;
const FOS_FORCEFILESYSTEM = 0x40;
const FOS_ALLOWMULTISELECT = 0x200;
const FOS_PATHMUSTEXIST = 0x800;
const FOS_FILEMUSTEXIST = 0x1000;
const SIGDN_FILESYSPATH: u32 = 0x80058000;

const clsid_file_open_dialog = GUID.parse("{DC1C5A9C-E88A-4dde-A5A1-60F82A20AEF7}");
const iid_file_open_dialog = GUID.parse("{d57c7288-d4ad-4768-be02-9d969532d960}");
const iid_shell_item = GUID.parse("{43826d1e-e718-42ee-bc55-a1e261c37bfe}");

const FilterSpec = extern struct {
    name: [*:0]const u16,
    spec: [*:0]const u16,
};

/// Each interface's table: IUnknown, then the interface's own slots, in order.
const Unknown = extern struct {
    QueryInterface: *const fn (*anyopaque, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
    AddRef: *const fn (*anyopaque) callconv(.winapi) u32,
    Release: *const fn (*anyopaque) callconv(.winapi) u32,
};

const FileOpenDialog = extern struct {
    vtable: *const extern struct {
        unknown: Unknown,
        // IModalWindow
        Show: *const fn (*FileOpenDialog, ?HWND) callconv(.winapi) HRESULT,
        // IFileDialog
        SetFileTypes: *const fn (*FileOpenDialog, u32, [*]const FilterSpec) callconv(.winapi) HRESULT,
        SetFileTypeIndex: *const fn (*FileOpenDialog, u32) callconv(.winapi) HRESULT,
        GetFileTypeIndex: *const anyopaque,
        Advise: *const anyopaque,
        Unadvise: *const anyopaque,
        SetOptions: *const fn (*FileOpenDialog, u32) callconv(.winapi) HRESULT,
        GetOptions: *const fn (*FileOpenDialog, *u32) callconv(.winapi) HRESULT,
        SetDefaultFolder: *const anyopaque,
        SetFolder: *const fn (*FileOpenDialog, *ShellItem) callconv(.winapi) HRESULT,
        GetFolder: *const anyopaque,
        GetCurrentSelection: *const anyopaque,
        SetFileName: *const anyopaque,
        GetFileName: *const anyopaque,
        SetTitle: *const fn (*FileOpenDialog, [*:0]const u16) callconv(.winapi) HRESULT,
        SetOkButtonLabel: *const fn (*FileOpenDialog, [*:0]const u16) callconv(.winapi) HRESULT,
        SetFileNameLabel: *const anyopaque,
        GetResult: *const anyopaque,
        AddPlace: *const anyopaque,
        SetDefaultExtension: *const anyopaque,
        Close: *const anyopaque,
        SetClientGuid: *const anyopaque,
        ClearClientData: *const anyopaque,
        SetFilter: *const anyopaque,
        // IFileOpenDialog
        GetResults: *const fn (*FileOpenDialog, *?*ShellItemArray) callconv(.winapi) HRESULT,
        GetSelectedItems: *const anyopaque,
    },
};

const ShellItem = extern struct {
    vtable: *const extern struct {
        unknown: Unknown,
        BindToHandler: *const anyopaque,
        GetParent: *const anyopaque,
        GetDisplayName: *const fn (*ShellItem, u32, *?[*:0]u16) callconv(.winapi) HRESULT,
        GetAttributes: *const anyopaque,
        Compare: *const anyopaque,
    },
};

const ShellItemArray = extern struct {
    vtable: *const extern struct {
        unknown: Unknown,
        BindToHandler: *const anyopaque,
        GetPropertyStore: *const anyopaque,
        GetPropertyDescriptionList: *const anyopaque,
        GetAttributes: *const anyopaque,
        GetCount: *const fn (*ShellItemArray, *u32) callconv(.winapi) HRESULT,
        GetItemAt: *const fn (*ShellItemArray, u32, *?*ShellItem) callconv(.winapi) HRESULT,
        EnumItems: *const anyopaque,
    },
};

extern "ole32" fn CoInitializeEx(reserved: ?*anyopaque, flags: u32) callconv(.winapi) HRESULT;
extern "ole32" fn CoUninitialize() callconv(.winapi) void;
extern "ole32" fn CoCreateInstance(clsid: *const GUID, outer: ?*anyopaque, context: u32, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT;
extern "ole32" fn CoTaskMemFree(p: ?*anyopaque) callconv(.winapi) void;
extern "shell32" fn SHCreateItemFromParsingName(path: [*:0]const u16, bind: ?*anyopaque, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT;

fn release(p: anytype) void {
    _ = p.vtable.unknown.Release(p);
}

pub const Error = error{
    /// COM or the dialog failed (the HRESULT is logged).
    DialogFailed,
    OutOfMemory,
};

fn check(hr: HRESULT, what: []const u8) Error!void {
    if (hr < 0) {
        std.log.warn("file dialog: {s} failed (0x{x:0>8})", .{ what, @as(u32, @bitCast(hr)) });
        return error.DialogFailed;
    }
}

/// The dialog, made and set up but not shown: what `openFile` shows (and tests release).
pub const Prepared = struct {
    dialog: *FileOpenDialog,
    /// COM was set up by us on this thread (to undo after).
    com: bool,
    arena: std.heap.ArenaAllocator,

    pub fn deinit(p: *Prepared) void {
        release(p.dialog);
        if (p.com) CoUninitialize();
        p.arena.deinit();
        p.* = undefined;
    }

    /// The options the dialog has now.
    pub fn flags(p: *Prepared) Error!u32 {
        var f: u32 = 0;
        try check(p.dialog.vtable.GetOptions(p.dialog, &f), "GetOptions");
        return f;
    }
};

fn wide(a: Allocator, s: []const u8) Error![:0]const u16 {
    return std.unicode.wtf8ToWtf16LeAllocZ(a, s) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        // Our own words: never invalid; a folder that is gets no starting folder.
        error.InvalidWtf8 => return error.DialogFailed,
    };
}

/// Makes the dialog and gives it the options, without showing it.
pub fn prepare(gpa: Allocator, options: chooser.Options) Error!Prepared {
    const hr = CoInitializeEx(null, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    if (hr < 0 and hr != changed_mode) try check(hr, "CoInitializeEx");
    const com = hr == S_OK or hr == S_FALSE;
    errdefer if (com) CoUninitialize();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    errdefer arena.deinit();
    const a = arena.allocator();

    var out: ?*anyopaque = null;
    try check(CoCreateInstance(&clsid_file_open_dialog, null, CLSCTX_INPROC_SERVER, &iid_file_open_dialog, &out), "CoCreateInstance");
    const d: *FileOpenDialog = @ptrCast(@alignCast(out.?));
    errdefer release(d);

    var f: u32 = 0;
    try check(d.vtable.GetOptions(d, &f), "GetOptions");
    f |= FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST;
    f |= if (options.directory) FOS_PICKFOLDERS else FOS_FILEMUSTEXIST;
    if (options.multiple) f |= FOS_ALLOWMULTISELECT;
    try check(d.vtable.SetOptions(d, f), "SetOptions");
    try check(d.vtable.SetTitle(d, try wide(a, options.title)), "SetTitle");
    if (options.accept_label) |l| try check(d.vtable.SetOkButtonLabel(d, try wide(a, l)), "SetOkButtonLabel");
    if (options.filters.len > 0 and !options.directory) {
        const specs = try a.alloc(FilterSpec, options.filters.len);
        for (specs, options.filters) |*s, filter| {
            // Windows matches without case: one of each glob is enough, `;`-joined.
            var joined: std.ArrayList(u8) = .empty;
            for (filter.globs) |g| {
                if (std.mem.indexOf(u8, joined.items, g) != null) continue;
                if (joined.items.len > 0) try joined.append(a, ';');
                try joined.appendSlice(a, g);
            }
            s.* = .{ .name = try wide(a, filter.name), .spec = try wide(a, joined.items) };
        }
        try check(d.vtable.SetFileTypes(d, @intCast(specs.len), specs.ptr), "SetFileTypes");
        try check(d.vtable.SetFileTypeIndex(d, 1), "SetFileTypeIndex");
    }
    if (options.folder) |dir| folder: {
        const path = wide(a, try core.path.native(a, dir)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => break :folder,
        };
        var item: ?*anyopaque = null;
        // A folder that is gone: the dialog starts where it would.
        if (SHCreateItemFromParsingName(path, null, &iid_shell_item, &item) < 0) break :folder;
        const it: *ShellItem = @ptrCast(@alignCast(item.?));
        defer release(it);
        try check(d.vtable.SetFolder(d, it), "SetFolder");
    }
    return .{ .dialog = d, .com = com, .arena = arena };
}

/// Shows the dialog over `owner` until the user closes it.
pub fn openFile(gpa: Allocator, owner: ?HWND, options: chooser.Options) Error!chooser.Outcome {
    var p = try prepare(gpa, options);
    defer p.deinit();
    const d = p.dialog;
    const hr = d.vtable.Show(d, owner);
    if (hr == cancelled_hr) return .cancelled;
    try check(hr, "Show");
    var results: ?*ShellItemArray = null;
    try check(d.vtable.GetResults(d, &results), "GetResults");
    const items = results.?;
    defer release(items);
    var count: u32 = 0;
    try check(items.vtable.GetCount(items, &count), "GetCount");
    var paths: std.ArrayList([]const u8) = .empty;
    errdefer {
        for (paths.items) |x| gpa.free(x);
        paths.deinit(gpa);
    }
    for (0..count) |i| {
        var item: ?*ShellItem = null;
        try check(items.vtable.GetItemAt(items, @intCast(i), &item), "GetItemAt");
        const it = item.?;
        defer release(it);
        var name: ?[*:0]u16 = null;
        // An item with no path in the file system (FOS_FORCEFILESYSTEM should prevent it).
        if (it.vtable.GetDisplayName(it, SIGDN_FILESYSPATH, &name) < 0) continue;
        defer CoTaskMemFree(name);
        const utf8 = try std.unicode.wtf16LeToWtf8Alloc(gpa, std.mem.span(name.?));
        core.path.slashes(utf8);
        paths.append(gpa, utf8) catch |err| {
            gpa.free(utf8);
            return err;
        };
    }
    if (paths.items.len == 0) return .cancelled;
    return .{ .chosen = try paths.toOwnedSlice(gpa) };
}
