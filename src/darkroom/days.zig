//! Days as the Library names them: Today, Yesterday, a weekday within the week, else the date
//! (with the year when it is not this one).

const std = @import("std");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Str = bz_ui.Str;
const timeline = @import("bz_library").timeline;

const weekdays = [7]Str{ .weekday_monday, .weekday_tuesday, .weekday_wednesday, .weekday_thursday, .weekday_friday, .weekday_saturday, .weekday_sunday };
const months = [12]Str{ .month_january, .month_february, .month_march, .month_april, .month_may, .month_june, .month_july, .month_august, .month_september, .month_october, .month_november, .month_december };

pub fn weekday(w: u3) Str {
    return weekdays[@min(w, 6)];
}

/// `m` 1-12.
pub fn month(m: u8) Str {
    return months[std.math.clamp(m, 1, 12) - 1];
}

/// The name of `day` seen from `from`.
pub fn title(ui: *Ui, day: i64, from: i64) Ui.Error!Ui.Label {
    return switch (timeline.title(day, from)) {
        .today => .{ .str = .timeline_today },
        .yesterday => .{ .str = .timeline_yesterday },
        .weekday => .{ .str = weekday(timeline.civil(day).weekday) },
        .date => date(ui, day, false),
        .date_year => date(ui, day, true),
    };
}

/// The date of `day` in full when `title` does not say it (Today, Yesterday, a weekday).
pub fn full(ui: *Ui, day: i64, from: i64) Ui.Error!?Ui.Label {
    return switch (timeline.title(day, from)) {
        .today, .yesterday, .weekday => try date(ui, day, false),
        .date, .date_year => null,
    };
}

/// Weekday, day and month (and year).
pub fn date(ui: *Ui, day: i64, with_year: bool) Ui.Error!Ui.Label {
    const c = timeline.civil(day);
    const d = try ui.print("{d}", .{c.day});
    if (with_year) return ui.format(.timeline_date_year, &.{ ui.say(weekday(c.weekday)), d, ui.say(month(c.month)), try ui.print("{d}", .{c.year}) });
    return ui.format(.timeline_date, &.{ ui.say(weekday(c.weekday)), d, ui.say(month(c.month)) });
}

/// Today by this computer's clock and zone, as a day of `timeline.dayOf`.
pub fn today(io: std.Io) i64 {
    const d = @import("filing.zig").localDate(std.Io.Timestamp.now(io, .real).toSeconds());
    return timeline.dayFromCivil(d.year, d.month, d.day);
}

/// From the hour and minute of `start` to those of `end` (seconds by the camera's clock); one
/// time when they are the same minute.
pub fn hours(ui: *Ui, start: i64, end: i64) Ui.Error![]const u8 {
    const a: u64 = @intCast(@mod(start, std.time.s_per_day));
    const b: u64 = @intCast(@mod(end, std.time.s_per_day));
    if (a / 60 == b / 60 and end - start < std.time.s_per_day) return ui.print("{d:0>2}:{d:0>2}", .{ a / 3600, a / 60 % 60 });
    return ui.print("{d:0>2}:{d:0>2}–{d:0>2}:{d:0>2}", .{ a / 3600, a / 60 % 60, b / 3600, b / 60 % 60 });
}
