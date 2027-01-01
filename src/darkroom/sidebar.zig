//! The darkroom's one sidebar: the histogram on top, then the modules and the history (its own
//! file) as two tabs. The modules are listed in the order the picture goes through them, under the
//! heading of their section, each made from what
//! it declares: its switch in the header (none for one always on), a slider for a number, a
//! switch for a yes or no, side by side choices for an enum of two or three, a dropdown for
//! more; "advanced" parameters folded under their own header. Each instance of a repeatable
//! module is listed on its own; one the edit lacks shows its defaults, switched off, and is
//! added by the first change. The ↺ in a header puts the instance's values back to their
//! defaults (its switch and mask kept), a double click on a slider that value alone; each is one
//! change of the history, as is a turn of the wheel over a slider. The white balance has a picker: a click or a dragged area of the
//! photo taken as neutral; while it follows a preset, its temperature and tint show that
//! preset's light, and moving one starts from there. A module whose parameters are grouped
//! (AgX: input range, curve, look) shows each group under its name, with its own "advanced";
//! AgX's input range reads its white and black from the photo ("Auto range") and says how the
//! highlights are rebuilt, a row that leads to their module.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const raw = @import("bz_raw");
const core = @import("bz_core");
const ModulePresets = @import("bz_edit").ModulePresets;
const Facts = @import("bz_describe").Facts;
const kernels = @import("bz_kernels");
const Document = @import("Document.zig");
const own_presets = @import("own_presets.zig");
const words = @import("words.zig");
const history = @import("history.zig");
const info_tab = @import("info.zig");
const masks_tab = @import("masks.zig");
const retouch_ui = @import("retouch.zig");
pub const Info = info_tab.Info;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;
const cv = bz_ui.canvas;
const ranges = bz_ui.ranges;

/// The scope atop the sidebar: which one, and the counts of the edit's preview once developed.
pub const Scope = struct {
    kind: *bz_ui.scopes.Kind,
    data: ?*const bz_ui.scopes.Data,
};

/// The edit copied, kept by the program for every photo.
pub const Clipboard = history.Clipboard;

pub const scope_height = 120;

const Preset = modules.white_balance.Preset;
const Picked = modules.white_balance.Picked;

/// The light of each white balance preset in one photo, as the sliders take it: what the
/// temperature and tint show while an instance follows that preset. Null where the photo
/// cannot say (no colour matrix); `custom` is the instance's own.
pub const Lights = std.EnumArray(Preset, ?Picked);

/// The camera's own exposure in `image`: the picture's own while the edit lacks it, where its
/// slider starts and returns.
pub fn cameraEv(image: raw.SensorImage) f32 {
    return std.math.clamp(@as(f32, @floatCast(image.color.baseline_exposure)), -10, 10);
}

/// The lights of `image`'s presets: once per photo (auto reads its samples).
pub fn lightsOf(gpa: Allocator, image: raw.SensorImage) Allocator.Error!Lights {
    var out: Lights = .initFill(null);
    for (std.enums.values(Preset)) |p| {
        if (p == .custom) continue;
        const tt = try kernels.white_point.temperatureTintOf(gpa, image, modules.plan.whiteOf(.{ .preset = p })) orelse continue;
        out.set(p, modules.white_balance.pickedOf(tt.kelvin, tt.tint));
    }
    return out;
}

/// What a RAW file holds.
pub const Holds = enum {
    bayer,
    xtrans,
    /// Pixels of three colours: demosaiced before (linear raw).
    pixels,
    /// Pixels of one value: a monochrome sensor.
    grey,

    pub fn of(image: raw.SensorImage) Holds {
        if (image.isGrey()) return .grey;
        const cfa = image.cfa orelse return .pixels;
        return if (cfa.xtransPhase() != null) .xtrans else .bayer;
    }

    /// Whether there are photosites behind colour filters.
    fn mosaic(h: Holds) bool {
        return h == .bayer or h == .xtrans;
    }

    /// Why module `id` does nothing on such a photo; null: it works.
    fn idle(h: Holds, id: modules.Id) ?Str {
        return switch (id) {
            .denoise => if (h.mosaic()) null else .linear_no_denoise,
            .white_balance => if (h == .grey) .grey_no_white_balance else null,
            else => null,
        };
    }
};

