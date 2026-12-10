---
name: upgrade-opencj-server
description: Upgrade an installed OpenCJ gameplay server (for example main-de, acceptance or map-test) to a newer release or commit, completely, including the parts `opencj.sh upgrade` does not do - building and installing the matching compiled client mod (mod.ff and the OpenCJ IWD), restarting so the server advertises the new fastfile size, restoring the active map, checking startup, and updating the operator's own game client. Use whenever the user asks to upgrade, update or deploy a release to an installed server, or reports that an upgraded server is missing recent client or menu changes.
---

# Upgrade an OpenCJ server completely

The result is a server that runs the requested commit everywhere: scripts,
engine, database schema and the compiled client mod that players download. It
is back on the map it had before, starts without new errors, and advertises the
new `mod.ff` size. The operator's own client matches it, and there is a private
record of what changed and how to roll back.

`sudo bash opencj.sh upgrade` covers scripts, engine, migrations, grants and map
restoration. It never builds or installs the compiled client mod: that needs
the Windows CoD4 Mod Tools, and the server only links whatever `mod.ff` and
`*.iwd` files sit in the machine's shared mod asset folder. A plain upgrade
therefore leaves players on the old menus, HUDs and images. This skill closes
that gap.

## Before you start

- Read the repository `AGENTS.md`, its shared instructions and the private
  operator notes (`git rev-parse --git-path info/opencj-local.md`). The notes
  name the machines, SSH accounts, which instance runs where, the release
  checkout on each machine, the Mod Tools installation, the build folder and
  the operator's client folder, and the restart rules for rented servers. Keep
  those details in the notes. Do not copy them into this skill or public files.
- Work out the target instance from the user's request (for example "upgrade
  main-de"). Find its machine in the notes. Ask only if the notes do not settle
  which instance or machine is meant.
- Read the current [server setup guide](../../../docs/setup/server.md) sections
  "Change, upgrade and refresh" and "Try a release on one server first", and
  the [client asset procedure](../../../docs/operations/client-assets.md).
- Upgrading a production server changes a live service. Do it when the user
  asks for it; it does not need a second confirmation for each step below.
  Stop and ask if something outside the plan comes up (players connected on a
  rented server, a failed migration, unexpected local changes in the release
  checkout).

## 1. Decide the target commit

- Deploy only commits that are pushed and reviewed. Releases are fetched from
  the published repository on the server machine, so a local, unpushed commit
  cannot reach it. If the user means "main" and local main is ahead of the
  published main, say which commits would be left out and ask whether they
  want to publish first. Never push for them.
- On the server machine, record for every instance: its current source commit
  (`sudo opencj status` shows it), state, active map and connected players.
  Record the hashes and sizes of the files in the shared mod asset folder.
- Note which instances share a database: `upgrade NAME` upgrades the whole
  database group, and the machine-wide `upgrade` upgrades every instance.

## 2. See what the upgrade changes

Compare the instance's recorded source commit with the target commit, by area
(`git diff --stat OLD NEW -- <path>` in the canonical checkout). If the old
commit is no longer in history (rewritten history), compare trees by path
instead and say so.

| Area changed | What it needs besides `opencj.sh upgrade` |
| --- | --- |
| `client-mod/` (menus, materials, images, weapons, sounds, localized strings) | Build and install the client mod (step 4). |
| `server-db/` migrations | Nothing extra; the upgrade backs up and migrates. Read the new migrations so you can explain them. |
| Engine gitlinks or `server-ext/` | Nothing extra; the upgrade compiles the pinned engine. Confirm the gitlink commits are published. |
| Map-script overrides | Nothing extra; maps themselves are separate (`add-opencj-map`). |
| `discord-integration/`, website | Rebuilt by the upgrade; check the services in step 5. |

Also compare the live client mod with the source it was built from. When the
private record does not say which commit the live `mod.ff` came from, build
from the target commit anyway and compare compiled output (step 4) instead of
assuming it is current.

## 3. Run the upgrade

- From the machine's release checkout, fetch and check out the target commit,
  then run `sudo bash opencj.sh upgrade` (whole machine) or
  `sudo bash opencj.sh upgrade NAME` (one database group), as the setup guide
  describes. Rented servers: follow the operator notes' player rule before the
  restart; the command reports connected players and asks.
- Read the whole output. On failure, fix the reported problem and rerun the
  same command; it resumes. Never start an old release by hand against a
  database the upgrade left fenced.
- Afterwards `sudo opencj status` must show the target commit for every
  upgraded instance.

