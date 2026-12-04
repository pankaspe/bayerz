# Variants

Several versions of the same photo in one sidecar.

A sidecar holds one or more variants: a natural version and a punchy one, a colour one and a
black and white one. Each has its own edit, its own history and its own snapshots. One is
current: the one the darkroom shows and every command uses unless told otherwise.

## In the darkroom

The variants are at the top of the History tab: a click switches to one; right click to
rename or delete it. **New variant from this**, on a change or a snapshot, starts one from
that point.

## On the command line

```console
bayerz variant photo.ORF create punchy
photo.ORF.bz: created punchy from default; current: punchy

bayerz variant photo.ORF
  default  2 instances, 3 changes
* punchy   2 instances, 3 changes
```

`create` copies the current variant (or `--from` another), history included, and makes the
copy current. `switch` changes the current one, `rename` gives one another name, `delete`
removes one (not the last). A photo without a sidecar has one empty variant, `default`. Names
are 1 to 32 of `a-z 0-9 _ -`, starting with a letter.

Every command that reads an edit takes `--variant NAME`:

```console
bayerz edit photo.ORF --variant default set exposure.ev=0.3
bayerz render photo.ORF --variant punchy -o punchy.jpg
bayerz compare photo.ORF default punchy
```