/// What the sidebar keeps from frame to frame.
pub const Sidebar = struct {
    /// 0: the modules; 1: the history; 2: the file's info; 3: the masks (shown second).
    tab: usize = 0,
    /// The categories listed (all, or one).
    filter: Filter = .all,
    /// Each layer's category written after its name.
    tags: bool = false,
    /// The DEVELOP group unfolded.
    develop_open: bool = true,
    /// "+ Add a masked adjustment": the module chosen, its starts offered next.
    adding: ?modules.Id = null,
    /// A control of the sidebar is held (a slider dragged): the photo follows it as it moves,
    /// and the change is recorded once it is let go. The program clears it before each frame.
    held: bool = false,
    /// The white balance instance whose picker last marked the photo.
    picker: ?Key = null,
    /// What its last pick said, shown under its button.
    note: ?Str = null,
    /// AgX's "Auto range" was pressed: the program reads the photo (`auto_range` holds the
    /// instance) and clears it.
    auto_range: ?Key = null,
    /// What the last auto range said, shown under its button.
    range_note: ?Str = null,
    /// How much of the photo each masked denoise takes (read on the developing lane).
    shares: Shares = .{},
    /// A module to bring into view: its section and itself opened, the list scrolled to it.
    goto: ?modules.Id = null,
    /// One module open at a time (Settings; the program sets it each frame): opening one
    /// closes the one open, which is in focus while the others step back.
    accordion: bool = true,
    /// The open module, and one opened beside it with Shift.
    focus: ?Key = null,
    beside: ?Key = null,
    /// The open module was listed in the last frame (the others step back only then).
    focus_seen: bool = false,
    /// A module just put in focus, brought to the top of the list over the next frames
    /// (laid out anew, its place moves once the one closed above it is gone).
    bring: ?Key = null,
    bring_frames: u8 = 0,
    /// How far on its way there the list is.
    bring_glide: bz_ui.motion.Glide = .{},
    /// The photo's presets' lights (`lightsOf`).
    lights: Lights = .initFill(null),
    /// The photo's own exposure as its camera gives it (`cameraEv`).
    camera_ev: f32 = 0,
    /// What the camera recorded of its lens (the Lens row says so).
    lens: raw.SensorImage.Lens = .{},
    /// Whether the file maps its falloff point by point too (a DNG's gain maps).
    shaded: bool = false,
    /// What the file holds: the rows of what works on photosites say when there are none.
    holds: Holds = .bayer,
    /// The changes made by this frame's controls, for `apply` once the sidebar is drawn: the
    /// document is only read while it is (a change replaces the edit being listed).
    changes: [max_changes]Queued = undefined,
    count: u8 = 0,
    /// A mask changed by this frame's controls (`apply` makes it after the other changes).
    mask: ?QueuedMask = null,
    /// The instance whose mask the header's icon or M last named: shown over the photo while
    /// `show_mask`, and while one of its ranges is dragged (`peek_mask`, set each frame).
    mask_key: ?Key = null,
    show_mask: bool = false,
    /// `mask_key`'s layer was open last frame (its row, or its mask panel): closed, its mask
    /// is no longer shown.
    mask_layer_open: bool = false,
    peek_mask: bool = false,
    /// The instance whose mask picker last marked the photo, and what it said.
    mask_picker: ?Key = null,
    mask_note: ?Str = null,
    /// The instance whose mask is being saved under a name, and the name typed.
    naming: ?Key = null,
    typed: w.Edit = .{},
    focus_name: bool = false,
    /// A mask to save under a name, then used by its instance (`apply`).
    save_named: ?SaveNamed = null,
    /// A module's preset chosen this frame (`apply` sets its values, as one change).
    preset: ?QueuedPreset = null,
    /// The person's own presets, the program's (null: none offered), and the one chosen this
    /// frame, `apply`'s as `preset`.
    own: ?*own_presets.State = null,
    own_preset: ?QueuedOwn = null,
    /// The layer being renamed, and the name typed.
    renaming: ?Key = null,
    label_typed: w.Edit = .{},
    label_focus: bool = false,
    /// F2 was pressed: the layer in focus (or last touched) is renamed in the next frame.
    rename_asked: bool = false,
    /// The modules whose layers the edit's variant shows gathered (read from it each frame).
    grouped: Groups = .empty,
    /// The groups opened, for the session.
    groups_open: Groups = .empty,
    /// A module's layers gathered or spread this frame (`apply` keeps it with the variant).
    group: ?QueuedGroup = null,
    /// The layer last opened or touched: Ctrl+G and F2 act on it while none is in focus.
    last_layer: ?Key = null,
    /// The masks' thumbnails, read on the developing lane.
    thumbs: Thumbs = .{},
    /// The colour equalizer: the curve the graph and the photo change (hue, saturation,
    /// brightness), and the node chosen on it.
    ceq_curve: usize = 1,
    ceq_node: ?usize = null,
    /// The equalizer whose "Adjust on the photo" is on, and the node a press on the photo took.
    ceq_adjuster: ?Key = null,
    ceq_drag: ?CeqDrag = null,
    /// The hue last pressed on the photo, marked on the graph; what the press said.
    ceq_marker: ?f32 = null,
    ceq_note: ?Str = null,
    /// An equalizer's body was drawn this frame (its adjusting stops when none is).
    ceq_seen: bool = false,
    /// Colour grading: the zone whose wheel is chosen; the grading whose "Grade on the photo"
    /// is on, the drag a press on the photo began, what the press said; a zone shown while a
    /// ribbon edge is held (set each frame).
    cg_zone: usize = 0,
    cg_grader: ?Key = null,
    cg_drag: ?CgDrag = null,
    cg_note: ?Str = null,
    cg_seen: bool = false,
    cg_peek: ?modules.colour_grading.Zone = null,
    cg_peek_key: ?Key = null,
    /// Black and white: the layer whose "Adjust on the photo" is on, the drag a press on the
    /// photo began, what the press said, whether its body was drawn this frame; the colour
    /// chosen on the strip; the layer whose looks are wanted (set each frame its body is drawn)
    /// and the looks' pictures, read on the developing lane.
    bw_adjuster: ?Key = null,
    bw_drag: ?BwDrag = null,
    bw_note: ?Str = null,
    bw_seen: bool = false,
    bw_colour: ?usize = null,
    bw_wanted: ?Key = null,
    looks: LookThumbs = .{},
    /// Colour grading's Match: whether the camera's JPEG can be had, and the other photos open
    /// with a picture to measure (the program sets both each frame); a match asked this frame
    /// (the program measures, and clears it); the grading being measured, and the one the
    /// last note is about, with what it said.
    match_camera: bool = false,
    match_photos: [max_match_photos]MatchPhoto = undefined,
    match_photos_len: u8 = 0,
    match: ?MatchAsk = null,
    match_busy: ?Key = null,
    match_note: ?Str = null,
    match_note_key: ?Key = null,
    /// An instance's parameters changed together this frame (a node, a look): `apply` shows
    /// them, and records them unless `record` is false (a drag goes on).
    params: ?QueuedParams = null,
    /// The layer a tool of the bar edits on the photo (a graduated density): its guide is laid
    /// over the photo, its strip floats over it.
    tool: ?Key = null,
    /// What the bar or a key asked of the tool this frame (`apply` does it).
    tool_ask: ?ToolAsk = null,
    /// Retouching on the photo (Q): spots placed, picked and moved there.
    retouching: bool = false,
    /// The spot chosen, by its place among retouching's spots.
    spot: ?usize = null,
    /// How the next spot fills, and a disc's radius (a fraction of the longer side).
    spot_mode: pipe.retouch.Mode = .heal,
    spot_radius: f32 = 0.01,
    /// What a spot's controls asked this frame (`apply` does it).
    spot_ask: ?retouch_ui.Ask = null,
    /// A spot's slider held: its value.
    spot_hold: ?retouch_ui.Hold = null,
    /// A new spot to find a source for (taken by the developing lane), then one being found.
    spot_pending: ?retouch_ui.Pending = null,
    spot_busy: bool = false,
    /// Why the last spot was not added.
    spot_note: ?Str = null,
    /// The crop tool is on (the photo shown whole and turned, the kept part drawn over it):
    /// moving the kept part, or drawing a line to level along.
    cropping: ?CropMode = null,
    /// The lines over the kept part while a side is dragged.
    crop_grid: cv.CropGrid = .thirds,
    /// The photo's upright size, uncropped.
    photo: [2]u32 = .{ 0, 0 },
    /// What the History tab, or a key of the edit, asked this frame.
    action: ?history.Action = null,
    /// What a key of the same frame asks, done first.
    key_action: ?history.Action = null,
    history: history.State = .{},
    /// The instance whose mask the panel showed in the last frame: the bar's tools
    /// draw its shapes.
    mask_open: ?Key = null,
    mask_open_next: ?Key = null,
    /// The shape edited on the photo: its guide is laid over it.
    shape: ?ShapeAt = null,
    /// What the bar, a key or the mask panel asked of the shapes this frame (`apply` does it).
    shape_ask: ?ShapeAsk = null,
    /// New shapes take away from the mask instead of adding to it.
    shape_subtract: bool = false,
    /// A shape is being dragged on the photo: its mask shown in yellow meanwhile.
    shape_peek: bool = false,
    /// The shape dragged now has moved since the press.
    shape_moved: bool = false,
    /// A path being drawn on the open mask (not in it until closed).
    drawing: ?Drawing = null,
    /// The path's feather slider on the strip was held in the last frame.
    held_path_feather: bool = false,
    /// The node of the edited path whose handles show.
    path_node: ?u8 = null,
    /// The layer whose mask the mask panel beside the sidebar shows; null: the panel closed.
    panel: ?Key = null,
    /// The panel's layer, once its row was drawn open: that row folded closes the panel.
    panel_row: ?Key = null,
    /// The panel's layer row drawn this frame: whether open.
    panel_row_now: ?bool = null,
    /// The Masks tab: the named mask unfolded; one being renamed, and the name typed; one whose
    /// deletion asks first.
    masks_open: ?Document.Name = null,
    mask_renaming: ?Document.Name = null,
    mask_typed: w.Edit = .{},
    mask_rename_focus: bool = false,
    mask_deleting: ?Document.Name = null,
    /// What the Masks tab or the panel asked of the named masks this frame (`apply` does it).
    mask_ask: ?MaskAsk = null,

    pub const max_changes = 8;

    /// A named mask renamed, copied under the next free name, deleted (each layer using it
    /// keeps a copy), or copied for one layer only.
    pub const MaskAsk = union(enum) {
        rename: struct { name: Document.Name, to: Document.Name },
        duplicate: Document.Name,
        delete: Document.Name,
        detach: struct { key: Key, name: Document.Name },
    };

    /// Before the frame's panel and sidebar: what they set while drawn starts over.
    pub fn beginFrame(s: *Sidebar) void {
        s.peek_mask = false;
        s.mask_open_next = null;
        s.panel_row_now = null;
    }

    /// The mask panel opened on layer `key` (null: closed).
    pub fn openPanel(s: *Sidebar, key: ?Key) void {
        s.panel = key;
        if (key) |k| s.mask_key = k;
    }

    /// The layer the mask panel shows, if it still can: a masked adjustment of the edit. With
    /// one module open at a time it follows the module put in focus (closing on one without a
    /// mask).
    pub fn panelLayer(s: *Sidebar, doc: *const Document) ?Key {
        const key = s.panel orelse return null;
        if (s.accordion) if (s.focus) |f| if (!f.eql(key)) {
            s.panel = if (maskable(doc, f)) f else null;
        };
        const k = s.panel orelse return null;
        if (!maskable(doc, k)) {
            // A layer being added stays asked for.
            if (s.mask) |q| if (q.key.eql(k)) return null;
            s.panel = null;
            return null;
        }
        return k;
    }

    /// Mask `m` of layer `key` queued: into the named mask the layer is made of, when it is
    /// (`namedOnly`), else the layer's own.
    pub fn queueMaskFor(s: *Sidebar, doc: *const Document, key: Key, m: Parametric, record: bool) void {
        s.queueMask(doc, key, m, record);
    }

    fn queueMask(s: *Sidebar, doc: *const Document, key: Key, m: Parametric, record: bool) void {
        const into: ?Document.Name = if (layerOf(doc, key)) |inst| (if (namedOnly(inst.*)) |n| Document.Name.of(n) else null) else null;
        s.mask = .{ .key = key, .mask = m, .record = record, .into = into };
    }

    /// A shape of a mask: the instance, its place among the shapes.
    pub const ShapeAt = struct { key: Key, index: u8 };
    pub const ShapeAsk = union(enum) {
        /// A gradient or an ellipse added; a path begun (drawn on the photo first).
        add: Parametric.Shape.Kind,
        select: u8,
        remove: u8,
        /// Taking away (or adding): the shape edited and the next ones.
        subtract: bool,
        done,
        /// The path drawn: its last node taken back, closed (three nodes or more), given up.
        draw_back,
        draw_close,
        draw_cancel,
        /// The edited path's chosen node taken out.
        remove_node,
        /// The edited path's feather (a fraction of the longer side), recorded unless held.
        path_feather: struct { value: f32, held: bool },
    };
    /// A path being drawn: on which mask, as far as it goes.
    pub const Drawing = struct { key: Key, guide: cv.PathGuide };

    /// The mask of instance `key` as the next develop will have it: the change queued this
    /// frame, else the edit's (null when the panel cannot show it).
    fn maskNow(s: *const Sidebar, doc: *const Document, key: Key) ?Parametric {
        if (s.mask) |q| if (q.key.eql(key)) return q.mask;
        const inst = layerOf(doc, key) orelse return null;
        return editedMask(doc, inst.*);
    }

    /// The mask whose shapes the bar and the keys draw: the panel's, unless its layer
    /// has a tool of its own (a graduated density, a vignette) and no shape is edited.
    pub fn maskBar(s: *const Sidebar) ?Key {
        const key = s.mask_open orelse return null;
        if (s.shape != null or s.drawing != null) return key;
        const k = modules.Edit.parseKey(key.slice(), null) catch return null;
        return if (isTool(k.module)) null else key;
    }

    /// The shape edited on the photo, if its mask is in the panel and it is in the mask.
    pub fn shapeOn(s: *const Sidebar, doc: *const Document) ?struct { key: Key, index: u8, mask: Parametric } {
        const at = s.shape orelse return null;
        const open = s.mask_open orelse return null;
        if (!open.eql(at.key)) return null;
        const m = s.maskNow(doc, at.key) orelse return null;
        if (at.index >= m.shape_len) return null;
        return .{ .key = at.key, .index = at.index, .mask = m };
    }

    /// The pins of the open mask's other shapes (fractions of the whole photo), and the shape
    /// each stands for.
    pub fn shapePins(s: *const Sidebar, doc: *const Document, at: *[cv.max_pins][2]f64, index: *[cv.max_pins]u8) usize {
        const key = s.mask_open orelse return 0;
        const m = s.maskNow(doc, key) orelse return 0;
        const chosen: ?u8 = if (s.shapeOn(doc)) |on| on.index else null;
        var len: usize = 0;
        for (m.shapeSlice(), 0..) |sh, i| {
            if (chosen == @as(u8, @intCast(i)) or len == cv.max_pins) continue;
            at[len] = sh.centre();
            index[len] = @intCast(i);
            len += 1;
        }
        return len;
    }

    /// What `ask` wants of the open mask's shapes, on `doc`.
    fn askShape(s: *Sidebar, doc: *const Document, ask: ShapeAsk) void {
        switch (ask) {
            .done => {
                s.shape = null;
                s.drawing = null;
                s.path_node = null;
                return;
            },
            .draw_cancel => {
                s.drawing = null;
                return;
            },
            .draw_back => {
                if (s.drawing) |*d| {
                    if (d.guide.len > 0) d.guide.len -= 1;
                }
                return;
            },
            .draw_close => {
                const d = s.drawing orelse return;
                if (d.guide.len < pipe.mask.Path.min_nodes) return;
                var g = d.guide;
                g.drawing = false;
                s.finishPath(doc, g);
                return;
            },
            else => {},
        }
        if (ask == .subtract) s.shape_subtract = ask.subtract;
        const key = s.mask_open orelse return;
        var m = s.maskNow(doc, key) orelse return;
        switch (ask) {
            .add => |kind| {
                if (m.shape_len == Parametric.max_shapes) return;
                // One thing on the photo at a time.
                s.tool = null;
                s.cropping = null;
                s.path_node = null;
                if (kind == .path) {
                    s.shape = null;
                    s.drawing = .{ .key = key, .guide = .{ .drawing = true } };
                    return;
                }
                s.drawing = null;
                if (!m.addShape(.start(kind, s.shape_subtract))) return;
                s.shape = .{ .key = key, .index = m.shape_len - 1 };
            },
            .select => |i| {
                if (i >= m.shape_len) return;
                s.shape = .{ .key = key, .index = i };
                s.shape_subtract = m.shapes[i].subtract;
                s.tool = null;
                s.cropping = null;
                s.drawing = null;
                s.path_node = null;
                return;
            },
            .remove_node => {
                const on = s.shapeOn(doc) orelse return;
                const i = s.path_node orelse return;
                switch (m.shapes[on.index].form) {
                    .path => |*pa| if (!pa.removeNode(i)) return,
                    else => return,
                }
                s.path_node = null;
            },
            .path_feather => |pf| {
                const on = s.shapeOn(doc) orelse return;
                switch (m.shapes[on.index].form) {
                    .path => |*pa| {
                        const v = pathFeather(pf.value);
                        if (pa.feather == v and !pf.held) {
                            // Let go where it was: recorded as it is.
                        } else if (pa.feather == v) return;
                        pa.feather = v;
                    },
                    else => return,
                }
                if (pf.held) s.held = true;
                s.queueMask(doc, key, m, !pf.held);
                s.mask_key = key;
                s.shape_peek = pf.held;
                return;
            },
            .remove => |i| {
                if (i >= m.shape_len) return;
                m.removeShape(i);
                if (s.shape) |*at| if (at.key.eql(key)) {
                    if (at.index == i) s.shape = null else if (at.index > i) at.index -= 1;
                };
                s.path_node = null;
            },
            .subtract => |sub| {
                const on = s.shapeOn(doc) orelse return;
                if (m.shapes[on.index].subtract == sub) return;
                m.shapes[on.index].subtract = sub;
            },
            .done, .draw_back, .draw_close, .draw_cancel => unreachable,
        }
        s.queueMask(doc, key, m, true);
        s.mask_key = key;
    }

    /// The path drawn, closed as `g`, added to its mask and edited.
    fn finishPath(s: *Sidebar, doc: *const Document, g: cv.PathGuide) void {
        const d = s.drawing orelse return;
        s.drawing = null;
        var m = s.maskNow(doc, d.key) orelse return;
        const sh = shapeFromGuide(.{ .path = g }, .{ .subtract = s.shape_subtract, .form = .{ .path = .{} } }, s.photo);
        if (sh.form.path.len < pipe.mask.Path.min_nodes) return;
        // A path the mask refuses (its points on one line) is let go.
        if (pipe.mask.problem(&.{.{ .op = .add, .source = sh.source() }}, false) != null) return;
        if (!m.addShape(sh)) return;
        s.shape = .{ .key = d.key, .index = m.shape_len - 1 };
        s.path_node = null;
        s.queueMask(doc, d.key, m, true);
        s.mask_key = d.key;
    }

    /// A tool of the bar (by its module): on (the layer of its kind last added, or a new one
    /// when none) or off, a new layer; or the tool put away.
    pub const ToolAsk = union(enum) { toggle: modules.Id, new: modules.Id, done, level, retouch };

    pub const CropMode = enum { frame, level };
    pub const max_match_photos = 12;

    /// Another photo open, to match a grading to: its tab, and its name (the photo's).
    pub const MatchPhoto = struct { tab: u64, name: []const u8 };
    pub const MatchFrom = union(enum) { camera, photo: u64 };
    pub const MatchAsk = struct { key: Key, from: MatchFrom };

    /// A module's header asked to open or close (`accordion`); `open` as it was.
    pub fn fold(s: *Sidebar, asked_key: Key, ask: w.Fold, open: bool) void {
        const key = shownAs(asked_key);
        if (open) {
            if (s.beside != null and s.beside.?.eql(key)) {
                s.beside = null;
            } else {
                s.focus = s.beside;
                s.beside = null;
            }
            return;
        }
        if (ask == .beside and s.focus != null) {
            s.beside = key;
            return;
        }
        if (s.tool) |tk| if (!tk.eql(key)) {
            s.tool = null;
        };
        s.focus = key;
        s.beside = null;
        s.bringTo(key);
    }

    /// The layer list scrolled to `key`'s row.
    pub fn bringTo(s: *Sidebar, key: Key) void {
        s.bring = key;
        s.bring_frames = 3;
        s.bring_glide = .{};
    }

    /// `key` is open (`accordion`).
    pub fn opened(s: *const Sidebar, asked_key: Key) bool {
        const key = shownAs(asked_key);
        if (s.focus) |f| if (f.eql(key)) return true;
        if (s.beside) |b| if (b.eql(key)) return true;
        return false;
    }

    pub const Queued = struct {
        change: Document.Change,
        /// Recorded at once; else only shown, a control still held.
        record: bool,
        /// The instance named by the change's key back to its defaults (`Document.reset`).
        reset: bool = false,
        /// The instance named by the change's key taken out (`Document.remove`).
        remove: bool = false,
    };

    pub const SaveNamed = struct {
        key: Key,
        name: Document.Name,
        mask: Parametric,
    };

    pub const QueuedPreset = struct {
        key: Key,
        level: modules.Level,
    };

    pub const QueuedOwn = struct {
        key: Key,
        preset: ModulePresets.Preset,
    };

    pub const QueuedParams = struct {
        key: Key,
        /// The history entry's name: a look's, or `curves_entry`.
        name: []const u8,
        params: modules.Params,
        record: bool,
    };

    /// A node of an equalizer moved by a drag on the photo: its curve, its hue, its width, and
    /// its value when the press came.
    pub const CeqDrag = struct {
        key: Key,
        curve: modules.colour_equalizer.Curve,
        node: usize,
        at: f32,
        width: f32,
        start: f32,
    };

    /// A zone of a grading changed by a drag on the photo: its values when the press came.
    pub const CgDrag = struct {
        key: Key,
        zone: modules.colour_grading.Zone,
        saturation: f32,
        brilliance: f32,
    };

    /// Two colours of a black and white moved by a drag on the photo: each moves by its share
    /// of the hue pressed (the nearer one fully), from its value when the press came.
    pub const BwDrag = struct {
        key: Key,
        colours: [2]modules.black_white.Colour,
        weights: [2]f32,
        start: [2]f32,
    };

    pub const QueuedGroup = struct {
        id: modules.Id,
        on: bool,
    };

    /// The layer Ctrl+G and F2 act on: the one in focus, else the one last touched.
    fn target(s: *const Sidebar) ?Key {
        return s.focus orelse s.last_layer;
    }

    /// Instance `key`'s name typed anew, starting from `shown`.
    fn startRename(s: *Sidebar, key: Key, shown: []const u8) void {
        s.renaming = key;
        s.label_typed = .{};
        s.label_typed.set(shown);
        s.label_focus = true;
    }

    pub const QueuedMask = struct {
        key: Key,
        mask: Parametric,
        record: bool,
        /// The named mask the layer is made of, changed in its place (its users with it); the
        /// layer's opacity stays the layer's.
        into: ?Document.Name = null,
    };

    /// The defaults of module `id`'s instance called `name` in this photo: the picture's own
    /// exposure starts from the camera's.
    pub fn defaultsOf(s: *const Sidebar, id: modules.Id, name: []const u8) modules.Params {
        var p = modules.defaults(id);
        if (id == .exposure and name.len == 0) p.exposure.ev = s.camera_ev;
        return p;
    }

    /// Instance `key` back to its defaults, queued.
    fn queueReset(s: *Sidebar, key: []const u8) void {
        if (s.count == max_changes) return;
        const change = Document.Change.init(key, "") catch return;
        s.changes[s.count] = .{ .change = change, .record = true, .reset = true };
        s.count += 1;
    }

    /// Instance `key` taken out, queued.
    fn queueRemove(s: *Sidebar, key: []const u8) void {
        if (s.count == max_changes) return;
        const change = Document.Change.init(key, "") catch return;
        s.changes[s.count] = .{ .change = change, .record = true, .remove = true };
        s.count += 1;
    }

    /// `KEY.field=value`, queued.
    fn queue(s: *Sidebar, key: []const u8, field_name: []const u8, value: []const u8, record: bool) void {
        if (s.count == max_changes) return;
        var buf: [Document.Change.max_text]u8 = undefined;
        const full = std.fmt.bufPrint(&buf, "{s}.{s}", .{ key, field_name }) catch return;
        const change = Document.Change.init(full, value) catch return;
        s.changes[s.count] = .{ .change = change, .record = record };
        s.count += 1;
    }

    /// Makes the queued changes to `doc`, in order: shown, and recorded unless a control is
    /// still held. A change the edit refuses (locked, a value out of range) is dropped and the
    /// control goes back to the edit's value.
    /// `clip` holds the edit copied, for every photo. A tool or shape asked for (a key, a
    /// button anywhere) changes what this frame drew: `ui` is asked for the next.
    pub fn apply(s: *Sidebar, ui: *Ui, doc: *Document, clip: *history.Clipboard) Allocator.Error!void {
        defer s.count = 0;
        if (s.tool_ask) |ask| {
            s.tool_ask = null;
            s.askTool(doc, ask);
            ui.requestFrame();
        }
        if (s.spot_ask) |ask| {
            s.spot_ask = null;
            try retouch_ui.apply(s, doc, ask);
            ui.requestFrame();
        }
        if (s.shape_ask) |ask| {
            s.shape_ask = null;
            s.askShape(doc, ask);
            // A feather held changes the mask (developed, then shown): no frame of its own.
            if (ask != .path_feather) ui.requestFrame();
        }
        for (s.changes[0..s.count]) |*q| {
            const r = if (q.remove) doc.remove(q.change.key()) else if (q.reset) doc.reset(q.change.key()) else if (q.record) doc.change(q.change.key(), q.change.value()) else doc.set(q.change.key(), q.change.value());
            r catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        const shown: ?[]const u8 = if (s.mask_key) |*k| (if (s.show_mask or s.peek_mask or s.shape_peek) k.slice() else null) else null;
        s.shape_peek = false;
        if (s.cg_peek_key) |*k| {
            doc.showZone(k.slice(), s.cg_peek) catch {};
        } else doc.showMask(shown) catch {};
        if (s.save_named) |q| {
            s.save_named = null;
            var parts: [Parametric.max_parts]pipe.mask.Component = undefined;
            var own = q.mask;
            own.named = null;
            const ok = if (doc.changeNamedMask(q.name.slice(), own.components(&parts), own.refine)) true else |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => false,
            };
            if (ok) {
                var uses: Parametric = .{ .named = q.name, .opacity = q.mask.opacity };
                doc.changeMask(q.key.slice(), uses.components(&parts), uses.refine, uses.opacity) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => {},
                };
            }
        }
        if (s.preset) |q| {
            s.preset = null;
            doc.applyPreset(q.key.slice(), q.level) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        if (s.own_preset) |*q| {
            defer s.own_preset = null;
            var buf: [pipe.max_name]u8 = undefined;
            doc.applyValues(q.key.slice(), own_presets.entryName(q.preset.title.slice(), &buf), q.preset.params) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        if (s.params) |q| {
            s.params = null;
            const r = if (q.record) doc.changeParams(q.key.slice(), q.name, q.params) else doc.setParams(q.key.slice(), q.name, q.params);
            r catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        if (s.group) |g| {
            s.group = null;
            doc.group(g.id, g.on) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
            // Gathered: closed, the stack shorter at once.
            s.groups_open.remove(g.id);
        }
        if (s.mask) |q| {
            s.mask = null;
            var parts: [Parametric.max_parts]pipe.mask.Component = undefined;
            const was: ?f32 = if (layerOf(doc, q.key)) |inst| inst.opacity else null;
            const r = if (q.into) |*name| blk: {
                if (was != null and was.? != q.mask.opacity) {
                    // The layer's opacity, the named mask as it is.
                    const uses: Parametric = .{ .named = name.*, .opacity = q.mask.opacity };
                    const comps = uses.components(&parts);
                    break :blk if (q.record) doc.changeMask(q.key.slice(), comps, .{}, uses.opacity) else doc.setMask(q.key.slice(), comps, .{}, uses.opacity);
                }
                var own = q.mask;
                own.named = null;
                const comps = own.components(&parts);
                break :blk if (q.record) doc.changeNamedMask(name.slice(), comps, own.refine) else doc.setNamedMask(name.slice(), comps, own.refine);
            } else blk: {
                const comps = q.mask.components(&parts);
                break :blk if (q.record) doc.changeMask(q.key.slice(), comps, q.mask.refine, q.mask.opacity) else doc.setMask(q.key.slice(), comps, q.mask.refine, q.mask.opacity);
            };
            r catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        if (s.mask_ask) |ask| {
            s.mask_ask = null;
            try s.askMask(doc, ask);
            ui.requestFrame();
        }
        for ([_]*?history.Action{ &s.key_action, &s.action }) |asked| {
            const a = asked.* orelse continue;
            asked.* = null;
            try history.apply(&s.history, doc, clip, a);
        }
    }

    /// What `ask` wants of the named masks, on `doc`. A change the edit refuses is dropped.
    fn askMask(s: *Sidebar, doc: *Document, ask: MaskAsk) Allocator.Error!void {
        const r = switch (ask) {
            .rename => |rn| blk: {
                if (s.masks_open) |o| if (std.mem.eql(u8, o.slice(), rn.name.slice())) {
                    s.masks_open = rn.to;
                };
                break :blk doc.renameMask(rn.name.slice(), rn.to.slice());
            },
            .duplicate => |name| blk: {
                const m = doc.edit.findMask(name.slice()) orelse return;
                var buf: [pipe.max_name]u8 = undefined;
                const to = doc.edit.copyName(name.slice(), &buf);
                s.masks_open = .of(to);
                // The edit is replaced while the copy is made.
                const comps = try modules.Edit.dupeComponents(doc.gpa, m.components);
                defer modules.Edit.freeComponents(doc.gpa, comps);
                break :blk doc.changeNamedMask(to, comps, m.refine);
            },
            .delete => |name| blk: {
                s.mask_deleting = null;
                break :blk doc.deleteMask(name.slice());
            },
            .detach => |d| doc.detachMask(d.key.slice(), d.name.slice()),
        };
        r catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {},
        };
    }

    /// The keys of the edit (Ctrl+Z, Ctrl+Shift+Z, Ctrl+Y, Ctrl+Shift+C, Ctrl+Shift+V) and M (the
    /// mask last named shown over the photo, or not), whether
    /// the sidebar is shown or not;
    /// `apply` does what they ask.
    pub fn keys(s: *Sidebar, ui: *Ui) void {
        history.keys(ui, &s.key_action);
        maskKey(ui, s);
        layerKeys(ui, s);
        toolKeys(ui, s);
    }

    /// The layer a tool edits, if it is in the edit: the one it was given, else a layer of a
    /// tool's module open in the stack.
    pub fn toolKey(s: *const Sidebar, doc: *const Document) ?Key {
        const key = s.tool orelse (if (s.accordion) s.focus else null) orelse return null;
        const k = modules.Edit.parseKey(key.slice(), null) catch return null;
        if (!isTool(k.module)) return null;
        _ = doc.edit.find(k.module, k.instance) orelse return null;
        return key;
    }

    /// The module of the layer a tool edits, if any.
    pub fn toolModule(s: *const Sidebar, doc: *const Document) ?modules.Id {
        const key = s.toolKey(doc) orelse return null;
        return (modules.Edit.parseKey(key.slice(), null) catch return null).module;
    }

    /// The guide of the layer the tool edits, as the edit holds it, on a photo of `size`
    /// (its upright pixels).
    pub fn guideOf(s: *const Sidebar, doc: *const Document, size: [2]u32) ?cv.Guide {
        if (s.cropping != null) return .{ .crop = s.cropFrame(doc) };
        if (s.drawing) |d| if (s.mask_open) |open| if (open.eql(d.key)) return .{ .path = d.guide };
        if (s.shapeOn(doc)) |on| {
            var g = shapeGuide(on.mask.shapes[on.index], s.photo);
            if (g == .path) g.path.chosen = if (s.path_node) |i| (if (i < g.path.len) i else null) else null;
            return g;
        }
        const key = s.toolKey(doc) orelse return null;
        const k = modules.Edit.parseKey(key.slice(), null) catch return null;
        const inst = doc.edit.find(k.module, k.instance) orelse return null;
        switch (inst.params) {
            .graduated_density => |p| return .{ .line = .{ .centre = .{ p.x / 100, p.y / 100 }, .angle = p.angle, .band = Graduated.bandOf(p.hardness) } },
            .vignette => |p| {
                const v = Vignette.settingsOf(p);
                const wd: f64 = @floatFromInt(@max(size[0], 1));
                const ht: f64 = @floatFromInt(@max(size[1], 1));
                const a = v.axes(.{ wd, ht });
                return .{ .oval = .{ .centre = .{ p.x / 100, p.y / 100 }, .axes = .{ a[0] / wd, a[1] / ht }, .power = v.power, .inner = v.inner, .outer = v.outer } };
            },
            else => return null,
        }
    }

    /// The tool's layer given guide `g` (a drag on the photo), recorded once `held` ends.
    pub fn moveGuide(s: *Sidebar, doc: *const Document, g: cv.Guide, held: bool) void {
        if (g == .crop) return; // `moveCrop`
        if (g == .path) if (s.drawing) |*d| {
            if (g.path.drawing) {
                d.guide = g.path;
            } else s.finishPath(doc, g.path);
            return;
        };
        if (s.shapeOn(doc)) |on| {
            if (g == .path) s.path_node = g.path.chosen;
            var m = on.mask;
            const was = m.shapes[on.index];
            m.shapes[on.index] = shapeFromGuide(g, was, s.photo);
            if (held) {
                s.held = true;
                s.shape_peek = true;
            }
            s.mask_key = on.key;
            const same = std.meta.eql(m.shapes[on.index], was);
            if (!same) s.shape_moved = true;
            // Let go: one history entry, unless nothing moved.
            if (!held) {
                defer s.shape_moved = false;
                if (!s.shape_moved) return;
            } else if (same) return;
            s.queueMask(doc, on.key, m, !held);
            return;
        }
        const key = s.toolKey(doc) orelse return;
        const k = modules.Edit.parseKey(key.slice(), null) catch return;
        const inst = doc.edit.find(k.module, k.instance) orelse return;
        const tenth = struct {
            fn of(v: f64, lo: f32, hi: f32) f32 {
                return std.math.clamp(@as(f32, @floatCast(@round(v * 10) / 10)), lo, hi);
            }
        }.of;
        const c = g.centre();
        const x = tenth(c[0] * 100, -50, 150);
        const y = tenth(c[1] * 100, -50, 150);
        if (held) s.held = true;
        switch (inst.params) {
            .graduated_density => |was| {
                const l = switch (g) {
                    .line => |l| l,
                    else => return,
                };
                var p = was;
                p.x = x;
                p.y = y;
                p.angle = tenth(l.angle, -180, 180);
                p.hardness = Graduated.hardnessOf(@floatCast(l.band));
                if (std.meta.eql(p, was)) return;
                s.params = .{ .key = key, .name = line_entry, .params = .{ .graduated_density = p }, .record = false };
            },
            .vignette => |was| {
                const o = switch (g) {
                    .oval => |o| o,
                    else => return,
                };
                var p = was;
                p.x = x;
                p.y = y;
                p.size = Vignette.sizeOf(@floatCast(o.mid()));
                p.feather = Vignette.featherOf(@floatCast(o.outer - o.inner));
                if (std.meta.eql(p, was)) return;
                s.params = .{ .key = key, .name = oval_entry, .params = .{ .vignette = p }, .record = false };
            },
            else => {},
        }
    }

    /// What `ask` wants of the tools, on `doc`.
    fn askTool(s: *Sidebar, doc: *const Document, ask: ToolAsk) void {
        s.shape = null;
        s.drawing = null;
        const on = s.toolKey(doc);
        const on_module: ?modules.Id = if (on) |key| (modules.Edit.parseKey(key.slice(), null) catch return).module else null;
        const was_retouching = s.retouching;
        s.retouching = false;
        switch (ask) {
            .done => {
                s.cropping = null;
                s.putToolAway(on);
            },
            .retouch => {
                s.cropping = null;
                if (on != null) s.putToolAway(on);
                s.retouching = !was_retouching;
                // Its row open beside the photo.
                const key = Key.fromSlice("retouch");
                if (s.retouching and s.accordion and !s.opened(key)) s.fold(key, .toggle, false);
            },
            .level => {
                if (on != null) s.putToolAway(on);
                if (s.cropping == null) s.cropOn(doc);
                s.cropping = if (s.cropping == .level) .frame else .level;
            },
            .toggle => |id| {
                if (id == .crop) {
                    if (on != null) s.putToolAway(on);
                    if (s.cropping != null) {
                        s.cropping = null;
                    } else {
                        s.cropOn(doc);
                        s.cropping = .frame;
                    }
                    return;
                }
                s.cropping = null;
                if (on_module == id) return s.putToolAway(on);
                // Another tool's layer closed; the last layer of this one's kind, else a new one.
                if (on != null) s.putToolAway(on);
                var last: ?Key = null;
                for (doc.edit.instances.items) |inst| if (inst.id() == id) {
                    last = Key.of(inst);
                };
                if (last) |key| {
                    s.tool = key;
                    s.filter = .all;
                    s.groups_open.insert(id);
                    if (s.accordion and !s.opened(key)) s.fold(key, .toggle, false);
                } else s.newTool(doc, id);
            },
            .new => |id| {
                if (id == .crop) return;
                s.cropping = null;
                s.newTool(doc, id);
            },
        }
    }

    /// The crop tool taken up: a crop switched off is switched on.
    fn cropOn(s: *Sidebar, doc: *const Document) void {
        if (doc.edit.find(.crop, "")) |own| if (!own.enabled) s.queue("crop", pipe.enabled_field, "true", true);
    }

    /// The crop's parameters as the edit holds them (the defaults without its own).
    pub fn cropParams(doc: *const Document) modules.crop.Params {
        const own = doc.edit.find(.crop, "") orelse return .{};
        return own.params.crop;
    }

    /// What the photo shows of itself: the edit's crop; with the crop tool on, all of it
    /// turned by the crop's angle.
    pub fn shownCrop(s: *const Sidebar, doc: *const Document) kernels.crop.Crop {
        if (s.cropping != null) return .turned(cropParams(doc).angle, s.photo[0], s.photo[1]);
        return modules.crop.of(&doc.edit);
    }

    /// The crop tool's guide: the kept part over the photo shown whole and turned.
    pub fn cropFrame(s: *const Sidebar, doc: *const Document) cv.CropFrame {
        const uw = s.photo[0];
        const uh = s.photo[1];
        const p = cropParams(doc);
        const k = modules.crop.cropOf(p).fitted(uw, uh);
        const t: kernels.crop.Crop = .turned(k.angle, uw, uh);
        const ts = t.size(uw, uh);
        var lo = [2]f64{ std.math.inf(f64), std.math.inf(f64) };
        var hi = [2]f64{ -std.math.inf(f64), -std.math.inf(f64) };
        for (k.corners(uw, uh)) |q| {
            const r = t.fromPicture(uw, uh, q);
            lo = .{ @min(lo[0], r[0]), @min(lo[1], r[1]) };
            hi = .{ @max(hi[0], r[0]), @max(hi[1], r[1]) };
        }
        const tw: f64 = @floatFromInt(ts[0]);
        const th: f64 = @floatFromInt(ts[1]);
        return .{
            .rect = .{ lo[0] / tw, lo[1] / th, hi[0] / tw, hi[1] / th },
            .ratio = cropRatio(p, k, uw, uh),
            .grid = s.crop_grid,
            .level = s.cropping == .level,
        };
    }

    /// The crop given the tool's guide `g` (a drag on the photo, from `start`), recorded once
    /// `held` ends; a line drawn and let go levels the photo along it.
    pub fn moveCrop(s: *Sidebar, doc: *const Document, g: cv.CropFrame, start: ?cv.CropFrame, held: bool) void {
        const uw = s.photo[0];
        const uh = s.photo[1];
        if (uw == 0 or uh == 0) return;
        const was = cropParams(doc);
        const k = modules.crop.cropOf(was).fitted(uw, uh);
        if (g.line) |l| {
            if (held) return;
            const t: kernels.crop.Crop = .turned(k.angle, uw, uh);
            const ts = t.size(uw, uh);
            const tw: f64 = @floatFromInt(ts[0]);
            const th: f64 = @floatFromInt(ts[1]);
            const a = [2]f64{ l[0][0] * tw, l[0][1] * th };
            const b = [2]f64{ l[1][0] * tw, l[1][1] * th };
            // Too short to mean a direction: nothing.
            if (@abs(b[0] - a[0]) + @abs(b[1] - a[1]) < 8) return;
            const angle = std.math.clamp(@round((k.angle + kernels.crop.levelling(a, b)) * 100) / 100, -kernels.crop.max_angle, kernels.crop.max_angle);
            s.params = .{ .key = .fromSlice("crop"), .name = level_entry, .params = .{ .crop = angled(was, angle, uw, uh) }, .record = true };
            s.cropping = .frame;
            return;
        }
        const from = start orelse g;
        var crop = cropAt(g.rect, k.angle, uw, uh);
        if (!crop.fits(uw, uh)) {
            const begun = cropAt(from.rect, k.angle, uw, uh);
            if (!begun.fits(uw, uh)) {
                crop = crop.fitted(uw, uh);
            } else {
                // As far towards the pointer as the photo allows.
                var lo: f64 = 0;
                var hi: f64 = 1;
                for (0..24) |_| {
                    const mid = (lo + hi) / 2;
                    var r: [4]f64 = undefined;
                    for (&r, from.rect, g.rect) |*v, a, b| v.* = a + (b - a) * mid;
                    if (cropAt(r, k.angle, uw, uh).fits(uw, uh)) lo = mid else hi = mid;
                }
                var r: [4]f64 = undefined;
                for (&r, from.rect, g.rect) |*v, a, b| v.* = a + (b - a) * lo;
                crop = cropAt(r, k.angle, uw, uh);
            }
        }
        if (held) s.held = true;
        const p = modules.crop.paramsOf(crop, was.aspect);
        if (std.meta.eql(p, was)) return;
        s.params = .{ .key = .fromSlice("crop"), .name = crop_entry, .params = .{ .crop = p }, .record = false };
    }

    /// Module `id`'s own row brought in sight and opened (DEVELOP's, the Sensor row's).
    pub fn goTo(s: *Sidebar, id: modules.Id) void {
        s.tab = 0;
        s.goto = id;
    }

    /// A new layer of module `id` on the whole photo, opened; a tool's with the tool on it.
    pub fn addLayer(s: *Sidebar, doc: *const Document, id: modules.Id) void {
        s.tab = 0;
        if (isTool(id)) {
            s.tool_ask = .{ .new = id };
            return;
        }
        s.newTool(doc, id);
        s.tool = null;
        s.mask_key = s.mask.?.key;
        s.show_mask = false;
    }

    /// The layer the layers' keys act on, and whether it has a name of its own to change.
    pub fn keyLayer(s: *const Sidebar) struct { groups: bool = false, renames: bool = false } {
        const key = s.target() orelse return .{};
        const k = modules.Edit.parseKey(key.slice(), null) catch return .{};
        return .{ .groups = groupable(k.module), .renames = k.instance.len != 0 };
    }

    /// A new layer of tool `id` on the whole photo, opened, the tool on it.
    fn newTool(s: *Sidebar, doc: *const Document, id: modules.Id) void {
        const key = newKey(&doc.edit, id, Start.empty.name());
        s.mask = .{ .key = key, .mask = Start.empty.mask(), .record = true };
        s.filter = .all;
        s.groups_open.insert(id);
        s.tool = key;
        if (s.accordion) s.fold(key, .toggle, false);
    }

    /// The mask the panel showed this frame becomes the bar's; a shape of a mask no longer shown
    /// is put away.
    /// True when the panel closed with its layer: the frame to be made again.
    pub fn closeMasks(s: *Sidebar) bool {
        s.mask_open = s.mask_open_next;
        const closed = s.followPanelRow();
        s.followMaskLayer();
        if (s.shape) |at| if (s.mask_open == null or !s.mask_open.?.eql(at.key)) {
            s.shape = null;
        };
        if (s.drawing) |d| if (s.mask_open == null or !s.mask_open.?.eql(d.key)) {
            s.drawing = null;
        };
        return closed;
    }

    /// The mask panel closed when its layer's row, seen open, is drawn folded; not while a
    /// shape or path of it is being edited (then once done), nor when the row was never open.
    pub fn followPanelRow(s: *Sidebar) bool {
        const p = s.panel orelse {
            s.panel_row = null;
            return false;
        };
        if (s.panel_row) |r| if (!r.eql(p)) {
            s.panel_row = null;
        };
        const open = s.panel_row_now orelse return false;
        if (open) {
            s.panel_row = p;
            return false;
        }
        if (s.panel_row == null) return false;
        if (s.shape) |at| if (at.key.eql(p)) return false;
        if (s.drawing) |d| if (d.key.eql(p)) return false;
        s.panel = null;
        s.panel_row = null;
        return true;
    }

    /// The mask shown put away when its layer closes (its row folded, its panel shut); a mask
    /// shown on a layer never opened (M on a closed row, `--mask`) stays.
    pub fn followMaskLayer(s: *Sidebar) void {
        const open = if (s.mask_key) |k| (s.accordion and s.opened(k)) or (if (s.panel) |p| p.eql(k) else false) else false;
        if (s.mask_layer_open and !open) s.show_mask = false;
        s.mask_layer_open = open;
    }

    /// The tool put away: its layer closed (the layer stays).
    fn putToolAway(s: *Sidebar, on: ?Key) void {
        s.tool = null;
        const key = on orelse return;
        if (s.accordion and s.opened(key)) s.fold(key, .toggle, true);
    }
};

/// A path's feather as the edit keeps it: a fraction of the longer side, to 1e-4.
pub fn pathFeather(v: f32) f32 {
    return std.math.clamp(@round(v * 1e4) / 1e4, 0, pipe.mask.Path.max_feather);
}

/// The history entry of a crop drawn on the photo.
pub const crop_entry = "crop";
/// The history entry of the photo levelled along a line.
pub const level_entry = "straighten";

/// The crop whose kept part is `rect` (left, top, right, bottom: fractions of the photo shown
/// whole and turned by `angle`), on a photo of `uw` × `uh`.
pub fn cropAt(rect: [4]f64, angle: f64, uw: u32, uh: u32) kernels.crop.Crop {
    const t: kernels.crop.Crop = .turned(angle, uw, uh);
    const ts = t.size(uw, uh);
    const tw: f64 = @floatFromInt(ts[0]);
    const th: f64 = @floatFromInt(ts[1]);
    const fw: f64 = @floatFromInt(@max(uw, 1));
    const fh: f64 = @floatFromInt(@max(uh, 1));
    const mid = t.toPicture(uw, uh, .{ (rect[0] + rect[2]) / 2 * tw, (rect[1] + rect[3]) / 2 * th });
    return .{
        .angle = angle,
        .x = mid[0] / fw,
        .y = mid[1] / fh,
        .width = @max((rect[2] - rect[0]) * tw / fw, kernels.crop.min_side),
        .height = @max((rect[3] - rect[1]) * th / fh, kernels.crop.min_side),
    };
}

/// The shape (width over height, pixels) crop `p` keeps while it is drawn, its kept part `k`
/// deciding which way round; null: free.
pub fn cropRatio(p: modules.crop.Params, k: kernels.crop.Crop, uw: u32, uh: u32) ?f64 {
    const fw: f64 = @floatFromInt(@max(uw, 1));
    const fh: f64 = @floatFromInt(@max(uh, 1));
    const r = p.aspect.ratio(fw / fh) orelse return null;
    return if (k.width * fw >= k.height * fh) r else 1 / r;
}

/// The width over the height (pixels) of crop `k` on a photo of `uw` × `uh`.
fn keptRatio(k: kernels.crop.Crop, uw: u32, uh: u32) f64 {
    return (k.width * @as(f64, @floatFromInt(@max(uw, 1)))) / (k.height * @as(f64, @floatFromInt(@max(uh, 1))));
}

/// Crop `p` turned to `angle`: as large as its shape allows if it was, else as it was, made
/// smaller where it would reach out of the photo.
pub fn angled(p: modules.crop.Params, angle: f64, uw: u32, uh: u32) modules.crop.Params {
    const k = modules.crop.cropOf(p).fitted(uw, uh);
    const r = cropRatio(p, k, uw, uh) orelse keptRatio(k, uw, uh);
    var out = if (k.isLargest(uw, uh)) k.largest(angle, r, uw, uh) else blk: {
        var turned = k;
        turned.angle = angle;
        break :blk turned.fitted(uw, uh);
    };
    out.angle = angle;
    return modules.crop.paramsOf(out, p.aspect);
}

/// Crop `p` given shape `aspect`: as large as it allows about its centre, the same way round.
pub fn shaped(p: modules.crop.Params, aspect: modules.crop.Aspect, uw: u32, uh: u32) modules.crop.Params {
    var q = p;
    q.aspect = aspect;
    if (aspect == .free) return q;
    const k = modules.crop.cropOf(p).fitted(uw, uh);
    const r = cropRatio(q, k, uw, uh).?;
    return modules.crop.paramsOf(k.largest(k.angle, r, uw, uh), aspect);
}

/// Crop `p` the other way round: wide made tall, tall made wide, as large as it allows.
pub fn flipped(p: modules.crop.Params, uw: u32, uh: u32) modules.crop.Params {
    const k = modules.crop.cropOf(p).fitted(uw, uh);
    const r = cropRatio(p, k, uw, uh) orelse keptRatio(k, uw, uh);
    return modules.crop.paramsOf(k.largest(k.angle, 1 / r, uw, uh), p.aspect);
}

/// Shape `sh` of a mask as a guide over a photo of `size` (its upright pixels, uncropped): a
/// gradient as a line whose band runs from no effect to full, an ellipse as an oval whose
/// dashed curves are where it is full and where it ends.
pub fn shapeGuide(sh: Parametric.Shape, size: [2]u32) cv.Guide {
    const wd: f64 = @floatFromInt(@max(size[0], 1));
    const ht: f64 = @floatFromInt(@max(size[1], 1));
    const long = @max(wd, ht);
    switch (sh.form) {
        .gradient => |g| {
            const dx = (g.to[0] - g.from[0]) * wd;
            const dy = (g.to[1] - g.from[1]) * ht;
            const len = @sqrt(dx * dx + dy * dy);
            // The line's normal (sin a, −cos a) points towards full.
            const a = if (len > 0) std.math.radiansToDegrees(std.math.atan2(dx, -dy)) else 0;
            const c = sh.centre();
            return .{ .line = .{ .centre = c, .angle = if (a <= -180) a + 360 else a, .band = len / long } };
        },
        .ellipse => |e| return .{ .oval = .{
            .centre = .{ e.centre[0], e.centre[1] },
            .axes = .{ e.radii[0] * long / wd, e.radii[1] * long / ht },
            .inner = 1,
            .outer = 1 + e.feather,
            .angle = e.angle,
            .shaped = true,
        } },
        .path => |pa| {
            var g: cv.PathGuide = .{ .len = pa.len };
            for (pa.nodes[0..pa.len], g.nodes[0..pa.len]) |n, *o| o.* = .{
                .at = .{ n.at[0], n.at[1] },
                .in = .{ n.in[0], n.in[1] },
                .out = .{ n.out[0], n.out[1] },
            };
            return .{ .path = g };
        },
    }
}

/// The thinnest gradient band and the least feather a drag leaves a shape (a hard edge could
/// no longer be told from its line).
const min_shape_band = 0.002;
const min_shape_feather = 0.02;

/// Shape `was` given guide `g` (a drag on the photo, on a photo of `size`): its geometry
/// taken from the guide, whether it adds or takes away kept.
pub fn shapeFromGuide(g: cv.Guide, was: Parametric.Shape, size: [2]u32) Parametric.Shape {
    const wd: f64 = @floatFromInt(@max(size[0], 1));
    const ht: f64 = @floatFromInt(@max(size[1], 1));
    const long = @max(wd, ht);
    const fine = struct {
        fn of(v: f64, lo: f64, hi: f64) f32 {
            return @floatCast(std.math.clamp(@round(v * 1e4) / 1e4, lo, hi));
        }
    }.of;
    var out = was;
    switch (g) {
        .line => |l| {
            if (was.form != .gradient) return was;
            const half = @max(l.band, min_shape_band) / 2 * long;
            const n = l.normal();
            const cx = l.centre[0] * wd;
            const cy = l.centre[1] * ht;
            out.form = .{ .gradient = .{
                .from = .{ fine((cx - n[0] * half) / wd, -4, 4), fine((cy - n[1] * half) / ht, -4, 4) },
                .to = .{ fine((cx + n[0] * half) / wd, -4, 4), fine((cy + n[1] * half) / ht, -4, 4) },
            } };
        },
        .oval => |o| {
            if (was.form != .ellipse) return was;
            const inner = @max(o.inner, 0.01);
            var a = o.angle;
            while (a > 180) a -= 360;
            while (a <= -180) a += 360;
            out.form = .{ .ellipse = .{
                .centre = .{ fine(o.centre[0], -4, 4), fine(o.centre[1], -4, 4) },
                .radii = .{ fine(o.axes[0] * wd * inner / long, 0.001, 4), fine(o.axes[1] * ht * inner / long, 0.001, 4) },
                .angle = @floatCast(@round(a * 10) / 10),
                .feather = fine((o.outer - inner) / inner, min_shape_feather, 4),
            } };
        },
        .path => |pg| {
            if (was.form != .path) return was;
            var pa: Parametric.PathShape = .{ .feather = was.form.path.feather, .len = @min(pg.len, Parametric.PathShape.max_nodes) };
            for (pg.nodes[0..pa.len], pa.nodes[0..pa.len]) |n, *o| o.* = .{
                .at = .{ fine(n.at[0], -4, 4), fine(n.at[1], -4, 4) },
                .in = .{ fine(n.in[0], -4, 4), fine(n.in[1], -4, 4) },
                .out = .{ fine(n.out[0], -4, 4), fine(n.out[1], -4, 4) },
            };
            out.form = .{ .path = pa };
        },
        .crop => return was,
    }
    return out;
}

/// The modules a tool of the bar places on the photo.
pub fn isTool(id: modules.Id) bool {
    return id == .graduated_density or id == .vignette;
}

/// The tools' keys, unless something is typed: G the graduated density, V the vignette (each on
/// its kind's last layer, or a new one; again puts it away), with Shift another; Enter or Esc
/// put the tool away while it is on.
fn toolKeys(ui: *Ui, s: *Sidebar) void {
    if (ui.typing()) return;
    const k = ui.peekKey() orelse return;
    if (k.action == .release or k.mods.ctrl or k.mods.alt) return;
    // A mask panel open: G and E draw a gradient and an ellipse on its mask; Delete takes the
    // shape edited away, Enter or Esc put it away.
    if (s.maskBar() != null and !k.mods.shift) {
        // A path being drawn: Backspace takes the last node back, Enter closes it, Esc gives up.
        const drawing = s.drawing != null and ui.popups == 0;
        const ask: ?Sidebar.ShapeAsk = switch (k.key) {
            .g => .{ .add = .gradient },
            .e => .{ .add = .ellipse },
            .p => .{ .add = .path },
            .delete, .backspace => if (drawing) .draw_back else if (s.path_node != null and s.shape != null) .remove_node else if (s.shape) |at| .{ .remove = at.index } else null,
            .escape => if (drawing) .draw_cancel else if (s.shape != null and ui.popups == 0) .done else null,
            .enter => if (drawing) .draw_close else if (s.shape != null and ui.popups == 0) .done else null,
            else => null,
        };
        if (ask) |a| {
            if (k.action == .press) s.shape_ask = a;
            ui.consumeKey();
            ui.requestFrame();
            return;
        }
    }
    if (s.retouching and !k.mods.shift and ui.popups == 0) {
        // Retouching: Delete takes the chosen spot away.
        if ((k.key == .delete or k.key == .backspace) and s.spot != null) {
            if (k.action == .press) s.spot_ask = .{ .remove = s.spot.? };
            ui.consumeKey();
            ui.requestFrame();
            return;
        }
    }
    if (k.key == .q and !k.mods.shift) {
        if (k.action == .press) s.tool_ask = .retouch;
        ui.consumeKey();
        ui.requestFrame();
        return;
    }
    const id: ?modules.Id = switch (k.key) {
        .g => .graduated_density,
        .v => .vignette,
        .c => .crop,
        else => null,
    };
    if (id) |m| {
        if (k.action == .press) s.tool_ask = if (k.mods.shift) .{ .new = m } else .{ .toggle = m };
    } else if (k.key == .r and !k.mods.shift) {
        if (k.action == .press) s.tool_ask = .level;
    } else if ((k.key == .escape or k.key == .enter) and (s.tool != null or s.cropping != null or s.retouching) and ui.popups == 0 and !k.mods.shift) {
        if (k.action == .press) s.tool_ask = .done;
    } else if (k.key == .escape and s.panel != null and ui.popups == 0 and !k.mods.shift) {
        // Nothing else to put away: the mask panel closes.
        if (k.action == .press) s.panel = null;
    } else return;
    ui.consumeKey();
    ui.requestFrame();
}

/// The history entry of a graduated density's line moved on the photo.
pub const line_entry = "line";
/// The history entry of a vignette's oval moved or resized on the photo.
pub const oval_entry = "oval";

const Graduated = modules.graduated_density;
const Vignette = modules.vignette;

/// The strip floating over the bottom of the photo (`over`, the canvas's rect) while a tool
/// edits a layer: its name, its main sliders, Done.
pub fn toolStrip(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, over: Ui.Rect) Ui.Error!void {
    if (s.cropping != null) return cropStrip(ui, id, s, doc, over);
    if (s.drawing != null and s.maskBar() != null) return drawStrip(ui, id, s, over);
    if (s.shapeOn(doc)) |on| return shapeStrip(ui, id, s, on.mask.shapes[on.index], over);
    if (s.retouching) return retouch_ui.strip(ui, id, s, doc, over);
    const key = s.toolKey(doc) orelse return;
    const k = modules.Edit.parseKey(key.slice(), null) catch return;
    const inst = doc.edit.find(k.module, k.instance) orelse return;
    const t = &ui.theme;
    const cat = categoryOf(k.module).?;
    try ui.open(id, .{
        .direction = .row,
        .align_y = .center,
        .gap = 10,
        .padding = .{ .left = 10, .right = 8, .top = 4, .bottom = 4 },
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .float = .{ .anchor = .{ .rect = over }, .at = .{ .center, .end }, .pivot = .{ .center, .end }, .offset = .{ .y = -16 } },
    });
    try w.iconMark(ui, moduleIcon(k.module).?, t.category_strong[@backingInt(cat)], .{ .width = 16, .height = 24 });
    const title: Ui.Label = if (inst.label.len != 0) .{ .data = inst.label } else .{ .str = words.module(k.module) };
    try ui.text(.none, title, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    const defaults = s.defaultsOf(k.module, inst.name);
    switch (k.module) {
        inline .graduated_density, .vignette => |m| {
            const names = comptime if (m == .graduated_density) .{ "density", "hardness" } else .{ "amount", "roundness" };
            inline for (names) |name| {
                try ui.open(.none, .{ .width = .px(150), .direction = .column });
                try field(ui, id, s, key, inst.params, defaults, comptime fieldIndex(m, name));
                ui.close();
            }
        },
        else => {},
    }
    const done = Id.from(id, @src(), 0);
    if (try w.button(ui, done, .{ .str = .tool_done }, .{})) s.tool_ask = .done;
    try w.tooltip(ui, done, .{ .str = .tip_tool_done });
    ui.close();
}

/// The strip over the photo while a shape of a mask is edited: what it is, how to drag it,
/// Done.
fn shapeStrip(ui: *Ui, id: Id, s: *Sidebar, sh: Parametric.Shape, over: Ui.Rect) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(id, .{
        .direction = .row,
        .align_y = .center,
        .gap = 10,
        .padding = .{ .left = 10, .right = 8, .top = 4, .bottom = 4 },
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .float = .{ .anchor = .{ .rect = over }, .at = .{ .center, .end }, .pivot = .{ .center, .end }, .offset = .{ .y = -16 } },
    });
    const kind: Parametric.Shape.Kind = sh.form;
    try w.iconMark(ui, shapeIcon(kind), t.text, .{ .width = 16, .height = 24 });
    try ui.text(.none, .{ .str = shapeWord(kind) }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    try ui.text(.none, .{ .str = switch (kind) {
        .gradient => .hint_shape_gradient,
        .ellipse => .hint_shape_ellipse,
        .path => .hint_shape_path,
    } }, .{ .size = t.small_size, .color = t.text_dim });
    if (sh.form == .path) {
        // The feather in percent of the photo's longer side.
        const fid = Id.from(id, @src(), 0);
        var v: f32 = sh.form.path.feather * 100;
        try ui.open(.none, .{ .width = .px(150), .direction = .column });
        // Held, the slider gives the pointer's value each frame: asked only when the edit's
        // rounded value would change (asking each frame would ask for frames for ever).
        if (try w.slider(ui, fid, &v, .{ .min = 0, .max = 20, .default = Parametric.PathShape.default_feather * 100, .precision = 1, .unit = "%", .label = .{ .str = .param_path_feather } })) {
            if (pathFeather(v / 100) != sh.form.path.feather) s.shape_ask = .{ .path_feather = .{ .value = v / 100, .held = try w.sliderHeld(ui, fid) } };
        } else if (s.held_path_feather and !(try w.sliderHeld(ui, fid))) {
            // Let go: the last value recorded once.
            s.shape_ask = .{ .path_feather = .{ .value = v / 100, .held = false } };
        }
        s.held_path_feather = try w.sliderHeld(ui, fid);
        ui.close();
        try w.tooltip(ui, fid, .{ .str = .tip_path_feather });
    }
    const done = Id.from(id, @src(), 0);
    if (try w.button(ui, done, .{ .str = .tool_done }, .{})) s.shape_ask = .done;
    try w.tooltip(ui, done, .{ .str = .tip_shape_done });
    ui.close();
}

/// The strip over the photo while a path is drawn: how, Close (three nodes or more), Cancel.
fn drawStrip(ui: *Ui, id: Id, s: *Sidebar, over: Ui.Rect) Ui.Error!void {
    const t = &ui.theme;
    const d = s.drawing.?;
    try ui.open(id, .{
        .direction = .row,
        .align_y = .center,
        .gap = 10,
        .padding = .{ .left = 10, .right = 8, .top = 4, .bottom = 4 },
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .float = .{ .anchor = .{ .rect = over }, .at = .{ .center, .end }, .pivot = .{ .center, .end }, .offset = .{ .y = -16 } },
    });
    try w.iconMark(ui, shapeIcon(.path), t.text, .{ .width = 16, .height = 24 });
    try ui.text(.none, .{ .str = .shape_path }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    try ui.text(.none, .{ .str = if (d.guide.len == 0) .hint_path_start else .hint_path_more }, .{ .size = t.small_size, .color = t.text_dim });
    const close = Id.from(id, @src(), 0);
    if (try w.button(ui, close, .{ .str = .path_close }, .{ .enabled = d.guide.len >= pipe.mask.Path.min_nodes })) s.shape_ask = .draw_close;
    try w.tooltip(ui, close, .{ .str = .tip_path_close });
    const cancel = Id.from(id, @src(), 0);
    if (try w.button(ui, cancel, .{ .str = .path_cancel }, .{ .kind = .ghost })) s.shape_ask = .draw_cancel;
    try w.tooltip(ui, cancel, .{ .str = .tip_path_cancel });
    ui.close();
}

/// The strip over the photo while the crop tool is on: the shape and its flip, the angle, the
/// grid, the whole photo back, Done.
fn cropStrip(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, over: Ui.Rect) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(id, .{
        .direction = .row,
        .align_y = .center,
        .gap = 10,
        .padding = .{ .left = 10, .right = 8, .top = 4, .bottom = 4 },
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .float = .{ .anchor = .{ .rect = over }, .at = .{ .center, .end }, .pivot = .{ .center, .end }, .offset = .{ .y = -16 } },
    });
    try w.iconMark(ui, if (s.cropping == .level) cv.paintStraighten else cv.paintCrop, t.category_strong[@backingInt(Category.base)], .{ .width = 16, .height = 24 });
    try ui.text(.none, .{ .str = if (s.cropping == .level) .crop_straighten else .module_crop }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    try cropControls(ui, id, s, Sidebar.cropParams(doc), true);
    const done = Id.from(id, @src(), 0);
    if (try w.button(ui, done, .{ .str = .tool_done }, .{})) s.tool_ask = .done;
    try w.tooltip(ui, done, .{ .str = .tip_tool_done });
    ui.close();
}

/// A set of modules: those whose layers are gathered.
pub const Groups = @import("bz_edit").Variant.Groups;

/// Module `id`'s layers can be gathered in a group: the modules an adjustment can be.
pub fn groupable(id: modules.Id) bool {
    const info = modules.info(id);
    // Raw denoise stays in DEVELOP, unmasked.
    return info.masks and info.repeatable and id != .denoise;
}

/// The masks' thumbnails of the stack's layers, as the developing lane last read them.
pub const Thumbs = struct {
    /// The most layers with a thumbnail of their mask.
    pub const max = 16;
    /// The box read: twice the one shown, for screens of twice the pixels.
    pub const box = [2]u32{ 2 * w.thumb_width, 2 * w.thumb_height };
    pub const area = box[0] * box[1];

    /// The edit's generation they were checked for (0: never).
    generation: u64 = 0,
    /// Each thumbnail's size, the photo's shape in `box`.
    size: [2]u32 = .{ 0, 0 },
    len: usize = 0,
    keys: [max]Key = undefined,
    sums: [max]u64 = undefined,
    values: [max][area]u8 = undefined,

    /// The thumbnail of instance `key` whose mask reads as `sum` says (`thumbSum`); null when
    /// not read yet.
    pub fn of(t: *const Thumbs, key: Key, sum: u64) ?w.MaskThumb {
        for (t.keys[0..t.len], t.sums[0..t.len], 0..) |k, s, i| if (s == sum and k.eql(key)) {
            return .{ .width = t.size[0], .height = t.size[1], .values = t.values[i][0 .. t.size[0] * t.size[1]] };
        };
        return null;
    }
};

/// A black and white layer's looks as small pictures of the photo, read on the developing lane
/// for the edit around it as it is (its own values aside).
pub const LookThumbs = struct {
    pub const count = modules.black_white.looks.len;
    /// What the pictures cover: twice a tile, for screens of twice the pixels.
    pub const box = [2]u32{ 150, 128 };

    /// The layer and what they were read for (`lookSum`); `size` 0: none.
    key: Key = .{},
    sum: u64 = 0,
    size: [2]u32 = .{ 0, 0 },
    /// `count` pictures of `size`, one after another (the photo's allocator's).
    pixels: []u32 = &.{},

    /// Look `k`'s picture for layer `key` read as `sum`, if read.
    pub fn of(t: *const LookThumbs, key: Key, sum: u64, k: usize) ?bz_ui.bw.Picture {
        if (t.size[0] == 0 or t.sum != sum or !t.key.eql(key)) return null;
        const area = @as(usize, t.size[0]) * t.size[1];
        if (t.pixels.len < (k + 1) * area) return null;
        return .{ .width = t.size[0], .height = t.size[1], .pixels = t.pixels[k * area ..][0..area] };
    }

    pub fn deinit(t: *LookThumbs, gpa: Allocator) void {
        gpa.free(t.pixels);
        t.* = .{};
    }
};

/// What the looks' pictures of instance `index` of `e` depend on: every instance but its own
/// values.
pub fn lookSum(e: *const modules.Edit, index: usize) u64 {
    var h: std.hash.Wyhash = .init(1);
    for (e.instances.items, 0..) |i, k| {
        var it = i;
        if (k == index) {
            it.params = modules.defaults(it.id());
            it.enabled = true;
        }
        e.hashInstance(it, &h);
    }
    return h.final();
}

/// What the thumbnail of instance `index` of `e` depends on: the instances before it and its
/// mask (not its values, its switch nor its opacity: the mask is shown alone).
pub fn thumbSum(e: *const modules.Edit, index: usize) u64 {
    var h: std.hash.Wyhash = .init(0);
    for (e.instances.items[0..index]) |i| e.hashInstance(i, &h);
    var it = e.instances.items[index];
    it.params = modules.defaults(it.id());
    it.enabled = true;
    it.opacity = 1;
    e.hashInstance(it, &h);
    return h.final();
}

/// The layers of `e` whose masks have thumbnails: adjustments with a mask, at most
/// `Thumbs.max`, by index into its instances.
pub fn thumbed(e: *const modules.Edit, out: *[Thumbs.max]usize) []const usize {
    var n: usize = 0;
    for (e.instances.items, 0..) |inst, i| {
        if (n == Thumbs.max) break;
        if (!isAdjustment(inst) or inst.mask.len == 0 or !modules.info(inst.id()).masks) continue;
        out[n] = i;
        n += 1;
    }
    return out[0..n];
}

/// The named masks of `e` the Masks tab shows a thumbnail of their own for (no layer is made
/// of exactly them), by index into its masks, while `Thumbs` has room after `layers` layers.
pub fn namedThumbed(e: *const modules.Edit, layers: usize, out: *[Thumbs.max]usize) []const usize {
    var n: usize = 0;
    for (e.masks.items, 0..) |m, mi| {
        if (layers + n == Thumbs.max) break;
        if (namedMaskLayer(e, m.name) != null) continue;
        out[n] = mi;
        n += 1;
    }
    return out[0..n];
}

/// A layer of `e` made of exactly the named mask `name` (its thumbnail is the mask's).
pub fn namedMaskLayer(e: *const modules.Edit, name: []const u8) ?usize {
    for (e.instances.items, 0..) |inst, i| {
        if (!isAdjustment(inst)) continue;
        if (namedOnly(inst)) |n| if (std.mem.eql(u8, n, name)) return i;
    }
    return null;
}

/// What a named mask's own thumbnail depends on: the instances that make the picture it is
/// read on (all but the adjustments) and its content.
pub fn namedThumbSum(e: *const modules.Edit, name: []const u8) u64 {
    var h: std.hash.Wyhash = .init(1);
    for (e.instances.items) |i| if (!isAdjustment(i)) e.hashInstance(i, &h);
    const m = e.findMask(name) orelse return h.final();
    pipe.mask.hash(m.components, &h);
    m.refine.hash(&h);
    return h.final();
}

/// The key a named mask's own thumbnail is kept under: `named-mask:NAME`.
pub fn namedThumbKey(name: []const u8) Key {
    var k: Key = .{};
    var wr: std.Io.Writer = .fixed(&k.buf);
    wr.print("{s}{s}", .{ modules.Edit.named_mask_prefix, name }) catch unreachable; // 11 + 32 bytes at most
    k.len = @intCast(wr.end);
    return k;
}

/// The instance an edit gets to show a named mask's thumbnail: its mask that one alone.
pub const thumb_instance = "thumb-of-mask";

/// The thumbnail of `e`'s named mask `name`: a layer's made of it, else its own; null when not
/// read yet.
pub fn namedThumb(t: *const Thumbs, e: *const modules.Edit, name: []const u8) ?w.MaskThumb {
    if (namedMaskLayer(e, name)) |i| return t.of(.of(e.instances.items[i]), thumbSum(e, i));
    return t.of(namedThumbKey(name), namedThumbSum(e, name));
}

/// An instance's key: `module` or `module:name`.
/// How much of the photo each masked denoise takes, by instance name
/// (`kernels.develop.maskedShares`): a mask that selects nothing says so in its Mask part.
pub const Shares = struct {
    pub const max = 8;
    /// The edit's generation they were brought up to date for (0: never).
    generation: u64 = 0,
    /// The making they were read for; null: none read.
    key: ?kernels.develop.Making.Key = null,
    names: [max]Document.Name = undefined,
    values: [max]f32 = undefined,
    len: usize = 0,

    /// Below this share, a mask selects nothing (a thousandth of the photo).
    pub const nothing = 0.001;

    /// The share of instance `name`; null when not read.
    pub fn of(s: *const Shares, name: []const u8) ?f32 {
        for (s.names[0..s.len], s.values[0..s.len]) |*n, v| if (std.mem.eql(u8, n.slice(), name)) return v;
        return null;
    }

    /// The names of `plan`'s masked denoises, at most `max`, the values left as they are.
    pub fn rename(s: *Shares, names: []const []const u8) void {
        s.len = @min(names.len, max);
        for (names[0..s.len], s.names[0..s.len]) |n, *to| to.* = .of(n);
    }
};

pub const Key = struct {
    buf: [max]u8 = undefined,
    len: u8 = 0,

    pub const max = 2 * pipe.max_name + 1;

    pub fn of(i: modules.Edit.Instance) Key {
        var k: Key = .{};
        var wr: std.Io.Writer = .fixed(&k.buf);
        modules.Edit.writeKey(i, &wr) catch unreachable; // a module's name and an instance's: 65 bytes at most
        k.len = @intCast(wr.end);
        return k;
    }

    pub fn slice(k: *const Key) []const u8 {
        return k.buf[0..k.len];
    }

    /// The key written `text` (a module's own instance: its name).
    pub fn fromSlice(comptime text: []const u8) Key {
        comptime std.debug.assert(text.len <= max);
        var k: Key = .{ .len = text.len };
        @memcpy(k.buf[0..text.len], text);
        return k;
    }

    pub fn eql(a: Key, b: Key) bool {
        return std.mem.eql(u8, a.slice(), b.slice());
    }
};

/// What a module works on, for its colour in the stack and the "Show" filter.
pub const Category = enum {
    raw,
    base,
    detail,
    colour,
    effects,

    fn label(c: Category) Str {
        return switch (c) {
            .raw => .category_raw,
            .base => .category_base,
            .detail => .category_detail,
            .colour => .category_colour,
            .effects => .category_effects,
        };
    }

    fn tip(c: Category) Str {
        return switch (c) {
            .raw => .tip_category_raw,
            .base => .tip_category_base,
            .detail => .tip_category_detail,
            .colour => .tip_category_colour,
            .effects => .tip_category_effects,
        };
    }

    /// The categories some module is in, in order.
    pub const shown: []const Category = blk: {
        var out: []const Category = &.{};
        for (std.enums.values(Category)) |c| {
            for (std.enums.values(modules.Id)) |id| if (categoryOf(id) == c) {
                out = out ++ .{c};
                break;
            };
        }
        break :blk out;
    };
};

/// The stack's filter: every category, or one.
pub const Filter = union(enum) {
    all,
    only: Category,

    fn takes(f: Filter, c: Category) bool {
        return switch (f) {
            .all => true,
            .only => |o| o == c,
        };
    }
};

/// The category of module `id`; null for one with nothing to show (the demosaic).
pub fn categoryOf(id: modules.Id) ?Category {
    if (id == .demosaic) return null;
    if (onRaw(id)) return .raw;
    return switch (id) {
        .white_balance, .exposure, .agx => .base,
        .capture_sharpening, .sharpen, .local_contrast => .detail,
        .colour_equalizer, .colour_grading, .black_white => .colour,
        .graduated_density, .vignette => .effects,
        .lens, .retouch => .raw,
        .crop => .base,
        .hot_pixels, .highlights, .chromatic_aberration, .denoise, .demosaic => unreachable,
    };
}

/// Module `id`'s own instance is in DEVELOP: what every photo needs, on the whole photo, never
/// masked. Its named instances, and every other module's, are adjustments.
pub fn inDevelop(id: modules.Id) bool {
    return switch (id) {
        .hot_pixels, .highlights, .chromatic_aberration, .denoise, .retouch, .lens, .crop, .white_balance, .capture_sharpening, .exposure, .agx => true,
        .demosaic, .sharpen, .graduated_density, .vignette, .local_contrast, .colour_equalizer, .colour_grading, .black_white => false,
    };
}

/// Module `id`'s own instance is shown inside the Sensor row: the repairs of what the sensor
/// recorded, set once and rarely touched.
pub fn inSensor(id: modules.Id) bool {
    return switch (id) {
        .hot_pixels, .highlights, .chromatic_aberration, .demosaic => true,
        else => false,
    };
}

/// The Sensor row's key: its first part's.
pub fn sensorKey() Key {
    return Key.of(.{ .name = "", .params = modules.defaults(.hot_pixels), .enabled = true });
}

/// The key of the row instance `key` is shown in: the Sensor row's for one of its parts.
pub fn shownAs(key: Key) Key {
    const k = modules.Edit.parseKey(key.slice(), null) catch return key;
    if (k.instance.len != 0 or !inSensor(k.module)) return key;
    return sensorKey();
}

/// Instance `inst` is an adjustment of the stack (not DEVELOP's).
pub fn isAdjustment(inst: modules.Edit.Instance) bool {
    const id = inst.id();
    return id != .demosaic and (!inDevelop(id) or inst.name.len != 0);
}

/// Module `id` works on the raw, before the demosaic.
pub fn onRaw(id: modules.Id) bool {
    return @backingInt(id) < @backingInt(modules.Id.demosaic);
}

/// Instance `inst` of the edit is on where the module is off without it, off where it is on,
/// masked, named, or set otherwise than its defaults `defaults`.
pub fn differs(inst: modules.Edit.Instance, defaults: modules.Params) bool {
    const info = modules.info(inst.id());
    return inst.name.len != 0 or inst.mask.len != 0 or inst.spots.len != 0 or inst.enabled != info.implied() or !std.meta.eql(inst.params, defaults);
}

/// The sidebar's content, filling the panel the caller opened (no padding across: modules span
/// it). The changes its controls make are queued: `Sidebar.apply` makes them once it is drawn.
/// The sidebar: the scope, the tabs, and the tab chosen. `Sidebar.beginFrame` comes before it
/// and the mask panel, `Sidebar.closeMasks` after both.
pub fn sidebar(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, clip: *const history.Clipboard, c: *cv.Canvas, scope: Scope, file: Info) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
    defer ui.close();
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10, .bottom = 8 }, .gap = 8 });
    _ = try bz_ui.scopes.scope(ui, Id.from(id, @src(), 0), scope.kind, scope.data, .{ .height = scope_height });
    if (file.facts) |f| try shooting(ui, f);
    // Shown Modules, Masks, History, Info; kept as 0, 3, 1, 2.
    const labels = [_]Ui.Label{ .{ .str = .sidebar_modules }, .{ .str = .sidebar_masks }, .{ .str = .sidebar_history }, .{ .str = .sidebar_info } };
    const to_shown = [_]usize{ 0, 2, 3, 1 };
    const from_shown = [_]usize{ 0, 3, 1, 2 };
    var shown = to_shown[@min(s.tab, 3)];
    if (try w.segmented(ui, Id.from(id, @src(), 0), &labels, &shown, .{})) s.tab = from_shown[shown];
    if (s.tab == 0) try filterRow(ui, Id.from(id, @src(), 0), s);
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });

    // Grading on the photo lasts while its grading is shown.
    s.cg_seen = false;
    s.cg_peek = null;
    s.cg_peek_key = null;
    defer if (!s.cg_seen and s.cg_grader != null) {
        c.adjusting = false;
        s.cg_grader = null;
        s.cg_drag = null;
    };
    // Adjusting a black and white on the photo lasts while it is shown; its looks are read while
    // it is.
    s.bw_seen = false;
    s.bw_wanted = null;
    defer if (!s.bw_seen and s.bw_adjuster != null) {
        c.adjusting = false;
        s.bw_adjuster = null;
        s.bw_drag = null;
    };
    // Adjusting on the photo lasts while its equalizer is shown.
    s.ceq_seen = false;
    defer if (!s.ceq_seen and s.ceq_adjuster != null) {
        c.adjusting = false;
        s.ceq_adjuster = null;
        s.ceq_drag = null;
    };
    if (s.tab == 1) return history.tab(ui, Id.from(id, @src(), 0), &s.history, &s.action, doc, clip);
    if (s.tab == 2) return info_tab.tab(ui, Id.from(id, @src(), 0), file);
    if (s.tab == 3) return masks_tab.tab(ui, Id.from(id, @src(), 0), s, doc);
    return stack(ui, Id.from(id, @src(), 0), s, doc, c);
}

