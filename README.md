# ios-blockpost-esp

ESP overlay for BLOCKPOST MOBILE (`com.skullcapstudios.bpm`), Unity 6000.6.7f1,
il2cpp. Plain injected dylib: no jailbreak, no TrollStore, installs through
ordinary sideloading.

## What it does

* draws boxes, names, health and distance over live entities, in a transparent
  window above the game;
* the ESP canvas lives inside a secure `UITextField`, so it is excluded from
  screen recording and screenshots while staying visible on the device; if the
  secure container cannot be created, the canvas hides itself as soon as
  `UIScreen.isCaptured` reports a recording;
* the menu is ImGui on Metal, opened with a **three-finger double tap**, and
  does not swallow touches while closed;
* works without hooking anything: Unity objects are read through the exported
  `il2cpp_*` C API, so a game update breaks the class lookup, not the process.

## Class discovery

Entity classes are guessed at runtime from the `Assembly-CSharp` image:
`MonoBehaviour` subclasses whose name looks like an entity (`player`, `bot`,
`unit`, ...) or that carry a `health` field.

The guess is only a starting point. Twelve seconds after launch the dylib
writes `Documents/bpm_recon.txt`:

* every loaded assembly;
* each candidate class and how many live instances it has;
* for every class with a health-like member: its fields with offsets and
  types, and its methods.

To finish the ESP for a game revision whose names differ, drop the real class
name into `src/esp.mm` (`name_looks_like_entity`) or read the offsets from the
recon file.

The menu has a **Dump classes** button that rewrites the same file on demand.

## Build

CI builds `libBpmEsp.dylib` for arm64 and attaches it to the rolling `build`
release:

```
gh release download build -p libBpmEsp.dylib
```

## Use

```sh
python tools/inject_ipa.py --ipa BLOCKPOSTMOBILE.ipa --dylib libBpmEsp.dylib \
    -o BLOCKPOSTMOBILE-esp.ipa --force --file-sharing
```

`--file-sharing` makes `Documents` visible in the Files app, which is how the
recon file gets off the device.

Install with the usual sideloading tool. Three-finger double tap opens the
menu; while the menu is open the game does not receive touches.