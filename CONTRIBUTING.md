# Helping with Bayerz

There are many ways to help, and most of them don't involve programming. Pick the one that fits the
time you have.

| You have | What you can do |
| --- | --- |
| A few minutes | Give us [a RAW from a camera we're missing, or tell us how Bayerz runs on your Linux computer](README.md#community-testing) |
| Half an hour and a Mac or a Windows PC | [Try the port](#try-the-ports) and send us what the tests say |
| A free evening, and some Zig | Take [a small task](#take-a-small-task) |
| The wish to stay | [Look after an area](#look-after-an-area), such as Bayerz on macOS |

## Where the ports are

Bayerz only runs on Linux today. **There is nothing to download for macOS or Windows yet**, and we
have no date to promise. We will get there on our own if we have to, only more slowly.

| | macOS (Apple Silicon) | Windows |
| --- | --- | --- |
| Builds | Yes, from any system | Yes, from any system |
| Tests | Never run on a Mac | The engine's tests pass under Wine, fourteen of the whole suite's don't yet; never run on a real Windows |
| Graphics card | Needs a Metal backend, not started | Vulkan, as on Linux |
| Window | Not started | A first version, seen only under Wine |
| Opening RAW files | The program that reads them has no sandbox there yet | The same |
| Instructions | [`docs/osx/`](docs/osx/README.md) | To be written after our first round on Windows 11 |

## Try the ports

You need [Zig 0.17.1](https://ziglang.org/download/), that exact version, and a terminal. On a Mac
you also need Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/pankaspe/bayerz.git
cd bayerz
zig build test --summary line            # on a Mac
zig build test-windows --summary line    # on Windows
```

Then open an issue with **I tried Bayerz on macOS or Windows** and paste what the terminal says.
Failures are what we expect, and each one tells us what to fix first.

## Take a small task

Tasks ready to be taken are the issues marked
[help wanted](https://github.com/pankaspe/bayerz/labels/help%20wanted). Each one says which files it
touches and how to tell when it's done. Leave a comment before you start, so that two people don't
do the same work. If you change your mind, just say so and someone else can take it. If the list is
empty, open an issue and tell us what you'd like to work on.

If you have an idea of your own, open an issue first and let's talk about it. We say no to many
features to keep Bayerz small, and it would be a pity to find out after you've written the code.

## Look after an area

We'd love to find someone who uses macOS or Windows every day and wants to look after Bayerz there
for a while. You don't have to apply. Start with a small task or two, and if we enjoy working
together, we'll agree on an area that is yours.

Before starting on something large, ask in an issue who is already working on it.

## Find your way around the code

[ARCHITECTURE.md](ARCHITECTURE.md) explains in ten minutes how Bayerz is put together, where things are, and
what to touch to add a camera, a format or a module.

## What we ask of the code

- **No third-party code.** Bayerz uses Zig's standard library and what the operating system offers.
- **The same picture everywhere.** What runs on the graphics card is checked against the processor.
- **Tests.** New code comes with its own, and a fixed bug with a test that failed before.
- **Measurements.** If a change makes something faster, tell us by how much and on which computer.
- **Small pull requests**, one thing at a time, in English.
- **AI tools are welcome**, and we use them too. Send only code you understand and have run yourself
  on the system it's for.

Before you open a pull request, `zig build fmt-check` and `zig build test` must pass, or the pull
request must say what fails and why. `zig build check-ports` builds Bayerz for macOS and Windows from
any system, so you can see that a change for one doesn't break the other. For macOS there is also
[a guide of its own](docs/osx/README.md), with the plan and more detailed rules.

## What happens next

We read every pull request line by line, run it on our computers and merge it ourselves. This is
something we do in our free time, so an answer can take a few days. If you've heard nothing after two
weeks, write again.

The part that isolates the RAW decoder, the updates and the signing of releases protect the people
who use Bayerz. Please talk to us before touching them. Only the maintainer signs releases. If you
find a security problem, [report it in private](SECURITY.md).

Your code stays yours and is published under Bayerz's license, the [AGPL-3.0-or-later](LICENSE).
Never attach photos you don't want to be public.
