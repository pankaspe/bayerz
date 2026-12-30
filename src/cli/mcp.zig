//! The MCP server (Model Context Protocol): JSON-RPC 2.0 over stdio, one message per line. Each
//! tool is a CLI command: its description is the command's help, its arguments become the
//! command's arguments, its result is what the command prints with `--json`. So what an agent
//! can do and what a person can type never drift apart, and every check of the CLI applies.
//!
//! Requests are untrusted input: a line is at most `max_line` bytes, parsed by std's JSON
//! reader into an arena that lives for one request, and every argument is checked against the
//! tool's description before anything runs.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const cli = @import("root.zig");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Value = std.json.Value;

/// The longest request line read.
pub const max_line = 4 << 20;

/// The protocol versions understood, newest first; a client asking for another gets the newest.
pub const protocol_versions = [_][]const u8{ "2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05" };

const Kind = union(enum) {
    string,
    integer,
    number,
    boolean,
    /// A list of strings.
    strings,
    /// `{ "module.field": value, ... }`: parameters of the edit, each `KEY=VALUE`.
    changes,
    choice: []const []const u8,
};

const To = union(enum) {
    /// Right after the command name (before `words`), in the order of the params.
    first,
    /// After `words`, in the order of the params (a list: each item).
    positional,
    /// `FLAG VALUE` (a list: the flag before each item; a boolean: the flag alone when true).
    flag: []const u8,
};

const Param = struct {
    name: []const u8,
    kind: Kind,
    doc: []const u8,
    to: To,
    required: bool = false,
};

const Tool = struct {
    name: []const u8,
    title: []const u8,
    /// The CLI command it runs.
    command: []const u8,
    /// Fixed arguments after the `first` ones (`edit FILE set ...`).
    words: []const []const u8 = &.{},
    params: []const Param,
    read_only: bool,
    /// What the command's help does not say and an agent needs.
    note: []const u8 = "",
    /// The result is a picture, returned inline (`preview`).
    image: bool = false,
};

const file_param: Param = .{ .name = "file", .kind = .string, .doc = "The RAW file (ORF, DNG), a path from the server's working directory.", .to = .first, .required = true };
const variant_param: Param = .{ .name = "variant", .kind = .string, .doc = "The variant of the edit to use instead of the current one.", .to = .{ .flag = "--variant" } };
const backend_param: Param = .{ .name = "backend", .kind = .{ .choice = &.{ "auto", "gpu", "cpu" } }, .doc = "Where to develop: auto (the default) uses the GPU when it can.", .to = .{ .flag = "--backend" } };
const set_param: Param = .{ .name = "set", .kind = .changes, .doc = "Parameters changed for this call only, not saved.", .to = .{ .flag = "--set" } };

