# Obtain and check a map package

## Find the map

- The map name is the lowercase asset name: the `<map>` of `<map>.ff`. Users may
  give a display name; resolve it to the exact asset name and version. When
  versions differ in gameplay (`mp_x`, `mp_x_v2`, `mp_x_fixed`), ask which one.
- Look at what already exists before searching: the installed map folders
  listed in the operator notes, and `mapids` in each target database. A newer
  version is a different map name; ask whether it replaces the older one in the
  pool. Never delete or rename the older `mapids` row: records reference it.
- Search for the mapper's original release. Useful sources are the
  [CoDJumper map catalogue](https://www.codjumper.com/maps/index2.php?game=cod4),
  the mapper's release thread on community boards, map pages on ModDB or
  GameBanana, and community mirrors. Prefer the original release over a
  re-upload and record any mirror separately.
- Record the page URL and title, file name, size, SHA-256 and retrieval date in
  the private map record `dev-tools/local/add-map/<map>/notes.md`.
- If no usable source is found, or downloads fail, ask the user where the map is.
  Copy a Windows copy to the server's private staging folder; it is input, not a
  second source.

## Handle downloads as untrusted data

- Download into a new empty `download/` directory and extract into a separate
  empty `extracted/` directory. Keep your own scripts elsewhere and run Python
  readers with `-I`.
- List an archive before extracting it. Reject absolute paths, `..` components,
  links and device files.
- Never run anything shipped in a map archive (installers, `.exe`, `.bat`,
  `.cfg` autoexecs).
- Archives commonly contain `usermaps/<map>/`, a bare `<map>/` folder or loose
  files, plus readmes, screenshots, `.map` sources or `mods/` folders. Only the
  map folder is installed. Keep readmes and screenshots in the private record;
  they help with details and loading screens.

## Check the package

Do this before anything else with the files. Stop and report any failure.

1. **Layout.** The installable folder contains `<map>.ff`, optionally
   `<map>_load.ff`, and `.iwd` files only. This matches the rules of
   `opencj maps add` in `dev-tools/setup/maps.py`: the name matches
   `[a-z0-9_]{1,64}`, every entry is a regular `.ff` or `.iwd` file, and
   `<map>.ff` exists. Report any other file (`.gsc`, `.cfg`, `mod.ff`, loose
   images). Do not install it; extract what step 3 needs into the private record.
2. **Integrity.** Each IWD is a valid zip without traversal paths. Each fastfile
   opens and lists with the OpenAssetTools `Unlinker --list` (its location is in
   the operator notes). Record the SHA-256 of every file.
3. **Zone contents.** From the listings, confirm that the main zone holds this
   map's world, collision and map entities. Note its rawfiles (GSC), effects,
   sounds and number of localized strings. A localized-string-heavy map needs
   the map-change test in step 7. Confirm that `<map>_load.ff`, when present,
   holds the loading screen (`$levelbriefing`) for this map.
4. **Shadowing.** List IWD entries and fastfile rawfiles whose paths are not
   specific to this map. These include:
   - `maps/mp/gametypes/*`, generic `maps/mp/_*.gsc` helpers and
     `maps/mp/utility/*`
   - `ui_mp/*`, `mp/*.cfg` and stock weapon files
   - sound aliases
   - stock or `opencj_*` image and material names, and another map's
     `loadscreen_*`

   These files can replace other content while the map is loaded. Report them
   with their purpose. They are cleanup or removal decisions, made with the
   user when the intent is not obvious.
5. **Duplicates.** Compare the hashes with installed folders. Look for the same
   map under another name, or a different map that reuses this name.
6. **Size.** Record the total size. Players download it while joining.

Do not modify map binaries in this step. Later changes, such as a rebuilt loading
zone, are recorded with their before and after hashes.

## Tools

- `Unlinker --list <zone>` lists assets. Dump private study material with
  `--include-assets mapents,rawfile,material,localize -o <private dir>`, which
  writes `maps/mp/<map>.d3dbsp.ents`, the GSC and vision rawfiles, material
  JSON and localized strings.
- The private map recovery export (`create-codjumper-map` skill,
  `references/inspect-maps.md`) exports collision for a map installed on the
  host. Outputs stay private under `dev-tools/local/`.
- The fallback raw GSC layout for fastfiles is described in
  [script cleanup](script-cleanup.md#establish-the-source-and-behavior).