/// How the photo was taken, under its scope on every tab: focal length, aperture, shutter and
/// ISO side by side, then the camera and the lens; those known, nothing when none is.
fn shooting(ui: *Ui, f: *const Facts) Ui.Error!void {
    const t = &ui.theme;
    var parts: [4][]const u8 = undefined;
    var n: usize = 0;
    for ([_]?[]const u8{ f.focalShort(), f.get(.aperture), f.get(.shutter) }) |p| if (p) |v| {
        parts[n] = try ui.number("{s}", .{v});
        n += 1;
    };
    if (f.get(.iso)) |v| {
        parts[n] = try ui.print("ISO {s}", .{v});
        n += 1;
    }
    var gear: []const u8 = f.model orelse "";
    if (f.get(.lens)) |lens| gear = if (gear.len == 0) lens else try ui.print("{s} · {s}", .{ gear, lens });
    if (n == 0 and gear.len == 0) return;
    try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 3 });
    if (n > 0) {
        try ui.open(.none, .{ .width = .fill, .clip = true });
        for (parts[0..n], 0..) |p, i| {
            if (i > 0) try ui.leaf(.none, .{ .width = .fill });
            try ui.text(.none, .{ .data = p }, .{ .size = t.text_size, .color = t.text });
        }
        ui.close();
    }
    if (gear.len > 0) try ui.textIn(.none, .{ .data = gear }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// The room the adjustments keep while a DEVELOP module is open: their caption and three rows.
const caption_height = 26;
const add_height = 42;

/// The layer stack: the adjustments, last applied on top, scrolling in their own room; DEVELOP
/// anchored under them; "+ Add an adjustment mask" at the very bottom.
fn stack(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, c: *cv.Canvas) Ui.Error!void {
    const t = &ui.theme;
    const adj_id = Id.from(id, @src(), 0);
    const dev_id = Id.from(id, @src(), 0);
    if (s.goto) |g| {
        const key = shownAs(Key.of(.{ .name = "", .params = modules.defaults(g), .enabled = true }));
        const develop = inDevelop(g) or inSensor(g);
        s.filter = .all;
        if (develop) s.develop_open = true;
        if (s.accordion and !s.opened(key)) s.fold(key, .toggle, false);
        if (try w.scrollTo(ui, if (develop) dev_id else adj_id, moduleId(id, key), 0)) s.goto = null;
    }
    if (s.bring) |key| {
        const list = if (inStackDevelop(key)) dev_id else adj_id;
        const share = ui.glide(&s.bring_glide);
        if (share < 1) {
            // While its parts unfold, the list goes along.
            try w.scrollToward(ui, list, moduleId(id, key), share);
        } else {
            _ = try w.scrollTo(ui, list, moduleId(id, key), 0);
            s.bring_frames -|= 1;
            if (s.bring_frames == 0) s.bring = null else ui.requestFrame();
        }
    }
    const seen_before = s.focus_seen;
    s.focus_seen = false;
    if (doc.locked) |why| try note(ui, try ui.format(.sidebar_read_only, &.{why}), .{ .str = .sidebar_read_only_hint });
    if (doc.unsaved) |why| try note(ui, try ui.format(.sidebar_save_failed, &.{why}), null);
    var highlights: modules.highlights.Params = .{};
    var highlights_on = true;
    for (doc.edit.instances.items) |inst| switch (inst.params) {
        .highlights => |p| {
            highlights = p;
            highlights_on = inst.enabled;
        },
        else => {},
    };
    const extras: Extras = .{
        .highlights = if (highlights_on) words.choices(.highlights, 0)[@backingInt(highlights.method)] else .highlights_off,
        .focus_shown = seen_before,
    };
    // The whole stack's height, as laid out last frame: DEVELOP takes what it needs of it,
    // leaving the adjustments their least.
    const column_id = Id.from(id, @src(), 0);
    try ui.open(column_id, .{ .width = .fill, .height = .fill, .direction = .column });
    defer ui.close();
    const room = if (ui.interaction(column_id).rect) |r| r.h else 0;

    try caption(ui, Id.from(id, @src(), 0), .{ .str = .stack_adjustments }, .{ .note = .{ .str = .stack_order }, .tip = .{ .str = .tip_stack_adjustments } });
    s.grouped = doc.groups();
    {
        const sc = try w.scroll(ui, adj_id, .{ .height = .{ .grow = .{ .min = 3 * t.layer_height } } });
        var any = false;
        const items = doc.edit.instances.items;
        var i = items.len;
        while (i > 0) {
            i -= 1;
            const inst = items[i];
            if (!isAdjustment(inst) or !s.filter.takes(categoryOf(inst.id()).?)) continue;
            any = true;
            const kind = inst.id();
            if (groupable(kind) and s.grouped.contains(kind)) {
                // The kind's layers, side by side in the edit, under one row.
                var first = i;
                while (first > 0 and items[first - 1].id() == kind) first -= 1;
                try groupRow(ui, id, s, c, doc, kind, items[first .. i + 1], extras);
                i = first;
                continue;
            }
            try instance(ui, id, s, c, doc, inst, true, extras);
        }
        if (!any) try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = .stack_empty }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = w.module_pad + 6, .right = w.module_pad + 6, .top = 14, .bottom = 10 }, .center);
        try sc.end();
    }

    var fold_dev = false;
    try caption(ui, Id.from(id, @src(), 0), .{ .str = .stack_develop }, .{ .fold = &fold_dev, .open = s.develop_open, .lock = .{ .str = .tip_stack_develop_lock }, .tip = .{ .str = .tip_stack_develop }, .shade = true });
    if (fold_dev) {
        s.develop_open = !s.develop_open;
        ui.requestFrame();
    }
    const dev_body = Id.from(dev_id, @src(), 0);
    if (try ui.beginFold(dev_body, s.develop_open, .column)) {
        defer ui.endFold();
        try ui.open(dev_body, .{ .width = .fill, .direction = .column, .motion = .fold });
        defer ui.close();
        const most = @max(room - 3 * t.layer_height - 2 * caption_height - add_height, t.layer_height);
        const want_id = Id.from(dev_id, @src(), 0);
        const want = (try ui.state(f32, want_id, 7 * t.layer_height)).*;
        const sc = try w.scroll(ui, dev_id, .{ .height = .px(@min(want, most)) });
        // Top to bottom, the order they apply reversed: AgX, which forms the picture, on top.
        comptime var k = modules.list.len;
        inline while (k > 0) {
            k -= 1;
            const id_ = @field(modules.Id, modules.list[k].name);
            if (comptime inDevelop(id_) and !inSensor(id_)) if (s.filter.takes(categoryOf(id_).?)) {
                if (doc.edit.find(id_, "")) |own| {
                    try instance(ui, id, s, c, doc, own.*, true, extras);
                } else {
                    const absent: modules.Edit.Instance = .{ .name = "", .params = s.defaultsOf(id_, ""), .enabled = modules.infos[k].implied() };
                    try instance(ui, id, s, c, doc, absent, false, extras);
                }
            };
        }
        // The sensor's repairs, the first to apply, at the bottom.
        if (s.filter.takes(.raw)) try sensor(ui, id, s, doc, extras);
        if (sc.content != want) {
            (try ui.state(f32, want_id, 0)).* = sc.content;
            ui.requestFrame();
        }
        try sc.end();
    }
    try addMasked(ui, Id.from(id, @src(), 0), s, doc);
}

