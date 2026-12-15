# Vote icons and the generic map picture

The vote panel (`ui_mp/hud.menu`, menu `Vote`) shows a picture cell next to the
vote's title. Extension votes show `opencj_vote_extend` (a white clock with a plus in
the panel's yes green) and end-map votes `opencj_vote_end` (a muted stop sign,
kept dark so it does not pull attention from players who are jumping). The
white `opencj_vote_check` marks the player's own ballot; the menu tints it green
for yes and red for no.

`opencj_map_generic` stands in for maps whose preview does not ship in the mod,
in the vote panel, the map list and the end-of-map vote. It is a crop of the
shard band of `opencj_loading_3`, below the dark title window, in the 53:30 shape
of the vote panel's picture cell.

## Rebuild

From the repository root, with Python, Pillow and CairoSVG:

```sh
python client-mod/source/build_vote_images.py
```

It renders the SVGs (256 px, 128 px for the check; RGBA, complete mip chain),
writes `source/texture_source/*.tga` and `cod4/images/*.iwi`, clones the
materials from the compiled 2D badge material `opencj_icon_fps_any` and adds
their GDT entries after it; the generic picture is 1024x512 RGBA with a complete
mip chain (sharp in the map list's large preview, steady in the vote panel's
small cell), cloned from the 2D preview material like the map previews. It adds the `mod.csv` lines once.
`manifest.json` records the inputs and outputs; the PNG files are review previews.

## Provenance

The icons are original OpenCJ artwork. The generic picture is cropped from the
loading-screen collage, whose images belong to the maps' authors; see
[loading screen backgrounds](../loading-backgrounds/README.md).
