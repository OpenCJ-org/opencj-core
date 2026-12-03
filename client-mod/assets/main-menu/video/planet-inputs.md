# Planetary texture inputs

The detailed sky uses two original full-globe maps, supplied as private renderer
inputs. Download only these maps from their primary sources, retain their credits,
and pass a relative-path JSON manifest to the renderer with `--planet-inputs`.
The original images stay outside Git; only the rendered menu footage is packaged.

| Role | Source | Dimensions | SHA256 |
| --- | --- | --- | --- |
| Gas giant | [Cassini Jupiter PIA07782](https://science.nasa.gov/photojournal/cassinis-best-maps-of-jupiter-cylindrical-map/) | 3601x1801 | `f92ffc7a2fa0235c47ec8f1f168dd36bffeb6acc318292b237878a00a48cf7d9` |
| Rocky world | [NASA CGI Moon Kit, 2025 color map](https://svs.gsfc.nasa.gov/4720/) | 4096x2048 | `9731fa8af425b6c2f88f277ecca82bf8c603f3743894f64ed7b25c5bfefa22ff` |

Use the ungridded Jupiter TIFF from the official [PDS archive](https://pds-atmospheres.nmsu.edu/Jupiter/PIA07782.tif),
not the resized web preview. Its 3601x1801 dimensions include the endpoint samples
of the full longitude/latitude grid. The [Moon TIFF](https://svs.gsfc.nasa.gov/vis/a000000/a004700/a004720/lroc_color_16bit_srgb_4k.tif)
is the original 16-bit sRGB map. Both use equirectangular sphere UVs and sRGB color.

A minimal manifest uses filenames relative to its own directory:

```json
{
  "textures": {
    "gas_giant": {"file": "jupiter_pia07782.tif", "color_space": "sRGB"},
    "rocky": {"file": "lroc_color_16bit_srgb_4k.tif", "color_space": "sRGB"}
  }
}
```

Keep the original URLs, checksums and requested source credits with the private
input manifest. The render is an artistic adaptation; do not describe the result
as a NASA visualization or imply institutional endorsement. The distributed
credits and reuse-policy links are in
[opencj-menu-planets.txt](../../../cod4/licenses/opencj-menu-planets.txt).
The maps are supplied under those image-use policies, not a blanket CC0 license.