/// The row of the group of module `kind`'s layers (`members`, in the edit's order; the
/// module's own DEVELOP instance among them is left out), and while open the layers.
fn groupRow(ui: *Ui, list: Id, s: *Sidebar, c: *cv.Canvas, doc: *const Document, kind: modules.Id, members: []const modules.Edit.Instance, extras: Extras) Ui.Error!void {
    const t = &ui.theme;
    var n: usize = 0;
    var on = false;
    var inside = false;
    var brought = false;
    for (members) |m| if (isAdjustment(m)) {
        n += 1;
        on = on or m.enabled;
        const mk = Key.of(m);
        if (s.focus) |f| if (f.eql(mk)) {
            inside = true;
        };
        if (s.bring) |b| if (b.eql(mk)) {
            brought = true;
        };
    };
    if (n == 0) return;
    const was_on = on;
    const gid = Id.from(list, @src(), @backingInt(kind));
    const cat = categoryOf(kind).?;
    // One of its layers just put in focus: opened, to show it.
    if (brought) s.groups_open.insert(kind);
    const open = s.groups_open.contains(kind);
    const body = try w.layer(ui, gid, try ui.format(.group_title, &.{ ui.say(words.module(kind)), try ui.print("{d}", .{n}) }), .{
        .shown = open,
        .tint = t.category[@backingInt(cat)],
        .strong = t.category_strong[@backingInt(cat)],
        .icon = moduleIcon(kind),
        .tag = if (s.tags) .{ .str = cat.label() } else null,
        .visible = &on,
        .eye_tip = .{ .str = .tip_group_eye },
        .dimmed = s.accordion and extras.focus_shown and s.focus != null and !inside,
        .group = true,
    });
    if ((body != null) != open) s.groups_open.setPresent(kind, body != null);
    try w.tooltip(ui, gid, .{ .str = .tip_group });
    if (on != was_on) {
        var buf: [Key.max]u8 = undefined;
        const every = std.fmt.bufPrint(&buf, "{s}:{s}", .{ @tagName(kind), modules.Edit.every }) catch unreachable; // a module's name and one more
        s.queue(every, pipe.enabled_field, if (on) "true" else "false", true);
    }
    if (try w.contextMenu(ui, gid)) |menu_| {
        var menu = menu_;
        defer menu.end();
        if (try menu.item(try ui.format(.layer_ungroup, &.{ui.say(words.module(kind))}), .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"G"}) })) s.group = .{ .id = kind, .on = false };
    }
    const b = body orelse return;
    defer b.end();
    var k = members.len;
    while (k > 0) {
        k -= 1;
        if (isAdjustment(members[k])) try instance(ui, list, s, c, doc, members[k], true, extras);
    }
}

/// Ctrl+G: the layers of the kind of the one in focus (or last touched) gathered, or spread;
/// F2: that layer renamed.
fn layerKeys(ui: *Ui, s: *Sidebar) void {
    if (ui.typing()) return;
    const k = ui.peekKey() orelse return;
    if (k.action != .press or k.mods.alt or k.mods.shift) return;
    const key = s.target() orelse return;
    const parsed = modules.Edit.parseKey(key.slice(), null) catch return;
    if (k.key == .g and k.mods.ctrl) {
        if (!groupable(parsed.module)) return;
        s.group = .{ .id = parsed.module, .on = !s.grouped.contains(parsed.module) };
    } else if (k.key == .f2 and !k.mods.ctrl) {
        if (parsed.instance.len == 0) return;
        s.rename_asked = true;
    } else return;
    ui.consumeKey();
    ui.requestFrame();
}

/// Instance `key` is listed in DEVELOP.
fn inStackDevelop(key: Key) bool {
    const k = modules.Edit.parseKey(key.slice(), null) catch return false;
    return k.instance.len == 0 and inDevelop(k.module);
}

pub const CaptionOptions = struct {
    /// Dim at the right.
    note: ?Ui.Label = null,
    tip: ?Ui.Label = null,
    /// A padlock after the name, with this tooltip.
    lock: ?Ui.Label = null,
    /// Folds what follows: set true when clicked; `open` as it is.
    fold: ?*bool = null,
    open: bool = true,
    /// A slight shade above it: what scrolls above passes under.
    shade: bool = false,
};

/// A group's caption in the stack: its name in small capitals on a band a step darker than the
/// panel.
pub fn caption(ui: *Ui, cid: Id, name: Ui.Label, o: CaptionOptions) Ui.Error!void {
    const t = &ui.theme;
    const in = ui.interaction(cid);
    if (o.fold) |f| if (in.clicks > 0 or w.activates(ui, cid)) {
        f.* = true;
    };
    const text = try ui.resolve(name);
    const caps = try ui.arena().alloc(u8, text.len);
    for (text, caps) |ch, *d| d.* = std.ascii.toUpper(ch);
    try ui.open(cid, .{
        .width = .fill,
        .height = .px(caption_height),
        .padding = .{ .left = w.focus_edge + 4, .right = w.module_pad },
        .gap = 4,
        .align_y = .center,
        .fill = if (o.fold != null and in.hovered) t.control else t.band,
        .hit = o.fold != null or o.tip != null,
        .focusable = o.fold != null,
        .border = w.ring(in),
        .border_color = t.focus,
        .paint = try ui.paintWith(CaptionPaint, .{ .divider = t.divider, .shade = o.shade }, paintCaption),
    });
    if (o.fold != null) {
        try w.iconMark(ui, if (o.open) w.paintChevronDown else w.paintChevronRight, t.text_dim, .{ .width = 14, .height = caption_height });
    } else try ui.leaf(.none, .{ .width = .px(14) });
    try ui.textIn(.none, .{ .data = caps }, .{ .size = t.small_size - 1, .weight = .semibold, .color = t.text_dim }, .{ .width = .fit_content });
    if (o.lock) |tip| {
        const lid = Id.from(cid, @src(), 0);
        try ui.leaf(lid, .{ .width = .px(16), .height = .px(caption_height), .hit = true, .paint = try ui.paintWith(LockPaint, .{ .color = t.text_off }, paintLockMark) });
        try w.tooltip(ui, lid, tip);
    }
    try ui.leaf(.none, .{ .width = .fill });
    if (o.note) |n| try ui.textIn(.none, n, .{ .size = t.small_size - 1, .color = t.text_dim }, .{ .width = .fit_content, .clip = true });
    ui.close();
    if (o.tip) |tip| try w.tooltip(ui, cid, tip);
}

const LockPaint = struct { color: u32 };

fn paintLockMark(v: *const LockPaint, p: *Ui.Painter, a: Ui.Rect) std.mem.Allocator.Error!void {
    try w.paintLock(p, a, v.color);
}

const CaptionPaint = struct { divider: u32, shade: bool };

/// A caption's lines: one under it, one over it; with `shade`, a shadow above fading up.
fn paintCaption(v: *const CaptionPaint, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    if (v.shade) {
        const parts = [_]u32{ 0x30, 0x1c, 0x0e, 0x06 };
        for (parts, 0..) |n, i| try p.rect(.{ .x = a.x, .y = a.y - 1 - @as(f32, @floatFromInt(i)), .w = a.w, .h = 1 }, n << 24, 0, 0);
    }
    try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = 1 }, v.divider, 0, 0);
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, v.divider, 0, 0);
}

/// "Show [All ▾]" and the tags' switch: which categories the stack lists, and whether each
/// layer names its own.
fn filterRow(ui: *Ui, rid: Id, s: *Sidebar) Ui.Error!void {
    const t = &ui.theme;
    var labels: [Category.shown.len + 1]Ui.Label = undefined;
    labels[0] = .{ .str = .stack_all };
    for (Category.shown, labels[1..]) |cat, *l| l.* = .{ .str = cat.label() };
    var sel: usize = switch (s.filter) {
        .all => 0,
        .only => |o| 1 + (std.mem.findScalar(Category, Category.shown, o) orelse 0),
    };
    try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 6 });
    try ui.textIn(.none, .{ .str = .stack_show }, .{ .size = t.text_size, .color = t.text_dim }, .{ .width = .fit_content });
    const did = Id.from(rid, @src(), 0);
    if (try w.dropdown(ui, did, &labels, &sel, .{})) {
        s.filter = if (sel == 0) .all else .{ .only = Category.shown[sel - 1] };
        ui.requestFrame();
    }
    try w.tooltip(ui, did, .{ .str = .tip_stack_show });
    _ = try w.iconSwitch(ui, Id.from(rid, @src(), 0), &s.tags, paintTag, .{ .width = 28, .height = t.control_height, .tip = .{ .str = .tip_stack_tags } });
    ui.close();
}

/// A tag: a label's outline pointing right, with its hole.
fn paintTag(p: *Ui.Painter, a: Ui.Rect, color: u32) Allocator.Error!void {
    const x = @round(a.x + (a.w - 14) / 2);
    const cy = @round(a.y + a.h / 2);
    const pts = [_]Ui.Point{ .{ .x = x, .y = cy - 5 }, .{ .x = x + 8, .y = cy - 5 }, .{ .x = x + 13, .y = cy }, .{ .x = x + 8, .y = cy + 5 }, .{ .x = x, .y = cy + 5 }, .{ .x = x, .y = cy - 5 } };
    for (pts[0 .. pts.len - 1], pts[1..]) |q, r| try p.line(q, r, 1.3, color);
    try p.rect(.{ .x = x + 3, .y = cy - 1.5, .w = 3, .h = 3 }, color, 1.5, 0);
}

/// A line or two of words on the panel.
fn note(ui: *Ui, line: Ui.Label, hint: ?Ui.Label) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10 }, .gap = 2 });
    try ui.textIn(.none, line, .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
    if (hint) |h| try ui.textIn(.none, h, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// The module's presets side by side, low, medium and high; none chosen once its values are
/// another's. A DEVELOP module off until asked for (raw denoise) has Off first: switched off.
fn presetRow(ui: *Ui, rid: Id, s: *Sidebar, key: Key, inst: modules.Edit.Instance) Ui.Error!void {
    const levels = std.enums.values(modules.Level);
    const id = inst.id();
    const off: usize = @intFromBool(inst.name.len == 0 and inDevelop(id) and modules.info(id).presence == .off);
    const now = modules.presetOf(inst.params);
    var labels: [levels.len + 1]Ui.Label = undefined;
    if (off == 1) labels[0] = .{ .str = .value_off };
    for (levels, labels[off..][0..levels.len]) |l, *d| d.* = .{ .str = words.preset(l) };
    const n = levels.len + off;
    // None chosen while the values are another's (Custom).
    var sel: usize = if (off == 1 and !inst.enabled) 0 else if (now) |l| off + @backingInt(l) else n;
    const before = sel;
    const did = try w.segmented(ui, rid, labels[0..n], &sel, .{});
    try w.tooltip(ui, rid, .{ .str = .tip_preset });
    if (!did or sel >= n or sel == before) return;
    if (off == 1 and sel == 0) {
        s.queue(key.slice(), pipe.enabled_field, "false", true);
    } else s.preset = .{ .key = key, .level = levels[sel - off] };
    ui.requestFrame();
}

/// What a module shows of the rest of the edit.
const Extras = struct {
    /// The highlights' method, in words (AgX's input range names it).
    highlights: Str,
    /// The module in focus was listed in the last frame: the others step back.
    focus_shown: bool = false,
};

/// The id of an instance's header in the list `list`.
fn moduleId(list: Id, key: Key) Id {
    return Id.from(list, @src(), std.hash.Wyhash.hash(0, key.slice()));
}

/// One instance: its layer's row, and while open its parameters (and its mask, for an
/// adjustment).
fn instance(ui: *Ui, list: Id, s: *Sidebar, c: *cv.Canvas, doc: *const Document, inst: modules.Edit.Instance, exists: bool, extras: Extras) Ui.Error!void {
    const t = &ui.theme;
    const id = inst.id();
    const info = modules.info(id);
    const key = Key.of(inst);
    const mod_id = moduleId(list, key);
    const cat = categoryOf(id).?;
    // A module asked for opens.
    if (!s.accordion) if (s.goto) |g| if (g == id and inst.name.len == 0) {
        (try ui.state(bool, mod_id, exists)).* = true;
    };
    const held = s.accordion and s.opened(key);
    if (held and s.focus.?.eql(key)) s.focus_seen = true;
    var asked: w.Fold = .none;
    const named = inst.name.len != 0;
    const title: Ui.Label = if (inst.label.len != 0) .{ .data = inst.label } else if (named) .{ .data = try displayName(ui, inst.name) } else .{ .str = words.module(id) };
    // F2 asked for this one.
    if (s.rename_asked and named and exists) if (s.target()) |tk| if (tk.eql(key)) {
        s.rename_asked = false;
        s.startRename(key, try ui.resolve(title));
    };
    const renaming = if (s.renaming) |r| r.eql(key) else false;
    var naming: w.Naming = .{ .edit = &s.label_typed, .focus = renaming and s.label_focus };
    if (renaming) s.label_focus = false;
    var reset = false;
    var presets_pressed = false;
    // What this photo has nothing for says so in its row.
    const idle = s.holds.idle(id);
    const mine: ?*own_presets.State = if (ModulePresets.holds(id) and idle == null) s.own else null;
    var on = inst.enabled;
    const was = on;
    const defaults = s.defaultsOf(id, inst.name);
    // Masks live in adjustments (named instances), never in a module's own.
    const sub = exists and named and info.masks;
    const fixed = info.fixed(inst.name) or idle != null;
    var removed = false;
    const was_open = if (s.accordion) held else (try ui.state(bool, mod_id, exists)).*;
    var thumb_clicked = false;
    const thumb: w.Thumb = if (!isAdjustment(inst)) .none else if (inst.mask.len == 0) .whole else blk: {
        const at = indexIn(&doc.edit, inst) orelse break :blk .part;
        break :blk if (s.thumbs.of(key, thumbSum(&doc.edit, at))) |m| .{ .mask = m } else .part;
    };
    const m = try w.layer(ui, mod_id, title, .{
        .shown = if (s.accordion) held else null,
        .asked = if (s.accordion) &asked else null,
        .tint = t.category[@backingInt(cat)],
        .strong = t.category_strong[@backingInt(cat)],
        .icon = moduleIcon(id),
        .kind = if (named) .{ .str = words.module(id) } else null,
        .tag = if (s.tags) .{ .str = cat.label() } else null,
        .value = if (idle != null) .{ .str = .value_not_used } else if (try ownTitle(ui, mine, inst, exists)) |title_| title_ else try summary(ui, asPhotoGets(s, inst), exists),
        .thumb = thumb,
        .thumb_clicked = if (sub) &thumb_clicked else null,
        .thumb_tip = if (!sub) null else if (inst.mask.len == 0) .{ .str = .tip_thumb_whole } else if (thumb == .part) .{ .str = .tip_thumb_reading } else .{ .str = .tip_thumb_mask },
        .visible = if (fixed) null else &on,
        .eye_tip = .{ .str = .tip_eye },
        .locked_tip = .{ .str = idle orelse .tip_eye_locked },
        .reset = &reset,
        .can_reset = exists and !std.meta.eql(inst.params, defaults),
        .reset_tip = .{ .str = .tip_reset_module },
        .presets = if (mine != null) &presets_pressed else null,
        .presets_tip = .{ .str = .own_presets_tip },
        .remove = if (exists and isAdjustment(inst)) &removed else null,
        .remove_tip = .{ .str = .tip_remove_instance },
        .dimmed = s.accordion and extras.focus_shown and s.focus != null and !held,
        .naming = if (renaming) &naming else null,
    });
    if (mine) |o| if (try own_presets.menu(ui, o, mod_id, presets_pressed, inst.params, defaults)) |picked| {
        s.last_layer = key;
        switch (picked) {
            .defaults => if (exists) s.queueReset(key.slice()),
            .preset => |p| s.own_preset = .{ .key = key, .preset = p },
        }
        ui.requestFrame();
    };
    if (s.panel) |p| if (p.eql(key)) {
        s.panel_row_now = m != null;
    };
    if (renaming) if (naming.done) |done| {
        s.renaming = null;
        ui.requestFrame();
        if (done) {
            const typed = std.mem.trim(u8, s.label_typed.slice(), " ");
            // Its own name typed back, or nothing: no label.
            const own = try displayName(ui, inst.name);
            const value = if (std.mem.eql(u8, typed, own)) "" else typed;
            if ((value.len == 0 or pipe.validLabel(value)) and !std.mem.eql(u8, value, inst.label)) s.queue(key.slice(), pipe.label_field, value, true);
        }
    };
    if (asked != .none) {
        s.fold(key, asked, held);
        s.last_layer = key;
    }
    if (exists and isAdjustment(inst)) if (try w.contextMenu(ui, mod_id)) |menu_| {
        s.last_layer = key;
        var menu = menu_;
        defer menu.end();
        if (named) if (try menu.item(.{ .str = .layer_rename }, .{ .shortcut = .{ .data = "F2" } })) {
            s.startRename(key, try ui.resolve(title));
            ui.requestFrame();
        };
        if (groupable(id)) {
            const grouped = s.grouped.contains(id);
            if (try menu.item(try ui.format(if (grouped) .layer_ungroup else .layer_group, &.{ui.say(words.module(id))}), .{ .shortcut = try ui.format(.shortcut_ctrl, &.{"G"}) })) s.group = .{ .id = id, .on = !grouped };
        }
    };
    if (on != was) s.queue(key.slice(), pipe.enabled_field, if (on) "true" else "false", true);
    if (reset) s.queueReset(key.slice());
    if (removed) s.queueRemove(key.slice());
    if (thumb_clicked) {
        s.last_layer = key;
        // The mask panel shows its mask (again: closes it).
        s.openPanel(if (s.panel != null and s.panel.?.eql(key)) null else key);
        if (s.accordion) {
            if (!was_open) s.fold(key, .toggle, false);
        } else (try ui.state(bool, mod_id, exists)).* = true;
        ui.requestFrame();
    }
    const body = m orelse return;
    defer body.end();
    if (idle) |why| return w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = why }, .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    // A masked raw denoise from an older edit: still read, no longer offered.
    if (id == .denoise and named) try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .denoise_masked_old }, .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = words.about(id) }, .{ .size = t.small_size, .color = t.text_dim }, .{ .bottom = 4 });
    const no_radius = id == .capture_sharpening and !s.holds.mosaic();
    if (no_radius) try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .linear_no_auto_radius }, .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    if (id == .lens) try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = lensRecorded(s.lens, s.shaded) }, .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    if (modules.presets(id).len != 0) try presetRow(ui, Id.from(mod_id, @src(), 0), s, key, inst);
    if (id == .local_contrast) try contrastLook(ui, mod_id, s, key, inst.params.local_contrast);
    if (id == .colour_grading) {
        try gradingBody(ui, mod_id, s, c, key, inst, defaults);
        if (sub) try maskRow(ui, mod_id, s, doc, key, inst);
        return;
    }
    if (id == .crop) return cropBody(ui, mod_id, s, key, inst, defaults);
    if (id == .retouch) return retouch_ui.body(ui, mod_id, s, doc);
    if (id == .black_white) {
        try bwBody(ui, mod_id, s, c, doc, key, inst, defaults);
        if (sub) try maskRow(ui, mod_id, s, doc, key, inst);
        return;
    }
    if (id == .colour_equalizer) {
        try equalizerBody(ui, mod_id, s, c, key, inst);
        if (sub) try maskRow(ui, mod_id, s, doc, key, inst);
        return;
    }
    const fields = info.fields;
    var k: usize = 0;
    while (k < fields.len) {
        // The fields of one group (all of them, for a module without groups).
        const g = fields[k].group;
        var end = k + 1;
        while (end < fields.len and sameGroup(fields[end].group, g)) end += 1;
        if (words.group(id, k)) |name| try groupCaption(ui, name, k == 0);
        if (id == .agx and k == range_group) try highlightsRow(ui, Id.from(mod_id, @src(), 0), s, extras.highlights);
        var advanced = false;
        for (k..end) |j| {
            if (no_radius and j == auto_radius_field) continue;
            if (fields[j].advanced) {
                advanced = true;
                continue;
            }
            try field(ui, mod_id, s, key, inst.params, defaults, j);
        }
        if (id == .agx and k == range_group) try autoRange(ui, Id.from(mod_id, @src(), 0), s, key);
        if (advanced) {
            const advanced_id = Id.from(mod_id, @src(), k);
            if (try w.section(ui, advanced_id, .{ .str = .sidebar_advanced }, .{ .open = false })) {
                const nest = try w.nested(ui, advanced_id);
                defer nest.end();
                for (k..end) |j| if (fields[j].advanced) try field(ui, mod_id, s, key, inst.params, defaults, j);
            }
        }
        k = end;
    }
    if (id == .white_balance) try picker(ui, mod_id, s, c, key);
    if (id == .graduated_density or id == .vignette) try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = if (id == .vignette) .vg_hint else .gd_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 2, .bottom = 4 });
    if (sub and id != .denoise) {
        try maskRow(ui, mod_id, s, doc, key, inst);
    } else if (exists and inst.mask.len != 0 and !named) try oldMask(ui, mod_id, s, key);
}

/// Capture sharpening's switch for the radius read from the photo.
const auto_radius_field = fieldIndex(.capture_sharpening, "auto_radius");

/// The crop's shape: its place among the fields.
const aspect_field = fieldIndex(.crop, "aspect");

/// The Crop row's body: the kept size, the shape and its flip, the angle, the tools; its
/// place and size under Advanced.
fn cropBody(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key, inst: modules.Edit.Instance, defaults: modules.Params) Ui.Error!void {
    const t = &ui.theme;
    const p = inst.params.crop;
    const uw = s.photo[0];
    const uh = s.photo[1];
    if (uw != 0 and uh != 0) {
        const sz = (if (inst.enabled) modules.crop.cropOf(p) else kernels.crop.Crop.whole).fitted(uw, uh).size(uw, uh);
        try w.paragraph(ui, Id.from(mod_id, @src(), 0), try ui.format(.crop_size, &.{ try ui.print("{d}", .{sz[0]}), try ui.print("{d}", .{sz[1]}) }), .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    }
    try cropControls(ui, mod_id, s, p, false);
    try ui.open(.none, .{ .width = .fill, .gap = 6, .padding = .{ .top = 4, .bottom = 4 } });
    const crop_id = Id.from(mod_id, @src(), 0);
    if (try w.button(ui, crop_id, .{ .str = .crop_on_photo }, .{ .kind = if (s.cropping == .frame) .primary else .normal })) s.tool_ask = .{ .toggle = .crop };
    try w.tooltip(ui, crop_id, try w.withKey(ui, .{ .str = .tip_tool_crop }, .{ .data = "C" }));
    const level_id = Id.from(mod_id, @src(), 0);
    if (try w.button(ui, level_id, .{ .str = .crop_straighten }, .{ .kind = if (s.cropping == .level) .primary else .normal })) s.tool_ask = .level;
    try w.tooltip(ui, level_id, try w.withKey(ui, .{ .str = .tip_tool_straighten }, .{ .data = "R" }));
    ui.close();
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = if (s.cropping == .level) .crop_level_hint else .crop_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 2, .bottom = 4 });
    const advanced_id = Id.from(mod_id, @src(), 0);
    if (try w.section(ui, advanced_id, .{ .str = .sidebar_advanced }, .{ .open = false })) {
        const nest = try w.nested(ui, advanced_id);
        defer nest.end();
        for (modules.info(.crop).fields, 0..) |f, j| if (f.advanced) try field(ui, mod_id, s, key, inst.params, defaults, j);
    }
}

