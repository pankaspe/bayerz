# The sidecar

The text file next to each photo where its edit is kept.

The edit of `photo.ORF` is in `photo.ORF.bz`, in the same folder. It is a short plain text file in
ZON, the notation that the Zig language uses for data. You can safely copy it, back it up, keep it
under version control or delete it. If you delete it, the photo goes back to its default look.

Bayerz completes the new sidecar before it replaces the old one, so you never end up with half a
file.

## What it holds

```zig
.{
    .schema = 17,
    .written_by = "Bayerz 0.16.10",
    .rating = 4,
    .tags = .{ "glacier", "Monte Rosa" },
    .current = "punchy",
    .variants = .{
        .{
            .name = "default",
            .edit = .{
                .instances = .{
                    .{ .module = .white_balance, .params = .{ .preset = .cloudy, .temperature = 5500, .tint = 0, .adaptation = 100 } },
                    .{ .module = .exposure, .params = .{ .ev = 0.5 } },
                },
                .masks = .{},
            },
            .history = .{
                .{ .at = "2026-12-04T09:44:36Z", .set = "exposure.ev=0.5" },
                .{ .at = "2026-12-04T09:44:36Z", .set = "white_balance.preset=cloudy" },
            },
            .snapshots = .{
                .{ .at = "2026-12-04T09:44:36Z", .name = "first look", .step = 2, .edit = .{ ... } },
            },
        },
        .{ .name = "punchy", ... },
    },
}
```

- `schema` is the version of the format. Bayerz reads all the older ones and writes the newest. It
  can read a sidecar from a newer Bayerz, but never writes over it.
- `written_by` is the version of Bayerz that saved it last.
- `rating` is the photo's rating, from 1 to 5 stars or `.rejected`, and is missing if there is none.
  It belongs to the photo and not to a variant. You set it in the
  [Library](../library/ratings.md#rating-photos) or with [`bayerz rate`](../command-line/rate.md). A
  sidecar with only a rating doesn't count as an edit, and is deleted when you take the rating away.
- `tags` are the photo's tags, in alphabetical order, and are missing if there are none. Like the
  rating they belong to the photo, and tags alone don't count as an edit. You give them in the
  [Library](../library/ratings.md#tags) or with [`bayerz tag`](../command-line/tag.md).
- `current` is the [variant](../editing/variants.md) that commands use.
- `edit` holds the instances, in the order they run, and the named masks.
- `history` holds every change with its time. Undo and redo move along it.
- `snapshots` holds the pinned points, each with its own copy of the edit.

The text inside, such as the name of a snapshot or the label of a layer, is UTF-8 and can be in any
script. It can't contain `"` or `\` (there are no escapes), control characters, or invisible
characters that change the order of what you see. Internal names (variants, instances, masks) only
use `a-z`, digits, `_` and `-`.

## Editing it by hand

You can change the file in a text editor. The next time Bayerz reads it, it notices and adds your
changes to the history as one entry, which you can undo like any other. If Bayerz can't read a
sidecar, it never writes over it. The darkroom opens the photo with its edit locked, and commands
stop with a message that gives the line.
