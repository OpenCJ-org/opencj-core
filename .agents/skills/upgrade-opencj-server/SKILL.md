---
name: upgrade-opencj-server
description: Upgrade an installed OpenCJ gameplay server (for example main-de, acceptance or map-test) to a newer release or commit, completely, including the parts `opencj.sh upgrade` does not do - building and installing the matching compiled client mod (mod.ff and the OpenCJ IWD), restarting so the server advertises the new fastfile size, restoring the active map, checking startup, and updating the operator's own game client. Use whenever the user asks to upgrade, update or deploy a release to an installed server, or reports that an upgraded server is missing recent client or menu changes.
---

# Upgrade an OpenCJ server completely

The result is a server that runs the requested commit everywhere: scripts,
engine, database schema and the compiled client mod that players download. It
is back on the map it had before, starts without new errors, and offers the new
`mod.ff`. The operator's own client matches it, and there is a private record
of what changed and how to roll back.

`sudo bash opencj.sh upgrade` covers scripts, engine, migrations, grants and map
restoration. It never builds or installs the compiled client mod: that needs
the Windows CoD4 Mod Tools, and the server only links whatever `mod.ff` and
`*.iwd` files sit in the machine's shared mod asset folder. This skill closes
that gap with three tools:

| Tool | Runs on | Does |
| --- | --- | --- |
| `dev-tools/scripts/client_release.py export COMMIT` | canonical checkout | Writes the Windows build inputs as a tar in the build folder layout |
| `dev-tools/scripts/client_release.py compare ...` | canonical checkout | Unlinker dumps of new, live and dev builds, the differences, compiled-menus checks, IWD entry comparison |
| `sudo opencj client-mod install --mod-ff F --iwd F` | server machine | Backup, atomic install, full restart of running servers with map restore, offered-size check |

`sudo opencj restart NAME` restarts one server the same way, and
`sudo opencj status` lists the installed client files and warns about any server
that still offers an older `mod.ff`.

## Before you start

- Read the repository `AGENTS.md`, its shared instructions and the private
  operator notes (`git rev-parse --git-path info/opencj-local.md`). The notes
  name the machines, SSH accounts, which instance runs where, the release
  checkout on each machine, the Mod Tools installation, the build folder, the
  operator's client folder, the Unlinker location, connection limits and the
  restart rules for rented servers. Keep those details in the notes, not here.
- Work out the target instance from the user's request (for example "upgrade
  main-de"). Ask only if the notes do not settle which instance is meant.
- Upgrading a production server changes a live service. Do it when the user
  asks for it; it needs no second confirmation for each step below. Stop and
  ask if something outside the plan comes up (players connected on a rented
  server, a failed migration, unexpected local changes in the release
  checkout, a compiled difference nobody can explain).
- Group the commands for one machine into one connection per step; some
  machines limit how many connections they accept in a short time.

## 1. Decide the target commit

- Deploy only pushed commits: the server machine fetches the published
  repository. If the user means "main" and local main is ahead of the
  published main, say which commits would be left out and ask whether they
  want to publish first. Never push for them.
- On the server machine, run `sudo opencj status` and keep its output: each
  instance's source commit, state, map and players, and the installed client
  files with the size each running server offers.
- `upgrade NAME` upgrades the whole database group; the machine-wide `upgrade`
  upgrades every instance.

## 2. See what the upgrade changes

Compare the instance's recorded source commit with the target commit by area
(`git diff --stat OLD NEW -- <path>` in the canonical checkout):

| Area changed | What it needs besides `opencj.sh upgrade` |
| --- | --- |
| `client-mod/` (menus, materials, images, weapons, sounds, localized strings) | Build and install the client mod (step 4). |
| `server-db/` migrations | Nothing extra; read them so you can explain them. |
| Engine gitlinks or `server-ext/` | Nothing extra; the upgrade compiles the pinned engine. |
| Map-script overrides | Nothing extra; maps themselves are separate (`add-opencj-map`). |
| `discord-integration/`, website | Rebuilt by the upgrade; check them in step 5. |

When the private record does not say which commit the live `mod.ff` came from,
build from the target commit anyway and let the comparison decide.

## 3. Run the upgrade and the client build in parallel

The server upgrade and the Windows build do not depend on each other. Start
both, in the background, and review whichever finishes first.