/// The crop's shape (with its flip), the angle and, on the photo's strip, the grid; `strip`
/// lays them in a row.
fn cropControls(ui: *Ui, id: Id, s: *Sidebar, p: modules.crop.Params, strip: bool) Ui.Error!void {
    const t = &ui.theme;
    const uw = s.photo[0];
    const uh = s.photo[1];
    const names = words.choices(.crop, aspect_field);
    const labels = try ui.arena().alloc(Ui.Label, names.len);
    for (names, labels) |n, *l| l.* = .{ .str = n };
    var sel: usize = @backingInt(p.aspect);
    try ui.open(.none, .{ .width = if (strip) .fit_content else .fill, .align_y = .center, .gap = 8 });
    if (!strip) try ui.textIn(.none, .{ .str = words.param(.crop, aspect_field) }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(96) });
    if (try w.dropdown(ui, Id.from(id, @src(), 0), labels, &sel, .{})) {
        s.params = .{ .key = .fromSlice("crop"), .name = crop_entry, .params = .{ .crop = shaped(p, @fromBackingInt(@intCast(sel)), uw, uh) }, .record = true };
    }
    const flip_id = Id.from(id, @src(), 0);
    if (try w.button(ui, flip_id, .{ .str = .crop_flip }, .{})) {
        s.params = .{ .key = .fromSlice("crop"), .name = crop_entry, .params = .{ .crop = flipped(p, uw, uh) }, .record = true };
    }
    try w.tooltip(ui, flip_id, .{ .str = .tip_crop_flip });
    ui.close();
    const angle_id = Id.from(id, @src(), 0);
    if (strip) try ui.open(.none, .{ .width = .px(170), .direction = .column });
    var v = p.angle;
    const changed = try w.slider(ui, angle_id, &v, .{
        .min = -kernels.crop.max_angle,
        .max = kernels.crop.max_angle,
        .default = 0,
        .origin = 0,
        .from = 0,
        .precision = 1,
        .unit = ui.say(.unit_degrees),
        .label = .{ .str = words.param(.crop, 0) },
    });
    if (strip) ui.close();
    const held = try w.sliderHeld(ui, angle_id);
    if (held) s.held = true;
    if (changed) {
        const angle = std.math.clamp(@round(@as(f64, v) * 10) / 10, -kernels.crop.max_angle, kernels.crop.max_angle);
        s.params = .{ .key = .fromSlice("crop"), .name = level_entry, .params = .{ .crop = angled(p, angle, uw, uh) }, .record = !held };
    }
    if (!strip) return;
    const grids = [_]Ui.Label{ .{ .str = .crop_grid_thirds }, .{ .str = .crop_grid_golden } };
    var g: usize = @backingInt(s.crop_grid);
    const grid_id = Id.from(id, @src(), 0);
    if (try w.segmented(ui, grid_id, &grids, &g, .{})) s.crop_grid = @fromBackingInt(@intCast(g));
    try w.tooltip(ui, grid_id, .{ .str = .tip_crop_grid });
    const whole_id = Id.from(id, @src(), 0);
    if (try w.button(ui, whole_id, .{ .str = .crop_whole }, .{})) {
        s.params = .{ .key = .fromSlice("crop"), .name = crop_entry, .params = .{ .crop = .{ .aspect = p.aspect } }, .record = true };
    }
    try w.tooltip(ui, whole_id, .{ .str = .tip_crop_whole });
}

/// What the file records of its lens, in words; `shaded`: a map of its falloff too.
pub fn lensRecorded(l: raw.SensorImage.Lens, shaded: bool) Str {
    const vignetting = l.vignetting != null or shaded;
    if (l.distortion != null and vignetting) return .lens_recorded_both;
    if (l.distortion != null) return .lens_recorded_distortion;
    if (vignetting) return .lens_recorded_vignetting;
    return .lens_recorded_none;
}

/// A module's own instance in the edit, or as it is without one.
const Own = struct {
    inst: modules.Edit.Instance,
    exists: bool,

    fn of(doc: *const Document, s: *const Sidebar, id: modules.Id) Own {
        if (doc.edit.find(id, "")) |own| return .{ .inst = own.*, .exists = true };
        return .{ .inst = .{ .name = "", .params = s.defaultsOf(id, ""), .enabled = modules.info(id).implied() }, .exists = false };
    }

    /// Set otherwise than a photo starts with.
    fn changed(o: Own) bool {
        return o.exists and (o.inst.enabled != modules.info(o.inst.id()).implied() or !std.meta.eql(o.inst.params, modules.defaults(o.inst.id())));
    }

    fn key(o: Own) Key {
        return Key.of(o.inst);
    }
};

/// The Sensor row: the repairs of what the sensor and the lens recorded (hot pixels,
/// highlights, chromatic aberration, the demosaic's false colours), each part its own module,
/// in one row of compact lines.
fn sensor(ui: *Ui, list: Id, s: *Sidebar, doc: *const Document, extras: Extras) Ui.Error!void {
    const t = &ui.theme;
    const key = sensorKey();
    const mod_id = moduleId(list, key);
    const held = s.accordion and s.opened(key);
    if (held and s.focus.?.eql(key)) s.focus_seen = true;
    const hot: Own = .of(doc, s, .hot_pixels);
    const hl: Own = .of(doc, s, .highlights);
    const dm: Own = .of(doc, s, .demosaic);
    const ca: Own = .of(doc, s, .chromatic_aberration);
    const method: Str = if (!hl.inst.enabled) .value_off else words.choices(.highlights, 0)[@backingInt(hl.inst.params.highlights.method)];
    const level = dm.inst.params.demosaic.false_colour;
    const level_word = words.choices(.demosaic, 0)[@backingInt(level)];
    var asked: w.Fold = .none;
    var reset = false;
    const cat: Category = .raw;
    const m = try w.layer(ui, mod_id, .{ .str = .sensor }, .{
        .shown = if (s.accordion) held else null,
        .asked = if (s.accordion) &asked else null,
        .tint = t.category[@backingInt(cat)],
        .strong = t.category_strong[@backingInt(cat)],
        .icon = icon.sensor,
        .tag = if (s.tags) .{ .str = cat.label() } else null,
        .value = if (s.holds == .grey) .{ .str = method } else try ui.format(.value_sensor, &.{ ui.say(method), ui.say(level_word) }),
        .eyeless = true,
        .reset = &reset,
        .can_reset = hot.changed() or hl.changed() or dm.changed() or ca.changed(),
        .reset_tip = .{ .str = .tip_sensor_reset },
        .dimmed = s.accordion and extras.focus_shown and s.focus != null and !held,
    });
    if (asked != .none) {
        s.fold(key, asked, held);
        s.last_layer = key;
    }
    if (reset) for ([_]Own{ hot, hl, dm, ca }) |o| if (o.exists) s.queueReset(o.key().slice());
    const body = m orelse return;
    defer body.end();

    const mosaic = s.holds.mosaic();
    const colour = s.holds != .grey;
    // Hot pixels: on or off.
    {
        const rid = Id.from(mod_id, @src(), 0);
        try sensorLine(ui, rid, .module_hot_pixels, .sensor_hot_pixels_hint, if (mosaic) .about_module_hot_pixels else .linear_no_photosites);
        var on = hot.inst.enabled;
        if (!mosaic) {
            try ui.text(.none, .{ .str = .value_not_used }, .{ .size = t.small_size, .color = t.text_dim });
        } else if (try w.toggle(ui, Id.from(mod_id, @src(), 0), &on, null)) s.queue(hot.key().slice(), pipe.enabled_field, if (on) "true" else "false", true);
        ui.close();
    }
    // Highlights: a method, or off.
    {
        const rid = Id.from(mod_id, @src(), 0);
        try sensorLine(ui, rid, .module_highlights, .sensor_highlights_hint, .about_module_highlights);
        const names = words.choices(.highlights, 0);
        var labels: [3]Ui.Label = undefined;
        for (names, labels[0..names.len]) |n, *l| l.* = .{ .str = n };
        labels[names.len] = .{ .str = .value_off };
        var sel: usize = if (!hl.inst.enabled) names.len else @backingInt(hl.inst.params.highlights.method);
        if (try w.dropdown(ui, Id.from(mod_id, @src(), 0), labels[0 .. names.len + 1], &sel, .{ .width = .px(sensor_control) })) {
            const k = hl.key();
            if (sel == names.len) {
                s.queue(k.slice(), pipe.enabled_field, "false", true);
            } else {
                if (!hl.inst.enabled) s.queue(k.slice(), pipe.enabled_field, "true", true);
                if (sel != @backingInt(hl.inst.params.highlights.method)) s.queue(k.slice(), "method", @tagName(@as(kernels.highlights.Method, @fromBackingInt(@intCast(sel)))), true);
            }
        }
        ui.close();
    }
    // Chromatic aberration: the lateral one on or off, then the purple fringe's level. Switched
    // off as a whole (from the command line), both read off; turning either on again leaves
    // the other off.
    {
        const rid = Id.from(mod_id, @src(), 0);
        try sensorLine(ui, rid, .param_chromatic_aberration_lateral, .sensor_lateral_hint, if (mosaic) .tip_sensor_lateral else .linear_no_photosites);
        var on = ca.inst.enabled and ca.inst.params.chromatic_aberration.lateral;
        if (!mosaic) {
            try ui.text(.none, .{ .str = .value_not_used }, .{ .size = t.small_size, .color = t.text_dim });
        } else if (try w.toggle(ui, Id.from(mod_id, @src(), 0), &on, null)) {
            const k = ca.key();
            if (on and !ca.inst.enabled) {
                s.queue(k.slice(), pipe.enabled_field, "true", true);
                s.queue(k.slice(), "fringe", "off", true);
            }
            s.queue(k.slice(), "lateral", if (on) "true" else "false", true);
        }
        ui.close();
    }
    {
        const rid = Id.from(mod_id, @src(), 0);
        try sensorLine(ui, rid, .param_chromatic_aberration_fringe, .sensor_fringe_hint, if (colour) .tip_sensor_fringe else .grey_no_colour);
        const names = words.choices(.chromatic_aberration, 1);
        var labels: [3]Ui.Label = undefined;
        for (names, &labels) |n, *l| l.* = .{ .str = n };
        var sel: usize = if (ca.inst.enabled) @backingInt(ca.inst.params.chromatic_aberration.fringe) else 0;
        if (!colour) {
            try ui.text(.none, .{ .str = .value_not_used }, .{ .size = t.small_size, .color = t.text_dim });
        } else if (try w.segmented(ui, Id.from(mod_id, @src(), 0), &labels, &sel, .{ .width = .px(sensor_control) })) {
            const k = ca.key();
            if (!ca.inst.enabled) {
                s.queue(k.slice(), pipe.enabled_field, "true", true);
                s.queue(k.slice(), "lateral", "false", true);
            }
            s.queue(k.slice(), "fringe", @tagName(@as(kernels.fringe.Level, @fromBackingInt(@intCast(sel)))), true);
        }
        ui.close();
    }
    // False colours: off, low, high.
    {
        const rid = Id.from(mod_id, @src(), 0);
        try sensorLine(ui, rid, .param_demosaic_false_colour, .sensor_false_colour_hint, if (colour) .tip_sensor_false_colour else .grey_no_colour);
        const names = words.choices(.demosaic, 0);
        var labels: [3]Ui.Label = undefined;
        for (names, &labels) |n, *l| l.* = .{ .str = n };
        var sel: usize = @backingInt(level);
        if (!colour) {
            try ui.text(.none, .{ .str = .value_not_used }, .{ .size = t.small_size, .color = t.text_dim });
        } else if (try w.segmented(ui, Id.from(mod_id, @src(), 0), &labels, &sel, .{ .width = .px(sensor_control) })) {
            s.queue(dm.key().slice(), "false_colour", @tagName(@as(kernels.false_colour.Level, @fromBackingInt(@intCast(sel)))), true);
        }
        ui.close();
    }
    // The demosaic's method: the sensor decides.
    {
        const rid = Id.from(mod_id, @src(), 0);
        try sensorLine(ui, rid, .module_demosaic, .sensor_demosaic_hint, switch (s.holds) {
            .bayer => .tip_sensor_demosaic,
            .xtrans => .tip_sensor_xtrans,
            .pixels => .tip_sensor_done,
            .grey => .tip_sensor_grey,
        });
        try ui.text(.none, .{ .str = switch (s.holds) {
            .bayer => .sensor_rcd,
            .xtrans => .sensor_xtrans,
            .pixels => .sensor_done,
            .grey => .sensor_grey,
        } }, .{ .size = t.small_size, .color = t.text_dim });
        ui.close();
    }
    if (!mosaic) return;
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
    const advanced_id = Id.from(mod_id, @src(), 0);
    if (try w.section(ui, advanced_id, .{ .str = .sidebar_advanced }, .{ .open = false })) {
        const nest = try w.nested(ui, advanced_id);
        defer nest.end();
        try fieldAs(ui, mod_id, s, hot.key(), hot.inst.params, modules.defaults(.hot_pixels), 0, .sensor_hot_threshold);
    }
}

/// The width of a Sensor line's control.
const sensor_control = 150;

/// A Sensor line opened: its name over a dim hint at the left (`tip` over both); the caller
/// adds the control at the right, then closes it.
fn sensorLine(ui: *Ui, rid: Id, name: Str, hint: Str, tip: Str) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8, .padding = .{ .top = 3, .bottom = 3 } });
    try ui.open(rid, .{ .width = .fill, .direction = .column, .gap = 1, .hit = true });
    try ui.textIn(.none, .{ .str = name }, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
    try ui.textIn(.none, .{ .str = hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
    try w.tooltip(ui, rid, .{ .str = tip });
}

/// Where `inst` (one of `e`'s, by value) is among `e`'s instances.
/// Instance `key` of the edit shown.
pub fn layerOf(doc: *const Document, key: Key) ?*modules.Edit.Instance {
    const k = modules.Edit.parseKey(key.slice(), null) catch return null;
    return doc.edit.find(k.module, k.instance);
}

/// The named mask `inst`'s mask is exactly, nothing of its own beside it (no refinement):
/// the mask panel changes that named mask in its place.
pub fn namedOnly(inst: modules.Edit.Instance) ?[]const u8 {
    if (inst.mask.len != 1 or !inst.refine.isNone()) return null;
    const c = inst.mask[0];
    if (c.op != .add or c.source != .named) return null;
    return c.source.named;
}

/// The mask the panel changes for `inst`: the named mask it is made of (with its opacity),
/// else its own; null when the panel cannot show it.
pub fn editedMask(doc: *const Document, inst: modules.Edit.Instance) ?Parametric {
    if (namedOnly(inst)) |name| {
        const m = doc.edit.findMask(name) orelse return null;
        return Parametric.of(.{ .name = "", .params = inst.params, .mask = m.components, .refine = m.refine, .opacity = inst.opacity });
    }
    return Parametric.of(inst);
}

/// Layer `key` takes a mask the panel shows: an adjustment of a module with masks (a masked
/// raw denoise is no longer offered).
pub fn maskable(doc: *const Document, key: Key) bool {
    const inst = layerOf(doc, key) orelse return false;
    return inst.name.len != 0 and modules.info(inst.id()).masks and inst.id() != .denoise;
}

/// The layers of `e` using the named mask `name`, by index.
pub fn usersOf(e: *const modules.Edit, name: []const u8, out: []usize) []const usize {
    var n: usize = 0;
    for (e.instances.items, 0..) |inst, i| for (inst.mask) |c| {
        if (c.source == .named and std.mem.eql(u8, c.source.named, name)) {
            if (n < out.len) {
                out[n] = i;
                n += 1;
            }
            break;
        }
    };
    return out[0..n];
}

/// "Module · Layer" for instance `inst`.
pub fn layerName(ui: *Ui, inst: modules.Edit.Instance) Ui.Error![]const u8 {
    const kind = ui.say(words.module(inst.id()));
    const title = if (inst.label.len != 0) inst.label else if (inst.name.len != 0) try displayName(ui, inst.name) else return kind;
    return ui.print("{s} · {s}", .{ kind, title });
}

fn indexIn(e: *const modules.Edit, inst: modules.Edit.Instance) ?usize {
    for (e.instances.items, 0..) |i, k| if (i.id() == inst.id() and std.mem.eql(u8, i.name, inst.name)) return k;
    return null;
}

/// An instance's name as a layer shows it: its first letter a capital, dashes as spaces.
pub fn displayName(ui: *Ui, name: []const u8) Ui.Error![]const u8 {
    const out = try ui.arena().dupe(u8, name);
    for (out) |*ch| if (ch.* == '-' or ch.* == '_') {
        ch.* = ' ';
    };
    if (out.len != 0) out[0] = std.ascii.toUpper(out[0]);
    return out;
}

/// The name of the person's preset a layer's values are, for a row that has no number or choice
/// of its own to say.
fn ownTitle(ui: *Ui, own: ?*const own_presets.State, inst: modules.Edit.Instance, exists: bool) Ui.Error!?Ui.Label {
    const o = own orelse return null;
    if (!exists or !inst.enabled) return null;
    switch (inst.id()) {
        .agx, .denoise, .sharpen, .local_contrast, .colour_equalizer, .colour_grading, .black_white => {},
        else => return null,
    }
    const p = o.list.matching(inst.params) orelse return null;
    return .{ .data = try ui.arena().dupe(u8, p.title.slice()) };
}

/// `inst` as the photo gets it: no radius read where there are no photosites.
fn asPhotoGets(s: *const Sidebar, inst: modules.Edit.Instance) modules.Edit.Instance {
    var out = inst;
    if (!s.holds.mosaic()) switch (out.params) {
        .capture_sharpening => |*p| p.auto_radius = false,
        else => {},
    };
    return out;
}

/// What a layer's row says it is set to, at its right: a number, a preset, a choice.
fn summary(ui: *Ui, inst: modules.Edit.Instance, exists: bool) Ui.Error!?Ui.Label {
    switch (inst.params) {
        .exposure => |p| return .{ .data = try ui.number("{s}{d:.2} EV", .{ if (p.ev > 0) "+" else "", p.ev }) },
        .white_balance => |p| {
            if (p.preset == .custom) return .{ .data = try std.fmt.allocPrint(ui.arena(), "{d:.0} K", .{p.temperature}) };
            return .{ .str = words.choices(.white_balance, 0)[@backingInt(p.preset)] };
        },
        .highlights => |p| return if (!inst.enabled) .{ .str = .value_off } else .{ .str = words.choices(.highlights, 0)[@backingInt(p.method)] },
        .capture_sharpening => |p| return if (!inst.enabled) .{ .str = .value_off } else if (p.auto_radius) .{ .str = .value_auto } else .{ .data = try ui.number("{d:.2} px", .{p.radius}) },
        .denoise, .sharpen => {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            if (modules.presetOf(inst.params)) |l| return .{ .str = words.preset(l) };
            return .{ .str = .value_custom };
        },
        .hot_pixels => return if (!inst.enabled) .{ .str = .value_off } else null,
        .chromatic_aberration => |p| return if (!inst.enabled or (!p.lateral and p.fringe == .off)) .{ .str = .value_off } else null,
        .lens => |p| return if (!inst.enabled or (!p.distortion and !p.vignetting)) .{ .str = .value_off } else null,
        .crop => |p| {
            if (!inst.enabled) return .{ .str = .value_off };
            if (modules.crop.cropOf(p).isWhole()) return null;
            const shape = ui.say(words.choices(.crop, aspect_field)[@backingInt(p.aspect)]);
            if (p.angle == 0) return .{ .data = shape };
            return .{ .data = try ui.print("{s} · {s}°", .{ shape, try ui.number("{d:.1}", .{p.angle}) }) };
        },
        .graduated_density => |p| {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            return .{ .data = try ui.number("{s}{d:.1} EV", .{ if (p.density > 0) "+" else "", p.density }) };
        },
        .vignette => |p| {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            return .{ .data = try ui.number("{s}{d:.1} EV", .{ if (p.amount > 0) "+" else "", p.amount }) };
        },
        .local_contrast => |p| {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            if (Contrast.lookOf(p)) |l| return .{ .str = contrastLookWord(l.name) };
            return .{ .str = .value_custom };
        },
        .colour_equalizer => |p| {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            const E = modules.colour_equalizer;
            if (E.lookOf(p)) |l| return .{ .str = lookWord(l.name) };
            var n: usize = 0;
            for (std.enums.values(E.Curve)) |cv_| for (0..E.nodes) |k| {
                if (E.node(p, cv_, k).value != 0) n += 1;
            };
            if (n == 0) return null;
            return try ui.format(.value_nodes, &.{try ui.print("{d}", .{n})});
        },
        .colour_grading => |p| {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            const G = modules.colour_grading;
            if (G.lookOf(p)) |l| return .{ .str = gradingLookWord(l.name) };
            var n: usize = 0;
            for (std.enums.values(G.Zone)) |z| n += @intFromBool(G.changed(p, z));
            if (n == 0) return null;
            return try ui.format(.value_zones, &.{try ui.print("{d}", .{n})});
        },
        .black_white => |p| {
            if (!inst.enabled or !exists) return .{ .str = .value_off };
            if (Bw.lookOf(p)) |l| return .{ .str = bwLookWord(l.name) };
            return .{ .str = .value_custom };
        },
        .retouch => {
            // No spots: nothing to say; spots switched off: Off.
            if (!exists or inst.spots.len == 0) return null;
            if (!inst.enabled) return .{ .str = .value_off };
            if (inst.spots.len == 1) return .{ .str = .value_one_spot };
            return try ui.format(.value_spots, &.{try ui.print("{d}", .{inst.spots.len})});
        },
        .agx, .demosaic => return null,
    }
}

/// Module `id`'s icon, drawn in its category's colour.
fn moduleIcon(id: modules.Id) ?w.IconPaintFn {
    return switch (id) {
        .hot_pixels => icon.hotPixels,
        .highlights => icon.highlights,
        .chromatic_aberration => null,
        .lens => icon.lens,
        .retouch => cv.paintRetouch,
        .crop => cv.paintCrop,
        .denoise => icon.denoise,
        .demosaic => null,
        .white_balance => icon.whiteBalance,
        .capture_sharpening => icon.capture,
        .exposure => icon.exposure,
        .agx => icon.agx,
        .sharpen => icon.sharpen,
        .local_contrast => icon.localContrast,
        .graduated_density => cv.paintGraduated,
        .vignette => cv.paintVignette,
        .colour_equalizer => icon.equalizer,
        .colour_grading => icon.grading,
        .black_white => icon.blackWhite,
    };
}

/// The modules' icons, 14 px, in lines and boxes.
const icon = struct {
    const P = Ui.Painter;
    const R = Ui.Rect;
    const E = Allocator.Error;

    fn origin(a: R) [2]f32 {
        return .{ @round(a.x + (a.w - 14) / 2), @round(a.y + (a.h - 14) / 2) };
    }

    fn poly(p: *P, o: [2]f32, pts: []const [2]f32, width: f32, color: u32) E!void {
        for (pts[0 .. pts.len - 1], pts[1..]) |q, r| try p.line(.{ .x = o[0] + q[0], .y = o[1] + q[1] }, .{ .x = o[0] + r[0], .y = o[1] + r[1] }, width, color);
    }

    /// A frame cut by its diagonal, the lower half filled: light and shade.
    fn exposure(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1, .y = o[1] + 1, .w = 12, .h = 12 }, color, 2, 1.3);
        for (0..6) |i| {
            const f: f32 = @floatFromInt(i);
            try p.rect(.{ .x = o[0] + 12 - 2 * f - 1, .y = o[1] + 2 + 2 * f, .w = 2 * f + 1, .h = 2 }, color, 0, 0);
        }
    }

    /// A chip holding a 2 × 2 colour mosaic: the sensor.
    fn sensor(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1, .y = o[1] + 1, .w = 12, .h = 12 }, color, 2, 1.2);
        const faint = (color & 0x00ffffff) | ((color >> 25) << 24);
        for (0..2) |r| for (0..2) |c| {
            const f = if (r == c) color else faint;
            try p.rect(.{ .x = o[0] + 3.5 + 3.75 * @as(f32, @floatFromInt(c)), .y = o[1] + 3.5 + 3.75 * @as(f32, @floatFromInt(r)), .w = 3.25, .h = 3.25 }, f, 0, 0);
        };
    }

    /// A thermometer: a stem and its bulb.
    fn whiteBalance(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 5, .y = o[1], .w = 4, .h = 10 }, color, 2, 1.2);
        try p.rect(.{ .x = o[0] + 3.5, .y = o[1] + 7.5, .w = 7, .h = 6.5 }, color, 3.5, 0);
        try p.line(.{ .x = o[0] + 11, .y = o[1] + 3 }, .{ .x = o[0] + 13, .y = o[1] + 3 }, 1.2, color);
        try p.line(.{ .x = o[0] + 11, .y = o[1] + 6 }, .{ .x = o[0] + 13, .y = o[1] + 6 }, 1.2, color);
    }

    /// An S-shaped curve in a frame: the tone curve that forms the picture.
    fn agx(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1, .y = o[1] + 1, .w = 12, .h = 12 }, color, 2, 1.2);
        try poly(p, o, &.{ .{ 2, 12 }, .{ 4.5, 11.5 }, .{ 6, 9.5 }, .{ 8, 4.5 }, .{ 9.5, 2.5 }, .{ 12, 2 } }, 1.4, color);
    }

    /// A sun on the horizon: rays over a line.
    fn highlights(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.line(.{ .x = o[0], .y = o[1] + 12 }, .{ .x = o[0] + 14, .y = o[1] + 12 }, 1.3, color);
        try p.rect(.{ .x = o[0] + 4, .y = o[1] + 6, .w = 6, .h = 6 }, color, 3, 1.3);
        try poly(p, o, &.{ .{ 7, 1 }, .{ 7, 4 } }, 1.3, color);
        try poly(p, o, &.{ .{ 1.5, 4.5 }, .{ 3.5, 6.5 } }, 1.3, color);
        try poly(p, o, &.{ .{ 12.5, 4.5 }, .{ 10.5, 6.5 } }, 1.3, color);
    }

    /// Scattered grains, settling: three rows of dots, fewer down.
    fn denoise(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        const dots = [_][2]f32{ .{ 1, 1 }, .{ 6, 1 }, .{ 11, 1 }, .{ 3.5, 6 }, .{ 8.5, 6 }, .{ 1, 11 }, .{ 6, 11 }, .{ 11, 11 } };
        for (dots) |d| try p.rect(.{ .x = o[0] + d[0], .y = o[1] + d[1], .w = 2.2, .h = 2.2 }, color, 1.1, 0);
    }

    /// A grid of pixels, one lit.
    fn hotPixels(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1, .y = o[1] + 1, .w = 12, .h = 12 }, color, 1, 1.2);
        try p.line(.{ .x = o[0] + 5, .y = o[1] + 1 }, .{ .x = o[0] + 5, .y = o[1] + 13 }, 1, color);
        try p.line(.{ .x = o[0] + 9, .y = o[1] + 1 }, .{ .x = o[0] + 9, .y = o[1] + 13 }, 1, color);
        try p.line(.{ .x = o[0] + 1, .y = o[1] + 5 }, .{ .x = o[0] + 13, .y = o[1] + 5 }, 1, color);
        try p.line(.{ .x = o[0] + 1, .y = o[1] + 9 }, .{ .x = o[0] + 13, .y = o[1] + 9 }, 1, color);
        try p.rect(.{ .x = o[0] + 5, .y = o[1] + 5, .w = 4, .h = 4 }, color, 0, 0);
    }

    /// A lens seen from the front: its barrel and its glass.
    fn lens(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1, .y = o[1] + 1, .w = 12, .h = 12 }, color, 6, 1.2);
        try p.rect(.{ .x = o[0] + 4, .y = o[1] + 4, .w = 6, .h = 6 }, color, 3, 1.2);
    }

    /// A focusing ring with its cross: the capture's own sharpness given back.
    fn capture(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 2, .y = o[1] + 2, .w = 10, .h = 10 }, color, 5, 1.3);
        try p.line(.{ .x = o[0] + 7, .y = o[1] }, .{ .x = o[0] + 7, .y = o[1] + 4 }, 1.3, color);
        try p.line(.{ .x = o[0] + 7, .y = o[1] + 10 }, .{ .x = o[0] + 7, .y = o[1] + 14 }, 1.3, color);
        try p.line(.{ .x = o[0], .y = o[1] + 7 }, .{ .x = o[0] + 4, .y = o[1] + 7 }, 1.3, color);
        try p.line(.{ .x = o[0] + 10, .y = o[1] + 7 }, .{ .x = o[0] + 14, .y = o[1] + 7 }, 1.3, color);
    }

    /// Three overlapping rings: a grade of three zones.
    fn grading(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        for ([_][2]f32{ .{ 7, 4.5 }, .{ 4.5, 9 }, .{ 9.5, 9 } }) |c| {
            try p.rect(.{ .x = o[0] + c[0] - 4, .y = o[1] + c[1] - 4, .w = 8, .h = 8 }, color, 4, 1.2);
        }
    }

    /// A circle, its left half filled: black and white.
    fn blackWhite(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1.5, .y = o[1] + 1.5, .w = 11, .h = 11 }, color, 5.5, 1.2);
        for (0..9) |i| {
            const y = @as(f32, @floatFromInt(i)) + 2.5;
            const dy = y + 0.5 - 7;
            const half = @sqrt(@max(0, 5.5 * 5.5 - dy * dy));
            try p.rect(.{ .x = o[0] + 7 - half, .y = o[1] + y, .w = half, .h = 1 }, color, 0, 0);
        }
    }

    /// Three sliders' knobs at different heights: an equalizer.
    fn equalizer(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        for ([_][2]f32{ .{ 3, 5 }, .{ 7, 9 }, .{ 11, 4 } }) |b| {
            try p.rect(.{ .x = o[0] + b[0] - 0.5, .y = o[1] + 1.5, .w = 1, .h = 11 }, color & 0x00ffffff | 0x90000000, 0, 0);
            try p.rect(.{ .x = o[0] + b[0] - 2, .y = o[1] + b[1] - 1.5, .w = 4, .h = 3 }, color, 1, 0);
        }
    }

    /// A frame cut by its diagonal, the lower half filled, a small square inside it straddling
    /// the two: detail against its surroundings.
    fn localContrast(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try p.rect(.{ .x = o[0] + 1, .y = o[1] + 1, .w = 12, .h = 12 }, color, 2, 1.2);
        for (0..6) |i| {
            const f: f32 = @floatFromInt(i);
            try p.rect(.{ .x = o[0] + 12 - 2 * f - 1, .y = o[1] + 2 + 2 * f, .w = 2 * f + 1, .h = 2 }, color, 0, 0);
        }
        try p.rect(.{ .x = o[0] + 4.5, .y = o[1] + 4.5, .w = 5, .h = 5 }, color, 0.5, 1.2);
    }

    fn sharpen(p: *P, a: R, color: u32) E!void {
        const o = origin(a);
        try poly(p, o, &.{ .{ 0.5, 12 }, .{ 4, 3 }, .{ 7, 9 }, .{ 10, 2 }, .{ 13.5, 12 } }, 1.4, color);
    }
};

