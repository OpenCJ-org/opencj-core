# CoD4 asset formats used by skins

Layouts below were measured from stock Mod Tools `raw/` files, stock IWDs and
converter output. Validate the template before patching; never assume a layout for an
asset type that was not measured.

## Compiled material (`raw/materials/<name>`)

| Offset | Content |
| --- | --- |
| 0x00 | pointer to the material name |
| 0x04 | pointer to the reference image name |
| 0x08–0x2F | game flags, sort key, surface-type bits, reference image size (0x18 holds width/height, e.g. 0x04000400 for 1024), state bits |
| 0x30 | u8 texture count |
| 0x32 | u8 constant count |
| 0x34 | pointer to the techset name |
| 0x38 | offset of the texture table |
| 0x3C | offset of the constant table |

- Texture entry, 12 bytes: name pointer, u32 sampler word, image-name pointer.
  The sampler word's second byte is the semantic (2 colour or detail, 5 normal,
  8 specular); its low byte is the sampler state: bits 0–2 filter (1 nearest,
  2 linear, 3 aniso 2×, 4 aniso 4×), bits 3–4 mip (0x08 nearest, 0x10 linear),
  0x20/0x40/0x80 clamp U/V/W. GDT `filter*` values compile to: `mip standard (2x
  bilinear)` 0x0B, `mip expensive (4x bilinear)` 0x0C, `mip more expensive (2x
  trilinear)` 0x13, `mip most expensive (4x trilinear)` 0x14, `nomip nearest` 0x01,
  `nomip bilinear` 0x02 (all verified with converter probes). Patching this byte in a
  cloned material is a value change inside an unchanged layout.
- The runtime struct (pinned engine `src/xassets/material.h`, OpenAssetTools IW3
  headers) adds game flags (stock weapons: `CASTS_SHADOW` and 0x10), sort key (4 for
  opaque models), surface-type bits, a camera region (lit, decal for additive/blend,
  emissive) and per-technique state bits. OpenAssetTools' Unlinker dumps these as JSON.
- Constant entry, 20 bytes: name pointer, then four floats.
- Strings follow the tables in a pool. Clone by rebuilding the pool and patching
  every pointer (`clone_material`).
- Stock pistol/RPG/body materials: three textures (colour, normal, specular) and two
  constants (`envMapParms` entry at 0x64 with floats at 0x68, `colorTint` entry at
  0x78 with floats at 0x7C). The pointer list in the
  generator is valid only for that shape. Converter output with a detail map has four
  textures and three constants (`detailScale`, `envMapParms`, `colorTint`); unlit
  materials have one texture and one constant.
- `material_properties/<name>` is a small companion file; copy it with the material.

Building new material variants (normal map added, detail map, unlit additive,
scroll) is safer through the Mod Tools converter than by binary patching. Patch
binaries only for value changes inside an unchanged layout (renames, envMap,
sampler byte). `colorTint` can be patched but lit model shaders ignore it.

In a linked fastfile, model materials appear as `mc/<name>` with techset
`mc_<techset>`; the raw files and `mod.csv` use the plain names.

## IWI image (`images/<name>.iwi`, version 6)

- Header: `IWi`, version 6, format, flags, u16 width, height, depth, then four u32 file
  sizes (from the full image down to mip 3). Mips are stored smallest first, so the full
  mip ends the file.
- Formats: 1 ARGB32, 2 RGB24, 3 GA, 4 A8, 11 DXT1, 12 DXT3, 13 DXT5.
- Flags: 0x01 no-picmip, 0x02 no-mipmaps, 0x04 cubemap, 0x08 volume, 0x10 streaming,
  0x20 legacy normal encoding, 0x40 clamp U, 0x80 clamp V.
- Stock usage: model colour maps DXT1 flags 0; specular composites DXT5 flags 0;
  normal maps DXT5 flags 0 or 0x20; weapon icons DXT5 0xC1; HUD elements 0xC3.
