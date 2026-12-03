# Reconstructed widescreen backgrounds

These are the optional wide variants used by the Lumines port. They replace
full-screen background resources at draw time, so the game fills a 16:9
display without stretching or letterboxing the play field.

## Naming

Each file is named after the jar resource it replaces, with an image extension:

| File      | Replaces jar entry | Used for                          |
|-----------|--------------------|-----------------------------------|
| `a1.png`  | `a1`               | Arcade/skin play background       |
| `a7.png`  | `a7`               | Skin background                   |
| `a8.png`  | `a8`               | Skin background                   |
| `aa.png`  | `aa`               | Skin background                   |
| `ab.png`  | `ab`               | Skin background                   |
| `ad.png`  | `ad`               | Skin background                   |
| `y1.png`  | `y1`               | Menu / results background         |
| `zy.png`  | `zy`               | Title screen                      |

The converter inserts them into the jar as `w<name>` (`wa1`, `wy1`, `wzy`, ...).
`Image.java` looks for that entry when the game loads a full-screen background
(200x200 or larger) and `Graphics.java` draws it across the whole virtual
canvas, center-cropped to the device aspect.

## Making your own

1. Take a screenshot of the original 240x320 background, or dump the resource
   from your own copy of the game.
2. Extend/crop it to widescreen (16:9 is a good target, e.g. 1344x756 or
   1920x1080). Keep the original composition in the center; the sides will be
   center-cropped on taller screens.
3. Save as `<resource-name>.png` in a folder and pass it with `-Wide <folder>`
   (or `WIDE=<folder>` to make).

Only images whose name matches an existing jar resource are injected; anything
else is skipped with a warning. No wide pack means the original 240x320 art is
used with `scale=fit` (letterboxed, undistorted).

These images were reconstructed for this project; they are not extracted game
assets. See `NOTICE`.
