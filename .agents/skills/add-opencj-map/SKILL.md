---
name: add-opencj-map
description: Add a CoD4 CoDJumper map to OpenCJ gameplay servers and their map pools, from finding and checking the package through mapper and route details, loading screens, hiding explicit pictures, map-script cleanup, checkpoint status, installation and fast downloads. Also use for map-script cleanup or picture review of maps that are already installed.
---

# Add a map to OpenCJ

**Status: developing workflow.** The result is a map that loads cleanly,
credits its mappers, shows the right loading and preview images, shows no
explicit pictures, runs
OpenCJ-compatible scripts, is installed on the servers the user chose and, when
the user agrees, is in those servers' map pools. The user decides which servers
and pools. Own everything else, and ask focused questions only where this skill
says so or where evidence is genuinely unclear. Continue independent steps
while waiting for an answer.

## Before you start

- Read the repository `AGENTS.md`, its shared instructions, the active coding
  policy (`opencj-coding-guidelines`) and the private operator notes
  (`git rev-parse --git-path info/opencj-local.md`). The notes name the
  installations, database access, tool locations and the restart rules. Keep
  those details in the notes. Do not copy them into this skill or public files.
- Make tracked changes (map-script overrides, preview assets, tests) on a
  separate branch or worktree. Keep downloads, extracted files, evidence and
  the map record private under ignored `dev-tools/local/add-map/<map>/`.
- Community CJ maps are shared openly and their mappers allow redistribution.
  No permission step is needed. Still record the source and the mapper credits,
  as the licensing rule requires, and never commit extracted map files.

## Questions for the user

Ask each one when its step is reached, not all at once:

1. Where the map is on disk, only when no usable online source exists (step 1).
2. Confirmation of mappers, release date and route names wherever the evidence
   is incomplete or conflicting (step 3).
3. Whether to hide a picture that the explicit-picture rules do not settle
   (step 5).
4. Whether the routes are already checkpointed, and if not, whether to
   checkpoint them now (step 7).
5. Which gameplay servers to install the map on, such as main, acceptance or
   map test. If a development server is known from the operator notes, offer
   to install it there first (step 9).
6. Whether to add the map to each selected server's map pool (step 10).

Script cleanup can raise its own focused questions about uncertain mechanics.

## Workflow

### 1. Obtain the map

Resolve the exact asset name and version (`mp_name`, `_v2`, `_fixed`). Check the
installed map folders and the target databases' `mapids` first: the map, another
version of it, or a different map with the same name may already be there. Then
find the mapper's original release online. If nothing usable is found, ask the
user where the map is. Download into a new empty private directory and record
the URL, file name, size, SHA-256 and date. See
[obtain and check](references/obtain-and-check.md).

### 2. Check the package

Do this first, as soon as the files are available. Stop and report on any failure.
Check the folder layout against the installer's rules, file integrity, zone
contents, files that could shadow stock or other maps' files, duplicates and
size. Details are in [obtain and check](references/obtain-and-check.md).

### 3. Collect the map details

Collect the mappers (exact credited handles, existing `mappers` rows, aliases),
the release date and its basis, and the routes (name, type, start, finish)
derived from the map's scripts, entities, localized strings and release
material. Present a short summary. Confirm anything uncertain with the user.
See [map details](references/map-details.md).

### 4. Loading screen and map-list preview

Check the connection loading screen from `<map>_load.ff` and the client mod's
`loadscreen_<map>` preview used by the map list and vote menus. Fix or add them
following [loading screens](references/loading-screens.md). A preview change is a
client-mod release. Ask whether to ship it now or with the next client release.

### 5. Hide explicit pictures

Draw contact sheets of every picture the map ships, including its loading
screen, and look at all of them. Add pictures in the hidden categories (sexual
content, gore, hate, gestures, slurs or hate speech in text, drugs, mocking real
people, crude jokes, political parodies) to the hidden-picture list. Build the
map's `zzz_replaced_images.iwd` and add it to the checked folder. Mild swearing,
clearly fake horror, offensive file names, stock game art and the recorded
exemptions stay. Ask about stronger language and anything else unclear. The
rules, commands and exemptions are in [explicit
pictures](references/explicit-pictures.md). The map's own files are never
modified.

### 6. Clean up the map scripts

Apply [script cleanup](references/script-cleanup.md) to the map's GSC dependency
closure. Preserve every route, secret, mover and credit. Remove obsolete mod
hooks, GUID perks, forced settings (including forced FPS) and duplicate
services. Remove map
messages printed at start, on a timer or along the route (welcomes, map name,
credits, adverts, old contacts); credits stay at the finish and finish
messages go only to the finishing player. If nothing needs
changing, record that. Tracked overrides reach release servers only with an
OpenCJ release. If the map needs a cleanup that is not yet released, ask
whether to install it on those servers now or wait.

### 7. Checkpoint status

Ask whether the routes are checkpointed. Verify it on each target database by
counting the map's active checkpoints (`checkpoints` joined through `mapids`).
If they are not, ask whether to checkpoint now. If yes, use the
`checkpoint-opencj-routes` skill with the route list from step 3. A map without
checkpoints can still be installed and, if the user agrees, added to the pool.

### 8. Load test

Before any live server, run the map in an isolated fixture
(`dev-tools/tests/gsc_fixture.py`, no players, no gameplay database callbacks)
with the scripts the target will run:

- The map loads with no script errors.
- The first `mp_dm_spawn` exists.
- Changing to another map and back works. Maps that add localized strings once
  crashed the server at the next map change.
- `cm_printall` reports sensible collision materials.

Note anything that conflicts with competitive integrity (R14), such as forced
movement dvars or RPG rules, and settle it with the user. Forced FPS is simply
removed in step 6.
The private map recovery export (`create-codjumper-map` skill) helps review
out-of-map areas and unintended bounce faces when needed. A fixture pass is
not a playthrough.

### 9. Install and fast downloads

Ask which servers to install on. Install the checked folder with the
installation's map command, or with the operator notes' procedure for older
installations. Verify the hashes and permissions, and copy the map to the user's
Windows client for the final check. Fast downloads are automatic on current
servers, so verify them rather than configure them. See
[install and pool](references/install-and-pool.md).

### 10. Map pool

For each selected server whose pool the user wants the map in, update that
server's database directly in one transaction. Create the `mapids` row if
needed. Set the release date and mapper links, then set `inRotation = 1` last.
Servers sharing that database pick it up at their next map. The SQL and its
checks are in [install and pool](references/install-and-pool.md).

### 11. Hand over

Restart only when a changed client or loading fastfile requires it, and follow
the operator's restart rules. Report:

- the source and hashes
- the details recorded
- the loading and preview state
- the script changes
- the checkpoint state
- the servers installed and pools changed
- what was not verified

Leave the in-game check to the user at the end. If the user wants an
announcement, draft it for their approval. Password-protected servers stay
silent. Rollback is in [install and pool](references/install-and-pool.md#rollback).