/// What the panel shows of a mask: a range on each of lightness, hue and chroma (the whole
/// scale: left out), all three to be met, then refined and mixed by the opacity.
pub const Parametric = struct {
    points: [n][4]f32 = .{ ranges.Scale.lightness.whole(), ranges.Scale.hue.whole(), ranges.Scale.chroma.whole() },
    invert: [n]bool = @splat(false),
    refine: pipe.mask.Refine = .{},
    opacity: f32 = 1,
    /// A named mask of the edit the ranges are met with.
    named: ?Document.Name = null,
    /// Where on the photo: the shapes, each added or taken away in turn; the tones (the named
    /// mask and the ranges) are then met with what they make.
    shapes: [max_shapes]Shape = @splat(.{}),
    shape_len: u8 = 0,

    pub const n = 3;
    /// The most shapes the panel's mask has.
    pub const max_shapes = 8;
    /// The most parts the panel's mask has: the shapes, a named mask and the three ranges.
    pub const max_parts = max_shapes + n + 1;
    pub const scales = [n]ranges.Scale{ .lightness, .hue, .chroma };
    const channels = [n]pipe.mask.Channel{ .luminance, .hue, .chroma };

    /// A shape of the mask: drawn on the whole upright photo, added or taken away.
    pub const Shape = struct {
        subtract: bool = false,
        form: Form = .{ .gradient = .{ .from = .{ 0, 0 }, .to = .{ 0, 0 } } },

        pub const Form = union(enum) { gradient: pipe.mask.Gradient, ellipse: pipe.mask.Ellipse, path: PathShape };
        pub const Kind = std.meta.Tag(Form);

        /// A new shape of `kind`: a gradient from the top down to the middle, an ellipse in
        /// the middle (a path is drawn first: a triangle in the middle stands for one).
        pub fn start(kind: Kind, subtract: bool) Shape {
            return .{ .subtract = subtract, .form = switch (kind) {
                .gradient => .{ .gradient = .{ .from = .{ 0.5, 0.5 }, .to = .{ 0.5, 0.15 } } },
                .ellipse => .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.3, 0.2 }, .feather = 0.5 } },
                .path => .{ .path = PathShape.of(.{ .nodes = &.{ .{ .at = .{ 0.5, 0.3 } }, .{ .at = .{ 0.7, 0.7 } }, .{ .at = .{ 0.3, 0.7 } } } }).? },
            } };
        }

        /// Where its pin lies: a gradient's middle, an ellipse's centre, the middle of a
        /// path's points (fractions).
        pub fn centre(sh: Shape) [2]f64 {
            return switch (sh.form) {
                .gradient => |g| .{ (g.from[0] + g.to[0]) / 2, (g.from[1] + g.to[1]) / 2 },
                .ellipse => |e| .{ e.centre[0], e.centre[1] },
                .path => |*pa| pa.centre(),
            };
        }

        /// As a part of a mask (a path's nodes stay `sh`'s).
        pub fn source(sh: *const Shape) pipe.mask.Source {
            return switch (sh.form) {
                .gradient => |g| .{ .gradient = g },
                .ellipse => |e| .{ .ellipse = e },
                .path => |*pa| .{ .path = pa.path() },
            };
        }
    };

    /// A closed path of a mask, its nodes held in place (unused ones left zero).
    pub const PathShape = struct {
        nodes: [max_nodes]pipe.mask.Node = @splat(.{ .at = .{ 0, 0 } }),
        len: u8 = 0,
        feather: f32 = default_feather,

        /// The most nodes the panel's path has.
        pub const max_nodes = cv.max_path_nodes;
        pub const default_feather = (pipe.mask.Path{ .nodes = &.{} }).feather;

        /// `pa` held here; null when it has more nodes than the panel's paths.
        pub fn of(pa: pipe.mask.Path) ?PathShape {
            if (pa.nodes.len > max_nodes) return null;
            var out: PathShape = .{ .feather = pa.feather, .len = @intCast(pa.nodes.len) };
            @memcpy(out.nodes[0..pa.nodes.len], pa.nodes);
            return out;
        }

        pub fn path(ps: *const PathShape) pipe.mask.Path {
            return .{ .nodes = ps.nodes[0..ps.len], .feather = ps.feather };
        }

        pub fn centre(ps: *const PathShape) [2]f64 {
            if (ps.len == 0) return .{ 0.5, 0.5 };
            var lo: [2]f32 = ps.nodes[0].at;
            var hi = lo;
            for (ps.nodes[0..ps.len]) |node| for (0..2) |j| {
                lo[j] = @min(lo[j], node.at[j]);
                hi[j] = @max(hi[j], node.at[j]);
            };
            return .{ (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2 };
        }

        /// Node `i` taken out (three stay at least).
        pub fn removeNode(ps: *PathShape, i: usize) bool {
            if (ps.len <= pipe.mask.Path.min_nodes or i >= ps.len) return false;
            var k = i;
            while (k + 1 < ps.len) : (k += 1) ps.nodes[k] = ps.nodes[k + 1];
            ps.len -= 1;
            ps.nodes[ps.len] = .{ .at = .{ 0, 0 } };
            return true;
        }
    };

    /// The shapes in use.
    pub fn shapeSlice(m: *const Parametric) []const Shape {
        return m.shapes[0..m.shape_len];
    }

    /// `sh` added after the others (when there is room).
    pub fn addShape(m: *Parametric, sh: Shape) bool {
        if (m.shape_len == max_shapes) return false;
        m.shapes[m.shape_len] = sh;
        m.shape_len += 1;
        return true;
    }

    /// Shape `i` taken out, those after it moved up.
    pub fn removeShape(m: *Parametric, i: usize) void {
        if (i >= m.shape_len) return;
        var k = i;
        while (k + 1 < m.shape_len) : (k += 1) m.shapes[k] = m.shapes[k + 1];
        m.shape_len -= 1;
        m.shapes[m.shape_len] = .{};
    }

    /// `inst`'s mask as the panel shows it; null when it has parts the panel cannot show
    /// (shapes after the tones, a shape met by intersecting, other channels, two ranges on
    /// one, another way of combining).
    pub fn of(inst: modules.Edit.Instance) ?Parametric {
        var out: Parametric = .{ .refine = inst.refine, .opacity = inst.opacity };
        var seen: [n]bool = @splat(false);
        var k: usize = 0;
        // The shapes first, each added or taken away.
        while (k < inst.mask.len) : (k += 1) {
            const c = inst.mask[k];
            const form: Shape.Form = switch (c.source) {
                .gradient => |g| .{ .gradient = g },
                .ellipse => |e| .{ .ellipse = e },
                .path => |pa| .{ .path = PathShape.of(pa) orelse return null },
                else => break,
            };
            if (c.op == .intersect or !out.addShape(.{ .subtract = c.op == .subtract, .form = form })) return null;
        }
        const first = k;
        for (inst.mask[first..], first..) |c, j| {
            // The first part met with the whole picture is the part itself.
            if (c.op != .intersect and !(j == 0 and c.op == .add)) return null;
            const r = switch (c.source) {
                .range => |r| r,
                .named => |name| {
                    if (j != first or name.len > pipe.max_name) return null;
                    out.named = .of(name);
                    continue;
                },
                else => return null,
            };
            const ch = std.mem.findScalar(pipe.mask.Channel, &channels, r.channel) orelse return null;
            if (seen[ch]) return null;
            seen[ch] = true;
            out.points[ch] = r.points;
            out.invert[ch] = r.invert;
        }
        return out;
    }

    /// Feathering added around a sample's span, per scale: where the mask fades out.
    pub const sample_feather = [n]f32{ 10, 15, 8 };

    /// `m` with its ranges taken from a sample of the photo: each scale full over the sample's
    /// span and fading out beyond it; a hue only when the sample has one (else all hues).
    /// Its inversions are cleared; refinements and opacity kept.
    pub fn fromSample(m: Parametric, sample: kernels.mask.Sampled) Parametric {
        var out = m;
        out.invert = @splat(false);
        out.points[0] = linear(sample.lightness, sample_feather[0], 100);
        out.points[2] = linear(sample.chroma, sample_feather[2], 100);
        out.points[1] = ranges.Scale.hue.whole();
        if (sample.hue) |h| if (h[1] - h[0] + 2 * sample_feather[1] < 360) {
            var p: [4]f32 = .{ h[0] - sample_feather[1], h[0], h[1], h[1] + sample_feather[1] };
            if (p[0] < 0) for (&p) |*v| {
                v.* += 360;
            };
            out.points[1] = tenths(p);
        };
        return out;
    }

    fn linear(span: [2]f32, feather: f32, top: f32) [4]f32 {
        const lo = std.math.clamp(span[0], 0, top);
        const hi = std.math.clamp(span[1], lo, top);
        return tenths(.{ @max(lo - feather, 0), lo, hi, @min(hi + feather, top) });
    }

    fn tenths(p: [4]f32) [4]f32 {
        var out = p;
        for (&out) |*v| v.* = @round(v.* * 10) / 10 + 0.0;
        return out;
    }

    /// The mask's parts, in `buf`: a range that takes the whole scale is left out.
    pub fn components(m: *const Parametric, buf: *[max_parts]pipe.mask.Component) []const pipe.mask.Component {
        var len: usize = 0;
        for (m.shapes[0..m.shape_len]) |*sh| {
            buf[len] = .{ .op = if (sh.subtract) .subtract else .add, .source = sh.source() };
            len += 1;
        }
        if (m.named) |*name| {
            buf[len] = .{ .op = if (len == 0) .add else .intersect, .source = .{ .named = name.slice() } };
            len += 1;
        }
        for (0..n) |j| {
            if (!m.invert[j] and std.meta.eql(m.points[j], scales[j].whole())) continue;
            buf[len] = .{ .op = if (len == 0) .add else .intersect, .source = .{ .range = .{ .channel = channels[j], .points = m.points[j], .invert = m.invert[j] } } };
            len += 1;
        }
        return buf[0..len];
    }
};

/// The line of a layer's body about its mask: which (a named mask and how many layers use
/// it, or its own), and a click opens the mask panel beside the sidebar on it (or closes it).
fn maskRow(ui: *Ui, mod_id: Id, s: *Sidebar, doc: *const Document, key: Key, inst: modules.Edit.Instance) Ui.Error!void {
    const t = &ui.theme;
    const rid = Id.from(mod_id, @src(), 0);
    const in = ui.interaction(rid);
    const open = if (s.panel) |k| k.eql(key) else false;
    var named: ?[]const u8 = null;
    for (inst.mask) |cm| if (cm.source == .named) {
        named = cm.source.named;
    };
    const what: Ui.Label = if (named) |n| blk: {
        var buf: [Edit.max_instances]usize = undefined;
        const users = usersOf(&doc.edit, n, &buf).len;
        break :blk try ui.format(if (users == 1) .mask_row_named_one else .mask_row_named, &.{ try displayName(ui, n), try ui.print("{d}", .{users}) });
    } else if (inst.mask.len == 0) .{ .str = .mask_row_whole } else .{ .str = .mask_row_own };
    try ui.open(rid, .{
        .width = .fill,
        .height = .px(30),
        .gap = 8,
        .align_y = .center,
        .padding = .{ .left = 8, .right = 4 },
        .fill = if (open) t.control_press else if (in.hovered) t.control_hover else t.control,
        .radius = t.radius_sm,
        .hit = true,
    });
    try w.iconMark(ui, w.paintMask, if (open) t.accent else t.text_dim, .{ .width = 18, .height = 30 });
    try ui.textIn(.none, .{ .str = .mask }, .{ .size = t.small_size, .color = t.text_dim }, .{});
    try ui.textIn(.none, what, .{ .size = t.small_size, .weight = .semibold, .color = t.text }, .{ .width = .fill, .clip = true });
    // The panel opens on the sidebar's left.
    try w.iconMark(ui, w.paintChevronLeft, if (open) t.accent else t.text_dim, .{ .width = 18, .height = 30 });
    ui.close();
    try w.tooltip(ui, rid, .{ .str = if (open) .tip_mask_row_close else .tip_mask_row });
    if (in.clicks > 0) {
        s.openPanel(if (open) null else key);
        ui.requestFrame();
    }
}

const Edit = modules.Edit;

/// The mask panel's width, beside the sidebar.
pub const panel_width = 300;
/// The least room the photo keeps beside a panel pushing it: narrower, the panel lies over it.
pub const panel_photo_min = 520;

/// The mask panel beside the sidebar, on `Sidebar.panel`'s layer: what it is the mask of, and
/// for a named mask how many layers use it (and Detach), then its shapes, ranges and
/// refinements. `over`: laid over the photo, `room` high (the photo's room). `left`: the sidebar
/// is at the left of the photo.
pub fn maskPanel(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, c: *cv.Canvas, over: bool, left: bool, room: f32) Ui.Error!void {
    const shown = s.panelLayer(doc);
    // Beside the photo it slides in and out, the photo making room; over it, it fades.
    if (!over and !try ui.beginFold(id, shown != null, .row)) return;
    defer if (!over) ui.endFold();
    const key = shown orelse return;
    const inst = layerOf(doc, key).?.*;
    const t = &ui.theme;
    const fl: ?Ui.Float = if (over) if (left)
        .{ .anchor = .parent, .at = .{ .start, .start }, .offset = .{ .x = 10, .y = 10 } }
    else
        .{ .anchor = .parent, .at = .{ .end, .start }, .pivot = .{ .end, .start }, .offset = .{ .x = -10, .y = 10 } } else null;
    try ui.open(id, .{
        .width = .px(panel_width),
        .height = if (over) .px(@max(room - 20, 120)) else .fill,
        .direction = .column,
        .fill = t.module_body,
        .float = fl,
        .radius = if (over) 6 else 0,
        .motion = if (over) .pop else .fold,
        .hit = true,
        .paint = try ui.paintWith(PanelEdge, .{ .divider = t.divider, .over = over, .left = left }, paintPanelEdge),
    });
    defer ui.close();
    const named = namedOnly(inst);
    // The header: what is changed; the start it was born with (↺); ×.
    try ui.open(.none, .{ .width = .fill, .height = .px(44), .gap = 8, .align_y = .center, .padding = .{ .left = w.module_pad + 2, .right = 6 }, .paint = try ui.paintWith(u32, t.divider, paintBottomLine) });
    try w.iconMark(ui, w.paintMask, t.accent, .{ .width = 18, .height = 44 });
    try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 1 });
    const title: Ui.Label = if (named) |n| .{ .data = try displayName(ui, n) } else .{ .str = .panel_own };
    try ui.textIn(.none, title, .{ .size = t.text_size, .weight = .semibold, .color = t.text }, .{ .width = .fill, .clip = true });
    try ui.textIn(.none, try ui.format(.panel_of, &.{try layerName(ui, inst)}), .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
    const start = Start.of(inst.name);
    if (start) |st| {
        const now = Parametric.of(inst);
        const can = if (now) |n| !std.meta.eql(n, st.mask()) else true;
        const bid = Id.from(id, @src(), 0);
        if (try w.iconButton(ui, bid, w.paintReset, .{ .tip = .{ .str = .tip_mask_reset }, .enabled = can })) {
            s.mask = .{ .key = key, .mask = st.mask(), .record = true };
            ui.requestFrame();
        }
    }
    const xid = Id.from(id, @src(), 0);
    if (try w.iconButton(ui, xid, w.paintDelete, .{ .tip = try w.withKey(ui, .{ .str = .tip_panel_close }, .{ .data = "Esc" }) })) {
        s.panel = null;
        ui.requestFrame();
    }
    ui.close();
    if (named) |n| {
        var buf: [Edit.max_instances]usize = undefined;
        const users = usersOf(&doc.edit, n, &buf).len;
        try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center, .padding = .{ .left = w.module_pad + 2, .right = w.module_pad, .top = 8, .bottom = 8 }, .fill = t.panel, .paint = try ui.paintWith(u32, t.divider, paintBottomLine) });
        const said: Ui.Label = if (users > 1) try ui.format(.panel_used_by, &.{try ui.print("{d}", .{users})}) else .{ .str = .panel_used_once };
        try w.paragraph(ui, Id.from(id, @src(), 0), said, .{ .size = t.small_size, .color = t.text_dim }, .{});
        const did = Id.from(id, @src(), 0);
        if (try w.button(ui, did, .{ .str = .panel_detach }, .{ .enabled = users > 1 })) s.mask_ask = .{ .detach = .{ .key = key, .name = .of(n) } };
        try w.tooltip(ui, did, .{ .str = if (users > 1) .tip_panel_detach else .tip_panel_detach_alone });
        ui.close();
    }
    const sc = try w.scroll(ui, Id.from(id, @src(), 0), .{ .height = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 6, .bottom = 12 }, .gap = 6 });
    try maskBody(ui, Id.from(id, @src(), 0), s, c, doc, key, inst, named);
    try sc.end();
}

const PanelEdge = struct { divider: u32, over: bool, left: bool };

fn paintPanelEdge(v: *const PanelEdge, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    if (v.over) return p.rect(a, v.divider, 6, 1);
    // Towards the photo.
    try p.rect(.{ .x = if (v.left) a.x + a.w - 1 else a.x, .y = a.y, .w = 1, .h = a.h }, v.divider, 0, 0);
}

fn paintBottomLine(color: *const u32, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, color.*, 0, 0);
}

/// The mask panel's body for layer `key`: its shapes, ranges, picker, the named mask it starts
/// from, opacity and refinements. `named`: the layer is that named mask, changed in its place.
fn maskBody(ui: *Ui, sid: Id, s: *Sidebar, c: *cv.Canvas, doc: *const Document, key: Key, inst: modules.Edit.Instance, named: ?[]const u8) Ui.Error!void {
    const t = &ui.theme;
    const now = editedMask(doc, inst);
    // The mask over the photo, in yellow (M).
    if (inst.mask.len != 0) {
        const named_here = if (s.mask_key) |k| k.eql(key) else false;
        var shown = named_here and s.show_mask;
        const tid = Id.from(sid, @src(), 0);
        if (try w.toggle(ui, tid, &shown, .{ .str = .mask_show })) {
            s.mask_key = key;
            s.show_mask = shown;
        }
        try w.tooltip(ui, tid, .{ .str = .tip_mask_show });
    }
    var m = now orelse {
        try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_elsewhere }, .{ .size = t.small_size, .color = t.text_dim }, .{});
        return;
    };
    s.mask_open_next = key;
    var changed = false;
    var held = false;
    var peek = false;
    try partCaption(ui, .mask_shapes, .mask_shapes_where);
    if (try shapeRows(ui, Id.from(sid, @src(), 0), s, key, &m)) changed = true;
    try partCaption(ui, .mask_range, .mask_range_which);
    if (afterBlackWhite(doc, inst)) try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_after_bw }, .{ .size = t.small_size, .color = t.text_dim }, .{});
    const labels = [Parametric.n]Str{ .mask_lightness, .mask_hue, .mask_chroma };
    for (0..Parametric.n) |j| {
        const bid = Id.from(sid, @src(), j);
        if (try ranges.rangeBar(ui, bid, &m.points[j], .{ .scale = Parametric.scales[j], .label = .{ .str = labels[j] }, .invert = &m.invert[j] })) changed = true;
        if (ranges.rangeHeld(ui, bid)) {
            held = true;
            peek = true;
        }
        try w.tooltip(ui, bid, .{ .str = .tip_mask_range });
    }
    try maskPicker(ui, Id.from(sid, @src(), 0), s, c, key);
    if (try namedMasks(ui, Id.from(sid, @src(), 0), s, doc, key, &m, named)) changed = true;
    const Slider = struct { label: Str, max: f32, min: f32 = 0, precision: u8 };
    const opacity_id = Id.from(sid, @src(), 0);
    var pct = m.opacity * 100;
    if (try w.slider(ui, opacity_id, &pct, .{ .min = 0, .max = 100, .default = 100, .precision = 0, .unit = "%", .label = .{ .str = .mask_opacity } })) {
        m.opacity = rounded(pct, 0) / 100;
        changed = true;
    }
    if (try w.sliderHeld(ui, opacity_id)) held = true;
    const refine_id = Id.from(sid, @src(), 0);
    if (try w.section(ui, refine_id, .{ .str = .mask_refine }, .{ .open = !m.refine.isNone() })) {
        const part = try w.unfolded(ui, refine_id, 6);
        defer part.end();
        const refines = [_]Slider{
            .{ .label = .mask_feather, .max = 100, .precision = 1 },
            .{ .label = .mask_blur, .max = 100, .precision = 1 },
            .{ .label = .mask_contrast, .min = -1, .max = 1, .precision = 2 },
        };
        const values = [_]*f32{ &m.refine.feather, &m.refine.blur, &m.refine.contrast };
        for (refines, values, 0..) |r, v, j| {
            const rid = Id.from(sid, @src(), j);
            if (try w.slider(ui, rid, v, .{ .min = r.min, .max = r.max, .default = 0, .origin = if (r.min < 0) 0 else null, .precision = r.precision, .label = .{ .str = r.label } })) {
                v.* = rounded(v.*, r.precision);
                changed = true;
            }
            if (try w.sliderHeld(ui, rid)) held = true;
        }
    }
    if (held) s.held = true;
    if (changed) s.queueMask(doc, key, m, !held);
    if (changed or held) if (s.mask_key == null or !s.mask_key.?.eql(key)) {
        s.mask_key = key;
        s.show_mask = false;
    };
    if (peek) s.peek_mask = true;
}

/// Whether a black and white that is on turns the photo grey before `inst` reads its mask (its
/// finish reads its mix's mask: not after it).
fn afterBlackWhite(doc: *const Document, inst: modules.Edit.Instance) bool {
    const at = @backingInt(inst.id());
    const bw_at = @backingInt(modules.Id.black_white);
    if (at < bw_at) return false;
    for (doc.edit.instances.items) |o| {
        if (o.id() != .black_white or !o.enabled) continue;
        if (at > bw_at) return true;
        // Of black and whites, those earlier in the edit.
        if (std.mem.eql(u8, o.name, inst.name)) return false;
        return true;
    }
    return false;
}

/// A heading inside the mask panel: its name in small capitals, what it is for on the right.
fn partCaption(ui: *Ui, name: Str, what: Str) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .direction = .row, .align_y = .center, .padding = .{ .top = 4, .bottom = 2, .left = 2, .right = 2 } });
    try ui.text(.none, .{ .str = name }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim });
    try ui.leaf(.none, .{ .width = .fill });
    try ui.text(.none, .{ .str = what }, .{ .size = t.small_size, .color = t.text_dim });
    ui.close();
}

/// The mask's shapes, one row each (a click edits it on the photo: its guide laid over it),
/// whether it adds or takes away, × takes it out; then a button per kind of shape. True when
/// `m` changed here.
fn shapeRows(ui: *Ui, bid: Id, s: *Sidebar, key: Key, m: *Parametric) Ui.Error!bool {
    const t = &ui.theme;
    var changed = false;
    const chosen: ?u8 = if (s.shape) |at| (if (at.key.eql(key)) at.index else null) else null;
    for (m.shapeSlice(), 0..) |sh, i| {
        const rid = Id.from(bid, @src(), i);
        const in = ui.interaction(rid);
        const here = chosen == @as(u8, @intCast(i));
        try ui.open(rid, .{
            .width = .fill,
            .direction = .row,
            .align_y = .center,
            .gap = 6,
            .padding = .{ .left = 4, .right = 2, .top = 2, .bottom = 2 },
            .hit = true,
            .radius = t.radius_sm,
            .fill = if (here) t.control_press else if (in.hovered) t.control_hover else 0,
        });
        const kind: Parametric.Shape.Kind = sh.form;
        try w.iconMark(ui, shapeIcon(kind), if (here) t.text else t.text_dim, .{ .width = 18, .height = 24 });
        try ui.textIn(.none, .{ .str = shapeWord(kind) }, .{ .size = t.small_size, .color = t.text, .weight = if (here) .semibold else .regular }, .{ .width = .fill, .clip = true });
        var op: usize = @intFromBool(sh.subtract);
        const oid = Id.from(rid, @src(), 0);
        const ops = [_]Ui.Label{ .{ .str = .shape_add }, .{ .str = .shape_subtract } };
        if (try w.segmented(ui, oid, &ops, &op, .{ .width = .px(132) })) {
            m.shapes[i].subtract = op == 1;
            if (here) s.shape_subtract = op == 1;
            changed = true;
        }
        try w.tooltip(ui, oid, .{ .str = .tip_shape_op });
        const xid = Id.from(rid, @src(), 0);
        if (try w.iconButton(ui, xid, w.paintDelete, .{ .tip = .{ .str = .tip_shape_remove } })) s.shape_ask = .{ .remove = @intCast(i) };
        ui.close();
        if (in.clicks > 0) s.shape_ask = if (here) .done else .{ .select = @intCast(i) };
        try w.tooltip(ui, rid, .{ .str = .tip_shape_row });
    }
    try ui.open(.none, .{ .width = .fill, .direction = .row, .gap = 6 });
    const room = m.shape_len < Parametric.max_shapes;
    for ([_]Parametric.Shape.Kind{ .gradient, .ellipse, .path }, 0..) |kind, j| {
        const aid = Id.from(bid, @src(), j);
        const label: Str, const tip: Str, const key_name: []const u8 = switch (kind) {
            .gradient => .{ .mask_add_gradient, .tip_mask_add_gradient, "G" },
            .ellipse => .{ .mask_add_ellipse, .tip_mask_add_ellipse, "E" },
            .path => .{ .mask_add_path, .tip_mask_add_path, "P" },
        };
        if (try w.button(ui, aid, .{ .str = label }, .{ .kind = .ghost, .enabled = room })) {
            s.mask_open_next = key;
            s.mask_open = key;
            s.shape_ask = .{ .add = kind };
        }
        try w.tooltip(ui, aid, if (!room) .{ .str = .tip_shapes_full } else try w.withKey(ui, .{ .str = tip }, .{ .data = key_name }));
    }
    ui.close();
    return changed;
}

