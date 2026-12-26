# About the project

Why Bayerz exists, how it is made, and why these notes are here.

Bayerz began on 21 November 2026 with a photographer, an OM System OM-1 and a simple wish: the
few tools that take a picture from the camera to a finished image, without the hundred others.
It is inspired by darktable, whose way of working on the light of the scene it shares.

## Everything written here

The RAW decoders, the colour, the code for the graphics card, the window, the text on it and the
JPEG it writes are all in one repository, in one language, Zig, with no outside library. That is
slower to build. It has two rewards. We know what every part does, and we can change any of it.

It also makes Bayerz a way to study. To write a decoder you have to understand the file, and to
write a demosaic you have to understand the sensor. We build it to use it, and to learn how a
photograph is made.

## How a choice is made

- **Measure, then choose.** When there are two ways to do something, both are tried on real
  photos, with numbers. The numbers are kept, also when Bayerz loses.
- **Then look.** A number can prefer the worse picture. The last word is at 100 % on the screen.
- **Check against others.** The samples Bayerz reads from a RAW are compared with those of LibRaw,
  one by one. Where they differ we look for the reason and write it down.
- **Say what does not work.** The bug tracker lists what is open. A page of this wiki says what a
  module cannot do yet.

## Three things it does

[The Library](../library/overview.md) finds the photos, [the image viewer](../viewer/viewing.md)
looks at them, [the darkroom](../darkroom/window.md) develops them. The rest is there to serve these.

## These notes

The pages in this part are our study diary: what we tried, what we got wrong, what we understood.
They are not needed to use Bayerz. [What is known, what is ours](known-and-ours.md) tells which ideas
come from others, [A demosaic for X-Trans](x-trans.md) tells how one piece was
made, and [Things we learned](learned.md) gathers the smaller ones.
