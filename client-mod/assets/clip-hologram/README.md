# Clip hologram

`opencj_clip_hologram` is the translucent red figure that `!showdemos` places
where clips start (see `docs/reference/demos/viewing.md`). It is the dark OpenCJ
player body with its head joined on, frozen in the rig's bind pose (arms lowered,
hands forward) and rebuilt as one rigid model: CoD4 multiplayer script models
cannot play player animations.

## Files

| File in `cod4/` | Contents |
| --- | --- |
| `xmodel/opencj_clip_hologram` | Rigid model, one `tag_origin` bone, two detail levels (switch at 600 units, hidden beyond 6000) |
| `xmodelparts/opencj_clip_hologram1` | Its single bone |
| `xmodelsurfs/opencj_clip_hologram1` | High detail: the LOD1 body and head, about 4,400 triangles |
| `xmodelsurfs/opencj_clip_hologram_medium1` | Medium detail: the LOD3 body and head, about 470 triangles |
| `materials/opencj_clip_hologram_glow`, `material_properties/opencj_clip_hologram_glow` | Unlit, additive, view-angle falloff (stock `unlit_falloff_add` technique): faint where the surface faces the viewer, brighter at the silhouette |
| `images/opencj_clip_hologram_col.iwi` | 8x32 red scan-line strip, tiled once every 4 units of height |

`mod.csv` links only the model; the linker pulls in its material, image and the
stock technique set.

## Rebuilding

`source/build_clip_hologram.py` writes the Mod Tools inputs (two XMODEL_EXPORT
files, the texture and a GDT) from OpenAssetTools XMODEL_EXPORT dumps of
`body_opencj_dark` and `head_opencj_dark` (`Unlinker --include-assets xmodel
--model-format XMODEL_EXPORT` on a built `mod.ff`). It checks that the head's
neck and head bones land on the body's before writing. Then convert the material
before the model:

```text
converter.exe -nopause -nocachedownload -single material opencj_clip_hologram_glow
converter.exe -nopause -nocachedownload -single xmodel opencj_clip_hologram
```

and copy the seven outputs listed above from the Mod Tools `raw` folders. Read the
converter output: it returns success even after errors.

## Provenance and licensing

The geometry is derived from Call of Duty 4 stock player meshes (through the
`body_opencj_dark`/`head_opencj_dark` models, see `../beta-skins/README.md`);
the texture and material are generated. The same Mod Tools license terms apply as
for the beta skins: free, non-commercial distribution with the retail game only,
and Activision owns the derived files, so they are not covered by the project's
AGPL license. `build_clip_hologram.py` itself is OpenCJ code. The stock dumps are
not stored in this repository.