## 4. Build and install the client mod

Do this whenever step 2 found client changes, and whenever the live mod was not
built from the target commit.

1. **Export exactly the target commit.** Take a `git archive` of
   `client-mod/cod4`, the Windows build helper
   (`client-mod/source/build_client_assets_windows.py`), the shaders it needs
   (`flag_atlas.hlsl`, `menu_video.hlsl`) and the menu video manifest
   (`client-mod/assets/main-menu/video/manifest.json`). Do not build from a
   development server's mod or from an older build folder: those carry
   unmerged branches.
2. **Stage a new private build folder** under the installed builder's folder,
   named `_release_<date>` or similar: `stage/` is the archive's
   `client-mod/cod4`, and `source/` holds the helper, `opencj_flag_atlas.hlsl`,
   `opencj_menu_video.hlsl` and `opencj_menu_video_manifest.json`. Run the
   helper with explicit `--mod-tools` and `--game-dir` from the notes. Clear
   `NoDefaultCurrentDirectoryInExePath` for the build process only, or
   `makeMod.py` cannot start the linker.
3. **Accept only a clean build.** The helper must print `BUILD COMPLETE`,
   `makeMod.log` must show the linker's `done` with no `ERROR:` or
   `Menu load error` lines, and `build-isolation.json` must report no changed
   shared files.
4. **Check the compiled result**, not the source:
   - Dump menus, materials, localized strings, techsets and weapons with
     Unlinker for the new build, the live production build and the build last
     tested on the development server. Explain every difference: expected
     feature changes from the commits, development-only branches, removals.
     Stop on anything unexplained.
   - Run the `compiled-menus` test group's commands on the new dump (see
     `python3 -B dev-tools/scripts/test.py list`).
   - Compare IWD entries with the live IWD: every live entry must still be
     there or be explained (for example an unreferenced image removed from the
     source), including `licenses/`.
   - Record SHA-256 and byte size of both files.
5. **Install on the server machine.** Upload to a private staging folder and
   verify the hashes. Copy the live pair into a dated backup folder beside the
   shared mod asset folder. Then put each new file into the asset folder under
   a temporary name and rename it over the live file. The server links every
   `*.iwd` in that folder, so do not leave stray IWDs there. Check the hashes
   on the host and inside the running game container's mod mount.
6. **Fully restart the game server process.** A map change or reconnect does
   not update the advertised fastfile size; only a process restart does. Use
   the instance's stop and start commands (`sudo opencj stop NAME`, then
   `sudo opencj start NAME`), after the player check for rented servers. Start
   loads the configured start map, so restore the map recorded in step 1 over
   rcon (`map <name>`).
7. **Verify the advertisement.** Over rcon, read `sv_referencedFFNames` and
   `sv_referencedFFCheckSums`. The value at the position of `mods/opencj/mod`
   must equal the new `mod.ff` byte size. Read the rcon password from the
   instance's private file inside the command; never print it.

Every instance on the machine shares the asset folder. Restart the other
running instances too, so they advertise the new size. On-demand instances
pick it up at their next start.

## 5. Check the running result

- `sudo opencj status`: every upgraded instance healthy, on the target commit,
  on its previous map, services (database, downloads, website, Discord bridge
  where configured) running.
- Scan the game log since the restart for script compile or runtime errors and
  database errors. Compare suspicious lines with the previous startup before
  blaming the upgrade (for example a start map's own missing-weapon warnings).
- Do not join, switch maps or play-test on a production server unless asked.

## 6. Update the operator's own client

Install the same `mod.ff` and IWD in the operator's client mod folder (from the
notes), with `.before-<task>.bak` backups on the same volume, using atomic
replacement as the client asset procedure describes. Never close, kill or
restart the operator's game. If the running game holds the IWD open, stage the
new file beside it, keep the original, and tell the user. Joining the server
also downloads the new IWD; swap the staged file once the game lets go.

## 7. Record and clean up

- Add a private receipt (commit, file hashes and sizes, backup locations,
  restart and verification results, rollback steps) and a short entry in the
  operator notes. Rollback is: copy the backup pair back, fully restart, and
  restore the map.
- Remove what the task no longer needs: staging copies on the server machine,
  Unlinker dumps and archive copies, the extracted build inputs. Keep the
  receipt and the server-side backup. Offer to remove the Windows build folder
  once the user has checked the result in game.
- Report to the user: what changed for players (features, larger download),
  what was verified, anything left for them.
