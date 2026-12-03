# Main-menu animation layers

The front end draws a fixed native-resolution sky and a cropped RGBA animation
layer. The whole composition is authored at 2560x1440. Cropping removes unused
pixels; it does not downsample the player, platform, bounce or background. The
current sequence has 216 frames at 24 FPS and lasts nine seconds. No cinematic,
map, audio playback, server response or script-menu slot is started.

## Render and package

Use the [material/render recipe](material-inputs.md) with the renderer's
`--layers` option and a new empty output directory. It writes:

- `background.png`: the full opaque 2560x1440 sky and planets.
- `frame_0000.png` through `frame_0215.png`: native-sized foreground crops.
- `render.json`: completion marker, canvas/FPS metadata and each crop's pixel bounds.

A cropped image is smaller than the screen because it covers only part of the
screen. Keep its recorded bounds: enlarging it to fill the screen would change
both character scale and pixel density. The renderer clips evaluated mesh bounds
to the camera frustum, adds an antialiasing margin and keeps the original lighting.
Its camera-fixed sky must remain fixed; a moving camera orientation or moving
planet design requires revisiting this decomposition.

From client-mod, using Pillow with DXT5 DDS encoding:

```sh
python source/build_main_menu_video.py --input-frames-dir "$FRAME_DIR" --fps 24 --still-frame 10 --output cod4 --manifest-output assets/main-menu/video/manifest.json
```

The packer rejects incomplete/resized layer sets and records source hashes. It
packs adjacent frames under a common crop rectangle without scaling them. Use
ignored output and manifest paths for experiments. Register exactly the generated
material names in mod.csv; the packer does not edit it. Frame 10 is the selected
jump-off view for Motion off, rather than the grounded loop-seam pose.

## Texture and shader contract

The background uses six lossless BGRA8 power-of-two tiles, each no larger than
1024 square. Only areas beyond the screen are padded. The foreground uses
2048-square DXT5 pages, with four-pixel transparent gutters and RGB extended
under transparent edges. A page's cells share its union crop, with dimensions
rounded up to multiples of eight pixels. Page grouping stops before the next
frame would overflow. All images have one mip and flags 0xC3: no picmip, no
mipmaps, clamp U/V. World texture settings are unchanged.

Each image stays below the stock image loader's 6 MiB temporary buffer. The
packer and build helper cap the whole set at 48 images; read the final manifest
for the actual count and resident payload. Only the current animation page draws,
but all images stay resident with the mod, including while Motion is off. Payload
arithmetic is not a GPU/process peak measurement; follow the resource review.

The foreground shader receives cell width/8 and cell height/8 in the red and
green vertex bytes. Blue packs column count minus one in its low three bits and
populated frame count minus one in its high five bits, bounding pages to eight
columns and 32 frames. Alpha carries the one-based frame selector. The shader
returns sampled RGBA, so the image's coverage alpha blends over the sky. The
vertex color is data, not a tint or opacity control. Use a separate overlay to
darken the movie. Ordinary 2D materials draw the lossless sky tiles.

Use one integer millisecond clock modulo the precomputed loop duration. For this
clip it is 9000 ms. Explicit page windows cover the loop without gaps or overlap;
window lengths follow the number of frames actually packed on each page. The
continuous page-local frame position is encoded as
`(localFramePosition + 1.001) / 255.0`. The native clock is read separately for
visibility and alpha; a boundary can pass between those reads. The shader clamps
the decoded slot to the page's populated frames, so a visible page holds its
endpoint instead of sampling an empty cell. Do not put nested `min(max(...))`
calls in the UI expression: the legacy linker can move their parentheses while
still producing balanced output. CoD4x truncates alpha times 255 to the vertex
byte. Constant selector/layout channels use the same positive quarter-byte margin. Other requested durations round to the nearest millisecond.

Do not use a nested cast/frame-modulo clock: it produced malformed linked tokens
and then incorrect native timing. The explicit millisecond clock's normal speed
has been confirmed in the client. A new packaging/layout build still needs its
own native visual check. The compiled check verifies expression balance, complete
time windows, native pixel rectangles, RGB cell layout and the selected still.
It also evaluates every millisecond with steady and advancing selector clocks,
including wrap, and models the shader bound without changing normal frame timing.
Inspect the compiled SM2/SM3 shader guard separately; the menu check does not
execute GPU bytecode or establish complete native UI behavior.

The populated-frame clamp prevents an invalid cell selection; it does not make
visibility and alpha share a timestamp. Treat a future synchronized playback path
as an architectural change: verify the clock actually advances while disconnected,
including after a reload or disconnect, and measure its drawing workload. A
renderer time binding by itself does not prove those properties. Keep the
client-validated bounded path until a replacement is equally validated.

## Build and verification

Stage source/menu_video.hlsl as source/opencj_menu_video.hlsl and the generated
manifest as source/opencj_menu_video_manifest.json for the private Windows build.
The helper checks all image/material/technique/include hashes before linking and
compiles SM2 and SM3 shaders through the unchanged installed makeMod.py.
Flag-only builds retain their existing path.

Decode every packed frame and reassemble its full-resolution composition. Check
coverage, crop placement, borders, complete frame order, the jump-off still and
both sides of the loop seam. Inspect at the target display resolution, then
inspect the actual client. A small preview or a larger canvas containing an
upscaled low-resolution render does not establish native-resolution detail.

Keep the original game/planet notices in the distributed package. See
[material inputs](material-inputs.md) and [planet inputs](planet-inputs.md).
