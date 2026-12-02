# Designing skins for the CoD4 renderer

Read [pipeline.md](pipeline.md) first: it decodes what the shaders actually compute.
This page turns that into design decisions. *Unverified* marks what still needs a
client check.

## What each material feature can do

| Feature (GDT option) | Techset part | Use it for | Limits |
| --- | --- | --- | --- |
| colour map | `c0` | base colour, painted detail | lit like paint; no glow |
| specular colour + gloss (`specColorMap`, `cosinePowerMap`) | `s0` | metal vs paint vs rubber, gold/anodised tints, wear | needs reflection probes to look metallic |
| `envMapMin/Max/Exponent` | constant | chrome (high min), lacquer (low min, high max) | values ×4 internally |
| normal map | `n0` | machined edges, engraving, grip texture | stored as slopes, ±2 range |
| detail map + `detailScaleX/Y` | `d0` | brushed metal, carbon weave, knurling on magnified parts | multiplies colour; not on additive |
| `texScroll` | `_scroll` | moving stripes, conveyor-like patterns | V direction only, fixed speed |
| `alphaTest GE128`, `cullFace None` | `_t0` | cut-outs, mesh grilles | no reflection; DXT3 |
| `blendFunc Blend` | `_b0` | glass, lenses | sorting artefacts |
| `model unlit` + `blendFunc Add` | `unlit_add` | true glow strips, holographic lines | needs its own surface; vertex colour tints it |
| `model unlit` + `falloff` | `unlit_falloff_add` | ghost/hologram rims by view angle | per-vertex; needs dense mesh |
| `customString Skin` | `_skin` | skin/glove shading (stock hands) | Replace/Always only |
| `model ambient` | `ambient_r0c0` | flat, softly lit stylised parts | no sun, no specular |
| `noReceiveDynamicShadow` | `l_` instead of `l_sm_` | parts that look wrong when shadowed | |
| `filterColor` etc. | sampler byte | `mip most expensive (4x trilinear)` for fine patterns | per material |
| `nopicmipColor` etc. | image flag 0x01 | keep thin lines at low texture settings | full memory always |

Things CoD4 lit models **cannot** do: use `colorTint`, use vertex colour, have an
emissive map, animate textures other than V-scroll, or change material per entity at
run time. A colour variant therefore needs its own image (or a shared image and a
different specular/envMap setup), and a runtime "camo" needs another model (index).

Beyond stock shaders: mods can ship custom techsets/techniques with HLSL compiled by
fxc (community tooling: xoxor4d's shader tutorials, a shader-name linker). That allows
real emissive or animated effects, but is SM3-only, needs extra tooling and is
*unverified* for CoD4x clients here. Treat it as a separate project.

## Choosing values

- **Albedo** stays in the stock range (pistol mean ≈ 80/255, highlights ≤ 190).
  The shader doubles light-grid lighting; bright albedo blows out under bright grids.
- **Metal look** comes from specular, not from painting reflections. Chrome: spec
  RGB high, gloss ≥ 0.6, envMap min = max. Painted/cerakote: spec RGB 30–60, gloss
  0.2–0.4, envMap min low, max moderate. Rubber grip: spec RGB < 20.
- **Gloss controls blur.** A glossy black needs gloss ≥ 0.7 so the probe
  reflection is sharp; otherwise it reads grey. Glossy black also depends on the map
  having reflection probes.
- **Coloured metal** (gold, anodised blue/purple): colour the specular RGB as well as
  the albedo; specular dominates on metals.
- **Wear and edges:** vary gloss and spec along edges; it survives lighting changes
  better than painted highlights.
- **Neon:** a painted neon line is only a bright albedo, dark in shadow. For lines
  that must glow, add an unlit additive strip surface (custom model, custom-models.md).

## Size and legibility

- Design against the view model's texel density and magnification (pipeline.md §1):
  judge sizes in first person, not in UV space (`TexelScale`).
- Review textures at mip 1 and mip 2. Lines thinner than about 4 texels vanish or
  shimmer there. Thicken them, give them a dark outline, align them to 4-texel DXT
  blocks, or set no-picmip.
- Default sampling is anisotropic 2× with **nearest** mip selection: fine repeating
  patterns pop between mips as the gun moves. Use trilinear filtering for such
  materials (converter route) or coarser patterns.
- DXT1 rounds near-black greys towards green: snap greys (`dxt1_neutral`). Two
  saturated colours inside one 4×4 block bleed: separate them with a dark texel row.
- Mirrored UVs make asymmetric text read backwards on one side; use symmetric marks or
  remap UVs.

## Viewing conditions to design for

- First person at `cg_fov` 65–90 and possibly moved with `cg_gun_*`; third person at
  LOD1/LOD2 most of the time; the shop mannequin close up.
- Dark, bright and probe-less maps; sun visible or not; shadows on or off.
- Picmip 0–2, bloom off, `r_specular 0` (then only albedo × lighting remains), and
  possibly `r_fullbright` via client plugins.

## Icons

Weapon shop/HUD icons are 2D materials (`2d` techset) on DXT5 images with flags 0xC1
(no-picmip, clamped, mipped); HUD bullets use 0xC3 (no mips). Stock pistol icons are
128×128, rifles 256×128. Paint patterns at icon scale.