pub const tools = [_]Tool{
    .{ .name = "info", .title = "Describe a RAW file", .command = "info", .read_only = true, .params = &.{file_param} },
    .{ .name = "modules", .title = "List the processing modules and their parameters", .command = "modules", .read_only = true, .params = &.{} },
    .{ .name = "get", .title = "Read the values of a picture's edit", .command = "get", .read_only = true, .params = &.{
        file_param,
        .{ .name = "keys", .kind = .strings, .doc = "Parameters (exposure.ev) or instances (exposure:sky) to read; all when absent. The picture's own exposure (exposure.ev) is the camera's while the edit lacks it, read from the file.", .to = .positional },
        variant_param,
    } },
    .{ .name = "edit_set", .title = "Set parameters of a picture's edit", .command = "edit", .words = &.{"set"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "changes", .kind = .changes, .doc = "The parameters to set; each one is a step of the edit's history.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_remove", .title = "Remove instances from a picture's edit", .command = "edit", .words = &.{"remove"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "instances", .kind = .strings, .doc = "The instances to remove: module:name, or a module for its unnamed one.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_reset", .title = "Put instances of a picture's edit back to their defaults", .command = "edit", .words = &.{"reset"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "instances", .kind = .strings, .doc = "The instances to reset: module:name, or a module for its unnamed one. Each keeps its switch and mask; the picture's own white balance and exposure go back to the camera's.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_paste", .title = "Give a picture the edit of another", .command = "edit", .words = &.{"paste"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "from", .kind = .string, .doc = "The picture whose edit (its current variant, all of it) the file takes, as one step of its history.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_mask", .title = "Give an instance of a picture's edit a mask", .command = "edit", .words = &.{"mask"}, .read_only = false, .note = "This tool is its mask action only: instance names the instance, mask its parts and settings in the words above.", .params = &.{
        file_param,
        .{ .name = "instance", .kind = .string, .doc = "The instance: module:name, or a module for its unnamed one (added when missing).", .to = .positional, .required = true },
        .{ .name = "mask", .kind = .string, .doc = "The mask in words, as bayerz get prints it: \"add luminance 45 55 100 100 intersect mask sky feather 8 opacity 0.8\", \"add gradient 0.5 0.6 0.5 0.2\", \"add ellipse 0.5 0.5 0.2 0.1 angle 30 soft 0.5\"; empty for the whole picture.", .to = .positional },
        variant_param,
    } },
    .{ .name = "edit_named_mask", .title = "Define a named mask of a picture's edit", .command = "edit", .words = &.{"named-mask"}, .read_only = false, .note = "This tool is its named-mask action only: name names the mask, mask its parts and settings in the words above.", .params = &.{
        file_param,
        .{ .name = "name", .kind = .string, .doc = "The mask's name (a-z 0-9 _ -, from a letter).", .to = .positional, .required = true },
        .{ .name = "mask", .kind = .string, .doc = "Its parts and refinements in words, as for edit_mask (no opacity, no other named mask).", .to = .positional },
        variant_param,
    } },
    .{ .name = "edit_rename_mask", .title = "Rename a named mask of a picture's edit", .command = "edit", .words = &.{"rename-mask"}, .read_only = false, .note = "The instances using it follow.", .params = &.{
        file_param,
        .{ .name = "name", .kind = .string, .doc = "The named mask.", .to = .positional, .required = true },
        .{ .name = "to", .kind = .string, .doc = "Its new name (a-z 0-9 _ -, from a letter).", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_delete_mask", .title = "Delete a named mask of a picture's edit", .command = "edit", .words = &.{"delete-mask"}, .read_only = false, .note = "Each instance using it first gets a copy of its own (NAME_2, …): the picture does not change.", .params = &.{
        file_param,
        .{ .name = "name", .kind = .string, .doc = "The named mask.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_detach_mask", .title = "Give an instance its own copy of a named mask", .command = "edit", .words = &.{"detach"}, .read_only = false, .note = "The copy (NAME_2, …) takes the named mask's place in that instance only: the picture does not change, later changes to the named mask no longer reach it.", .params = &.{
        file_param,
        .{ .name = "instance", .kind = .string, .doc = "The instance: module:name.", .to = .positional, .required = true },
        .{ .name = "name", .kind = .string, .doc = "The named mask it uses.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_retouch_add", .title = "Cover something small in a picture with the picture from nearby", .command = "edit", .words = &.{ "retouch", "add" }, .read_only = false, .note = "Positions are fractions of the camera's picture as the sensor records it: before the picture is turned upright, its lens corrected or cropped (bayerz info prints the orientation). Without from, the source is found nearby. Each spot is one step of the history.", .params = &.{
        file_param,
        .{ .name = "spot", .kind = .string, .doc = "The spot in words, as bayerz get prints it: \"circle 0.31 0.42 0.01\", \"path 0.6 0.2 0.7 0.25 0.65 0.4 soft 0.003\", then optionally \"from DX DY\" (the source's offset), \"heal\" or \"clone\", \"opacity 0.8\".", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_retouch_remove", .title = "Take a retouching spot of a picture away", .command = "edit", .words = &.{ "retouch", "remove" }, .read_only = false, .params = &.{
        file_param,
        .{ .name = "spot", .kind = .number, .doc = "The spot's number, from 1, as bayerz get lists them.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_pick_white", .title = "Balance a picture for the light of something neutral in it", .command = "edit", .words = &.{"pick-white"}, .read_only = false, .note = "This tool is its pick-white action only: the area is read from the RAW file and taken as grey; it sets white_balance.temperature and .tint (the preset becomes custom).", .params = &.{
        file_param,
        .{ .name = "instance", .kind = .string, .doc = "A white_balance instance (white_balance:name); the unnamed one by default.", .to = .positional },
        .{ .name = "x", .kind = .number, .doc = "Left edge of the area (or the point) as a fraction of the upright picture's width.", .to = .positional, .required = true },
        .{ .name = "y", .kind = .number, .doc = "Top edge of the area (or the point) as a fraction of its height.", .to = .positional, .required = true },
        .{ .name = "width", .kind = .number, .doc = "The area's width as a fraction; with height. Without both: a point.", .to = .positional },
        .{ .name = "height", .kind = .number, .doc = "The area's height as a fraction.", .to = .positional },
        variant_param,
    } },
    .{ .name = "edit_auto_range", .title = "Set AgX's range from the light of a picture", .command = "edit", .words = &.{"auto-range"}, .read_only = false, .note = "This tool is its auto-range action only: the picture is developed small with its edit and read; it sets agx.white and agx.black.", .params = &.{
        file_param,
        variant_param,
    } },
    .{ .name = "edit_undo", .title = "Undo changes of a picture's edit", .command = "edit", .words = &.{"undo"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "steps", .kind = .integer, .doc = "How many changes to take back (1 by default).", .to = .positional },
        variant_param,
    } },
    .{ .name = "edit_redo", .title = "Redo changes of a picture's edit", .command = "edit", .words = &.{"redo"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "steps", .kind = .integer, .doc = "How many changes to bring back (1 by default).", .to = .positional },
        variant_param,
    } },
    .{ .name = "edit_off", .title = "Switch instances of a picture's edit off", .command = "edit", .words = &.{"off"}, .read_only = false, .note = "An instance switched off keeps its values and does nothing until edit_on. Always on: the demosaic, AgX, and the picture's own white balance and exposure (their unnamed instances); hot pixels, the highlights and capture sharpening are on until switched off (the highlights off: clipped light keeps the colour the white balance gives it).", .params = &.{
        file_param,
        .{ .name = "instances", .kind = .strings, .doc = "The instances: module:name, or a module for its unnamed one.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "edit_on", .title = "Switch instances of a picture's edit back on", .command = "edit", .words = &.{"on"}, .read_only = false, .params = &.{
        file_param,
        .{ .name = "instances", .kind = .strings, .doc = "The instances: module:name, or a module for its unnamed one.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "preset_list", .title = "List the saved presets", .command = "preset", .words = &.{"list"}, .read_only = true, .params = &.{} },
    .{ .name = "preset_show", .title = "Show what a preset holds", .command = "preset", .words = &.{"show"}, .read_only = true, .params = &.{
        .{ .name = "preset", .kind = .string, .doc = "A preset's name, or a preset file (NAME.bzp).", .to = .positional, .required = true },
    } },
    .{ .name = "preset_save", .title = "Save part of a picture's edit as a preset", .command = "preset", .words = &.{"save"}, .read_only = false, .params = &.{
        .{ .name = "name", .kind = .string, .doc = "The preset's name (a-z 0-9 _ -, from a letter).", .to = .positional, .required = true },
        .{ .name = "file", .kind = .string, .doc = "The RAW file whose edit is kept.", .to = .positional, .required = true },
        .{ .name = "modules", .kind = .string, .doc = "Only the instances of these modules, comma-separated (exposure); all when absent.", .to = .{ .flag = "--modules" } },
        variant_param,
        .{ .name = "force", .kind = .boolean, .doc = "Replace a preset of that name.", .to = .{ .flag = "--force" } },
    } },
    .{ .name = "preset_apply", .title = "Apply a preset to pictures", .command = "preset", .words = &.{"apply"}, .read_only = false, .note = "One change of each picture's history, undone like any other.", .params = &.{
        .{ .name = "preset", .kind = .string, .doc = "A preset's name, or a preset file (NAME.bzp).", .to = .positional, .required = true },
        .{ .name = "files", .kind = .strings, .doc = "The RAW files to give it to.", .to = .positional, .required = true },
        variant_param,
    } },
    .{ .name = "variants", .title = "List, create, switch to, rename or delete variants of an edit", .command = "variant", .read_only = false, .params = &.{
        file_param,
        .{ .name = "action", .kind = .{ .choice = &.{ "list", "create", "switch", "rename", "delete" } }, .doc = "What to do (list by default).", .to = .positional },
        .{ .name = "name", .kind = .string, .doc = "The variant created, switched to, renamed or deleted.", .to = .positional },
        .{ .name = "new_name", .kind = .string, .doc = "With rename: its new name.", .to = .positional },
        .{ .name = "from", .kind = .string, .doc = "With create: the variant to copy (the current one by default).", .to = .{ .flag = "--from" } },
    } },
    .{ .name = "snapshots", .title = "List, pin, name or unpin snapshots of an edit, or make a variant of one", .command = "snapshot", .read_only = false, .params = &.{
        file_param,
        .{ .name = "action", .kind = .{ .choice = &.{ "list", "pin", "rename", "unpin", "variant" } }, .doc = "What to do (list by default).", .to = .positional },
        .{ .name = "number", .kind = .integer, .doc = "With pin: the step to pin (the edit as it is now when absent); with rename, unpin and variant: the snapshot's number, from 1.", .to = .positional },
        .{ .name = "name", .kind = .string, .doc = "With variant: the new variant's name; with rename: the snapshot's name (none takes it away).", .to = .positional },
        variant_param,
    } },
    .{ .name = "rate", .title = "Show or set a photo's rating: 1 to 5 stars, reject, or none", .command = "rate", .read_only = false, .params = &.{
        file_param,
        .{ .name = "rating", .kind = .{ .choice = &.{ "0", "1", "2", "3", "4", "5", "reject", "none" } }, .doc = "The rating to set (shown, not changed, when absent).", .to = .positional },
    } },
    .{ .name = "tag", .title = "Show a photo's tags, add some or take them away", .command = "tag", .read_only = false, .params = &.{
        file_param,
        .{ .name = "action", .kind = .{ .choice = &.{ "add", "remove", "clear" } }, .doc = "What to do (the tags are shown when absent).", .to = .positional },
        .{ .name = "tags", .kind = .strings, .doc = "With add and remove: the tags.", .to = .positional },
    } },
    .{ .name = "analyze", .title = "Measure clipping and tones of a developed picture", .command = "analyze", .read_only = true, .params = &.{
        file_param,
        variant_param,
        set_param,
        .{ .name = "no_sidecar", .kind = .boolean, .doc = "Develop with no edit at all.", .to = .{ .flag = "--no-sidecar" } },
        backend_param,
    } },
    .{ .name = "compare", .title = "Compare the original and the edit, or two variants", .command = "compare", .read_only = false, .params = &.{
        file_param,
        .{ .name = "variants", .kind = .strings, .doc = "None: original against the current variant; one: original against it; two: the first against the second.", .to = .positional },
        set_param,
        .{ .name = "threshold", .kind = .number, .doc = "The ΔE 2000 over which a pixel differs (2 by default).", .to = .{ .flag = "--threshold" } },
        .{ .name = "ignore", .kind = .strings, .doc = "Rectangles left out, each \"X,Y,W,H\" in the upright picture's pixels.", .to = .{ .flag = "--ignore" } },
        .{ .name = "output", .kind = .string, .doc = "A PNG of the difference to write (a path ending in .png).", .to = .{ .flag = "-o" } },
        backend_param,
    } },
    .{ .name = "render", .title = "Develop RAW files to PNG, TIFF, JPEG or WebP", .command = "render", .read_only = false, .params = &.{
        .{ .name = "files", .kind = .strings, .doc = "The RAW files; several (or an output directory) make a batch.", .to = .first, .required = true },
        .{ .name = "output", .kind = .string, .doc = "The picture to write, or a directory for a batch.", .to = .{ .flag = "-o" }, .required = true },
        .{ .name = "export_preset", .kind = .string, .doc = "An export preset giving size, format, quality, colour space, sharpening and metadata: web, instagram, full, print, or the title of one saved in the darkroom. Other arguments given win.", .to = .{ .flag = "--export-preset" } },
        .{ .name = "format", .kind = .{ .choice = &.{ "png", "tiff", "jpeg", "webp" } }, .doc = "The format, when the output's extension does not say.", .to = .{ .flag = "--format" } },
        .{ .name = "size", .kind = .integer, .doc = "The longest side in pixels (never enlarged).", .to = .{ .flag = "--size" } },
        .{ .name = "region", .kind = .string, .doc = "\"X,Y,W,H\": only that part of the upright picture.", .to = .{ .flag = "--region" } },
        .{ .name = "quality", .kind = .integer, .doc = "JPEG or WebP quality, 1 to 100: JPEG 90 without it, WebP lossless.", .to = .{ .flag = "--quality" } },
        .{ .name = "depth", .kind = .{ .choice = &.{ "8", "16" } }, .doc = "Bits per sample.", .to = .{ .flag = "--depth" } },
        .{ .name = "profile", .kind = .string, .doc = "The colour space written: srgb (the default), display-p3, adobe-rgb, prophoto, rec2020, cmyk (a generic coated press; TIFF or JPEG), or the path of an ICC profile (RGB of matrix and curves, or RGB or CMYK of lookup tables).", .to = .{ .flag = "--profile" } },
        .{ .name = "gps", .kind = .boolean, .doc = "Keep where the photo was taken (left out by default).", .to = .{ .flag = "--gps" } },
        .{ .name = "no_metadata", .kind = .boolean, .doc = "Write none of the RAW's metadata (camera, lens, date, shooting data).", .to = .{ .flag = "--no-metadata" } },
        variant_param,
        set_param,
        .{ .name = "no_sidecar", .kind = .boolean, .doc = "Develop with no edit at all.", .to = .{ .flag = "--no-sidecar" } },
        backend_param,
    } },
    .{ .name = "preview", .title = "Look at a RAW file as developed", .command = "preview", .read_only = false, .image = true, .note = "The picture comes back in the result (JPEG); output also keeps it as a file.", .params = &.{
        file_param,
        .{ .name = "size", .kind = .integer, .doc = "The longest side in pixels (1568 by default).", .to = .{ .flag = "--size" } },
        .{ .name = "region", .kind = .string, .doc = "\"X,Y,W,H\": only that part of the upright picture.", .to = .{ .flag = "--region" } },
        variant_param,
        set_param,
        .{ .name = "no_sidecar", .kind = .boolean, .doc = "Develop with no edit at all.", .to = .{ .flag = "--no-sidecar" } },
        .{ .name = "output", .kind = .string, .doc = "Also keep the picture at this path.", .to = .{ .flag = "-o" } },
        backend_param,
    } },
};

comptime {
    for (tools) |t| {
        if (cli.commands.byName(t.command) == null) @compileError("MCP tool " ++ t.name ++ " runs no command " ++ t.command);
    }
}

fn toolByName(name: []const u8) ?*const Tool {
    for (&tools) |*t| if (std.mem.eql(u8, t.name, name)) return t;
    return null;
}

/// The server's state across requests.
pub const Server = struct {
    gpa: Allocator,
    io: std.Io,
    decoder: cli.Decoder,
    temp_dir: []const u8,
    /// Passed on to the commands (presets).
    config_dir: ?[]const u8 = null,
    /// For the names of passing files.
    calls: u64 = 0,

    /// Answers one request line: writes zero lines (a notification) or one (a response) to `out`.
    pub fn handle(s: *Server, line: []const u8, out: *Writer) Writer.Error!void {
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        s.respond(arena.allocator(), line, out) catch |err| switch (err) {
            error.WriteFailed => return error.WriteFailed,
            error.OutOfMemory => try writeError(out, .null, -32603, "out of memory"),
        };
    }

    fn respond(s: *Server, a: Allocator, line: []const u8, out: *Writer) (Writer.Error || Allocator.Error)!void {
        const text = std.mem.trim(u8, line, " \t\r");
        if (text.len == 0) return;
        const parsed = std.json.parseFromSliceLeaky(Value, a, text, .{ .max_value_len = max_line }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return writeError(out, .null, -32700, "not JSON"),
        };
        const msg = switch (parsed) {
            .object => |o| o,
            .array => return writeError(out, .null, -32600, "batches are not supported: one request per line"),
            else => return writeError(out, .null, -32600, "a request is a JSON object"),
        };
        const id: ?Value = msg.get("id");
        if (id) |i| switch (i) {
            .string, .integer => {},
            else => return writeError(out, .null, -32600, "id is a string or a whole number"),
        };
        const version = msg.get("jsonrpc") orelse Value{ .null = {} };
        if (version != .string or !std.mem.eql(u8, version.string, "2.0")) return writeError(out, id orelse .null, -32600, "jsonrpc is \"2.0\"");
        const method_value = msg.get("method") orelse {
            // A response from the client (it sends none we asked for): nothing to say.
            return;
        };
        if (method_value != .string) return writeError(out, id orelse .null, -32600, "method is a string");
        const method = method_value.string;
        const params: ?std.json.ObjectMap = if (msg.get("params")) |p| switch (p) {
            .object => |o| o,
            else => return writeError(out, id orelse .null, -32602, "params is an object"),
        } else null;
        // A notification (no id) gets no answer, whatever it is.
        const request_id = id orelse return;

        if (std.mem.eql(u8, method, "initialize")) return s.initialize(out, request_id, params);
        if (std.mem.eql(u8, method, "ping")) return writeResult(out, request_id, struct {
            fn write(_: void, jw: *std.json.Stringify) Writer.Error!void {
                try jw.beginObject();
                try jw.endObject();
            }
        }.write, {});
        if (std.mem.eql(u8, method, "tools/list")) return writeResult(out, request_id, listTools, {});
        if (std.mem.eql(u8, method, "tools/call")) return s.call(a, out, request_id, params);
        return writeError(out, request_id, -32601, "no such method");
    }

    fn initialize(_: *Server, out: *Writer, id: Value, params: ?std.json.ObjectMap) Writer.Error!void {
        var version: []const u8 = protocol_versions[0];
        if (params) |p| if (p.get("protocolVersion")) |v| if (v == .string) {
            for (protocol_versions) |known| if (std.mem.eql(u8, known, v.string)) {
                version = known;
            };
        };
        try writeResult(out, id, struct {
            fn write(v: []const u8, jw: *std.json.Stringify) Writer.Error!void {
                try jw.write(.{
                    .protocolVersion = v,
                    .capabilities = .{ .tools = .{ .listChanged = false } },
                    .serverInfo = .{ .name = "bayerz", .title = "Bayerz", .version = core.version },
                    .instructions = instructions,
                });
            }
        }.write, version);
    }

    fn call(s: *Server, a: Allocator, out: *Writer, id: Value, params: ?std.json.ObjectMap) (Writer.Error || Allocator.Error)!void {
        const p = params orelse return writeError(out, id, -32602, "tools/call needs params");
        const name = p.get("name") orelse return writeError(out, id, -32602, "tools/call needs a name");
        if (name != .string) return writeError(out, id, -32602, "name is a string");
        const tool = toolByName(name.string) orelse return writeError(out, id, -32602, "no such tool (tools/list)");
        const arguments: std.json.ObjectMap = if (p.get("arguments")) |args| switch (args) {
            .object => |o| o,
            else => return writeError(out, id, -32602, "arguments is an object"),
        } else .empty;

        var why: []const u8 = "";
        var temp: ?[]const u8 = null;
        const argv = argvOf(a, tool, arguments, &why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => return writeToolError(out, id, why),
        };
        var args = argv;
        // A preview with no output goes to a passing file, read back and removed.
        if (tool.image and arguments.get("output") == null) {
            s.calls += 1;
            const path = try std.fmt.allocPrint(a, "{s}/bayerz-mcp-{d}-{d}.jpg", .{ s.temp_dir, std.Io.Clock.real.now(s.io).nanoseconds, s.calls });
            temp = path;
            args = try std.mem.concat(a, []const u8, &.{ argv, &.{ "-o", path } });
        }
        defer if (temp) |t| std.Io.Dir.cwd().deleteFile(s.io, t) catch {};

        var cmd_out: Writer.Allocating = .init(a);
        var cmd_err: Writer.Allocating = .init(a);
        // Both writers are in memory: one that fails is out of it.
        const code = cli.run(s.gpa, s.io, .{ .decoder = s.decoder, .temp_dir = s.temp_dir, .config_dir = s.config_dir }, args, &cmd_out.writer, &cmd_err.writer) catch
            return error.OutOfMemory;
        const document = std.mem.trimEnd(u8, cmd_out.written(), "\n");
        const structured: ?Value = std.json.parseFromSliceLeaky(Value, a, document, .{}) catch null;
        if (code != .ok) {
            // The command's own error document: its message is what the agent needs.
            var message: []const u8 = document;
            if (structured) |v| if (v == .object) if (v.object.get("error")) |e| if (e == .object) if (e.object.get("message")) |m| if (m == .string) {
                message = m.string;
            };
            return writeToolError(out, id, message);
        }

        var image: ?[]const u8 = null;
        if (tool.image) {
            const picture_path = if (arguments.get("output")) |o| o.string else temp.?;
            const bytes = std.Io.Dir.cwd().readFileAlloc(s.io, picture_path, a, .limited(64 << 20)) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return writeToolError(out, id, "the picture was made but cannot be read back"),
            };
            const encoded = try a.alloc(u8, std.base64.standard.Encoder.calcSize(bytes.len));
            image = std.base64.standard.Encoder.encode(encoded, bytes);
        }
        const Result = struct { text: []const u8, structured: ?Value, image: ?[]const u8 };
        const result: Result = .{ .text = document, .structured = structured, .image = image };
        try writeResult(out, id, struct {
            fn write(c: Result, jw: *std.json.Stringify) Writer.Error!void {
                try jw.beginObject();
                try jw.objectField("content");
                try jw.beginArray();
                if (c.image) |data| try jw.write(.{ .type = "image", .data = data, .mimeType = "image/jpeg" });
                try jw.write(.{ .type = "text", .text = c.text });
                try jw.endArray();
                if (c.structured) |v| if (v == .object) {
                    try jw.objectField("structuredContent");
                    try jw.write(v);
                };
                try jw.objectField("isError");
                try jw.write(false);
                try jw.endObject();
            }
        }.write, result);
    }
};

pub const instructions =
    "Bayerz develops RAW photographs. An edit lives in a sidecar next to the RAW file (FILE.bz) " ++
    "as named variants, each a list of module instances with parameters; the RAW is never " ++
    "changed. Start with modules (the parameters and their ranges) and get (the current values); " ++
    "change them with edit_set, try a change without saving through the set argument of " ++
    "preview, analyze or compare; look with preview, measure with analyze (clipping, tones) and " ++
    "compare (the original against the edit, in ΔE 2000). Paths are relative to the server's " ++
    "working directory.";

/// The command line `tool` runs for `arguments`; `error.Invalid` with `why` set when they do not
/// fit its description.
fn argvOf(a: Allocator, tool: *const Tool, arguments: std.json.ObjectMap, why: *[]const u8) error{ OutOfMemory, Invalid }![]const []const u8 {
    var it = arguments.iterator();
    while (it.next()) |entry| {
        for (tool.params) |p| {
            if (std.mem.eql(u8, p.name, entry.key_ptr.*)) break;
        } else {
            why.* = try std.fmt.allocPrint(a, "unknown argument '{s}' for {s}", .{ entry.key_ptr.*, tool.name });
            return error.Invalid;
        }
    }
    var first: std.ArrayList([]const u8) = .empty;
    var rest: std.ArrayList([]const u8) = .empty;
    var flags: std.ArrayList([]const u8) = .empty;
    try first.appendSlice(a, &.{ "--json", tool.command });
    // The word left out that says what to do: the ones after it would be read in its place.
    var unsaid: ?[]const u8 = null;
    for (tool.params) |p| {
        const v = arguments.get(p.name) orelse {
            if (p.to == .positional and p.kind == .choice) unsaid = p.name;
            if (p.required) {
                why.* = try std.fmt.allocPrint(a, "{s} needs the argument '{s}'", .{ tool.name, p.name });
                return error.Invalid;
            }
            continue;
        };
        if (v == .null and !p.required) {
            if (p.to == .positional and p.kind == .choice) unsaid = p.name;
            continue;
        }
        if (p.to == .positional) if (unsaid) |name| {
            why.* = try std.fmt.allocPrint(a, "argument '{s}' of {s} needs the argument '{s}'", .{ p.name, tool.name, name });
            return error.Invalid;
        };
        var items: std.ArrayList([]const u8) = .empty;
        valuesOf(a, p, v, &items) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => {
                why.* = try std.fmt.allocPrint(a, "argument '{s}' of {s}: {s}", .{ p.name, tool.name, kindText(p.kind) });
                return error.Invalid;
            },
        };
        // A word of its own that starts with '-' would be read as an option.
        if (p.to != .flag) for (items.items) |item| if (item.len > 1 and item[0] == '-') {
            why.* = try std.fmt.allocPrint(a, "argument '{s}' of {s}: a value starting with '-' would read as an option", .{ p.name, tool.name });
            return error.Invalid;
        };
        switch (p.to) {
            .first => try first.appendSlice(a, items.items),
            .positional => try rest.appendSlice(a, items.items),
            .flag => |flag| {
                if (p.kind == .boolean) {
                    if (v.bool) try flags.append(a, flag);
                } else for (items.items) |item| try flags.appendSlice(a, &.{ flag, item });
            },
        }
    }
    return std.mem.concat(a, []const u8, &.{ first.items, tool.words, rest.items, flags.items });
}

/// `v` as command-line words, checked against `p`'s kind.
fn valuesOf(a: Allocator, p: Param, v: Value, out: *std.ArrayList([]const u8)) error{ OutOfMemory, Invalid }!void {
    switch (p.kind) {
        .string => {
            if (v != .string) return error.Invalid;
            try out.append(a, v.string);
        },
        .integer => switch (v) {
            .integer => |n| try out.append(a, try std.fmt.allocPrint(a, "{d}", .{n})),
            else => return error.Invalid,
        },
        .number => try out.append(a, try numberText(a, v)),
        .boolean => if (v != .bool) return error.Invalid,
        .strings => {
            if (v != .array) return error.Invalid;
            for (v.array.items) |item| {
                if (item != .string) return error.Invalid;
                try out.append(a, item.string);
            }
        },
        .choice => |names| {
            if (v != .string) return error.Invalid;
            for (names) |n| {
                if (std.mem.eql(u8, n, v.string)) break;
            } else return error.Invalid;
            try out.append(a, v.string);
        },
        .changes => {
            if (v != .object) return error.Invalid;
            var it = v.object.iterator();
            while (it.next()) |e| {
                const value = switch (e.value_ptr.*) {
                    .string => |t| t,
                    .bool => |b| if (b) "true" else "false",
                    else => try numberText(a, e.value_ptr.*),
                };
                try out.append(a, try std.fmt.allocPrint(a, "{s}={s}", .{ e.key_ptr.*, value }));
            }
        },
    }
}

fn numberText(a: Allocator, v: Value) error{ OutOfMemory, Invalid }![]const u8 {
    return switch (v) {
        .integer => |n| std.fmt.allocPrint(a, "{d}", .{n}),
        .float => |f| if (std.math.isFinite(f)) std.fmt.allocPrint(a, "{d}", .{f}) else error.Invalid,
        .number_string => |t| t,
        else => error.Invalid,
    };
}

fn kindText(k: Kind) []const u8 {
    return switch (k) {
        .string => "expected a string",
        .integer => "expected a whole number",
        .number => "expected a number",
        .boolean => "expected true or false",
        .strings => "expected a list of strings",
        .changes => "expected an object of parameter keys to values",
        .choice => "not one of the choices",
    };
}

fn listTools(_: void, jw: *std.json.Stringify) Writer.Error!void {
    try jw.beginObject();
    try jw.objectField("tools");
    try jw.beginArray();
    for (tools) |t| {
        const command = cli.commands.byName(t.command).?;
        try jw.beginObject();
        try jw.objectField("name");
        try jw.write(t.name);
        try jw.objectField("title");
        try jw.write(t.title);
        try jw.objectField("description");
        try jw.beginWriteRaw();
        try jw.writer.writeByte('"');
        try writeEscaped(jw.writer, command.summary);
        try jw.writer.writeAll(". ");
        try writeEscaped(jw.writer, command.description);
        if (t.note.len != 0) {
            try jw.writer.writeByte(' ');
            try writeEscaped(jw.writer, t.note);
        }
        try jw.writer.writeByte('"');
        jw.endWriteRaw();
        try jw.objectField("inputSchema");
        try jw.beginObject();
        try jw.objectField("type");
        try jw.write("object");
        try jw.objectField("properties");
        try jw.beginObject();
        for (t.params) |p| {
            try jw.objectField(p.name);
            try schemaOf(jw, p);
        }
        try jw.endObject();
        try jw.objectField("required");
        try jw.beginArray();
        for (t.params) |p| if (p.required) try jw.write(p.name);
        try jw.endArray();
        try jw.objectField("additionalProperties");
        try jw.write(false);
        try jw.endObject();
        try jw.objectField("annotations");
        try jw.write(.{ .title = t.title, .readOnlyHint = t.read_only, .destructiveHint = false, .idempotentHint = t.read_only, .openWorldHint = false });
        try jw.endObject();
    }
    try jw.endArray();
    try jw.endObject();
}

fn schemaOf(jw: *std.json.Stringify, p: Param) Writer.Error!void {
    try jw.beginObject();
    switch (p.kind) {
        .string => {
            try jw.objectField("type");
            try jw.write("string");
        },
        .integer => {
            try jw.objectField("type");
            try jw.write("integer");
        },
        .number => {
            try jw.objectField("type");
            try jw.write("number");
        },
        .boolean => {
            try jw.objectField("type");
            try jw.write("boolean");
        },
        .strings => {
            try jw.objectField("type");
            try jw.write("array");
            try jw.objectField("items");
            try jw.write(.{ .type = "string" });
        },
        .choice => |names| {
            try jw.objectField("type");
            try jw.write("string");
            try jw.objectField("enum");
            try jw.write(names);
        },
        .changes => {
            try jw.objectField("type");
            try jw.write("object");
            try jw.objectField("additionalProperties");
            try jw.write(.{ .type = [_][]const u8{ "number", "string", "boolean" } });
        },
    }
    try jw.objectField("description");
    try jw.beginWriteRaw();
    try jw.writer.writeByte('"');
    try writeEscaped(jw.writer, p.doc);
    if (p.kind == .changes) {
        // The keys come from the modules themselves.
        try jw.writer.writeAll(" Keys are module.field, or module:name.field for another instance of a repeatable module:");
        for (modules.infos) |m| for (m.fields) |f| {
            try jw.writer.print(" {s}.{s} (", .{ m.name, f.name });
            switch (f.kind) {
                .float => |r| {
                    try pipe.param.writeFloat(jw.writer, r.min);
                    try jw.writer.writeAll(" to ");
                    try pipe.param.writeFloat(jw.writer, r.max);
                    if (f.unit != .none) try jw.writer.print(" {t}", .{f.unit});
                },
                .boolean => try jw.writer.writeAll("true or false"),
                .choice => |c| for (c.names, 0..) |n, i| try jw.writer.print("{s}{s}", .{ if (i == 0) "" else " | ", n }),
            }
            try jw.writer.writeAll("): ");
            try writeEscaped(jw.writer, f.doc);
            try jw.writer.writeByte('.');
        };
    }
    try jw.writer.writeByte('"');
    jw.endWriteRaw();
    try jw.endObject();
}

/// `text` as the inside of a JSON string.
fn writeEscaped(w: *Writer, text: []const u8) Writer.Error!void {
    try std.json.Stringify.encodeJsonStringChars(text, .{}, w);
}

fn writeResult(out: *Writer, id: Value, comptime body: anytype, context: anytype) Writer.Error!void {
    var jw: std.json.Stringify = .{ .writer = out };
    try jw.beginObject();
    try jw.objectField("jsonrpc");
    try jw.write("2.0");
    try jw.objectField("id");
    try jw.write(id);
    try jw.objectField("result");
    try body(context, &jw);
    try jw.endObject();
    try out.writeByte('\n');
    try out.flush();
}

fn writeError(out: *Writer, id: Value, code: i32, message: []const u8) Writer.Error!void {
    var jw: std.json.Stringify = .{ .writer = out };
    try jw.write(.{ .jsonrpc = "2.0", .id = id, .@"error" = .{ .code = code, .message = message } });
    try out.writeByte('\n');
    try out.flush();
}

/// A tool that ran and failed: a result the agent reads, not a protocol error.
fn writeToolError(out: *Writer, id: Value, message: []const u8) Writer.Error!void {
    try writeResult(out, id, struct {
        fn write(m: []const u8, jw: *std.json.Stringify) Writer.Error!void {
            try jw.write(.{ .content = .{.{ .type = "text", .text = m }}, .isError = true });
        }
    }.write, message);
}

/// Serves requests from `in` until it ends.
pub fn serve(s: *Server, in: *std.Io.Reader, out: *Writer) (Writer.Error || error{ReadFailed})!void {
    var line: Writer.Allocating = .init(s.gpa);
    defer line.deinit();
    while (true) {
        line.clearRetainingCapacity();
        _ = in.streamDelimiterLimit(&line.writer, '\n', .limited(max_line)) catch |err| switch (err) {
            error.ReadFailed => return error.ReadFailed,
            error.WriteFailed => {
                // Out of memory for the line: skip it.
                _ = in.discardDelimiterInclusive('\n') catch return;
                try writeError(out, .null, -32603, "out of memory");
                continue;
            },
            error.StreamTooLong => {
                _ = in.discardDelimiterInclusive('\n') catch return;
                try writeError(out, .null, -32700, "request over 4 MiB");
                continue;
            },
        };
        // The newline, or the end of the input after a last line without one.
        _ = in.takeByte() catch |err| switch (err) {
            error.ReadFailed => return error.ReadFailed,
            error.EndOfStream => return s.handle(line.written(), out),
        };
        try s.handle(line.written(), out);
    }
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("testing.zig");

fn ask(s: *Server, line: []const u8) !std.json.Parsed(Value) {
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try s.handle(line, &out.writer);
    try testing.expect(std.mem.endsWith(u8, out.written(), "\n"));
    try testing.expectEqual(1, std.mem.count(u8, out.written(), "\n"));
    return std.json.parseFromSlice(Value, testing.allocator, out.written(), .{});
}

fn testServer() Server {
    return .{ .gpa = testing.allocator, .io = testing.io, .decoder = .in_process, .temp_dir = ".zig-cache/tmp" };
}

test "the protocol: initialize, ping, notifications, errors" {
    var s = testServer();
    {
        var r = try ask(&s, "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\"}}");
        defer r.deinit();
        const result = r.value.object.get("result").?.object;
        try testing.expectEqualStrings("2025-06-18", result.get("protocolVersion").?.string);
        try testing.expectEqualStrings("bayerz", result.get("serverInfo").?.object.get("name").?.string);
        try testing.expect(result.get("capabilities").?.object.get("tools") != null);
    }
    {
        // A version not known: the newest.
        var r = try ask(&s, "{\"jsonrpc\":\"2.0\",\"id\":\"a\",\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"1999-01-01\"}}");
        defer r.deinit();
        try testing.expectEqualStrings(protocol_versions[0], r.value.object.get("result").?.object.get("protocolVersion").?.string);
        try testing.expectEqualStrings("a", r.value.object.get("id").?.string);
    }
    {
        var r = try ask(&s, "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"ping\"}");
        defer r.deinit();
        try testing.expectEqual(0, r.value.object.get("result").?.object.count());
    }
    // Notifications, responses and blank lines get no answer.
    for ([_][]const u8{ "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}", "{\"jsonrpc\":\"2.0\",\"method\":\"nonsense\"}", "{\"jsonrpc\":\"2.0\",\"id\":3,\"result\":{}}", "", "  \r" }) |line| {
        var out: Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try s.handle(line, &out.writer);
        try testing.expectEqualStrings("", out.written());
    }
    for ([_]struct { line: []const u8, code: i64 }{
        .{ .line = "not json", .code = -32700 },
        .{ .line = "[{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}]", .code = -32600 },
        .{ .line = "42", .code = -32600 },
        .{ .line = "{\"jsonrpc\":\"1.0\",\"id\":1,\"method\":\"ping\"}", .code = -32600 },
        .{ .line = "{\"jsonrpc\":\"2.0\",\"id\":1.5,\"method\":\"ping\"}", .code = -32600 },
        .{ .line = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":3}", .code = -32600 },
        .{ .line = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/cal\"}", .code = -32601 },
        .{ .line = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":[]}", .code = -32602 },
        .{ .line = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"develop\"}}", .code = -32602 },
        .{ .line = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"info\",\"arguments\":[1]}}", .code = -32602 },
    }) |c| {
        var r = try ask(&s, c.line);
        defer r.deinit();
        try testing.expectEqual(c.code, r.value.object.get("error").?.object.get("code").?.integer);
    }
}

test "a tool that can write a file never says it is read-only" {
    for (tools) |t| {
        const writes = for (t.params) |p| {
            if (std.mem.eql(u8, p.name, "output")) break true;
        } else false;
        if (writes and t.read_only) {
            std.log.err("{s} writes a file but is read-only", .{t.name});
            return error.TestUnexpectedResult;
        }
    }
}

test "tools/list: every tool, its command's help, a schema from the modules" {
    var s = testServer();
    var r = try ask(&s, "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}");
    defer r.deinit();
    const list = r.value.object.get("result").?.object.get("tools").?.array.items;
    try testing.expectEqual(tools.len, list.len);
    for (list, tools) |t, want| {
        try testing.expectEqualStrings(want.name, t.object.get("name").?.string);
        try testing.expect(std.mem.startsWith(u8, t.object.get("description").?.string, cli.commands.byName(want.command).?.summary));
        const schema = t.object.get("inputSchema").?.object;
        try testing.expectEqualStrings("object", schema.get("type").?.string);
        try testing.expectEqual(want.params.len, schema.get("properties").?.object.count());
    }
    const edit_set = list[3].object.get("inputSchema").?.object.get("properties").?.object.get("changes").?.object;
    try testing.expect(std.mem.indexOf(u8, edit_set.get("description").?.string, "exposure.ev (-10 to 10 ev)") != null);
}

fn argvText(tool_name: []const u8, json: []const u8) ![]const u8 {
    const a = testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    const v = try std.json.parseFromSliceLeaky(Value, arena.allocator(), json, .{});
    var why: []const u8 = "";
    const argv = argvOf(arena.allocator(), toolByName(tool_name).?, v.object, &why) catch |err| switch (err) {
        error.Invalid => return a.dupe(u8, why),
        else => |e| return e,
    };
    return std.mem.join(a, " ", argv);
}

test "arguments become the command line, checked against the tool" {
    const cases = [_]struct { tool: []const u8, json: []const u8, want: []const u8 }{
        .{ .tool = "edit_set", .json = "{\"file\":\"a.orf\",\"changes\":{\"exposure.ev\":0.7,\"exposure:sky.ev\":-1},\"variant\":\"v\"}", .want = "--json edit a.orf set exposure.ev=0.7 exposure:sky.ev=-1 --variant v" },
        .{ .tool = "render", .json = "{\"files\":[\"a.orf\",\"b.orf\"],\"output\":\"out/\",\"size\":2000,\"set\":{\"exposure.ev\":1},\"no_sidecar\":true,\"backend\":\"cpu\"}", .want = "--json render a.orf b.orf -o out/ --size 2000 --set exposure.ev=1 --no-sidecar --backend cpu" },
        .{ .tool = "render", .json = "{\"files\":[\"a.orf\"],\"output\":\"a.png\",\"no_sidecar\":false}", .want = "--json render a.orf -o a.png" },
        .{ .tool = "render", .json = "{\"files\":[\"a.orf\"],\"output\":\"a.tif\",\"profile\":\"prophoto\"}", .want = "--json render a.orf -o a.tif --profile prophoto" },
        .{ .tool = "render", .json = "{\"files\":[\"a.orf\"],\"output\":\"a.jpg\",\"gps\":true}", .want = "--json render a.orf -o a.jpg --gps" },
        .{ .tool = "render", .json = "{\"files\":[\"a.orf\"],\"output\":\"a.jpg\",\"export_preset\":\"web\"}", .want = "--json render a.orf -o a.jpg --export-preset web" },
        .{ .tool = "compare", .json = "{\"file\":\"a.orf\",\"variants\":[\"x\",\"y\"],\"ignore\":[\"0,0,1,1\",\"2,2,3,3\"],\"threshold\":1.5}", .want = "--json compare a.orf x y --threshold 1.5 --ignore 0,0,1,1 --ignore 2,2,3,3" },
        .{ .tool = "variants", .json = "{\"file\":\"a.orf\",\"action\":\"create\",\"name\":\"punchy\",\"from\":\"default\"}", .want = "--json variant a.orf create punchy --from default" },
        .{ .tool = "edit_undo", .json = "{\"file\":\"a.orf\",\"steps\":2}", .want = "--json edit a.orf undo 2" },
        .{ .tool = "edit_pick_white", .json = "{\"file\":\"a.orf\",\"x\":0.4,\"y\":0.25,\"width\":0.1,\"height\":0.05}", .want = "--json edit a.orf pick-white 0.4 0.25 0.1 0.05" },
        .{ .tool = "edit_pick_white", .json = "{\"file\":\"a.orf\",\"instance\":\"white_balance:lamp\",\"x\":0.5,\"y\":0.5}", .want = "--json edit a.orf pick-white white_balance:lamp 0.5 0.5" },
        .{ .tool = "edit_auto_range", .json = "{\"file\":\"a.orf\",\"variant\":\"warm\"}", .want = "--json edit a.orf auto-range --variant warm" },
        .{ .tool = "modules", .json = "{}", .want = "--json modules" },
        .{ .tool = "tag", .json = "{\"file\":\"a.orf\",\"action\":\"add\",\"tags\":[\"clear\"]}", .want = "--json tag a.orf add clear" },
        .{ .tool = "tag", .json = "{\"file\":\"a.orf\",\"tags\":[\"clear\"]}", .want = "argument 'tags' of tag needs the argument 'action'" },
        .{ .tool = "variants", .json = "{\"file\":\"a.orf\",\"action\":null,\"name\":\"delete\"}", .want = "argument 'name' of variants needs the argument 'action'" },
        .{ .tool = "info", .json = "{}", .want = "info needs the argument 'file'" },
        .{ .tool = "info", .json = "{\"file\":\"a\",\"verbose\":true}", .want = "unknown argument 'verbose' for info" },
        .{ .tool = "render", .json = "{\"files\":\"a.orf\",\"output\":\"x\"}", .want = "argument 'files' of render: expected a list of strings" },
        .{ .tool = "render", .json = "{\"files\":[\"a\"],\"output\":\"x\",\"format\":\"gif\"}", .want = "argument 'format' of render: not one of the choices" },
        .{ .tool = "render", .json = "{\"files\":[\"a\"],\"output\":\"x\",\"size\":2.5}", .want = "argument 'size' of render: expected a whole number" },
        .{ .tool = "edit_set", .json = "{\"file\":\"a\",\"changes\":{\"exposure.ev\":[1]}}", .want = "argument 'changes' of edit_set: expected an object of parameter keys to values" },
        .{ .tool = "info", .json = "{\"file\":\"-o\"}", .want = "argument 'file' of info: a value starting with '-' would read as an option" },
        .{ .tool = "preset_apply", .json = "{\"preset\":\"look\",\"files\":[\"a.orf\",\"--force\"]}", .want = "argument 'files' of preset_apply: a value starting with '-' would read as an option" },
        .{ .tool = "preset_save", .json = "{\"name\":\"look\",\"file\":\"a.orf\",\"modules\":\"exposure\",\"force\":true}", .want = "--json preset save look a.orf --modules exposure --force" },
    };
    for (cases) |c| {
        const got = try argvText(c.tool, c.json);
        defer testing.allocator.free(got);
        try testing.expectEqualStrings(c.want, got);
    }
}

test "tools/call: edit, read back, look, and a failure the agent can read" {
    var f: cli_testing.Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    var s = testServer();
    var buf: [1024]u8 = undefined;
    {
        var r = try ask(&s, try std.fmt.bufPrint(&buf, "{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{{\"name\":\"edit_set\",\"arguments\":{{\"file\":\"{s}\",\"changes\":{{\"exposure.ev\":0.5}}}}}}}}", .{f.path}));
        defer r.deinit();
        const result = r.value.object.get("result").?.object;
        try testing.expect(!result.get("isError").?.bool);
        try testing.expectEqualStrings("exposure.ev=0.5", result.get("structuredContent").?.object.get("changes").?.array.items[0].string);
    }
    {
        var r = try ask(&s, try std.fmt.bufPrint(&buf, "{{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{{\"name\":\"get\",\"arguments\":{{\"file\":\"{s}\",\"keys\":[\"exposure.ev\"]}}}}}}", .{f.path}));
        defer r.deinit();
        const instances = r.value.object.get("result").?.object.get("structuredContent").?.object.get("instances").?.array.items;
        try testing.expectEqual(1, instances.len);
    }
    {
        var r = try ask(&s, try std.fmt.bufPrint(&buf, "{{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{{\"name\":\"preview\",\"arguments\":{{\"file\":\"{s}\",\"backend\":\"cpu\"}}}}}}", .{f.path}));
        defer r.deinit();
        const content = r.value.object.get("result").?.object.get("content").?.array.items;
        try testing.expectEqualStrings("image", content[0].object.get("type").?.string);
        try testing.expectEqualStrings("image/jpeg", content[0].object.get("mimeType").?.string);
        var jpeg: [8]u8 = undefined;
        try std.base64.standard.Decoder.decode(&jpeg, content[0].object.get("data").?.string[0..8]);
        try testing.expect(std.mem.startsWith(u8, &jpeg, "\xff\xd8\xff"));
        // The passing file is gone.
        const written = r.value.object.get("result").?.object.get("structuredContent").?.object.get("output").?.string;
        try testing.expectError(error.FileNotFound, std.Io.Dir.cwd().access(testing.io, written, .{}));
    }
    {
        var r = try ask(&s, try std.fmt.bufPrint(&buf, "{{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{{\"name\":\"edit_set\",\"arguments\":{{\"file\":\"{s}\",\"changes\":{{\"exposure.ev\":11}}}}}}}}", .{f.path}));
        defer r.deinit();
        const result = r.value.object.get("result").?.object;
        try testing.expect(result.get("isError").?.bool);
        try testing.expectEqualStrings("edit set exposure.ev=11: out of range", result.get("content").?.array.items[0].object.get("text").?.string);
    }
}

test "serve: one answer per request line, the last one without a newline, a line too long" {
    var s = testServer();
    const long = try testing.allocator.alloc(u8, max_line + 10);
    defer testing.allocator.free(long);
    @memset(long, 'x');
    const input = try std.mem.concat(testing.allocator, u8, &.{
        "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}\n",
        "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n",
        long,
        "\n{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}",
    });
    defer testing.allocator.free(input);
    var in: std.Io.Reader = .fixed(input);
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try serve(&s, &in, &out.writer);
    var lines = std.mem.tokenizeScalar(u8, out.written(), '\n');
    try cli_testing.expectContains(lines.next().?, "\"id\":1,\"result\":{}");
    try cli_testing.expectContains(lines.next().?, "request over 4 MiB");
    try cli_testing.expectContains(lines.next().?, "\"id\":2,\"result\":{}");
    try testing.expectEqual(null, lines.next());
}

fn handleOne(a: Allocator, bytes: []const u8) !void {
    var s: Server = .{ .gpa = a, .io = testing.io, .decoder = .in_process, .temp_dir = ".zig-cache/tmp" };
    var out: Writer.Allocating = .init(a);
    defer out.deinit();
    s.handle(bytes, &out.writer) catch |err| switch (err) {
        error.WriteFailed => return error.OutOfMemory,
    };
    // Nothing, or one line of JSON.
    const text = out.written();
    if (text.len == 0) return;
    if (std.mem.count(u8, text, "\n") != 1 or text[text.len - 1] != '\n') @panic("not one line");
    if (!try std.json.validate(a, text)) @panic("not JSON");
}

test "fuzz requests" {
    try core.testing.fuzzParser(handleOne, &.{
        "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\"}}",
        "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}",
        "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"modules\",\"arguments\":{}}}",
        "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"edit_set\",\"arguments\":{\"file\":\"/nonexistent\",\"changes\":{\"exposure.ev\":1}}}}",
        "{\"jsonrpc\":\"2.0\",\"method\":\"ping\"}",
    });
}

test "out of memory anywhere in a request: an answer, no leak" {
    for ([_][]const u8{
        "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}",
        "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"modules\",\"arguments\":{}}}",
        "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"get\",\"arguments\":{\"file\":\"/nonexistent\"}}}",
    }) |line| {
        var fail_index: usize = 0;
        while (true) : (fail_index += 1) {
            var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = fail_index });
            var s: Server = .{ .gpa = failing.allocator(), .io = testing.io, .decoder = .in_process, .temp_dir = ".zig-cache/tmp" };
            var out: Writer.Allocating = .init(testing.allocator);
            defer out.deinit();
            try s.handle(line, &out.writer);
            try testing.expect(try std.json.validate(testing.allocator, out.written()));
            if (!failing.has_induced_failure) break;
        }
    }
}
