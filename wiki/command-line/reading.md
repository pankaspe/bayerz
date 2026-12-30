# Reading this section

What a command line is, how to read the commands on these pages, and three commands to try. Start
here if you have never typed one.

You can do everything the darkroom does from a **command line** too, which is a window where you
type an instruction and press `Enter`. You never need it to edit your photos. It helps when you want
to develop a whole folder at once, repeat the same steps on many photos, or let a script or an AI
assistant work with Bayerz.

## Opening a terminal

The command line runs in a program called a **terminal**. On most Linux desktops you find it by
typing "terminal" in the applications menu. On GNOME and KDE, `Ctrl` + `Alt` + `T` often opens one
straight away. When you see a line ending in `$`, you can start typing.

## How to read a command

Every command starts with `bayerz`, followed by what to do and the file to do it on:

```console
bayerz render photo.ORF -o photo.jpg
```

- `bayerz` is the program.
- `render` is the **command**, which says what to do. This one develops a photo to a file.
- `photo.ORF` is the **file** to work on. Type the name of your own file. If it is in another
  folder, type its path, such as `~/Pictures/photo.ORF`.
- `-o photo.jpg` is an **option**, which adds a detail to the command. Options start with `-` or
  `--`, and `-o` says where to write the result.

The lines on these pages that show how to use a command follow a few conventions:

| You see | It means |
| --- | --- |
| `FILE` | A word in capitals stands for a value of yours, such as `photo.ORF`. |
| `[--json]` | What is in square brackets is optional. |
| `FILE...` | Three dots mean one or more, such as several files. |
| `a\|b` | A bar means one or the other, such as `--backend gpu` or `--backend cpu`. |
| `# words` | In an example, what follows `#` is a comment for you and is not part of the command. |

Each example has a **Copy** button. Copy it, paste it into the terminal (`Ctrl` + `Shift` + `V` in
most of them), change the file name and press `Enter`.

## Three to try

See the information stored in a RAW file, such as the camera, the lens and the exposure:

```console
bayerz info photo.ORF
```

Develop it to a JPEG, with its edit if it has one:

```console
bayerz render photo.ORF -o photo.jpg
```

Make it half a stop brighter and save that in its edit, so that you see it in the darkroom too:

```console
bayerz edit photo.ORF set exposure.ev=0.5
```

## Getting help

You can ask for help on every command:

```console
bayerz help            # every command, one line each
bayerz help render     # one command in full
```

## Good to know

- **Your RAW files are never changed.** Edits are saved in the small sidecar next to each photo, the
  same one that the darkroom uses. See [Edits and sidecars](../editing/edits.md).
- **You can make mistakes.** If Bayerz doesn't understand a command, it tells you why and changes
  nothing. To take back the last change, use `bayerz edit photo.ORF undo`.
- **Names with spaces** go in quotes: `bayerz info "My photo.ORF"`.

From here you can go on to the [Overview](overview.md), which lists all the commands and the options
they share.
