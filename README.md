# Golf Membership for GTA 6

A single-player mod that lets you buy a membership at the Leaf Links and Mount Hailes golf clubs with in-game cash. It's a Luau script for [VISE](https://github.com/letilav0/VISE) and targets game version 1.0.2.1.

> **Status: early.** Buying a membership and being left alone by club security have worked in the game. Split payments are new and unconfirmed, and the tests in `tests/` have not been run.

## Features

- Three tiers: day pass ($500), 30 in-game days ($5,000) and lifetime ($50,000)
- One membership covers both clubs
- Pays from your wallet first, then your bank, splitting the price if needed
- Club security ignores members on the grounds
- Firing a gun removes that protection for two minutes, and a wanted level removes it until the level clears
- Members can have a golf cart brought to them
- The membership is saved between sessions, and renewing adds time

## Install

1. Install VISE, including its `scripts/lib` modules.
2. Copy `scripts/golf_membership.luau` into the `scripts` folder next to the game's `.exe`.

Use the prompt at either club, or press F8 anywhere on the grounds.

## Settings

Prices, tiers, the menu key, club positions and the size of the grounds are at the top of `scripts/golf_membership.luau`.

## Not yet confirmed

- **Split payments:** the on-screen bank balance is two accounts added together. Taking money from the second one hasn't been checked in the game.
- **Prompt positions:** these come from VISE's map catalog. The Leaf Links prompt is at the champagne bar.
- **Size of the grounds:** the radius for each club is an estimate.

## Tests

The tests run the mod against a small fake game, so they don't show how it behaves in the real one. They need the [Luau](https://github.com/luau-lang/luau/releases) command-line program on your `PATH`:

```bash
bash tests/run.sh
```

## Legal

For offline, single-player use with a legal copy of the game. This repo contains no game files and no VISE code. It is not affiliated with Rockstar Games, Take-Two or VISE.