- Converter naming: a plain TGA keeps its file stem; a specular composite becomes
  `~<spec>-rgb&<cos>-l-11` or a hashed `~…~xxxxxxxx` name when too long.
- The CoD4 client loads a file through a 6 MiB temporary buffer; keep each image's
  file well below that (a 2048² DXT5 with mips is about 5.3 MiB).

## xmodel (`raw/xmodel/<name>`)

Strings are read sequentially: LOD surface file names (with a leading LOD byte), then
one material name per surface per LOD. Rename materials or LOD files by replacing
`name\0` with an exact expected occurrence count (`clone_model`). The xmodel holds
no bone names.

## xmodelparts v25 (`raw/xmodelparts/<lod0 surfs name>`)

- u16 version 25, u16 child-bone count, u16 root-bone count.
- One 19-byte record per child bone: u8 parent distance (bones back in the list),
  float3 local translation, int16×3 quaternion x, y, z (/32767, w reconstructed).
- Then every bone name (roots first) as C strings, then one part-classification byte per
  bone.
- It is named after the LOD0 surfaces file; a model whose LOD0 surfaces are renamed
  needs a copy under the new name.

## xmodelsurfs v25 (`raw/xmodelsurfs/<name>`)

- u16 version 25, u16 surface count; each surface: a small header with vertex and
  triangle counts, a bone table of variable length, vertices, then u16 triangles.
- Vertex: normal float3, colour (4 bytes), UV float2 at +16, binormal, tangent; rigid
  surfaces are 60 bytes with the position at +48; weighted surfaces add a u8 extra-weight
  count and u16 bone before the position and 4 bytes per extra weight.
- Positions are in bind-pose model space (observed on a converted multi-bone pistol).
  The head model's surfaces are in its own root frame (the head is a separate model
  rooted at `j_spine4`; the generator offsets it onto the body).
- `parse_surfaces` locates each surface's vertices by consistency checks and requires
  the parse to consume every byte; use it rather than fixed offsets.

## XMODEL_EXPORT v6 (converter input text)

```text
MODEL
VERSION 6
NUMBONES n
BONE index parent "name"          (root parent -1)
BONE index / OFFSET x, y, z / SCALE 1, 1, 1 / X ax / Y ay / Z az   (model-space bind pose)
NUMVERTS n
VERT i / OFFSET x, y, z / BONES k / BONE b weight  (k lines)
NUMFACES n
TRI object material 0 0, then three corners: VERT i / NORMAL / COLOR r g b a / UV 1 u v
NUMOBJECTS / OBJECT i "name"
NUMMATERIALS / MATERIAL i "gdt material" "Lambert" "file.tga" + Maya shading lines
```

- Use `COLOR 1 1 1 1` on lit surfaces. Lit model techniques ignore vertex colour,
  but unlit/additive and falloff techniques multiply by it, so `COLOR` can tint
  glow strips.
- GDT files need doubled backslashes in paths (`"folder\\file.XMODEL_EXPORT"`); a
  single backslash is a parse error. Shells and printf can silently collapse them.
- The material name must match a GDT `material.gdf` entry that has already been
  converted, or the model conversion aborts with "Can't find material".
- Stock exports use up to eight weights per vertex. The converter prints a surface
  summary (`… physiqued` for multi-bone surfaces).
- Some third-party exporters write VERSION 7 or 8; CoD4 needs VERSION 6.

## Weapon file (`weapons/mp/<name>`)

`WEAPONFILE\key\value\…`. The linker and server reject files over 0x27FF bytes: drop
empty keys. Model keys: `gunModel`, `gunModel2`…`gunModel16` (view) and `worldModel`…
`worldModel16` (third person), one pair per model index; `handModel`; single
`rocketModel`, `projectileModel`, `knifeModel`, `worldClipModel`. The engine
ignores keys outside its field table, such as `isHandModelOverridable`,
`adsZoomGunFov` and `projectileDLight`; see `opencj-weapon-files`. New weapon files load only when linked into mod.ff
(`weapon,mp/<name>` in mod.csv); stock-name overrides need the same line.
