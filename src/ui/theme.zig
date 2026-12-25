//! The widgets' colours and measures. Three themes, light, medium and dark grey, and nothing
//! else: neutral greys, so the interface never tints the judgement of colour; the accent only
//! on controls, a muted yellow only for rating stars. Colours `0xAARRGGBB`, sizes logical.

const std = @import("std");

pub const Theme = struct {
    /// Behind the work: the canvas, the active tab.
    workspace: u32,
    /// The window's bar, inactive tabs.
    bar: u32,
    /// Sidebars.
    panel: u32,
    /// An opened module's body in a sidebar: a step darker than the panel.
    module_body: u32,
    /// A part folded inside an opened module (its Advanced), open: a step darker again.
    module_nested: u32,
    /// A control at rest, hovered, pressed.
    control: u32,
    control_hover: u32,
    control_press: u32,
    /// A slider's filled part.
    fill: u32,
    fill_hover: u32,
    divider: u32,
    text: u32,
    text_dim: u32,
    text_off: u32,
    accent: u32,
    accent_hover: u32,
    /// Text on the accent.
    on_accent: u32,
    /// The keyboard's focus: a lighter grey (darker on the light theme, to show).
    focus: u32,
    /// Behind something chosen (a photo, a row): a lighter grey.
    selection: u32,
    /// Rating stars, the one other colour.
    star: u32,
    /// How dark an open module's drawer is shaded under its header: the line's black, in 0-255
    /// (the fade below follows it).
    drawer_shade: u8 = 0x60,
    /// A field to type in, and its outline: seen for what it is (3:1) on any part of the window.
    field: u32,
    edge: u32,
    popup: u32,
    popup_border: u32,
    /// A popup's row under the pointer or the keys.
    highlight: u32,
    shadow: u32,
    /// The categories of a sidebar's modules (raw, base, detail, colour, effects), muted: a
    /// row's stripe and icon.
    category: [5]u32,
    /// The same, stronger: the bar down an open module.
    category_strong: [5]u32,
    /// Behind the tag of a photo the camera made of several exposures ("HR", "ND64"): the
    /// violet its makers give those modes; and the tag's words.
    computed: u32 = 0xff7d4fc9,
    on_computed: u32 = 0xffffffff,
    /// Behind a group's caption in a sidebar: a band a step darker than the panel.
    band: u32,
    radius: f32 = 4,
    radius_sm: f32 = 3,
    text_size: f32 = 13,
    small_size: f32 = 12,
    control_height: f32 = 26,
    row_height: f32 = 26,
    /// A slider under its words, and the words' line.
    slider_height: f32 = 38,
    slider_words: f32 = 18,
    slider_top: f32 = 2,
    /// A layer's row in a stack.
    layer_height: f32 = 30,
    /// An open module's rows apart, and the room above the first and under the last.
    module_gap: f32 = 4,
    module_top: f32 = 10,
    module_bottom: f32 = 12,

    pub const Kind = enum(u2) { light, medium, dark };

    /// How close the sidebar's rows and controls are; the text is the same size.
    pub const Density = enum(u1) { normal, compact };

    /// The theme with `d`'s measures. Compact, nothing the pointer takes is under 24 pixels.
    pub fn spaced(t: Theme, d: Density) Theme {
        var out = t;
        if (d == .compact) {
            out.control_height = 24;
            out.row_height = 24;
            out.slider_height = 30;
            out.slider_words = 16;
            out.slider_top = 0;
            out.layer_height = 26;
            out.module_gap = 2;
            out.module_top = 6;
            out.module_bottom = 8;
        }
        return out;
    }

    /// An icon that switches something on and off (a bar's switches): what is behind it and
    /// the icon's colour. On, it sits on the accent, so it reads as on by its brightness as
    /// well as its hue; off, it is a plain icon, brighter under the pointer.
    pub const IconColors = struct { fill: u32, icon: u32 };

    pub fn iconSwitch(t: Theme, on: bool, hovered: bool, held: bool) IconColors {
        if (on) return .{ .fill = if (hovered or held) t.accent_hover else t.accent, .icon = t.on_accent };
        return .{
            .fill = if (held) t.control_press else if (hovered) t.control_hover else 0,
            .icon = if (hovered or held) t.text else t.text_dim,
        };
    }

    /// `ink` where it reads as text on `bg` (4.5:1), else the plain text colour.
    pub fn readable(t: Theme, ink: u32, bg: u32) u32 {
        return if (contrast(ink, bg) >= 4.5) ink else t.text;
    }

    pub fn of(kind: Kind) Theme {
        return switch (kind) {
            .light => light,
            .medium => medium,
            .dark => dark,
        };
    }

    pub const dark: Theme = .{
        .workspace = 0xff262626,
        .bar = 0xff1b1b1b,
        .panel = 0xff2b2b2b,
        .module_body = 0xff242424,
        .module_nested = 0xff1d1d1d,
        .control = 0xff383838,
        .control_hover = 0xff424242,
        .control_press = 0xff4c4c4c,
        .fill = 0xff575757,
        .fill_hover = 0xff626262,
        .divider = 0xff3a3a3a,
        .text = 0xffdcdcdc,
        .text_dim = 0xff9a9a9a,
        .text_off = 0xff666666,
        .accent = 0xfff7a41d,
        .accent_hover = 0xfff9b445,
        .on_accent = 0xff1b1b1b,
        .focus = 0xffb4b4b4,
        .selection = 0xff4a4a4a,
        .star = 0xffc9a646,
        .field = 0xff1d1d1d,
        .edge = 0xff8a8a8a,
        .popup = 0xff313131,
        .popup_border = 0xff464646,
        .highlight = 0xff454545,
        .shadow = 0x30000000,
        .category = .{ 0xffa594c7, 0xff7ba2cc, 0xff7dac86, 0xffc98c8b, 0xff6fb1ab },
        .category_strong = .{ 0xffab8be3, 0xff5aa3ec, 0xff5cb572, 0xffe47b7c, 0xff45bdb2 },
        .band = 0xff222222,
    };

    pub const medium: Theme = .{
        .workspace = 0xff4d4d4d,
        .bar = 0xff3a3a3a,
        .panel = 0xff515151,
        .module_body = 0xff494949,
        .module_nested = 0xff414141,
        .control = 0xff5f5f5f,
        .control_hover = 0xff696969,
        .control_press = 0xff737373,
        .fill = 0xff7e7e7e,
        .fill_hover = 0xff898989,
        .divider = 0xff606060,
        .text = 0xfff0f0f0,
        .text_dim = 0xffcdcdcd,
        .text_off = 0xff878787,
        .accent = 0xfff7a41d,
        .accent_hover = 0xfff9b445,
        .on_accent = 0xff1b1b1b,
        .focus = 0xffd6d6d6,
        .selection = 0xff717171,
        .star = 0xffd6b65a,
        .field = 0xff414141,
        .edge = 0xffb2b2b2,
        .popup = 0xff575757,
        .popup_border = 0xff6d6d6d,
        .highlight = 0xff6b6b6b,
        .shadow = 0x30000000,
        .category = .{ 0xffb8a7da, 0xff8db5e0, 0xff8fbf98, 0xffdd9e9d, 0xff82c4be },
        .category_strong = .{ 0xffbe9df7, 0xff6db6ff, 0xff6fc884, 0xfff98e8f, 0xff57d1c5 },
        .band = 0xff474747,
    };

    pub const light: Theme = .{
        .workspace = 0xffc4c4c4,
        .bar = 0xffd4d4d4,
        .panel = 0xffe4e4e4,
        .module_body = 0xffdadada,
        .module_nested = 0xffcfcfcf,
        .control = 0xffcfcfcf,
        .control_hover = 0xffc5c5c5,
        .control_press = 0xffbbbbbb,
        .fill = 0xffa6a6a6,
        .fill_hover = 0xff9a9a9a,
        .divider = 0xffc0c0c0,
        .text = 0xff1e1e1e,
        .text_dim = 0xff505050,
        .text_off = 0xff959595,
        .accent = 0xffa8620a,
        .accent_hover = 0xff94560a,
        .on_accent = 0xffffffff,
        .focus = 0xff5c5c5c,
        .selection = 0xfff4f4f4,
        .star = 0xffa88a2e,
        .drawer_shade = 0x34,
        .field = 0xfff4f4f4,
        .edge = 0xff6a6a6a,
        .popup = 0xffefefef,
        .popup_border = 0xffc2c2c2,
        .highlight = 0xffdcdcdc,
        .shadow = 0x24000000,
        .category = .{ 0xff8170a0, 0xff577ea5, 0xff598763, 0xffa26868, 0xff4a8a84 },
        .category_strong = .{ 0xff8766bb, 0xff347ec4, 0xff348f4f, 0xffbb565a, 0xff218f85 },
        .band = 0xffd6d6d6,
    };
};

