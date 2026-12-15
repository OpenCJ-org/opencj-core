# Bounce hint

`opencj_bounce_hint` is the floating icon that shows a player the bounce their
next jump should use (`server-gsc/opencj/bouncehints.gsc`). Route editors place
the bounce spots with `!cp bounce` in the checkpoint editor.

The editable `bounce-hint.svg` draws a path that runs level into a steep bounce
face and leaves it upward, in the checkpoint waypoint's style: strokes over a
black contrast edge. The HUD tints the icon with the route color: the white path
shows in that color and the mid-gray face as a darker shade of it; the edge stays
black over bright scenery. `bounce-hint.png` is the untinted master.

## Rebuild

From the repository root, with Python, Pillow and CairoSVG:

```sh
python client-mod/source/build_bounce_hint.py
```

It renders the SVG like the checkpoint waypoints (512 px RGBA, complete mip
chain, clamp U/V), writes `source/texture_source/opencj_bounce_hint.tga` and
`cod4/images/opencj_bounce_hint.iwi`, and creates `cod4/materials/opencj_bounce_hint`
from the compiled `opencj_checkpoint_tint` material by renaming it and moving its
string pointers, so the icon draws with the same world-sprite technique and
`colorTint` constant. It adds `material,opencj_bounce_hint` to `cod4/mod.csv`
once. `manifest.json` records the inputs and outputs.

## Provenance

The artwork is original OpenCJ work, drawn for this icon.
