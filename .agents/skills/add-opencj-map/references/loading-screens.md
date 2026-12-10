# Loading screen and map-list preview

A map has two separate images. Check both.

## Connection loading screen

The connection screen uses `$levelbriefing` from the map's `<map>_load.ff`. It
normally points to a `loadscreen_<map>` material whose image ships in the map's
IWD or fastfile.

Check that:

- `<map>_load.ff` exists and its `$levelbriefing` names a material that exists
- the image shows this map, not a template, another map or a blank image
- the image's size and format load without errors

If the screen is missing or wrong, ask the user before changing it. To fix it,
rebuild only the loading zone, following the Futile procedure in
`client-mod/assets/map-previews/README.md`. Do this in an isolated Mod Tools
staging folder with the existing Windows Mod Tools installation. Deploy only
`<map>_load.ff`. Keep the main fastfile and IWDs unchanged, and record both
hashes. Replacing a loading fastfile that a running server has loaded needs a
full server restart (see `docs/operations/client-assets.md`).

## OpenCJ loading screen backgrounds

OpenCJ's own loading screen shows five shard collages of maps' loading images
(`client-mod/source/build_loading_backgrounds.py`, manifest
`client-mod/source/loading_backgrounds.json`); every map appears once. When a new
map has a good loading image in its IWD, add it: check a text-free crop with
`--add-map <map> --crop LEFT TOP RIGHT BOTTOM --preview <png>`, then run the same
command without `--preview`. It records the source hash, adds the map to the
background with the fewest maps and rebuilds the five images, their previews and
the map list. Skip plain, dated or text-only screens. Like any client-mod change
it ships with the next client build.

## Map-list and vote preview

The map list and end-map votes show a `loadscreen_<map>` 2D material bundled in
the OpenCJ client mod. Only pool maps show it
(`server-gsc/opencj/maps.gsc::previewImage`); other maps show
`opencj_missing_image`. A pool map without a bundled material shows the
built-in missing image.

To add a preview:

1. Choose the image. Use the map's original loading image when it shows the
   map. Otherwise use a starting-area game capture: follow the map-preview
   capture runbook named in the operator notes, or let the user supply the
   capture.
2. Add an entry to `client-mod/source/map_previews.json`. Use the existing
   entries as the pattern: source path inside the map IWD or capture file,
   source and image SHA-256, dimensions, and `kind` (`original_loading_screen`
   or `starting_area_capture`, with its capture record).
3. Run `python3 source/build_map_previews.py` from `client-mod` on the source
   host. It verifies source hashes and writes the image, material and `mod.csv`
   entry. Reused original pixels stay unchanged.
4. Add the mapper credit to `client-mod/licenses/map-previews.txt`. Do not
   extend the alpha-seed table in `docs/reference/maps/catalogue.md`; it
   documents migration 015 only.
5. Follow the client resource review rule
   (`.github/instructions/client-resources.instructions.md`). Every preview adds
   an image and material to the client mod.
6. Build with the existing Windows Mod Tools `makeMod.py` following the shared
   build reference, `docs/operations/client-assets.md`. Inspect the compiled
   fastfile and IWD. Deploy following the same page, the operator's restart
   rules and the user's Windows client copy.

A client-mod change reaches every player. Ask whether to ship the preview now or
with the next client release; until then the pool shows the fallback image.
