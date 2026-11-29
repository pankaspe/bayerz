//! Checks any platform keeps the parts of the contract that need no user: the same checks run
//! on the headless platform, on Wayland and on Win32. Leaves the clipboard and the title as
//! it set them. Ends with no frame awaiting `frame_ready`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Platform = @import("Platform.zig");
const event = @import("event.zig");
const Event = event.Event;

pub const Error = error{
    /// The platform broke a rule; `what` says which.
    Broken,
    OutOfMemory,
} || Platform.WaitError;

pub const Report = struct {
    what: []const u8 = "",
    /// False when the platform reported `NoClipboard` and the round trip was skipped.
    clipboard: bool = true,
};

/// How long a real platform may take to answer, in its own nanoseconds.
const patience: u64 = 2 * std.time.ns_per_s;

pub fn check(gpa: Allocator, p: Platform, report: *Report) Error!void {
    const g = p.windowGeometry();
    if (g.check()) |_| {} else |_| return fail(report, "the window's geometry is invalid");

    const t0 = p.now();
    var buf: [16]Event = undefined;

    // A poll returns.
    _ = try p.wait(&buf, 0);
    if (p.now() < t0) return fail(report, "the clock went backwards");

    // A wake makes a wait return.
    p.wake();
    if (!try waitFor(p, &buf, .woken)) return fail(report, "wake did not end a wait");

    // A timeout ends a wait that has nothing to give.
    const before = p.now();
    const timed = try p.wait(&buf, 1000);
    if (timed.events.len == 0 and !timed.woken and p.now() < before + 1000)
        return fail(report, "a wait returned empty before its timeout");

    // Frames: the window's size is accepted, another refused; one at a time.
    const size = p.windowGeometry().physical;
    const pixels = try gpa.alloc(u32, @as(usize, size.w) * size.h);
    defer gpa.free(pixels);
    @memset(pixels, 0xff202020);
    const frame: Platform.Frame = .{ .width = size.w, .height = size.h, .stride = size.w, .pixels = pixels };
    var wrong = frame;
    wrong.width -= @intFromBool(size.w > 1);
    wrong.height += @intFromBool(size.w <= 1);
    if (p.present(wrong)) |_| return fail(report, "a frame of the wrong size was shown") else |e| if (e != error.FrameSize)
        return fail(report, "a frame of the wrong size was refused for another reason");
    var short = frame;
    short.pixels = pixels[0 .. pixels.len - 1];
    if (p.present(short)) |_| return fail(report, "a frame with too few pixels was shown") else |_| {}
    p.present(frame) catch return fail(report, "the first frame was refused");
    if (p.present(frame)) |_| return fail(report, "a second frame was shown before frame_ready") else |e| if (e != error.FrameNotReady)
        return fail(report, "a second frame was refused for another reason");
    if (!try waitFor(p, &buf, .frame_ready)) return fail(report, "no frame_ready after a frame");
    p.present(frame) catch return fail(report, "a frame after frame_ready was refused");
    if (!try waitFor(p, &buf, .frame_ready)) return fail(report, "no frame_ready after the next frame");

    // Text out must be valid; the clipboard gives back what was put there.
    if (p.setTitle("Bayerz \xff")) |_| return fail(report, "an invalid title was accepted") else |_| {}
    p.setTitle("Bayerz — conformance") catch return fail(report, "a valid title was refused");
    if (p.setClipboard("\xc0\xaf")) |_| return fail(report, "invalid clipboard text was accepted") else |_| {}
    const sample = "Bayerz ✓\nline two";
    if (p.setClipboard(sample)) |_| {
        try clipboardBack(gpa, p, report, sample);
    } else |e| switch (e) {
        error.NoClipboard => report.clipboard = false,
        else => return fail(report, "valid clipboard text was refused"),
    }

    for (std.enums.values(Platform.Cursor)) |c| p.setCursor(c);
    p.setCursor(.default);

    // The UI's bar is taken (actions are not tried: they would move the user's window).
    var chrome: Platform.Chrome = .{ .bar = .{ .w = 200, .h = 36 }, .maximize = .{ .x = 120, .w = 40, .h = 36 } };
    chrome.addHole(.{ .w = 60, .h = 36 });
    p.setChrome(&chrome);
    p.setChrome(&.{});
    _ = p.windowState();
}

fn clipboardBack(gpa: Allocator, p: Platform, report: *Report, sample: []const u8) Error!void {
    const back = p.readClipboard(gpa) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return fail(report, "the clipboard could not be read"),
    } orelse return fail(report, "the clipboard was empty after a copy");
    defer gpa.free(back);
    if (!std.mem.eql(u8, back, sample)) return fail(report, "the clipboard gave back other text");
}

const Until = enum { woken, frame_ready };

/// Waits until a wake or a frame_ready arrives, within `patience`; checks every event met.
fn waitFor(p: Platform, buf: []Event, until: Until) Platform.WaitError!bool {
    const start = p.now();
    while (p.now() -| start <= patience) {
        const batch = try p.wait(buf, patience / 8);
        for (batch.events) |*e| if (!e.valid()) return false;
        switch (until) {
            .woken => if (batch.woken) return true,
            .frame_ready => for (batch.events) |e| if (e.kind == .frame_ready) return true,
        }
    }
    return false;
}

fn fail(report: *Report, what: []const u8) error{Broken} {
    report.what = what;
    return error.Broken;
}
