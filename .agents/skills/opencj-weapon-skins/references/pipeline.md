# From a flat texture to a pixel on screen

The whole path a weapon or player skin takes, with what each stage can change or
destroy. Facts are *observed* (measured from stock files, converter output, compiled
shaders or the pinned engine) unless marked otherwise.

## 1. Master artwork (flat, in UV space)

A texture is painted in the model's UV space: every triangle of the mesh owns a
2D region (an island) of the image. One image serves the view model, the world
model's LODs and, for players, several models.

- **Islands are shared.** Stock CoD4 meshes reuse texels heavily. On the Desert
  Eagle view model almost every side panel (frame, slide, grip, barrel) is used by
  both the left- and right-facing triangles, mirrored; very little is one-sided.
  About 60% of its triangles have reversed UV winding. The MP body mirrors its back
  and uses only the top half of its 2048 map.
- **Density varies.** Desert Eagle view model: about 50–200 texels per inch
  (median ~110) on its 1024 map; the RPG view model is similar per inch, but its tube
  passes the camera, so screen magnification differs by about ten times. MP body: about
  20 texels per inch on its 2048 map.
- **Asymmetry needs UV work.** Text, logos and arrows can only read correctly on both
  sides after giving one side its own island (remap UVs, see custom-models.md).
- Keep about 4–8 texels of padding (bleed) around islands: mips average neighbours,
  and DXT works in 4×4 blocks.

Maps to author for a lit weapon:

| Map | Content | Authoring range |
| --- | --- | --- |
| colour (albedo) | base colour, no lighting baked in | stock pistol mean ≈ 80/255; keep mid-tones |
| specular colour | highlight/reflection colour and strength | stock pistol RGB ≈ 120; coloured for gold/anodised |
| cosine power (gloss) | 0 rough … 255 mirror | stock pistol ≈ 145, RPG ≈ 54 |
| normal (tangent space) | relief | ordinary +Y-up tangent-space TGA; converter encodes |
| detail | small tiling grain | multiplied into colour |

## 2. Conversion (Mod Tools converter)

GDT `material.gdf` entry + TGA files → `raw/materials/<name>`,
`raw/material_properties/<name>`, `raw/images/*.iwi`.

- **Format** (`<auto compression>`): opaque colour → DXT1; colour with 1-bit-like
  alpha → DXT3 (observed for an alpha-tested probe); normal and specular → DXT5.
- **Specular composite:** specColorMap RGB × specColorStrength and cosinePowerMap ×
  cosinePowerStrength (× 30.5/32 with a colour map) are baked into one DXT5 image named
  `~<spec>-rgb&<cos>-l-11` (or a hashed `~…~xxxxxxxx` when long; strength values change
  the name, e.g. `-r-25g-25b-25`).
- **Normal maps** are stored as *slopes*: X in alpha, Y in green (replicated to R and B),
  each later expanded as value × 4.08 − 2.08 (about ±2), not as unit vectors.
- **Mipmaps** are generated down to 1×1. Mips are stored smallest first.
- **Image options are per image, not per material:** `nopicmip*`, `format*`, `tile*`
  write image flags (0x01 no-picmip, 0x40/0x80 clamp). Two GDT materials using the same
  TGA with different image options make the converter report "conflict between entry …";
  the failed run also **deletes the previously converted outputs** of the other entries.
  Give each image one consistent set of options.
- **Filter options are per material** (sampler byte, see formats.md).
- The converter exits 0 even after `ERROR`; read the log. Write GDT paths with doubled
  backslashes (`folder\\file.tga`).

## 3. Packaging and loading

- Materials, models, techsets and weapon definitions are linked into **mod.ff**.
  In the fastfile, model materials are named `mc/<material>`; the techset gains an
  `mc_` prefix (`mc_l_sm_r0c0s0`).
