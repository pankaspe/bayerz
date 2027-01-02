# Helping with Bayerz

Bayerz is made in our free time, and there are many ways to help. Most of them don't involve programming.

## If you use Linux

On Linux, Bayerz has only been tested on a few computers. Install it, open some photos and tell us how
it went, even if everything worked. [Reporting a bug](troubleshooting.md#reporting-a-bug) explains how to
do it from the program itself.

If your camera isn't among the [supported ones](file-formats/supported-cameras.md), or its colours look
wrong, give one of its RAW files to [raw.pixls.us](https://raw.pixls.us/) or
[RawDB](https://rawdb.dnglab.org/upload), where it becomes public, then
[open an issue](https://github.com/pankaspe/bayerz/issues/new/choose) with its link.

## If you use macOS or Windows

There is nothing to download for these systems yet. All the code can be built for them, but the
window and the sandbox that keeps the RAW decoder isolated still have to be written, on macOS more
than on Windows.

With half an hour to spare you can already help: build Bayerz, run its tests and send us what they
say. We expect some to fail, and each failure tells us what to fix first. The steps are in
[the guide for contributors](https://github.com/pankaspe/bayerz/blob/main/CONTRIBUTING.md#try-the-ports).

## If you write code

The tasks anyone can take are the issues marked
[help wanted](https://github.com/pankaspe/bayerz/labels/help%20wanted). If there are none, or you have
an idea of your own, open an issue before you start: we keep Bayerz small and say no to many features,
and we'd be sorry to tell you when the work is already done.

What we ask of the code, and what happens to a pull request, is in
[the guide for contributors](https://github.com/pankaspe/bayerz/blob/main/CONTRIBUTING.md).
