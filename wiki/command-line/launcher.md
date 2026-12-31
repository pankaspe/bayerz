# launcher

Put Bayerz in the applications menu, or take it out.

```console
bayerz launcher [--remove]
```

You rarely need it, because the installer runs it for you and an updated Bayerz does the same the
first time it starts. It writes two files in your home folder, the menu entry
(`~/.local/share/applications/bayerz.desktop`) and its icon
(`~/.local/share/icons/hicolor/scalable/apps/bayerz.svg`). With those in place Bayerz starts from the
menu, shows its icon in the taskbar and appears among the programs that can open a RAW file.

```console
$ bayerz launcher
Bayerz is in the applications menu.
```

| Option | What it does |
| --- | --- |
| `--remove` | Take the entry and the icon away. They stay away until you run `bayerz launcher` again. |

If you changed the entry by hand, or already had one of your own with that name, Bayerz leaves it
alone and tells you.

> [!NOTE]
> This works on a copy installed by the installer (exit code 4 on any other).

> [!NOTE]
> Most desktops know the RAW formats by name, but not Samsung's SRW, Leica's RWL and Olympus' ORI:
> for those "Open with" may not list Bayerz. If you never chose a program for your RAW files, your
> desktop may start opening them with Bayerz. You can pick another one in its settings.