- **Upgrade:** on the server machine, in the release checkout, fetch. When the
  target is the published `main`, check out the branch `main` and fast-forward
  it (`git merge --ff-only origin/main`), then confirm the commit; detach only
  for an older target, because a detached checkout stops the operator from
  pulling there. Then run `sudo bash opencj.sh upgrade < /dev/null`
  (or `upgrade NAME`) with its output saved to a log. Read the whole output.
  On failure, fix the problem and rerun the same command; it resumes. Never
  start an old release by hand against a database the upgrade left fenced.
- **Client build** (skip when step 2 found no client changes and the live mod
  is known to come from an earlier commit with the same `client-mod/`):
  1. In the canonical checkout,
     `python3 -B dev-tools/scripts/client_release.py export <commit>` writes a
     tar to standard output. Stream it to the Windows machine and extract it
     into a new, empty build folder under the installed builder's folder (the
     notes name it, for example `_release_<date>`). Never build from a
     development server's mod or from an older build folder.
  2. Run `source/build_client_assets_windows.py` from that folder with explicit
     `--mod-tools` and `--game-dir`, after clearing
     `NoDefaultCurrentDirectoryInExePath` for the build process only and
     putting the folder's `toolroot\bin` first on `PATH`.
  3. Accept only a clean build: `BUILD COMPLETE`, `Mod created successfully`
     and no `ERROR:` or `Menu load error` lines in `evidence/makeMod.log`, and
     `"shared_files_changed": []` in `evidence/build-isolation.json`.

## 4. Review and install the client mod

1. **Compare.** Copy the new `mod.ff` and IWD to a private folder in the
   canonical checkout's `dev-tools/local/`. The previous release receipt's
   `new-mod.ff` is the live `mod.ff`; check its hash against the status output.
   The operator's client usually holds the live IWD. Then run
   `client_release.py compare --new ... --live ... --dev <development server's mod.ff>
   --new-iwd ... --live-iwd ... --unlinker <from the notes> --work-dir ...`.
   - Every `live -> new` difference must come from the released commits, and
     every `dev -> new` difference from development-only branches (check with
     `git grep` that it is not on the target commit). Stop on anything
     unexplained.
   - All compiled-menus checks must pass.
   - When the IWD entries have the same contents, keep the live IWD and install
     only `mod.ff` (pass the live IWD as `--iwd`), so players do not download
     47 MB for nothing. The shared mod folder is readable only by root: copy
     the live IWD from it into the staging folder with `sudo cp` and give the
     copy to your own account.
2. **Install.** Upload both files to a private staging folder on the server
   machine and run `sudo opencj client-mod install --mod-ff ... --iwd ...`. It
   asks before disconnecting players, so on rented servers apply the notes'
   player rule first; pass `--yes` only when that rule allows the restart. It
   prints the backup folder; an exit status of 1 names servers it could not
   restart, to be restarted later with `sudo opencj restart NAME`.

## 5. Check the running result

- `sudo opencj status`: every upgraded instance healthy, on the target commit,
  on its previous map, services running, and every running server offering
  the installed `mod.ff`.
- Scan the game log since the restart for script compile or runtime errors and
  database errors. Compare suspicious lines with the previous startup before
  blaming the upgrade (for example a start map's own missing-weapon warnings).
- Do not join, switch maps or play-test on a production server unless asked.

## 6. Update the operator's own client

Install the same `mod.ff` and IWD in the operator's client mod folder (from the
notes) with `.before-<task>.bak` backups on the same volume, using atomic
replacement. Never close, kill or restart the operator's game. If the running
game holds the IWD open, stage the new file beside it and tell the user;
joining the server also downloads it.

## 7. Record and clean up

- Write a private receipt next to the copied build (commit, file hashes and
  sizes, backup folder, restart and verification results, rollback) and add a
  short entry to the operator notes. Rollback: `sudo opencj client-mod install`
  with the backup pair.
- Remove the comparison dumps and copied IWDs, keep the receipt and
  `new-mod.ff` (the next run's live baseline). Remove staging copies on the
  server machine. Keep the newest Windows build folder until the user has
  checked the result in game; remove older ones.
- Report to the user: what changed for players, what was verified, anything
  left for them.