/// A kind of shape's icon.
pub fn shapeIcon(kind: Parametric.Shape.Kind) w.IconPaintFn {
    return switch (kind) {
        .gradient => cv.paintGradientShape,
        .ellipse => cv.paintEllipseShape,
        .path => cv.paintPathShape,
    };
}

/// A kind of shape's name.
pub fn shapeWord(kind: Parametric.Shape.Kind) Str {
    return switch (kind) {
        .gradient => .shape_gradient,
        .ellipse => .shape_ellipse,
        .path => .shape_path,
    };
}

/// A module's own instance with a mask from an older edit: said so, and × takes it off (masks
/// live in sub-modules now).
fn oldMask(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key) Ui.Error!void {
    const t = &ui.theme;
    const sid = Id.from(mod_id, @src(), 0);
    var gone = false;
    const open = try w.section(ui, sid, .{ .str = .mask }, .{ .remove = &gone, .remove_tip = .{ .str = .tip_mask_old_remove } });
    if (gone) {
        s.mask = .{ .key = key, .mask = .{}, .record = true };
        ui.requestFrame();
    }
    if (!open) return;
    try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_old }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = 6, .bottom = 4 });
}

/// A way to start a masked instance: what it takes, as a mask the panel shows.
pub const Start = enum {
    shadows,
    midtones,
    highlights,
    sky,
    empty,

    pub fn mask(st: Start) Parametric {
        var m: Parametric = .{};
        switch (st) {
            .shadows => m.points[0] = .{ 0, 0, 25, 45 },
            .midtones => m.points[0] = .{ 25, 40, 65, 80 },
            .highlights => m.points[0] = .{ 55, 75, 100, 100 },
            .sky => {
                // Any light but the darkest, blue, with some colour (not the bluish snow).
                m.points[0] = .{ 15, 30, 100, 100 };
                m.points[1] = .{ 200, 215, 265, 285 };
                m.points[2] = .{ 6, 12, 100, 100 };
            },
            .empty => {},
        }
        return m;
    }

    /// The start an instance named `name` was born with: its name, a number after it or not.
    pub fn of(instance_name: []const u8) ?Start {
        var base = instance_name;
        if (std.mem.findScalarLast(u8, base, '-')) |dash| {
            const n = base[dash + 1 ..];
            if (n.len != 0 and for (n) |ch| {
                if (!std.ascii.isDigit(ch)) break false;
            } else true) base = base[0..dash];
        }
        // Named "mask" before 0.11.13.
        if (std.mem.eql(u8, base, "mask")) return .empty;
        for (std.enums.values(Start)) |st| if (std.mem.eql(u8, st.name(), base)) return st;
        return null;
    }

    /// The new instance's name before a number makes it unique.
    pub fn name(st: Start) []const u8 {
        return switch (st) {
            .empty => "layer",
            else => @tagName(st),
        };
    }

    fn label(st: Start) Str {
        return switch (st) {
            .shadows => .mask_start_shadows,
            .midtones => .mask_start_midtones,
            .highlights => .mask_start_highlights,
            .sky => .mask_start_sky,
            .empty => .mask_start_empty,
        };
    }
};

/// The key of a new instance of `id` named after `base`, unique in `e` (`base`, then
/// `base-2`, `base-3`…).
pub fn newKey(e: *const modules.Edit, id: modules.Id, base: []const u8) Key {
    var k: Key = .{};
    var n: usize = 1;
    while (true) : (n += 1) {
        var name_buf: [pipe.max_name]u8 = undefined;
        const name = if (n == 1) base else std.fmt.bufPrint(&name_buf, "{s}-{d}", .{ base, n }) catch unreachable; // short bases
        if (e.find(id, name) != null) continue;
        var wr: std.Io.Writer = .fixed(&k.buf);
        wr.print("{s}:{s}", .{ @tagName(id), name }) catch unreachable;
        k.len = @intCast(wr.end);
        return k;
    }
}

/// "+ Add an adjustment mask", pinned under the stack: a menu of the modules an adjustment can
/// be, then where its mask starts (the whole photo first); the start chosen adds an instance of
/// the module with that mask, opened.
fn addMasked(ui: *Ui, bid: Id, s: *Sidebar, doc: *const Document) Ui.Error!void {
    const t = &ui.theme;
    var ids: [modules.list.len]modules.Id = undefined;
    var n: usize = 0;
    for (std.enums.values(modules.Id)) |id| if (groupable(id)) {
        ids[n] = id;
        n += 1;
    };
    if (n == 0) return;
    const pick_id = Id.from(bid, @src(), 0);
    const start_id = Id.from(bid, @src(), 0);
    try ui.open(.none, .{ .width = .fill, .height = .px(add_height), .align_y = .center, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 6, .bottom = 6 }, .fill = t.band, .paint = try ui.paintWith(u32, t.divider, paintTopLine) });
    if (try w.button(ui, bid, .{ .str = .mask_add }, .{ .width = .fill })) try w.openMenu(ui, pick_id);
    try w.tooltip(ui, bid, .{ .str = .tip_mask_add });
    ui.close();
    const r = ui.interaction(bid).rect orelse return;
    if (try w.menu(ui, pick_id, .{ .anchor = .{ .rect = r } })) |menu_| {
        var menu = menu_;
        defer menu.end();
        for (ids[0..n]) |id| if (try menu.item(.{ .str = words.module(id) }, .{})) {
            s.adding = id;
            try w.openMenu(ui, start_id);
        };
        // A grading matched to the camera's colours at once, on the whole photo.
        if (groupable(.colour_grading)) {
            try menu.separator();
            if (try menu.item(.{ .str = .mask_add_camera }, .{ .enabled = s.match_camera and s.match_busy == null, .tip = .{ .str = if (s.match_camera) .tip_cg_match_camera else .tip_cg_match_no_camera } })) {
                const key = newKey(&doc.edit, .colour_grading, "camera");
                s.mask = .{ .key = key, .mask = Start.empty.mask(), .record = true };
                s.match = .{ .key = key, .from = .camera };
                s.mask_key = key;
                s.show_mask = false;
                s.filter = .all;
                s.groups_open.insert(.colour_grading);
                if (s.accordion) s.fold(key, .toggle, false);
            }
        }
    }
    var menu = try w.menu(ui, start_id, .{ .anchor = .{ .rect = r } }) orelse return;
    defer menu.end();
    const id = s.adding orelse return;
    const order = [_]Start{ .empty, .shadows, .midtones, .highlights, .sky };
    for (order) |st| {
        if (st == .shadows) try menu.separator();
        if (try menu.item(try ui.format(.mask_add_start, &.{ ui.say(words.module(id)), ui.say(st.label()) }), .{})) {
            const key = newKey(&doc.edit, id, st.name());
            s.mask = .{ .key = key, .mask = st.mask(), .record = true };
            s.mask_key = key;
            s.show_mask = false;
            s.adding = null;
            // Its mask beside it, to shape.
            s.openPanel(key);
            s.filter = .all;
            // Into a group: opened, to show it.
            s.groups_open.insert(id);
            if (s.accordion) s.fold(key, .toggle, false);
        }
    }
}

fn paintTopLine(color: *const u32, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = 1 }, color.*, 0, 0);
}

/// The mask's picker: a button that lets the photo be marked; the program reads the mark for
/// the instance in `Sidebar.mask_picker` and sets the ranges from it.
fn maskPicker(ui: *Ui, bid: Id, s: *Sidebar, c: *cv.Canvas, key: Key) Ui.Error!void {
    const t = &ui.theme;
    const mine = if (s.mask_picker) |p| p.eql(key) else false;
    const active = mine and c.picking;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, bid, .{ .str = .mask_pick }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.picking = false;
            c.pick_from = null;
        } else {
            c.picking = true;
            c.picked = null;
            s.mask_picker = key;
            s.mask_note = null;
            s.picker = null;
        }
    }
    try w.tooltip(ui, bid, .{ .str = .tip_mask_pick });
    if (mine) if (s.mask_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    try ui.leaf(.none, .{ .height = .px(2) });
}

/// What instance `key`'s mask would read of `area` (fractions of the upright photo): the area
/// developed small up to that instance, in the scene's light; null when nothing can be read.
pub fn sampleArea(gpa: Allocator, io: std.Io, image: raw.SensorImage, doc: *const Document, key: []const u8, area: [4]f64) !?kernels.mask.Sampled {
    const up = image.orientation.size(image.crop.width, image.crop.height);
    const fw: f64 = @floatFromInt(up[0]);
    const fh: f64 = @floatFromInt(up[1]);
    const x0: u32 = @intFromFloat(std.math.clamp(@floor(area[0] * fw), 0, fw - 1));
    const y0: u32 = @intFromFloat(std.math.clamp(@floor(area[1] * fh), 0, fh - 1));
    const x1: u32 = @intFromFloat(std.math.clamp(@ceil((area[0] + area[2]) * fw), @as(f64, @floatFromInt(x0 + 1)), fw));
    const y1: u32 = @intFromFloat(std.math.clamp(@ceil((area[1] + area[3]) * fh), @as(f64, @floatFromInt(y0 + 1)), fh));
    const region: core.Rect = .{ .x = x0, .y = y0, .width = x1 - x0, .height = y1 - y0 };
    // Small: a sample, not the picture.
    const long = @max(region.width, region.height);
    const div = @max(1, (long + max_sample - 1) / max_sample);
    const view = try kernels.develop.uprightView(image, region, @max(region.width / div, 1), @max(region.height / div, 1));
    var plan = try doc.planBefore(key);
    defer plan.deinit();
    var rgb = try kernels.develop.sceneView(gpa, io, image, view, plan.options);
    defer rgb.deinit(gpa);
    const work = try gpa.alloc(f32, rgb.pixels.len);
    defer gpa.free(work);
    // An exposure's or a sharpening's mask reads the light with the edit's exposures in, a
    // denoise's with the picture's own; the others without.
    const k = try modules.Edit.parseKey(key, null);
    const prescale: f32 = if (k.module == .exposure or k.module == .sharpen or k.module == .denoise or k.module == .colour_equalizer or k.module == .colour_grading or k.module == .black_white) 1 else 1 / kernels.exposure.gain(plan.options.change(image));
    return kernels.mask.sampled(rgb.pixels, prescale, work);
}

/// The longest side of a picker's sample, in pixels.
const max_sample = 96;

/// The edit's named masks: which one the ranges are met with (none, or one of them), and the
/// mask saved under a name to use in other modules. True when `m` changed. `named`: the layer
/// is that named mask (`m` is its content): another choice changes the layer, queued here.
fn namedMasks(ui: *Ui, rid: Id, s: *Sidebar, doc: *const Document, key: Key, m: *Parametric, named: ?[]const u8) Ui.Error!bool {
    const t = &ui.theme;
    var changed = false;
    const masks = doc.edit.masks.items;
    if (masks.len != 0) {
        const labels = try ui.arena().alloc(Ui.Label, masks.len + 1);
        labels[0] = .{ .str = .mask_named_none };
        var sel: usize = 0;
        const current: ?[]const u8 = named orelse if (m.named) |*cur| cur.slice() else null;
        for (masks, labels[1..], 1..) |nm, *l, k| {
            l.* = .{ .data = try displayName(ui, nm.name) };
            if (current) |cur| if (std.mem.eql(u8, cur, nm.name)) {
                sel = k;
            };
        }
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
        try ui.textIn(.none, .{ .str = .mask_named }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(96) });
        if (try w.dropdown(ui, Id.from(rid, @src(), 0), labels, &sel, .{})) {
            // Starting from a named mask: its own ranges take the whole scales again.
            const next: Parametric = if (sel == 0) .{ .opacity = m.opacity } else .{ .refine = if (named != null) .{} else m.refine, .opacity = m.opacity, .named = .of(masks[sel - 1].name) };
            if (named != null) {
                // The layer leaves the named mask it is made of.
                s.mask = .{ .key = key, .mask = next, .record = true };
                ui.requestFrame();
            } else {
                if (sel == 0) m.named = null else m.* = next;
                changed = true;
            }
        }
        ui.close();
    }
    // Saving needs ranges of its own (a named mask uses no other).
    if (m.named != null or named != null) return changed;
    const mine = if (s.naming) |k| k.eql(key) else false;
    if (mine) {
        const fid = Id.from(rid, @src(), 0);
        if (s.focus_name) {
            ui.setFocus(fid);
            s.focus_name = false;
        }
        try ui.text(.none, .{ .str = .mask_name_hint }, .{ .size = t.small_size, .color = t.text_dim });
        if (try w.textField(ui, fid, &s.typed, .{})) |done| {
            s.naming = null;
            ui.requestFrame();
            if (done and pipe.validName(s.typed.slice())) s.save_named = .{ .key = key, .name = .of(s.typed.slice()), .mask = m.* };
        }
    } else {
        const bid = Id.from(rid, @src(), 0);
        if (try w.button(ui, bid, .{ .str = .mask_save_named }, .{ .width = .fill })) {
            s.naming = key;
            s.typed = .{};
            s.typed.set("mask");
            s.focus_name = true;
        }
        try w.tooltip(ui, bid, .{ .str = .tip_mask_save_named });
    }
    return changed;
}

/// M: the mask last named shown over the photo, or not.
fn maskKey(ui: *Ui, s: *Sidebar) void {
    if (ui.typing()) return;
    const k = ui.peekKey() orelse return;
    if (k.key != .m or k.action != .press or k.mods.ctrl or k.mods.alt or k.mods.shift) return;
    if (s.mask_key == null) return;
    s.show_mask = !s.show_mask;
    ui.consumeKey();
    ui.requestFrame();
}

fn sameGroup(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?, b.?);
}

/// AgX's input range: its first field's place.
const range_group = fieldIndex(.agx, "white");

/// A group's name over its fields, in small capitals of the dim text.
fn groupCaption(ui: *Ui, name: Str, first: bool) Ui.Error!void {
    const t = &ui.theme;
    const text = ui.say(name);
    const caps = try ui.arena().alloc(u8, text.len);
    for (text, caps) |ch, *d| d.* = std.ascii.toUpper(ch);
    try ui.open(.none, .{ .width = .fill, .padding = .{ .top = if (first) 0 else 10, .bottom = 2 } });
    try ui.textIn(.none, .{ .data = caps }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// "Highlight reconstruction: METHOD": a row that leads to the highlights' module.
fn highlightsRow(ui: *Ui, rid: Id, s: *Sidebar, method: Str) Ui.Error!void {
    const t = &ui.theme;
    const row = try w.listRow(ui, rid, .{ .height = 24, .padding = .{ .left = 0, .right = 4 } });
    try ui.textIn(.none, try ui.format(.agx_highlights, &.{ui.say(method)}), .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
    try ui.text(.none, .{ .data = "\u{2192}" }, .{ .size = t.small_size, .weight = .semibold, .color = t.accent });
    row.end();
    if (row.clicked) s.goto = .highlights;
    try w.tooltip(ui, rid, .{ .str = .tip_agx_highlights });
}

/// AgX's "Auto range": the program reads the photo for instance `key`.
fn autoRange(ui: *Ui, bid: Id, s: *Sidebar, key: Key) Ui.Error!void {
    const t = &ui.theme;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, bid, .{ .str = .agx_auto_range }, .{ .width = .fill })) {
        s.auto_range = key;
        s.range_note = .agx_auto_range_reading;
    }
    try w.tooltip(ui, bid, .{ .str = .tip_agx_auto_range });
    if (s.range_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
}

/// The control of parameter `k` of an instance whose defaults are `defaults`.
fn field(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key, params: modules.Params, defaults: modules.Params, k: usize) Ui.Error!void {
    return fieldAs(ui, mod_id, s, key, params, defaults, k, null);
}

/// `field`, its label `named` when given.
fn fieldAs(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key, params: modules.Params, defaults: modules.Params, k: usize, named: ?Str) Ui.Error!void {
    const id = std.meta.activeTag(params);
    const f = modules.info(id).fields[k];
    const fid = Id.from(mod_id, @src(), k);
    const label: Ui.Label = .{ .str = named orelse words.param(id, k) };
    switch (f.kind) {
        .float => |r| {
            // A white balance following a preset shows its light; moving temperature or tint
            // makes it custom from there, the other one first set to the preset's.
            const preset_light: ?Picked = switch (params) {
                .white_balance => |p| if (p.preset != .custom and (k == temperature or k == tint)) s.lights.get(p.preset) else null,
                else => null,
            };
            var v = if (preset_light) |l| (if (k == temperature) l.temperature else l.tint) else valueOf(params, k).float;
            const precision = if (f.whole) 0 else precisionOf(r.min, r.max);
            const unit = if (words.unit(f.unit)) |u| ui.say(u) else "";
            const changed = try w.slider(ui, fid, &v, .{
                .min = r.min,
                .max = r.max,
                .default = valueOf(defaults, k).float,
                .origin = if (r.min < 0 and r.max > 0) 0 else null,
                .from = valueOf(defaults, k).float,
                .precision = precision,
                .unit = unit,
                .label = label,
                .gradient = gradient(f.track),
            });
            const held = try w.sliderHeld(ui, fid);
            if (held) s.held = true;
            if (changed) {
                if (preset_light) |l| {
                    const other = if (k == temperature) tint else temperature;
                    const ov = if (k == temperature) l.tint else l.temperature;
                    var ob: [64]u8 = undefined;
                    var ow: std.Io.Writer = .fixed(&ob);
                    pipe.param.writeFloat(&ow, ov) catch unreachable; // 64 bytes hold any f32
                    s.queue(key.slice(), modules.info(id).fields[other].name, ow.buffered(), true);
                }
                var buf: [64]u8 = undefined;
                var wr: std.Io.Writer = .fixed(&buf);
                pipe.param.writeFloat(&wr, rounded(v, precision)) catch unreachable; // 64 bytes hold any f32
                s.queue(key.slice(), f.name, wr.buffered(), !held);
            }
        },
        .boolean => {
            var on = valueOf(params, k).boolean;
            if (try w.toggle(ui, fid, &on, label)) s.queue(key.slice(), f.name, if (on) "true" else "false", true);
        },
        .choice => |ch| {
            const names = words.choices(id, k);
            const labels = try ui.arena().alloc(Ui.Label, names.len);
            for (names, labels) |n, *l| l.* = .{ .str = n };
            var sel = valueOf(params, k).choice;
            const changed = if (names.len <= 3) blk: {
                try ui.text(.none, label, .{ .size = ui.theme.small_size, .color = ui.theme.text_dim });
                break :blk try w.segmented(ui, fid, labels[0..names.len], &sel, .{});
            } else blk: {
                try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
                try ui.textIn(.none, label, .{ .size = ui.theme.text_size, .color = ui.theme.text }, .{ .width = .px(96) });
                const ch_ = try w.dropdown(ui, fid, labels[0..names.len], &sel, .{});
                ui.close();
                break :blk ch_;
            };
            if (changed) s.queue(key.slice(), f.name, ch.names[sel], true);
        },
    }
}

/// The white balance's temperature and tint: their fields' places.
const temperature = fieldIndex(.white_balance, "temperature");
const tint = fieldIndex(.white_balance, "tint");

fn fieldIndex(comptime id: modules.Id, comptime name: []const u8) usize {
    for (modules.info(id).fields, 0..) |f, k| if (std.mem.eql(u8, f.name, name)) return k;
    @compileError("no field " ++ name);
}

/// The white balance's picker: a button that lets the photo be marked; the program reads the
/// mark (`Canvas.picked`) for the instance in `Sidebar.picker`.
fn picker(ui: *Ui, mod_id: Id, s: *Sidebar, c: *cv.Canvas, key: Key) Ui.Error!void {
    const t = &ui.theme;
    const bid = Id.from(mod_id, @src(), 0);
    const mine = if (s.picker) |p| p.eql(key) else false;
    const active = mine and c.picking;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, bid, .{ .str = .pick_white }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.picking = false;
            c.pick_from = null;
        } else {
            c.picking = true;
            c.picked = null;
            s.picker = key;
            s.note = null;
            s.mask_picker = null;
        }
    }
    try w.tooltip(ui, bid, .{ .str = .tip_pick_white });
    if (mine) if (s.note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
}

/// What a track shows, left to right, in the picture's terms: a lower temperature turns the
/// picture cooler, a higher tint more magenta.
fn gradient(t: pipe.param.Track) []const u32 {
    return switch (t) {
        .plain => &.{},
        .temperature => &.{ 0xff3f74d6, 0xffb8b8b8, 0xffe3a23a },
        .tint => &.{ 0xff3fa850, 0xffb8b8b8, 0xffc44cb4 },
        .saturation => &.{ 0xff8a8a8a, 0xffa87868, 0xffe0442e },
        .exposure => &.{ 0xff0c0c0c, 0xff7a7a7a, 0xfff2f2f2 },
        .hue => &hue_track,
    };
}

/// The hues round Oklab's circle, as a hue slider's track shows them.
const hue_track: [13]u32 = blk: {
    @setEvalBranchQuota(20_000);
    var out: [13]u32 = undefined;
    for (&out, 0..) |*c, k| c.* = bz_ui.ranges.scaleColor(.hue, @as(f32, @floatFromInt(k)) / 12);
    break :blk out;
};

const Value = union(enum) { float: f32, boolean: bool, choice: usize };

/// The value of parameter `k` of `params`.
fn valueOf(params: modules.Params, k: usize) Value {
    switch (params) {
        inline else => |p| {
            const P = @TypeOf(p);
            const st = @typeInfo(P).@"struct";
            inline for (st.field_names, st.field_types, 0..) |n, F, i| if (i == k) {
                const v = @field(p, n);
                return switch (@typeInfo(F)) {
                    .float => .{ .float = v },
                    .bool => .{ .boolean = v },
                    .@"enum" => |e| blk: {
                        inline for (e.field_names, 0..) |tag, j| if (std.mem.eql(u8, tag, @tagName(v))) break :blk .{ .choice = j };
                        unreachable;
                    },
                    else => comptime unreachable,
                };
            };
            unreachable;
        },
    }
}

/// Digits after the point for a range: none for a wide one (kelvin), one for ±100, two below.
pub fn precisionOf(min: f32, max: f32) u8 {
    const span = max - min;
    return if (span > 400) 0 else if (span > 20) 1 else 2;
}

/// `v` to `digits` after the point, as the slider shows it (-0 as 0).
pub fn rounded(v: f32, digits: u8) f32 {
    const scale = std.math.pow(f32, 10, @floatFromInt(digits));
    return @round(v * scale) / scale + 0.0;
}

test precisionOf {
    try std.testing.expectEqual(0, precisionOf(2000, 12000));
    try std.testing.expectEqual(1, precisionOf(-100, 100));
    try std.testing.expectEqual(2, precisionOf(-10, 10));
    try std.testing.expectEqual(@as(f32, 0.37), rounded(0.3712, 2));
    try std.testing.expectEqual(@as(u32, 0), @as(u32, @bitCast(rounded(-0.001, 2))));
}

// --- The colour equalizer ---------------------------------------------------------------------

const Equalizer = modules.colour_equalizer;
const eq_graph = bz_ui.equalizer;

/// The history entry of a change of an equalizer's nodes (a look's is its name).
pub const curves_entry = "curves";

/// Each curve's values run from −span to +span (its fields' range).
const ceq_spans = [3]f32{ 90, 100, 2 };

/// How far a drag on the photo moves a value: the whole span over this many logical pixels.
const ceq_drag_pixels = 150;

/// A look's word, by its name.
pub fn lookWord(name: []const u8) Str {
    inline for (Equalizer.looks) |l| if (std.mem.eql(u8, l.name, name)) return @field(Str, "look_" ++ l.name);
    return .value_custom;
}

/// The colour a hue (Oklab's, degrees) is called.
pub fn hueName(h: f32) Str {
    const x = @mod(h, 360);
    if (x < 40 or x >= 345) return .hue_red;
    if (x < 75) return .hue_orange;
    if (x < 120) return .hue_yellow;
    if (x < 170) return .hue_green;
    if (x < 225) return .hue_cyan;
    if (x < 285) return .hue_blue;
    if (x < 315) return .hue_purple;
    return .hue_magenta;
}

/// A curve's value as its readout shows it: degrees, percent, stops.
fn ceqValue(ui: *Ui, c: Equalizer.Curve, v: f32) Ui.Error![]const u8 {
    const sign: []const u8 = if (v > 0) "+" else if (v < 0) "−" else "";
    return switch (c) {
        .hue => ui.print("{s}{d:.0}°", .{ sign, @abs(v) }),
        .saturation => ui.print("{s}{d:.0} %", .{ sign, @abs(v) }),
        .brightness => ui.number("{s}{d:.2} EV", .{ sign, @abs(v) }),
    };
}

/// The node a press on the photo at hue `h` takes on curve `c` of `p`: a used one within its
/// half width, the nearest; else a free one; null when every one is used far from it.
pub fn ceqNodeFor(p: Equalizer.Params, c: Equalizer.Curve, h: f32) ?usize {
    var best: ?usize = null;
    var dist: f32 = 360;
    for (0..Equalizer.nodes) |k| {
        if (!Equalizer.used(p, c, k)) continue;
        const n = Equalizer.node(p, c, k);
        const d = @abs(@mod(h - n.at + 540, 360) - 180);
        if (d <= @max(n.width / 2, 15) and d < dist) {
            dist = d;
            best = k;
        }
    }
    if (best) |b| return b;
    for (0..Equalizer.nodes) |k| if (!Equalizer.used(p, c, k)) return k;
    return null;
}

/// The colour equalizer's controls: its look, the curve edited, the graph, the chosen node's
/// readout, "Adjust on the photo".
fn equalizerBody(ui: *Ui, mod_id: Id, s: *Sidebar, c: *cv.Canvas, key: Key, inst: modules.Edit.Instance) Ui.Error!void {
    const t = &ui.theme;
    const p = inst.params.colour_equalizer;
    s.ceq_seen = s.ceq_seen or (if (s.ceq_adjuster) |a| a.eql(key) else false);
    if (s.ceq_curve > 2) s.ceq_curve = 1;
    const curve: Equalizer.Curve = @fromBackingInt(@intCast(s.ceq_curve));
    // The look.
    {
        const look_id = Id.from(mod_id, @src(), 0);
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
        try ui.textIn(.none, .{ .str = .ceq_look }, .{ .size = t.text_size, .color = t.text_dim }, .{});
        var labels: [Equalizer.looks.len + 2]Ui.Label = undefined;
        labels[0] = .{ .str = .ceq_look_none };
        inline for (Equalizer.looks, 1..) |l, k| labels[k] = .{ .str = @field(Str, "look_" ++ l.name) };
        labels[labels.len - 1] = .{ .str = .value_custom };
        const neutral = std.meta.eql(p, Equalizer.Params{});
        var sel: usize = if (neutral) 0 else if (Equalizer.lookOf(p)) |l| 1 + (l - &Equalizer.looks[0]) else labels.len - 1;
        const before = sel;
        // Custom is listed only while the values are someone's own.
        const shown = if (sel == labels.len - 1) labels[0..] else labels[0 .. labels.len - 1];
        if (try w.dropdown(ui, look_id, shown, &sel, .{}) and sel != before and sel < labels.len - 1) {
            const params: Equalizer.Params = if (sel == 0) .{} else Equalizer.looks[sel - 1].params;
            const name = if (sel == 0) "none" else Equalizer.looks[sel - 1].name;
            s.params = .{ .key = key, .name = name, .params = .{ .colour_equalizer = params }, .record = true };
            s.ceq_node = null;
            ui.requestFrame();
        }
        try w.tooltip(ui, look_id, .{ .str = .tip_ceq_look });
        ui.close();
    }
    // The curve edited.
    const curve_id = Id.from(mod_id, @src(), 0);
    const curve_labels = [_]Ui.Label{ .{ .str = .group_colour_equalizer_hue }, .{ .str = .group_colour_equalizer_saturation }, .{ .str = .group_colour_equalizer_brightness } };
    if (try w.segmented(ui, curve_id, &curve_labels, &s.ceq_curve, .{})) s.ceq_node = null;
    try w.tooltip(ui, curve_id, .{ .str = .tip_ceq_curve });
    // The graph.
    const settings = Equalizer.settingsOf(p);
    var o: eq_graph.Options = .{ .nodes = undefined, .shapes = undefined, .spans = ceq_spans, .chosen = s.ceq_curve };
    for (std.enums.values(Equalizer.Curve), 0..) |cc, ci| {
        for (0..Equalizer.nodes) |k| {
            const n = Equalizer.node(p, cc, k);
            o.nodes[ci][k] = .{ .at = n.at, .value = n.value, .width = n.width, .used = Equalizer.used(p, cc, k) };
        }
        for (&o.shapes[ci], 0..) |*v, i| {
            const h = @as(f32, @floatFromInt(i)) * 360 / (eq_graph.samples - 1);
            const raw_v = kernels.colour_equalizer.curveAt(settings, cc, h) * (if (cc == .saturation) @as(f32, 100) else 1);
            v.* = std.math.clamp(raw_v / ceq_spans[ci], -1, 1);
        }
    }
    for (0..Equalizer.nodes) |k| if (!o.nodes[s.ceq_curve][k].used) {
        o.free = k;
        break;
    };
    if (s.ceq_node) |k| if (k < Equalizer.nodes and o.nodes[s.ceq_curve][k].used) {
        o.selected = k;
    };
    if (c.adjusting and s.ceq_adjuster != null and s.ceq_adjuster.?.eql(key)) o.marker = s.ceq_marker;
    const graph_id = Id.from(mod_id, @src(), 0);
    try ui.leaf(.none, .{ .height = .px(2) });
    const r = try eq_graph.graph(ui, graph_id, o);
    if (r.selected) |k| s.ceq_node = k;
    if (r.moved) |m| {
        const was = Equalizer.node(p, curve, m.node);
        const width = if (Equalizer.used(p, curve, m.node)) was.width else Equalizer.freeNode(curve, m.node).width;
        s.params = .{ .key = key, .name = curves_entry, .params = .{ .colour_equalizer = Equalizer.withNode(p, curve, m.node, .{ .at = m.at, .value = m.value, .width = width }) }, .record = false };
    }
    if (r.removed) |k| {
        s.params = .{ .key = key, .name = curves_entry, .params = .{ .colour_equalizer = Equalizer.withNode(p, curve, k, Equalizer.freeNode(curve, k)) }, .record = true };
        s.ceq_node = null;
    }
    if (r.widened) |wd| {
        const n = Equalizer.node(p, curve, wd.node);
        s.params = .{ .key = key, .name = curves_entry, .params = .{ .colour_equalizer = Equalizer.withNode(p, curve, wd.node, .{ .at = n.at, .value = n.value, .width = wd.width }) }, .record = false };
        s.ceq_node = wd.node;
    }
    if (eq_graph.held(ui, graph_id) or ui.wheelCaught(graph_id)) s.held = true;
    if (ui.wheelCaught(graph_id)) ui.wakeAt(ui.gestureEnds());
    // The chosen node, in words.
    {
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
        const shown_node: ?usize = if (r.moved) |m| m.node else o.selected;
        if (shown_node) |k| {
            const n = if (r.moved) |m| Equalizer.Node{ .at = m.at, .value = m.value, .width = o.nodes[s.ceq_curve][k].width } else Equalizer.node(p, curve, k);
            const line = try ui.format(.ceq_readout, &.{ ui.say(hueName(n.at)), try ui.print("{d:.0}", .{n.at}), try ui.print("{d:.0}", .{n.width}) });
            try ui.textIn(.none, line, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
            try ui.textIn(.none, .{ .data = try ceqValue(ui, curve, n.value) }, .{ .size = t.small_size, .color = t.text, .weight = .semibold }, .{});
        } else try ui.textIn(.none, .{ .str = .ceq_no_node }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
        ui.close();
    }
    // Adjust on the photo.
    const adjust_id = Id.from(mod_id, @src(), 0);
    const mine = if (s.ceq_adjuster) |a| a.eql(key) else false;
    const active = mine and c.adjusting;
    if (try w.button(ui, adjust_id, .{ .str = .ceq_adjust }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.adjusting = false;
            s.ceq_adjuster = null;
        } else {
            c.adjusting = true;
            c.picking = false;
            c.pick_from = null;
            s.cg_grader = null;
            s.cg_drag = null;
            s.ceq_adjuster = key;
            s.ceq_note = null;
            s.ceq_seen = true;
            s.bw_adjuster = null;
            s.bw_drag = null;
        }
        s.ceq_drag = null;
    }
    try w.tooltip(ui, adjust_id, .{ .str = .tip_ceq_adjust });
    if (mine) if (s.ceq_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    // A drag on the photo: the node taken follows it.
    if (s.ceq_drag) |d| if (d.key.eql(key)) {
        if (c.adjust_rise) |rise| {
            s.held = true;
            const span = ceq_spans[@backingInt(d.curve)];
            const value = std.math.clamp(@round((d.start + rise / ceq_drag_pixels * span) * 100) / 100 + 0.0, -span, span);
            if (value != Equalizer.node(p, d.curve, d.node).value) {
                s.params = .{ .key = key, .name = curves_entry, .params = .{ .colour_equalizer = Equalizer.withNode(p, d.curve, d.node, .{ .at = d.at, .value = value, .width = d.width }) }, .record = false };
            }
        }
        if (c.adjust_done) s.ceq_drag = null;
    };
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .ceq_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 2, .bottom = 4 });
    // The edit changes once the sidebar is drawn: shown in the next frame.
    if (s.params != null) ui.requestFrame();
}

// --- Colour grading ---------------------------------------------------------------------------

const Grading = modules.colour_grading;
const Contrast = modules.local_contrast;

/// The word of local contrast's look `name`.
pub fn contrastLookWord(name: []const u8) Str {
    inline for (Contrast.looks) |l| if (std.mem.eql(u8, l.name, name)) return @field(Str, "look_" ++ l.name);
    return .value_custom;
}

/// Local contrast's looks: one of them sets every value, one history entry; values moved by
/// hand read Custom (shown, not offered).
fn contrastLook(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key, p: Contrast.Params) Ui.Error!void {
    const t = &ui.theme;
    const look_id = Id.from(mod_id, @src(), 0);
    try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8, .padding = .{ .bottom = 8 } });
    try ui.textIn(.none, .{ .str = .ceq_look }, .{ .size = t.text_size, .color = t.text_dim }, .{});
    var labels: [Contrast.looks.len + 1]Ui.Label = undefined;
    inline for (Contrast.looks, 0..) |l, k| labels[k] = .{ .str = @field(Str, "look_" ++ l.name) };
    labels[labels.len - 1] = .{ .str = .value_custom };
    var sel: usize = if (Contrast.lookOf(p)) |l| l - &Contrast.looks[0] else labels.len - 1;
    const before = sel;
    const shown = if (sel == labels.len - 1) labels[0..] else labels[0 .. labels.len - 1];
    if (try w.dropdown(ui, look_id, shown, &sel, .{}) and sel != before and sel < Contrast.looks.len) {
        const look = Contrast.looks[sel];
        s.params = .{ .key = key, .name = look.name, .params = .{ .local_contrast = look.params }, .record = true };
        ui.requestFrame();
    }
    try w.tooltip(ui, look_id, .{ .str = .tip_lc_look });
    ui.close();
}