- Images normally ship as `images/<name>.iwi` in the mod's IWD and are loaded from
  there by name (stock images stay in the game's IWDs; never repackage them).
- On load the client applies **picmip**: `r_picmip` (colour), `r_picmip_bump`
  (normal), `r_picmip_spec` (specular) drop 0–3 top mips unless the image has the
  no-picmip flag. Stock weapon images are not no-picmip.
- On GPUs with hardware shadow maps the engine swaps `l_sm` techsets for `l_hsm`
  ones (community-reported; the hsm model techniques have the same material inputs).
- Texture coordinates reach the vertex shader packed as half floats (observed in the
  shader code): ample for 0–1 UVs, not for very large tiling values.

## 4. Drawing the surface (lit model phong, decoded shader)

Per pixel, with N the (normal-mapped) normal, V the view direction, L the sun
direction, R the reflection of V:

```text
spec      = specularMap (RGB = colour, A = gloss g)
fresnel   = lerp(envMapParms.x, envMapParms.y, (1 - |N·V|) ^ envMapParms.z)
probe     = reflectionProbe(R, mip = 6 - 8·g) · probe.alpha          (HDR scale in alpha)
sunLobe   = saturate(exp((R·L - 0.99925) · (2^(9.3775·g) + 7)))      (sharper when glossy)
diffuse   = 2 · modelLighting(N) + shadow · sunDiffuse · saturate(N·L)
specular  = spec.rgb · fresnel · (probe + shadow · 0.625 · sunSpecular · sunLobe)
colour    = colorMap.rgb · diffuse + specular
final     = lerp(fogColor, colour, fog)        alpha = 1
```

- `modelLighting` is a 3D lighting texture built from the map's light grid around
  the model, looked up at the surface pushed along its normal; doubled.
- Gloss (specular alpha) drives **both** the sun highlight's size and the blur of
  the reflection (mip 6 at gloss 0, sharp at gloss 0.75+).
- `envMapParms` values are the GDT values ×4 (min, max), then exponent, then the
  fixed 0.625 sun factor. Stock pistol (4, 4, 6): constant ×4 — chrome. Body
  (0.4, 12, 3): mostly at grazing angles. RPG (0.8, 2, 1).
- **Not used by lit model shaders:** `colorTint` (0 of 1,912 lit model pixel shaders
  read it), vertex colour (model techniques are `_nc`), any emissive input.
- Without a normal map the shader uses the interpolated vertex normal.

Other material families:

- **Unlit additive** (`unlit_add` / technique `effect_add_fog`): texture × vertex
  colour, added to the frame, fading to black in fog, ignores lighting. True glow.
- **Unlit angle falloff** (`unlit_falloff_add`): colour lerps per *vertex* between
  `falloffBeginColor` and `falloffEndColor` by view angle (and optionally distance);
  used by community "ghost" skins. Needs enough vertices to look smooth.
- **Texture scroll**: V coordinate minus `gameTime.z`; fixed speed and direction.
- **Skin** (`customString Skin`, `l_sm_skin_…`): separate skin shading used by the stock
  gloves/hands; differences from phong not decoded.
- **Model ambient** (`ambient_r0c0`): light grid only, no sun or specular.
- **Alpha test** (`_t0`, cut-outs, DXT3) and **blend** (`_b0`) variants exist.

## 5. On the screen

- **View model:** drawn at the player's FOV (CJ players often `cg_fov 80`, plus
  `cg_fovscale`); some client plugins also unlock `cg_gun_x/y/z` and `r_fullbright`.
  Close parts (RPG tube, pistol slide top) are magnified; filtering is anisotropic
  2× with nearest-mip selection by default, so fine patterns can shimmer or pop at mip
  boundaries.
- **World model:** others see it at LOD0 (Desert Eagle 460 triangles) only within about
  100 units, then 186 triangles to 350 units and **42 triangles beyond**. At range a skin
  is a colour impression on a crude silhouette plus small mips.
- **Map dependence:** dark light grids darken the gun; maps without compiled reflection
  probes give flat or wrongly tinted reflections; sun specular appears only where the
  sun is visible; shadows depend on `sm_enable`.
- **Post effects:** bloom (`r_glow`) is often disabled by CJ players; never rely on it.
