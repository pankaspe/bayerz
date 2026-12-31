# Variants

Keep several versions of the same photo in one sidecar.

A photo can have more than one variant, for example a natural version and a punchy one, or one in
colour and one in black and white. Each has its own edit, history and snapshots. One of them is the
current variant, which is what the darkroom shows and what every command uses unless you name
another.

## In the darkroom

The variants are at the top of the History tab. Click one to switch to it, or right click to rename
or delete it. To start a new one from a change or a snapshot, choose **Create a variant from here**.

## On the command line

```console
bayerz variant photo.ORF create punchy
photo.ORF.bz: created punchy from default; current: punchy

bayerz variant photo.ORF
  default  2 instances, 3 changes
* punchy   2 instances, 3 changes
```

`create` copies the current variant, history included (or another, with `--from`), and makes the
copy current. `switch` makes another variant current, `rename` changes a name, and `delete` removes
a variant, except the last one. A photo without a sidecar has one empty variant called `default`.
Names have 1 to 32 characters from `a-z 0-9 _ -` and start with a letter.

Every command that reads an edit accepts `--variant NAME`:

```console
bayerz edit photo.ORF --variant default set exposure.ev=0.3
bayerz render photo.ORF --variant punchy -o punchy.jpg
bayerz compare photo.ORF default punchy
```