/// `top` over `bottom` (opaque), as the renderer blends: on encoded values.
pub fn over(top: u32, bottom: u32) u32 {
    const a = top >> 24;
    var out: u32 = 0xff000000;
    inline for (.{ 0, 8, 16 }) |sh| {
        const t = (top >> sh) & 0xff;
        const b = (bottom >> sh) & 0xff;
        out |= ((t * a + b * (255 - a) + 127) / 255) << sh;
    }
    return out;
}

/// The contrast ratio of two opaque colours as WCAG counts it, from 1 to 21: text wants 4.5,
/// icons and other shapes 3.
pub fn contrast(a: u32, b: u32) f64 {
    const la = luminance(a);
    const lb = luminance(b);
    return (@max(la, lb) + 0.05) / (@min(la, lb) + 0.05);
}

/// Relative luminance of an sRGB colour, 0 to 1.
pub fn luminance(c: u32) f64 {
    const w = [3]f64{ 0.2126, 0.7152, 0.0722 };
    var l: f64 = 0;
    inline for (.{ 16, 8, 0 }, w) |sh, k| {
        const v = @as(f64, @floatFromInt((c >> sh) & 0xff)) / 255;
        l += k * (if (v <= 0.04045) v / 12.92 else std.math.pow(f64, (v + 0.055) / 1.055, 2.4));
    }
    return l;
}
