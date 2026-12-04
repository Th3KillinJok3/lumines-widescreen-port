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

1. Dump the background resource from your own copy of the game (or take a
   clean 240x320 screenshot and crop out the permanent HUD).
2. Work out where the game draws that resource on its native screen. Many
   games use a background smaller than the screen: Lumines' play backgrounds
   are `240x260` and are drawn at `(0,30)`, with 30px HUD bands above and
   below.
3. Build the wide image on a canvas matching the virtual screen aspect (16:9).
   Put the original art at **native 1:1 scale** in exactly the position the
   game draws it, then extend only the outside edges. Do **not** scale the
   original up to fill the canvas height: the game still draws its sprites,
   grid and text at native size, so any scaling in the background shows up as
   a mismatch (blocks not landing on the background grid).
   For a 16:9 virtual canvas of `569x320`, a `240x260` play background belongs
   at `(164,30)` and is copied 1:1; only the side strips (and the HUD bands)
   need new art.
4. Save as `<resource-name>.png` in a folder and pass it with `-Wide <folder>`
   (or `WIDE=<folder>` to make).

The six play backgrounds in this pack (`a1`, `a7`, `a8`, `aa`, `ab`, `ad`) are
stored at `569x320`, the 16:9 virtual canvas, with the original `240x260`
resource composited 1:1 at `(164,30)`. The menu/title art (`y1`, `zy`) is full
`240x320`, so it is stored at `1344x756` and scaled to the canvas on load.

Only images whose name matches an existing jar resource are injected; anything
else is skipped with a warning. No wide pack means the original 240x320 art is
used with `scale=fit` (letterboxed, undistorted).

These images were reconstructed for this project; they are not extracted game
assets. See `NOTICE`.
