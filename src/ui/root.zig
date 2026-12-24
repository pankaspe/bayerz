//! bz_ui: the interface's immediate-mode core. Each frame describes the interface again, in
//! rows and columns of elements named by where they are written; the core lays them out,
//! answers what the pointer and the keys did from the frame before, keeps each widget's own
//! state, and leaves a draw packet for the renderer. Every word shown goes through `strings`.

const std = @import("std");

pub const Ui = @import("Ui.zig");
pub const Id = Ui.Id;
pub const Element = Ui.Element;
pub const Label = Ui.Label;
pub const TextStyle = Ui.TextStyle;
pub const Interaction = Ui.Interaction;
pub const layout = @import("layout.zig");
pub const draw = @import("draw.zig");
/// Short eased motion: what opens and closes.
pub const motion = @import("motion.zig");
pub const strings = @import("strings.zig");
pub const Str = strings.Str;
pub const theme = @import("theme.zig");
pub const Theme = theme.Theme;
pub const widgets = @import("widgets.zig");
/// The window's title bar and tab bar, the gear's menu and the sheets.
pub const shell = @import("shell.zig");
/// The commands' search.
pub const palette = @import("palette.zig");
/// The settings' tab.
pub const settings = @import("settings.zig");
/// The tabs as data: order, the one shown, the history.
pub const tabs = @import("tabs.zig");
/// Small icons drawn like glyphs.
pub const icons = @import("icons.zig");
/// The photo in the darkroom: fit, zoom, pan, clipping, before and after.
pub const canvas = @import("canvas.zig");
/// The whole photo, small, over one zoomed in.
pub const navigator = @import("navigator.zig");
/// Closed paths of curves as the canvas edits them.
pub const path = @import("path.zig");
pub const scopes = @import("scopes.zig");
/// A parametric mask's ranges: a bar with four handles per scale.
pub const ranges = @import("ranges.zig");
/// The colour equalizer's graph: three curves over the hues, free nodes.
pub const equalizer = @import("equalizer.zig");
/// Colour grading's three wheels and its brightness ribbon.
pub const wheels = @import("wheels.zig");
/// Black and white's looks, filters and colours.
pub const bw = @import("bw.zig");
/// The Bayerz mark as an outline.
pub const logo = @import("logo.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/layout_test.zig");
    _ = @import("tests/strings_test.zig");
    _ = @import("tests/ui_test.zig");
    _ = @import("tests/widgets_test.zig");
    _ = @import("tests/shell_test.zig");
    _ = @import("tests/palette_test.zig");
    _ = @import("tests/tabs_test.zig");
    _ = @import("tests/sample_test.zig");
    _ = @import("tests/canvas_test.zig");
    _ = @import("tests/navigator_test.zig");
    _ = @import("tests/path_test.zig");
    _ = @import("tests/icons_test.zig");
    _ = @import("tests/scopes_test.zig");
    _ = @import("tests/ranges_test.zig");
    _ = @import("tests/motion_test.zig");
    _ = @import("tests/coast_test.zig");
}
