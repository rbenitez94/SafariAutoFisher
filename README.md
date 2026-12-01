# Safari Auto-Fisher

An [Ironmon Tracker](https://github.com/besteon/Ironmon-Tracker) extension for Pokémon FireRed/LeafGreen. It fishes in the Safari Zone by itself, checks each encounter, and runs until the Pokémon (and level) you want appears.

## Install

1. In the Tracker, open Settings → Extensions → **Install a new extension**.
2. Paste this repository's URL and click **Install Extension**.
3. Enable **Safari Auto-Fisher** in the extensions list.

Manual install: copy `SafariAutoFisher.lua` into the Tracker's `extensions` folder, then open **Install a new extension** once so the Tracker finds it.

## Set up in game

- Register a rod to **Select**.
- Set text speed to **Fast** and battle scenes to **Off**.
- Face the water in the Safari Zone.

## Use

- **BizHawk:** press **K** on the keyboard to start or stop.
- **mGBA:** press **L + R** to start or stop.

When the target appears, the extension stops pressing buttons and prints `FOUND: ...` in the Lua console. The battle waits for you.

## Options

On BizHawk, click **Options** on the extension's page. On mGBA, edit the defaults at the top of `SafariAutoFisher.lua`.

| Option | Default | Meaning |
|---|---|---|
| Pokemon name | Dratini | Target species |
| Level | 0 | Target level; 0 = any |
| Dots wait | 50 | Frames to wait after casting before pressing A |
| Hook timeout | 240 | Frames without a battle before casting again |

## Known limits

- The bite delay is random, so an early A press can lose a bite. The extension just casts again.
- It stops if it can't leave a battle after several attempts.
- It has been used on BizHawk with FireRed. mGBA is untested.
