//! The widgets' colours and measures. Neutral greys, so the interface never tints the
//! judgement of colour; the accent only on controls. Colours `0xAARRGGBB`, sizes logical.

pub const Theme = struct {
    /// Behind the work: the canvas, the active tab.
    workspace: u32,
    /// The window's bar, inactive tabs.
    bar: u32,
    /// Sidebars.
    panel: u32,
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
    /// The keyboard's focus and a selection: a lighter grey.
    focus: u32,
    popup: u32,
    popup_border: u32,
    /// A popup's row under the pointer or the keys.
    highlight: u32,
    shadow: u32,
    radius: f32 = 4,
    radius_sm: f32 = 3,
    text_size: f32 = 13,
    small_size: f32 = 12,
    control_height: f32 = 26,
    row_height: f32 = 26,

    pub const dark: Theme = .{
        .workspace = 0xff262626,
        .bar = 0xff1b1b1b,
        .panel = 0xff2b2b2b,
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
        .popup = 0xff313131,
        .popup_border = 0xff464646,
        .highlight = 0xff454545,
        .shadow = 0x30000000,
    };
};