/// A grading look's word, by its name.
pub fn gradingLookWord(name: []const u8) Str {
    inline for (Grading.looks) |l| if (std.mem.eql(u8, l.name, name)) return @field(Str, "look_" ++ l.name);
    return .value_custom;
}

/// The history entry of a change of a grading's wheels, and of one made on the photo.
pub const tint_entry = "tint";
pub const grade_entry = "grade";
pub const zones_entry = "zones";

/// How far a drag on the photo moves a value: its whole span (−100 to 100) over this many
/// logical pixels.
const cg_drag_pixels = 400;

/// The words under each wheel.
const zone_words = [3]Str{ .group_colour_grading_shadows, .group_colour_grading_midtones, .group_colour_grading_highlights };

/// A percent as a readout shows it, signed.
fn signedPercent(ui: *Ui, v: f32) Ui.Error![]const u8 {
    const sign: []const u8 = if (v > 0) "+" else if (v < 0) "−" else "";
    return ui.print("{s}{d:.0} %", .{ sign, @abs(v) });
}

/// "Match ▾": the camera's JPEG first (greyed, saying why, when there is none), then the other
/// photos open; a choice asks the program to measure.
fn matchMenu(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key) Ui.Error!void {
    const bid = Id.from(mod_id, @src(), 0);
    const menu_id = Id.from(mod_id, @src(), 0);
    const busy = s.match_busy != null;
    if (try w.button(ui, bid, .{ .str = .cg_match }, .{ .chevron = true, .enabled = !busy })) try w.openMenu(ui, menu_id);
    try w.tooltip(ui, bid, .{ .str = .tip_cg_match });
    const r = ui.interaction(bid).rect orelse return;
    var menu = try w.menu(ui, menu_id, .{ .anchor = .{ .rect = r }, .at = .{ .end, .end }, .pivot = .{ .end, .start } }) orelse return;
    defer menu.end();
    if (try menu.item(.{ .str = .cg_match_camera }, .{ .enabled = s.match_camera, .tip = .{ .str = if (s.match_camera) .tip_cg_match_camera else .tip_cg_match_no_camera } })) {
        s.match = .{ .key = key, .from = .camera };
    }
    try menu.separator();
    if (s.match_photos_len == 0) _ = try menu.item(.{ .str = .cg_match_no_photo }, .{ .enabled = false });
    for (s.match_photos[0..s.match_photos_len]) |o| {
        if (try menu.item(.{ .data = o.name }, .{})) s.match = .{ .key = key, .from = .{ .photo = o.tab } };
    }
}

/// Under the look: while a match is measured, or after one failed, a note; after one, where it
/// was measured from. Then how much of the look or match applies (always there, so that the
/// wheels below never move under the pointer).
fn matchLine(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key, p: Grading.Params, defaults: modules.Params) Ui.Error!void {
    const t = &ui.theme;
    const busy = if (s.match_busy) |b| b.eql(key) else false;
    const noted = if (s.match_note_key) |b| b.eql(key) else false;
    if (busy) {
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 6, .padding = .{ .top = 4 } });
        try w.busy(ui, 12);
        try ui.textIn(.none, .{ .str = .cg_match_measuring }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
        ui.close();
    } else if (noted) if (s.match_note) |n| {
        try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 4 });
    };
    if (p.match != .none) try ui.textIn(.none, .{ .str = if (p.match == .camera) .cg_measured_camera else .cg_measured_photo }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true, .padding = .{ .top = 6 } });
    const params: modules.Params = .{ .colour_grading = p };
    try field(ui, mod_id, s, key, params, defaults, comptime fieldIndex(.colour_grading, "amount"));
}

/// The words over each group of looks in the menu ("None" is its first row).
const grading_headings = blk: {
    const groups = std.enums.values(Grading.LookGroup);
    var out: [groups.len]w.DropdownHeading = undefined;
    for (groups, &out) |g, *o| {
        const first = for (Grading.looks, 1..) |l, i| {
            if (l.group == g) break i;
        } else unreachable;
        o.* = .{ .before = first, .label = .{ .str = @field(Str, "look_group_" ++ @tagName(g)) } };
    }
    break :blk out;
};

/// Colour grading's controls: its look, the three wheels, the chosen zone's sliders, vibrance,
/// "Grade on the photo", and the zones' ribbon among the advanced ones.
fn gradingBody(ui: *Ui, mod_id: Id, s: *Sidebar, c: *cv.Canvas, key: Key, inst: modules.Edit.Instance, defaults: modules.Params) Ui.Error!void {
    const t = &ui.theme;
    const p = inst.params.colour_grading;
    s.cg_seen = s.cg_seen or (if (s.cg_grader) |a| a.eql(key) else false);
    if (s.cg_zone > 2) s.cg_zone = 0;
    // The look.
    {
        const look_id = Id.from(mod_id, @src(), 0);
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
        try ui.textIn(.none, .{ .str = .ceq_look }, .{ .size = t.text_size, .color = t.text_dim }, .{});
        var labels: [Grading.looks.len + 2]Ui.Label = undefined;
        labels[0] = .{ .str = .ceq_look_none };
        inline for (Grading.looks, 1..) |l, k| labels[k] = .{ .str = @field(Str, "look_" ++ l.name) };
        labels[labels.len - 1] = .{ .str = .value_custom };
        const neutral = Grading.untouched(p);
        var sel: usize = if (neutral) 0 else if (Grading.lookOf(p)) |l| 1 + (l - &Grading.looks[0]) else labels.len - 1;
        const before = sel;
        const shown = if (sel == labels.len - 1) labels[0..] else labels[0 .. labels.len - 1];
        if (try w.dropdown(ui, look_id, shown, &sel, .{ .headings = &grading_headings }) and sel != before and sel < labels.len - 1) {
            const params: Grading.Params = Grading.withEdgesOf(if (sel == 0) .{} else Grading.looks[sel - 1].params, p);
            const name = if (sel == 0) "none" else Grading.looks[sel - 1].name;
            s.params = .{ .key = key, .name = name, .params = .{ .colour_grading = params }, .record = true };
            ui.requestFrame();
        }
        try w.tooltip(ui, look_id, .{ .str = .tip_ceq_look });
        try matchMenu(ui, mod_id, s, key);
        ui.close();
    }
    try matchLine(ui, mod_id, s, key, p, defaults);
    // The wheels, and their zones' names under them (a dot by a changed one).
    var o: bz_ui.wheels.Options = .{ .tints = undefined, .chosen = s.cg_zone };
    for (std.enums.values(Grading.Zone), 0..) |z, k| {
        const v = Grading.zone(p, z);
        o.tints[k] = .{ .hue = v.hue, .strength = v.strength };
    }
    const wheels_id = Id.from(mod_id, @src(), 0);
    try ui.leaf(.none, .{ .height = .px(4) });
    const r = try bz_ui.wheels.wheels(ui, wheels_id, o);
    try w.tooltip(ui, wheels_id, .{ .str = .tip_cg_wheel });
    if (r.chosen) |k| s.cg_zone = k;
    if (r.moved) |m| {
        const z: Grading.Zone = @fromBackingInt(@intCast(m.zone));
        var v = Grading.zone(p, z);
        v.hue = m.tint.hue;
        v.strength = m.tint.strength;
        var next = Grading.withZone(p, z, v);
        if (m.mirror) if (Grading.opposite(z)) |oz| {
            var ov = Grading.zone(p, oz);
            ov.hue = Grading.complementary(m.tint.hue);
            ov.strength = m.tint.strength;
            next = Grading.withZone(next, oz, ov);
        };
        s.params = .{ .key = key, .name = tint_entry, .params = .{ .colour_grading = next }, .record = false };
    }
    if (r.cleared) |k| {
        const z: Grading.Zone = @fromBackingInt(@intCast(k));
        var v = Grading.zone(p, z);
        v.strength = 0;
        s.params = .{ .key = key, .name = tint_entry, .params = .{ .colour_grading = Grading.withZone(p, z, v) }, .record = true };
    }
    if (bz_ui.wheels.held(ui, wheels_id)) s.held = true;
    {
        try ui.open(.none, .{ .width = .fill, .gap = 10 });
        for (zone_words, 0..) |word, k| {
            const z: Grading.Zone = @fromBackingInt(@intCast(k));
            try ui.open(.none, .{ .width = .fill, .align_x = .center, .align_y = .center, .gap = 4 });
            const chosen = k == s.cg_zone;
            try ui.textIn(.none, .{ .str = word }, .{ .size = t.small_size, .color = if (chosen) t.text else t.text_dim, .weight = if (chosen) .semibold else .regular }, .{});
            if (Grading.changed(p, z)) try ui.leaf(.none, .{ .width = .px(5), .height = .px(5), .fill = t.accent, .radius = 2.5 });
            ui.close();
        }
        ui.close();
    }
    // The chosen zone's sliders.
    const zone: Grading.Zone = @fromBackingInt(@intCast(s.cg_zone));
    const params: modules.Params = .{ .colour_grading = p };
    const names = [_][]const u8{ "_hue", "_strength", "_saturation", "_brilliance" };
    const labels = [_]Str{ .cg_hue, .cg_strength, .cg_saturation, .cg_brilliance };
    switch (zone) {
        inline else => |z| inline for (names, labels) |n, l| {
            try fieldAs(ui, mod_id, s, key, params, defaults, comptime fieldIndex(.colour_grading, @tagName(z) ++ n), l);
        },
    }
    try field(ui, mod_id, s, key, params, defaults, comptime fieldIndex(.colour_grading, "vibrance"));
    // Grade on the photo.
    const grade_id = Id.from(mod_id, @src(), 0);
    const mine = if (s.cg_grader) |a| a.eql(key) else false;
    const active = mine and c.adjusting;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, grade_id, .{ .str = .cg_grade }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.adjusting = false;
            s.cg_grader = null;
        } else {
            c.adjusting = true;
            c.picking = false;
            c.pick_from = null;
            s.ceq_adjuster = null;
            s.ceq_drag = null;
            s.cg_grader = key;
            s.cg_note = null;
            s.cg_seen = true;
            s.bw_adjuster = null;
            s.bw_drag = null;
        }
        s.cg_drag = null;
    }
    try w.tooltip(ui, grade_id, .{ .str = .tip_cg_grade });
    if (mine) if (s.cg_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    // A drag on the photo: ↕ the zone's saturation, ↔ its brilliance.
    if (s.cg_drag) |d| if (d.key.eql(key)) {
        if (c.adjust_rise) |rise| {
            s.held = true;
            var v = Grading.zone(p, d.zone);
            const sat = std.math.clamp(@round(d.saturation + rise / cg_drag_pixels * 200), -100, 100);
            const bril = std.math.clamp(@round(d.brilliance + c.adjust_run / cg_drag_pixels * 200), -100, 100);
            if (sat != v.saturation or bril != v.brilliance) {
                v.saturation = sat;
                v.brilliance = bril;
                s.params = .{ .key = key, .name = grade_entry, .params = .{ .colour_grading = Grading.withZone(p, d.zone, v) }, .record = false };
            }
            const line = try ui.format(.cg_grade_readout, &.{ ui.say(zone_words[@backingInt(d.zone)]), try signedPercent(ui, sat), try signedPercent(ui, bril) });
            try ui.textIn(.none, line, .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
        }
        if (c.adjust_done) s.cg_drag = null;
    };
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .cg_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 2, .bottom = 4 });
    // The zones' ribbon and softness, advanced.
    const advanced_id = Id.from(mod_id, @src(), 0);
    if (try w.section(ui, advanced_id, .{ .str = .sidebar_advanced }, .{ .open = false })) {
        const nest = try w.nested(ui, advanced_id);
        defer nest.end();
        try ui.text(.none, .{ .str = .cg_zones }, .{ .size = t.small_size, .color = t.text_dim });
        const ribbon_id = Id.from(mod_id, @src(), 0);
        const rr = try bz_ui.wheels.ribbon(ui, ribbon_id, .{ .edges = .{ p.shadows_end, p.highlights_start }, .softness = p.softness });
        try w.tooltip(ui, ribbon_id, .{ .str = .tip_cg_zones });
        if (rr.moved) |m| {
            var next = p;
            if (m.edge == 0) next.shadows_end = m.value else next.highlights_start = m.value;
            s.params = .{ .key = key, .name = zones_entry, .params = .{ .colour_grading = next }, .record = false };
        }
        if (rr.holding) |e| {
            s.held = true;
            s.cg_peek = if (e == 0) .shadows else .highlights;
            s.cg_peek_key = key;
        }
        try field(ui, mod_id, s, key, params, defaults, comptime fieldIndex(.colour_grading, "softness"));
    }
    if (s.params != null) ui.requestFrame();
}

// --- Black and white --------------------------------------------------------------------------

const Bw = modules.black_white;

/// A black and white look's word, by its name.
pub fn bwLookWord(name: []const u8) Str {
    inline for (Bw.looks) |l| if (std.mem.eql(u8, l.name, name)) return @field(Str, "look_" ++ l.name);
    return .value_custom;
}

/// The history entries of a black and white's colours moved on the strip or on the photo.
pub const bw_colours_entry = "colours";
pub const bw_adjust_entry = "adjust";

/// How far a drag on the photo moves a colour: a stop over this many logical pixels.
const bw_drag_pixels = 100;

/// Each filter's hue on the swatches (none: no hue).
const filter_hues = [_]?f32{ null, 95, 60, 25, 145, 260 };

/// Stops as a readout shows them, signed.
fn signedStops(ui: *Ui, v: f32) Ui.Error![]const u8 {
    return ui.number("{s}{d:.2} EV", .{ if (v > 0) "+" else if (v < 0) "−" else "", @abs(v) });
}

fn bwBody(ui: *Ui, mod_id: Id, s: *Sidebar, c: *cv.Canvas, doc: *const Document, key: Key, inst: modules.Edit.Instance, defaults: modules.Params) Ui.Error!void {
    const t = &ui.theme;
    const p = inst.params.black_white;
    const params: modules.Params = .{ .black_white = p };
    s.bw_seen = s.bw_seen or (if (s.bw_adjuster) |a| a.eql(key) else false);
    s.bw_wanted = key;
    // The looks, on this photo.
    {
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .padding = .{ .top = 2 } });
        try ui.textIn(.none, .{ .str = .bw_look }, .{ .size = t.small_size, .color = t.text_dim, .weight = .semibold }, .{ .width = .fill });
        try ui.textIn(.none, .{ .str = .bw_looks_note }, .{ .size = t.small_size, .color = t.text_dim }, .{});
        ui.close();
        const sum = if (indexIn(&doc.edit, inst)) |at| lookSum(&doc.edit, at) else 0;
        var tiles: [Bw.looks.len + 1]bz_ui.bw.Tile = undefined;
        inline for (Bw.looks, 0..) |l, k| {
            const word: Str = @field(Str, "look_" ++ l.name);
            tiles[k] = .{
                .picture = s.looks.of(key, sum, k) orelse .{},
                .name = .{ .str = word },
                .tip = try ui.format(.tip_bw_look, &.{ui.say(word)}),
            };
        }
        const look = Bw.lookOf(p);
        const custom = look == null and !std.meta.eql(p, Bw.Params{});
        tiles[Bw.looks.len] = .{ .name = .{ .str = .value_custom }, .tip = .{ .str = .tip_bw_custom }, .plus = !custom };
        const chosen: ?usize = if (look) |l| l - &Bw.looks[0] else if (custom) Bw.looks.len else null;
        if (try bz_ui.bw.looks(ui, Id.from(mod_id, @src(), 0), &tiles, chosen)) |k| if (k < Bw.looks.len and chosen != k) {
            s.params = .{ .key = key, .name = Bw.looks[k].name, .params = .{ .black_white = Bw.looks[k].params }, .record = true };
        };
    }
    // The filter.
    {
        try ui.textIn(.none, .{ .str = .bw_filter }, .{ .size = t.small_size, .color = t.text_dim, .weight = .semibold }, .{ .width = .fill, .padding = .{ .top = 6 } });
        const filter_field = comptime fieldIndex(.black_white, "filter");
        const names = words.choices(.black_white, filter_field);
        var sw: [filter_hues.len]bz_ui.bw.Swatch = undefined;
        for (&sw, filter_hues, names) |*o, h, n| o.* = .{
            .hue = h,
            .name = .{ .str = n },
            .tip = if (h == null) .{ .str = .tip_bw_filter_none } else try ui.format(.tip_bw_filter, &.{ui.say(n)}),
        };
        if (try bz_ui.bw.filters(ui, Id.from(mod_id, @src(), 0), &sw, @backingInt(p.filter))) |k| if (k != @backingInt(p.filter)) {
            s.queue(key.slice(), "filter", @tagName(@as(Bw.Filter, @fromBackingInt(@intCast(k)))), true);
        };
    }
    try ui.leaf(.none, .{ .height = .px(4) });
    inline for (.{ "contrast", "fade", "grain" }) |n| try field(ui, mod_id, s, key, params, defaults, comptime fieldIndex(.black_white, n));
    // Adjust on the photo.
    const adjust_id = Id.from(mod_id, @src(), 0);
    const mine = if (s.bw_adjuster) |a| a.eql(key) else false;
    const active = mine and c.adjusting;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, adjust_id, .{ .str = .bw_adjust }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.adjusting = false;
            s.bw_adjuster = null;
        } else {
            c.adjusting = true;
            c.picking = false;
            c.pick_from = null;
            s.ceq_adjuster = null;
            s.ceq_drag = null;
            s.cg_grader = null;
            s.cg_drag = null;
            s.bw_adjuster = key;
            s.bw_note = null;
            s.bw_seen = true;
        }
        s.bw_drag = null;
    }
    try w.tooltip(ui, adjust_id, .{ .str = .tip_bw_adjust });
    if (mine) if (s.bw_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    // A drag on the photo: the two colours nearest the one pressed follow it.
    if (s.bw_drag) |d| if (d.key.eql(key)) {
        if (c.adjust_rise) |rise| {
            s.held = true;
            var next = p;
            var vals: [2]f32 = undefined;
            for (d.colours, d.weights, d.start, &vals) |col, wt, start, *v| {
                v.* = std.math.clamp(@round((start + rise / bw_drag_pixels * wt) * 100) / 100 + 0.0, -kernels.black_white.max_stops, kernels.black_white.max_stops);
                next = Bw.withColour(next, col, v.*);
            }
            if (!std.meta.eql(next, p)) s.params = .{ .key = key, .name = bw_adjust_entry, .params = .{ .black_white = next }, .record = false };
            const line = try ui.format(.bw_adjust_readout, &.{
                ui.say(words.param(.black_white, colourField(d.colours[0]))), try signedStops(ui, vals[0]),
                ui.say(words.param(.black_white, colourField(d.colours[1]))), try signedStops(ui, vals[1]),
            });
            try ui.textIn(.none, line, .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
            s.bw_colour = @backingInt(d.colours[0]);
        }
        if (c.adjust_done) s.bw_drag = null;
    };
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .bw_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 2, .bottom = 4 });
    // The eight colours, the toning, the grain's size and the channels, advanced.
    const advanced_id = Id.from(mod_id, @src(), 0);
    if (try w.section(ui, advanced_id, .{ .str = .sidebar_advanced }, .{ .open = false })) {
        const nest = try w.nested(ui, advanced_id);
        defer nest.end();
        try ui.text(.none, .{ .str = .bw_colours }, .{ .size = t.small_size, .color = t.text_dim });
        var values: [8]f32 = undefined;
        for (std.enums.values(Bw.Colour), &values) |col, *v| v.* = Bw.colour(p, col);
        const strip_id = Id.from(mod_id, @src(), 0);
        const r = try bz_ui.bw.strip(ui, strip_id, .{ .values = &values, .hues = &kernels.black_white.hues, .span = kernels.black_white.max_stops, .chosen = s.bw_colour });
        try w.tooltip(ui, strip_id, .{ .str = .tip_bw_colours });
        if (r.pressed) |k| s.bw_colour = k;
        if (r.moved) |m| s.params = .{ .key = key, .name = bw_colours_entry, .params = .{ .black_white = Bw.withColour(p, @fromBackingInt(@intCast(m.index)), m.value) }, .record = false };
        if (r.released) s.params = .{ .key = key, .name = bw_colours_entry, .params = .{ .black_white = p }, .record = true };
        if (r.cleared) |k| s.params = .{ .key = key, .name = bw_colours_entry, .params = .{ .black_white = Bw.withColour(p, @fromBackingInt(@intCast(k)), 0) }, .record = true };
        if (bz_ui.bw.held(ui, strip_id)) s.held = true;
        if (s.bw_colour) |k| if (k < 8) {
            const col: Bw.Colour = @fromBackingInt(@intCast(k));
            try ui.open(.none, .{ .width = .fill, .gap = 8 });
            try ui.textIn(.none, .{ .str = words.param(.black_white, colourField(col)) }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill });
            try ui.textIn(.none, .{ .data = try signedStops(ui, Bw.colour(p, col)) }, .{ .size = t.small_size, .color = t.text, .weight = .semibold }, .{});
            ui.close();
        };
        inline for (.{ "toning", "toning_strength", "grain_size", "mix_red", "mix_green", "mix_blue" }) |n| try field(ui, mod_id, s, key, params, defaults, comptime fieldIndex(.black_white, n));
    }
    if (s.params != null) ui.requestFrame();
}

/// Colour `col`'s field.
fn colourField(col: Bw.Colour) usize {
    return switch (col) {
        inline else => |tag| comptime fieldIndex(.black_white, @tagName(tag)),
    };
}
