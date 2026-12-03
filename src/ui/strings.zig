//! Every word the interface shows, by a stable name. A call site names a `Str`, never a
//! literal, so a translation later is one more table and no call site changes. Templates hold
//! numbered places `{0}`, `{1}` filled with already formatted text (`{{` writes a `{`).

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Str = enum(u16) {
    app_name,
    mode_library,
    tab_new,
    tab_back,
    tab_forward,
    backend_gpu,
    backend_cpu,
    identity_detail,
    about_graphics,
    about_cpu,
    shortcut_ctrl_shift,
    shortcut_alt,
    key_digits,
    key_left,
    key_right,
    shortcut_ctrl,
    shortcut_shift,
    module_exposure,
    module_white_balance,
    module_highlights,
    module_sharpening,
    param_exposure,
    param_black_level,
    param_temperature,
    param_tint,
    param_reconstruct,
    param_amount,
    param_radius,
    param_threshold,
    wb_as_shot,
    wb_daylight,
    wb_cloudy,
    wb_shade,
    wb_tungsten,
    wb_fluorescent,
    wb_flash,
    wb_custom,
    action_copy_edit,
    action_paste_edit,
    action_reset_edit,
    action_reset,
    action_export,
    action_open_folder,
    action_new_collection,
    menu_settings,
    menu_shortcuts,
    menu_documentation,
    menu_check_updates,
    menu_about,
    menu_quit,
    empty_tab_title,
    empty_tab_hint,
    action_open_file,
    recent_files,
    sheet_settings,
    sheet_shortcuts,
    sheet_about,
    settings_soon,
    about_tagline,
    about_version,
    about_license,
    key_escape,
    key_question,
    key_tab,
    shortcut_settings,
    shortcut_shortcuts,
    shortcut_quit,
    shortcut_close,
    shortcut_focus,
    shortcut_new_tab,
    shortcut_close_tab,
    shortcut_next_tab,
    shortcut_previous_tab,
    shortcut_tab_n,
    shortcut_back,
    shortcut_forward,
    shortcut_hide_panels,
    shortcut_sidebar,
    shortcut_theme,
    shortcut_change,
    shortcut_type,
    shortcut_next_field,
    key_up_down,
    key_left_right,
    key_enter,
    group_window,
    group_controls,
    settings_theme,
    settings_theme_hint,
    theme_light,
    theme_medium,
    theme_dark,
    canvas_fit,
    canvas_zoom,
    canvas_before,
    canvas_after,
    canvas_highlights,
    canvas_shadows,
    tip_with_key,
    tip_highlights,
    tip_shadows,
    tip_before,
    tip_split,
    tip_zoom,
    tip_settings,
    settings_marks,
    marks_colour,
    marks_stripes,
    settings_marks_hint,
    shortcut_fit_or_100,
    shortcut_fit,
    shortcut_zoom_in,
    shortcut_zoom_out,
    shortcut_highlights,
    shortcut_shadows,
    shortcut_before,
    shortcut_split,
    group_photo,
    key_backslash,
    demo_title,
    demo_canvas_hint,
    demo_library_soon,
    demo_chosen,
    demo_clicked,
    demo_panel,
    demo_row,
};

pub const Language = enum { english };

const Table = std.enums.EnumArray(Str, []const u8);

