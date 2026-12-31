# Ironveil Mouse

A small Mac app for the menu bar that makes a mouse behave as on Windows, in every game and app.

macOS changes what a mouse sends. It counts a slow notch of the wheel as a tenth of a step and a fast one as ten steps, turns the wheel around with "Natural scrolling", and multiplies every movement by the tracking speed. Ironveil Mouse takes that back:

- **Steady wheel:** one notch is one step, however fast you turn, and forward is up.
- **Exact movement:** every step of the mouse counts the same, without acceleration.
- **Your choice:** invert the wheel for games and apps apart, choose how far a notch goes, and use the wheel in games while Shift is held.

- **Trackpad in games:** a short swipe is one step, and a longer one goes on at an even pace. In all other apps, the trackpad stays as it is.

The movement of trackpads and of Apple's own mice stays as it is.

## Install

1. Download `Ironveil-Mouse.zip` from the [latest release](https://github.com/Nerts07/Ironveil-Mouse/releases/latest), open it, and move **Ironveil Mouse** into your Applications folder.
2. Open it. The app is not notarized by Apple, so macOS blocks the first start. Allow it in System Settings, Privacy & Security, with "Open Anyway".
3. Follow the orange box in its window to allow it under Privacy & Security, Accessibility. macOS wants this for every app that changes what other apps receive.

It needs a Mac with Apple silicon and macOS 15 or later.

## What it sees

The app asks macOS for scrolling only: no keys, no clicks. It asks GitHub for a new version every six hours and sends nothing else.

## Build it yourself

You need Xcode.

```sh
swift test
scripts/build.sh
```

Ironveil Mouse belongs to [Ironveil](https://github.com/Nerts07/Ironveil), which runs Windows games on a Mac, and works with or without it.
