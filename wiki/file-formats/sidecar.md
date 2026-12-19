# The sidecar

The text file beside each photo that holds its edit.

The edit of `photo.ORF` is kept in `photo.ORF.bz`, in the same folder. It is plain text (ZON,
Zig’s own data notation), short, and safe to copy, back up, put under version control or
delete. Deleting it puts the photo back to its default look.

A sidecar is written whole or not at all: the new one is complete before it replaces the old.

## What it holds

```zig
.{
    .schema = 16,
    .written_by = "Bayerz 0.12.10",
    .rating = 4,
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

- `schema`: the version of the format. Bayerz reads every older schema and writes the
  newest; a sidecar from a newer Bayerz is read but never written over.
- `written_by`: the Bayerz that saved it last.
- `rating`: the photo's rating, 1 to 5 stars or `.rejected`; absent when it has none. It is
  the photo's, whatever the variant (set in the [Library](../darkroom/library.md#rating-photos)
  or with [`bayerz rate`](../command-line/rate.md)). A sidecar holding nothing but a rating
  does not count as an edit, and goes away when the rating does.
- `current`: the [variant](../editing/variants.md) commands use.
- `edit`: the instances in the order they run, and the named masks.
- `history`: every change, with its time; undo and redo walk it.
- `snapshots`: pinned points, each with its own copy of the edit.

Text in it (a snapshot’s name, a layer’s label) is UTF-8: any script, but no `"` or `\`
(there are no escapes), no control characters and no invisible characters that reorder what
is shown. Internal names (variants, instances, masks) stay `a-z`, digits, `_` and `-`.

## Editing it by hand

You may. Bayerz notices the change the next time it reads the sidecar, and records it in the
history as one entry, so it can be undone like any other. A sidecar it cannot read is never
written over: the darkroom opens the photo with its edit locked, and commands stop with a
message giving the line.
