# Deploy client assets

Build from reviewed client-mod sources using a compatible Windows CoD4 Mod Tools
installation. Supply its location explicitly; do not put an operator's paths,
game configuration or credentials in project files.

This page is the shared build reference for menu, HUD, weapon, skin, icon,
sound and map-preview work. The skills for those areas point here and add only
their own checks.

## What a build produces

| Output | Contents | Built from |
| --- | --- | --- |
| `mod.ff` | Everything the Mod Tools linker links: menus and menu lists, materials, techsets, models, weapon definitions, sound aliases, effects, localized strings | `client-mod/cod4/` folders named in `makeMod.py` (`FASTFILE_FOLDERS`), selected by the lines of `mod.csv` |
| `z_opencj.iwd` | Images, weapon files and license notices (`ARCHIVE_FOLDERS`) | `client-mod/cod4/images`, `weapons`, `licenses` |

- An asset reaches `mod.ff` only through its `mod.csv` line (`menufile,`,
  `material,`, `xmodel,`, `weapon,` and so on). A new material's images ship
  in the IWD as well.
- Everything in `mod.ff` is loaded by the server and every client from map
  load, owned or not, so new entries count against the
  [client resource budgets](../reference/client-resource-budgets.md).
- Generated artwork comes from `client-mod/source/build_*.py` with editable
  sources in `client-mod/assets/`; keep generator inputs, outputs and
  attribution together.
- Map fastfiles (`<map>.ff`, `<map>_load.ff`) are built separately; see the
  map skills. Rebuilding a map does not rebuild `mod.ff`.

## Build and compare

1. Read the private operator notes for the Mod Tools installation, the
   private build folder and the deployment destinations. Do not guess them.
2. Stage only the intended source changes in a separate build directory.
   Preserve custom tool files and use the installation's existing makeMod.py.
   Add `mod.csv` lines for new assets; keep installation-only entries.
3. Before replacing a compiled `mod.ff` or IWD anywhere, keep a private copy of
   the previous one for comparison and rollback.
4. Generate artwork with the documented dependencies and retain component and
   third-party license files in the final package.
5. Read the whole linker output. The linker prints `done` and writes a
   fastfile even after `Menu load error` or `ERROR:` lines, and an asset with an
   error is silently left out. Use only outputs from a build that reports
   success and has no error lines.
6. Inspect the compiled fastfile and IWD, not only the source. Dump the changed
   asset types with Unlinker (`--include-assets <types> --output-folder
   <private dir>`) and compare with the previous build: changed assets, menu
   definitions, material/image references, package membership and anything
   that should not have changed. Run the compiled checks in the test catalogue
   that cover the change.
7. Retain rollback copies privately. Keep source, scripts, native executable
   and client assets from compatible revisions.

`dev-tools/scripts/client_release.py` covers the release steps around the
Windows build. `export COMMIT` writes one commit's build inputs as a tar archive
in the build folder layout: `stage/` holds `client-mod/cod4` and `source/` the
helper with the shader and manifest names it expects. `compare` dumps the new
build, the live build and optionally the development server's build with
Unlinker, lists every compiled file that differs, runs the `compiled-menus`
checks on the new build and compares IWD entries by content. It lists
differences; explaining each one is still part of the review.

The Windows helper requires explicit installation arguments:

```powershell
python source/build_client_assets_windows.py --mod-tools "$env:MOD_TOOLS" --game-dir "$env:GAME_DIR"
```

Run this from its staged private build directory, as described in the
[flag asset guide](../../client-mod/assets/flags/README.md).
The helper validates its placement beneath the selected Mod Tools installation.

## Legacy batch builder

`client-mod/cod4/makeMod.bat` needs a separately installed
[7-Zip](https://www.7-zip.org/download.html). Add its `7z.exe` directory to
`PATH`, or set `OPENCJ_7ZIP` to the full executable path before running the
batch file. The value is an executable path, without surrounding quotes or
extra arguments. Paths containing spaces are supported.

The builder checks tools and staged inputs before changing build output, and
returns failure if copying, linking or archive creation fails. It rejects a
successful linker exit that produced no new fastfile. It still requires the
Windows CoD4 Mod Tools installation.

The canonical Python builder uses Python's archive support and does not require
7-Zip. Its linker wait is limited to 180 seconds; the private Windows helper
uses its existing 45-second limit. Both canonical builders preserve previous
packages when prerequisites are missing. Once a validated build starts, they
invalidate the previous packages so a failed build cannot look newly completed.
Only use outputs from a build that reports success.

The `client-build-unit` tests use synthetic inputs. The manual
`client-build-windows` group exercises the actual batch file with an installed
7-Zip and a synthetic linker compiled by the selected .NET C# compiler. These
checks do not replace a real asset build and compiled-output comparison.

## Install and verify

Install matching compiled mod files into the server and client destinations
configured for that deployment. Check hashes and preserve unrelated assets.

On a server installed with `opencj.sh`, install with
`sudo opencj client-mod install --mod-ff FILE --iwd FILE`. It refuses an empty
file or a damaged IWD before changing anything, keeps the previous pair, replaces
both files atomically, restarts each running server and checks that the server
offers the new `mod.ff` size.

On the development server and the developer's game, install with
`dev-tools/scripts/dev_client_assets.py`, never by copying files by hand:

- `server` (on the development host) installs `mod.ff` and `z_opencj.iwd` from
  one build into `MOD_DIR`, keeps the previous files, restarts the server and
  restores its map.
- `client` (on the developer's machine) installs the same two files in the game's
  development mod folder. Read the script over SSH and run it from memory
  (`python - client --mod-ff ... --iwd ... --mod-folder ...`) instead of keeping
  a checkout there.

The game holds a loaded mod's IWDs open, so on Windows `z_opencj.iwd` cannot be
replaced while the mod is loaded. The client part therefore copies each build's
IWD in as `z_opencj_<first 8 hex digits of its SHA-256>.iwd` and deletes older
ones once the game lets go of them, and the development server's start script
advertises its `z_opencj.iwd` under that same name. The developer only has to
reconnect; do not ask them to unload the mod or quit the game. A pure server lists
IWDs by name, so a client file under any other name makes the game download the
server's copy. Production servers keep the plain `z_opencj.iwd` name.

Weapon files are in both outputs and each side reads a different copy: the
server reads `mod.ff`, the client the loose `weapons/` files in `z_opencj.iwd`.
After a weapon change, install both files from the same build, or players keep
the previous weapons while the server runs the new ones.

A server can keep an old fastfile size/checksum in memory after the file on disk
changes. Matching files alone therefore may not prevent a client download.
When changing a loaded fastfile, fully restart the game server process and
verify the advertised package information before asking clients to reconnect.

Capture the active map before a restart and restore it afterward. The
connected-player check and restart restriction apply only to rented servers,
using the operator's permitted-player policy. Development servers may restart
without a player check, regardless of occupancy. Preserve other services. Source checkout paths are not deployment targets.

Do not terminate the user's game process to deploy assets. Coordinate reconnect
or mod reload with the player. Verify the intended visual result in game and
retain installation-specific evidence privately.
