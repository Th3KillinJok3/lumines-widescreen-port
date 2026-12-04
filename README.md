# Lumines widescreen port (J2ME → Android)

Turns a **Lumines Mobile J2ME jar that you own** into a standalone Android APK
that starts straight into the game and fills a modern widescreen display
without stretching the play field and without black bars.

This is not an emulator front-end: each build is one APK with its own icon and
name, the game jar bundled, and the runtime patched so the 240x320 game is
composed on a device-aspect canvas. Reconstructed 16:9 backgrounds (included
in `wide/`) are swapped in behind the game, and full-width UI bands (message
banner, HUD, transitions) are extended to the screen edges.

> **You must supply your own jar.** No game data is included in this
> repository. See [Legal](#legal).

## Quick start

Requirements: Windows 10/11 with PowerShell 5.1+, JDK 17+ (JDK 21 tested),
Android SDK with **NDK 29.0.14206865**, and `adb` in
`ANDROID_HOME/platform-tools`. GNU make is optional. The APK targets
`arm64-v8a`, which covers modern phones and handhelds (TrimUI, Retroid, Ayn,
...).

```powershell
# from the repository root
make loader
make jar JAR=C:\games\Lumines.jar
make apk
make install          # optional: adb install -r + launch
```

One command:

```powershell
make JAR=C:\games\Lumines.jar
```

Without GNU make (or on a machine where `make` is not installed):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\port.ps1 `
  -Action all -Jar 'C:\games\Lumines.jar' -Name Lumines -Wide .\wide
```

The APK is written to `out/Lumines-1.0-debug.apk`.

## What it does

| Step | Result |
|------|--------|
| `loader` | Clones [J2ME Loader](https://github.com/nikita36078/J2ME-Loader) at the pinned `1.9.1` commit, initialises submodules, applies `tools/overlay` (the `port` product flavor + widescreen rendering changes). |
| `jar` | Copies your jar to `build/game.jar` and, when `-Wide` is given, injects each `<name>.png` as a `w<name>` entry. Matching only: files without a same-named jar resource are skipped. |
| `apk` | Writes `port.properties` (name, native size, `scale=fill` when wide art is present), generates launcher icons, runs `:app:assemblePortDebug`, copies the APK to `out/`. |
| `install` | `adb install -r` and launches the game activity. |

The first cold start unpacks and dexes the bundled jar into the app's private
storage, then launches the game directly. No loader UI, no storage permission.

### Baseline (no wide art)

`WIDE=` builds the original 240x320 presentation with `scale=fit`: the game is
scaled up with correct aspect ratio and letterboxed. Nothing is stretched.
`-Wide` is what enables `scale=fill` and the reconstructed backgrounds.

## Widescreen model

The game keeps running in its native 240x320 coordinate space, so the game
logic, touch regions and sprite math are untouched:

- `PortActivity` computes a virtual canvas (e.g. `569x320` on a 16:9 screen)
  when `scale=fill`, and records the native size in the profile.
- `Graphics` draws the native area centered inside that canvas and expands
  clear/clip rectangles and full-native-width UI strips to the canvas edges.
- `Image` loads an optional `w<name>` variant for full-screen background
  images (>= 200x200) and pre-scales it with a center-crop to the canvas
  aspect; `Graphics` draws it across the whole canvas. The wide art itself
  must keep any native-size content (play-field grid, HUD) at its original 1:1
  scale, because the game still draws blocks and text at native size.
- Loader presentation buffers are excluded from the centering offset so the
  final frame is copied 1:1.

Result: square blocks, centered gameplay, wide menus and banners, no bars.

## Wide backgrounds

The included `wide/` folder contains eight reconstructed backgrounds for
Lumines (`a1`, `a7`, `a8`, `aa`, `ab`, `ad`, `y1`, `zy`). Naming and how to
make your own are documented in [`wide/README.md`](wide/README.md).

> **Keep native content at native scale.** The play backgrounds are `240x260`
> resources drawn at `(0,30)`, so their wide variants embed that `240x260` art
> 1:1 in the centre and only extend the sides. Scaling the original up to fill
> the canvas height makes the baked play-field grid drift away from the blocks,
> which are still drawn at native size.

Use a different pack with `WIDE=<folder>`, or disable it with `WIDE=`.

## Options

| Variable | Default | Meaning |
|----------|---------|---------|
| `JAR` | — | Path to your game jar (required for `jar`/`apk`/`all`). |
| `NAME` | `Lumines` | App label / APK name. |
| `ID` | `com.damndan.port.<name>` | Application id. Debug builds append `.debug`. |
| `DIR` | name without spaces | Private folder for the extracted game. |
| `WIDE` | `wide` | Folder of reconstructed backgrounds; empty = original art. |
| `WIDTH` / `HEIGHT` | `240` / `320` | Native game resolution. |
| `ICON` | jar `icon.png` | Square PNG for the launcher icon. |
| `SCALE` | `auto` | `auto` = `fill` when the jar has wide entries, else `fit`. Also `none`. |
| `VERSION` | `1.0` | Version name. |
| `LOADER` | `build/loader` | Loader checkout location. |
| `OUT` | `out` | APK output folder. |

PowerShell equivalents use the same names (`-Name`, `-Wide`, ...).

## Controls

On handhelds (TrimUI Smart Pro, Retroid, Ayn, ...) the gamepad is mapped
automatically:

| Button | Action |
|--------|--------|
| D-pad | Move |
| A / center | Confirm, rotate |
| Y | Alternate rotate |
| X / Start / L1 | Select, pause / resume |
| B / Select / R1 | Back |

Phones without a gamepad get the loader's on-screen keypad. Note that the
early "activate sound?" / "hints?" prompts use the J2ME soft keys: **X = YES**,
**B = NO**.

## Troubleshooting

- **Changed the jar or `port.properties` but the game looks the same** — the
  jar is extracted once. Uninstall first, then install again:
  `adb uninstall com.damndan.port.lumines.debug`.
- **`make` not found** — use `tools/port.ps1` directly, or install make
  (`winget install ezwinports.make` / `choco install make`).
- **Gradle fails looking for the NDK** — install NDK `29.0.14206865` in the
  Android SDK Manager (the version pinned by loader 1.9.1).
- **No wide art on the sides** — check that the filenames match jar resources;
  the converter prints `Added wa1 <- a1.png` for every match and warns
  otherwise. Also make sure `scale=fill` (the default with wide art).
- **Different Lumines build/region** — the port works with any build that uses
  the 240x320 canvas. The included wide pack assumes the resource names above;
  without a matching pack the port falls back to the undistorted 240x320 view.

## Repository layout

```
Makefile                  convenience targets (optional)
tools/port.ps1            the converter engine
tools/overlay/            files applied on top of J2ME Loader 1.9.1
  app/build.gradle        port product flavor
  app/src/main/java/...   widescreen Graphics/Image/Canvas + profile fields
  app/src/port/...        single-game bootstrap activity, manifest, icons
wide/                     reconstructed Lumines backgrounds (optional)
```

## Legal

This project contains no Lumines jar, sprites, music or other game assets.
You must own the game and pass its jar yourself. The loader overlay is derived
from J2ME Loader (Apache-2.0); the widescreen changes and tooling are released
under the same license. The `wide/` images are reconstructions made for this
project, not extracted assets. Lumines and all related marks belong to their
respective owners; this is an unofficial compatibility project.

See [`NOTICE`](NOTICE) for details.
