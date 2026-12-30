# About the project

Why Bayerz exists, how we make it, and what these notes are for.

Bayerz began on 21 November 2026 with a photographer and an OM System OM-1. The wish was simple: to
have the few tools that take a photo from the camera to the finished picture, without a hundred
others around them. It is inspired by darktable, and like darktable it works on the light of the
scene.

## Everything written here

The RAW decoders, the colour, the code for the graphics card, the window with its text and the JPEGs
it writes are all in one repository, written in one language, Zig, without any outside library. It
takes longer to build a program this way, but we know what every part does and we can change any of
it.

It is also a way for us to study. You can't write a decoder without understanding the file, or a
demosaic without understanding the sensor. We build Bayerz to use it, and to learn how a photograph
is made.

## How a choice is made

- **We measure first.** When there are two ways to do something, we try both on real photos and
  write down the numbers, including the times when Bayerz loses.
- **Then we look.** Sometimes the numbers prefer the worse picture, so we make the final decision by
  eye, with the photo at 100 % on the screen.
- **We compare with others.** We check the values that Bayerz reads from a RAW against those of
  LibRaw, one by one. Where they differ, we look for the reason and write it down.
- **We say what doesn't work.** The bug tracker lists what is still open, and the pages of this wiki
  tell you what a module can't do yet.

## The three parts of Bayerz

[The Library](../library/overview.md) is where you find your photos, [the image
viewer](../viewer/viewing.md) is where you look at them, and [the darkroom](../darkroom/window.md)
is where you develop them. Everything else in Bayerz supports these three.

## These notes

This part of the wiki is our study diary: what we tried, what we got wrong and what we understood.
You don't need it to use Bayerz. [What is known, what is ours](known-and-ours.md) says which ideas
come from others, [A demosaic for X-Trans](x-trans.md) tells how one part was made, and [Things we
learned](learned.md) collects the shorter stories.