const english: Table = .init(.{
    .app_name = "Bayerz",
    .mode_library = "Library",
    .tab_new = "New tab",
    .tab_back = "Back",
    .tab_forward = "Forward",
    .backend_gpu = "GPU",
    .backend_cpu = "CPU",
    .identity_detail = "{0} · {1}",
    .about_graphics = "Developing on {0}",
    .about_cpu = "Developing on the CPU",
    .shortcut_ctrl_shift = "Ctrl+Shift+{0}",
    .shortcut_alt = "Alt+{0}",
    .key_digits = "1…9",
    .key_left = "←",
    .key_right = "→",
    .shortcut_ctrl = "Ctrl+{0}",
    .shortcut_shift = "Shift+{0}",
    .module_exposure = "Exposure",
    .module_white_balance = "White balance",
    .module_highlights = "Highlights",
    .module_sharpening = "Sharpening",
    .param_exposure = "Exposure",
    .param_black_level = "Black level",
    .param_temperature = "Temperature",
    .param_tint = "Tint",
    .param_reconstruct = "Reconstruct colour",
    .param_amount = "Amount",
    .param_radius = "Radius",
    .param_threshold = "Threshold",
    .wb_as_shot = "As shot",
    .wb_daylight = "Daylight",
    .wb_cloudy = "Cloudy",
    .wb_shade = "Shade",
    .wb_tungsten = "Tungsten",
    .wb_fluorescent = "Fluorescent",
    .wb_flash = "Flash",
    .wb_custom = "Custom",
    .action_copy_edit = "Copy edit",
    .action_paste_edit = "Paste edit",
    .action_reset_edit = "Reset edit",
    .action_reset = "Reset",
    .action_export = "Export",
    .action_open_folder = "Open folder",
    .action_new_collection = "New collection",
    .menu_settings = "Settings…",
    .menu_shortcuts = "Keyboard shortcuts",
    .menu_documentation = "Documentation",
    .menu_check_updates = "Check for updates",
    .menu_about = "About Bayerz",
    .menu_quit = "Quit",
    .empty_tab_title = "Open a photo",
    .empty_tab_hint = "Or double click one in the Library",
    .action_open_file = "Open file…",
    .recent_files = "Recent",
    .sheet_settings = "Settings",
    .sheet_shortcuts = "Keyboard shortcuts",
    .sheet_about = "About Bayerz",
    .settings_soon = "The other settings come in a later version.",
    .about_tagline = "A RAW photo developer",
    .about_version = "Version {0}",
    .about_license = "Free software under the GNU AGPL, version 3 or later",
    .key_escape = "Esc",
    .key_question = "?",
    .key_tab = "Tab",
    .shortcut_settings = "Open the settings",
    .shortcut_shortcuts = "Show the keyboard shortcuts",
    .shortcut_quit = "Quit Bayerz",
    .shortcut_close = "Close a menu or a sheet; leave a control",
    .shortcut_focus = "Move between the controls",
    .shortcut_new_tab = "Open a new tab",
    .shortcut_close_tab = "Close the tab",
    .shortcut_next_tab = "Next tab",
    .shortcut_previous_tab = "Previous tab",
    .shortcut_tab_n = "Go to a tab (1 is the Library)",
    .shortcut_back = "Back to the tab seen before",
    .shortcut_forward = "Forward again",
    .shortcut_hide_panels = "Hide or show every bar and panel",
    .shortcut_sidebar = "Hide or show the sidebar",
    .shortcut_theme = "Switch between the last two themes",
    .shortcut_change = "Change the value",
    .shortcut_type = "Type a number",
    .shortcut_next_field = "Next number, while typing",
    .key_up_down = "↑ ↓",
    .key_left_right = "← →",
    .key_enter = "Enter",
    .group_window = "Window and tabs",
    .group_controls = "View and controls",
    .settings_theme = "Theme",
    .settings_theme_hint = "{0} switches between the last two themes.",
    .theme_light = "Light grey",
    .theme_medium = "Medium grey",
    .theme_dark = "Dark grey",
    .canvas_fit = "Fit · {0} %",
    .canvas_zoom = "{0} %",
    .canvas_before = "Before",
    .canvas_after = "After",
    .canvas_highlights = "Highlights {0} %",
    .canvas_shadows = "Shadows {0} %",
    .tip_with_key = "{0} · {1}",
    .tip_highlights = "Clipped highlights",
    .tip_shadows = "Clipped shadows",
    .tip_before = "Before the edit",
    .tip_split = "Before and after, side by side",
    .tip_zoom = "Fit or 100 %",
    .tip_settings = "Settings",
    .settings_marks = "Clipping marks",
    .marks_colour = "Colour",
    .marks_stripes = "Stripes",
    .settings_marks_hint = "Stripes rise for highlights, fall for shadows: not colour alone.",
    .shortcut_fit_or_100 = "Fit or 100 % (or double click)",
    .shortcut_fit = "Fit",
    .shortcut_zoom_in = "Zoom in (or the wheel)",
    .shortcut_zoom_out = "Zoom out",
    .shortcut_highlights = "Clipped highlights",
    .shortcut_shadows = "Clipped shadows",
    .shortcut_before = "Before the edit (hold to peek)",
    .shortcut_split = "Before and after, split",
    .group_photo = "Photo",
    .key_backslash = "\\",
    .demo_title = "Bayerz — widgets",
    .demo_canvas_hint = "Right click for a menu · Tab hides every bar and panel · Ctrl+B the sidebar",
    .demo_library_soon = "The Library comes in a later version",
    .demo_chosen = "Chosen: {0}",
    .demo_clicked = "Clicked {0} times",
    .demo_panel = "Panel",
    .demo_row = "Row {0}",
});

pub fn get(language: Language, s: Str) []const u8 {
    return switch (language) {
        .english => english.get(s),
    };
}

pub const FormatError = Allocator.Error || error{BadTemplate};

/// `s`'s template with `{n}` replaced by `args[n]`, in `arena`.
pub fn format(arena: Allocator, language: Language, s: Str, args: []const []const u8) FormatError![]const u8 {
    return fill(arena, get(language, s), args);
}

pub fn fill(arena: Allocator, template: []const u8, args: []const []const u8) FormatError![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < template.len) {
        const c = template[i];
        if (c == '}') {
            if (i + 1 < template.len and template[i + 1] == '}') {
                try out.append(arena, '}');
                i += 2;
                continue;
            }
            return error.BadTemplate;
        }
        if (c != '{') {
            try out.append(arena, c);
            i += 1;
            continue;
        }
        if (i + 1 < template.len and template[i + 1] == '{') {
            try out.append(arena, '{');
            i += 2;
            continue;
        }
        const close = std.mem.indexOfScalarPos(u8, template, i + 1, '}') orelse return error.BadTemplate;
        const n = std.fmt.parseInt(u8, template[i + 1 .. close], 10) catch return error.BadTemplate;
        if (n >= args.len) return error.BadTemplate;
        try out.appendSlice(arena, args[n]);
        i = close + 1;
    }
    return out.items;
}

/// How many places a template needs (one past the largest `{n}`), or an error if it is malformed.
pub fn places(template: []const u8) error{BadTemplate}!usize {
    var buf: [4096]u8 = undefined;
    var fba: std.heap.FixedBufferAllocator = .init(&buf);
    var args: [10][]const u8 = @splat("");
    var need: usize = 0;
    for (0..args.len + 1) |n| {
        fba.reset();
        if (fill(fba.allocator(), template, args[0..n])) |_| {
            need = n;
            break;
        } else |err| switch (err) {
            error.BadTemplate => if (n == args.len) return error.BadTemplate,
            error.OutOfMemory => return error.BadTemplate,
        }
    }
    return need;
}
