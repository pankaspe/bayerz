# Reading this section

What a command line is, how to read the commands on these pages, and three to try. Start
here if you have never typed a command.

Everything Bayerz does in the darkroom it can also do from a **command line**: a window
where you type an instruction and press `Enter`. You never need it to edit your photos. It is
useful to develop a whole folder at once, to repeat the same steps on many photos, or to let a
script or an AI assistant work with Bayerz.

## Opening a terminal

The command line runs in a program called a **terminal**. On most Linux desktops, open your
applications menu and type "terminal"; on GNOME and KDE, `Ctrl` + `Alt` + `T` often opens one
straight away. A line ending in `$` waits for you to type.

## How to read a command

Every command starts with `bayerz`, then what to do, then what to do it to:

```console
bayerz render photo.ORF -o photo.jpg
```

- `bayerz` is the program.
- `render` is the **command**: what to do (here, develop a photo to a file).
- `photo.ORF` is the **file** to work on. Type your own file's name; if the file is in
  another folder, type its path, such as `~/Pictures/photo.ORF`.
- `-o photo.jpg` is an **option**: something extra. Options start with `-` or `--`. Here, `-o`
  says where to write the result.

On the pages of this section, the usage lines follow a few conventions:

| Written as | Means |
| --- | --- |
| `FILE` | Words in capitals: put your own value there, such as `photo.ORF`. |
| `[--json]` | In square brackets: optional, you may leave it out. |
| `FILE...` | Three dots: one or more, such as several files. |
| `a\|b` | A bar: one or the other, such as `--backend gpu` or `--backend cpu`. |
| `# words` | After `#` in an example: a comment for you, not part of the command. |

Each example box has a **Copy** button: copy, paste into the terminal (`Ctrl` + `Shift` +
`V` in most terminals), change the file name, press `Enter`.

## Three to try

Show what a RAW file says about itself: the camera, the lens, the shot.

```console
bayerz info photo.ORF
```

Develop it to a JPEG, with its edit if it has one.

```console
bayerz render photo.ORF -o photo.jpg
```

Make it half a stop brighter, and keep that in its edit (the darkroom will show it too).

```console
bayerz edit photo.ORF set exposure.ev=0.5
```

## Getting help

Every command explains itself:

```console
bayerz help            # every command, one line each
bayerz help render     # one command in full
```

## Good to know

- **Nothing touches your RAW files.** Edits go into the small sidecar next to each photo,
  the same one the darkroom uses. See [Edits and sidecars](../editing/edits.md).
- **Mistakes are safe.** A command that is not understood says why and changes nothing.
  `bayerz edit photo.ORF undo` takes back the last change.
- **Names with spaces** go in quotes: `bayerz info "My photo.ORF"`.

Then go on to the [Overview](overview.md), which lists every command and the options all of
them share.
