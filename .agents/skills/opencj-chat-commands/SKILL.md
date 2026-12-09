---
name: opencj-chat-commands
description: Add, change, review or explain OpenCJ chat commands (!commands), command-backed settings, aliases and help, and who may run them - permission bits and groups, the admin code unlock, uber-only abilities, moderation commands such as kick, ban, mute and rename, target matching by playerID or name, chat and command limits, the end-of-map vote lock, and moderation posts to Discord. Use for any new or changed command or setting, permission or moderation change, or chat handling. Also use opencj-coding-guidelines for code.
---

# OpenCJ chat commands and permissions

Players type `!name args` in chat. `server-gsc/opencj/commands_base.gsc` is the
single registry: the dispatcher, `!help`, the command browser menu and
permission checks all read `level.commands`, so a registered command needs no
menu catalogue. Everything a command does runs on the server and must treat
its arguments as untrusted input (R14).

Read `opencj-coding-guidelines` and the core instructions first. Before
touching who may run a command, read `docs/reference/permissions.md` in full
and `.github/instructions/permissions.instructions.md`. Related:
`docs/reference/ui/commands.md`, `docs/reference/gameplay/chat.md`.

## Registering a command

From `oldschool.gsc`:

```c
command = openCJ\commands_base::registerCommand("oldschool",
    "Jump as high as in old school mode. Marks your run unless the next checkpoint " +
    "allows old school. Usage: !oldschool [on/off]", ::_onCommand, 0, 1);
openCJ\commands_base::addAlias(command, "os");
```

`registerCommand(name, help, callback, minArgs, maxArgs, requiredPermission,
settingName)`:

- `name` is lowercased; the callback runs as `self [[callback]](arguments)`
  with the words after the command (strings).
- `help` is the description and usage shown by `!help <name>`, the browser, and
  when fewer than `minArgs` arguments are given. Write it as one short sentence
  plus `Usage: !name <required> [optional]`.
- With more than `maxArgs` arguments the command does not run and the caller
  is shown `help`.
- A handler that takes actions (`!vote extend`, `!cpc open`) must answer an
  unknown action privately with its usage, never ignore it silently.
- `requiredPermission` is a short name from the permission catalogue or
  undefined (everyone). An unknown name fails closed to uber-only with a
  warning.
- Set `cmd.redactArgs = true` when arguments are secret (admin codes, names
  under moderation); the server log then omits them.
- Settings: `openCJ\settings::addSettingBool|Int|Float|String(name, ...,
  help, updateFunc)` registers the `!name` command and stores the value in
  `playerSettings`; add a short alias with `addAlias`.
- Register during the feature's `onInit`; aliases registered later appear on
  the browser's next refresh.

Also add or update the row in `server-gsc/settings_and_commands.csv`
(name, aliases, type, default, options, description, game, permission).

## Writing the handler

- **Answer the caller** with `self sendLocalChatMessage(text, isError)`; use
  `iPrintLnBold` only for important run events. Keep replies short; chat lines
  are guaranteed commands that cost every client.
- **Check state on the server**: playing or spectating, in a run, not in a
  demo or the editor, mode allowances, cooldowns. The dispatcher already
  refuses commands until the player is ready (logged in, settings loaded) and
  during the end-of-map vote.
- **Targets**: use `moderation.gsc` `resolveTarget(text)` (playerID, online or
  offline, or a unique part of an online name; ambiguous matches list IDs) and
  `canModerate(target)` (not yourself, uber protected). Do not write another
  name matcher.
- **Database changes** go through the stored function that repeats the rules
  under locks (`setPlayerPermissions`, `banPlayer`, `mutePlayer`, ...); map its
  negative result codes to clear messages, as `banFailureText` does. Use
  `mysqlAsyncWrite` with a player key and recheck that the player and request
  are still current after the wait (see `opencj-database`).
- **Repeated use**: commands a launcher or bind repeats (`!tas`, `!tas auto`) stay silent
  when nothing changes; overlapping requests from one player are serialized
  (`beginRequest`/`endRequest` in moderation).
- **Moderation actions** call `reportAction(action, target, detail, reason)`,
  which posts to the private Discord moderation channel only (see
  `opencj-discord`). Kicks and bans need a reason of at most 150 characters.

## Checkpoint commands

`!cp` (alias `!checkpoint`) edits checkpoints inside an open draft. `!cpc` is a
separate registered command for opening and managing drafts. Use
`!cpc open <route> [#RRGGBB]` for create/resume, `!cpc discard <route>` to delete a
whole draft (backed up first; `!cp discard` stays the in-draft Num Del action), and
`!cp select next|prev|previous` for directional selection. `!cp area next|prev|previous` cycles alternatives within
the selected checkpoint; bare `!cp area` retains forward cycling. Both require `cpedit`; the workshop CPC block remains.
Bare prefixes show help. Unknown actions, legacy bare route names and commands
under the wrong prefix must not open, stop or alter a draft. Keep registry help,
HUD/list guidance, the command CSV and numpad bindings consistent with this split.
Selection is browsing: Fire/Detect appends from an unchanged confirmed checkpoint,
including after alternative cycling. `!cp edit <number>` explicitly enables area
replacement; pending edits do too. Confirm retains selection and ends explicit Edit.
`!cp insert`/`!cp postsert` insert after the selection; `!cp presert` inserts before it.

## Permissions

- Bits live in `playerInformation.permissions`; there are no levels. Bit 0
  (`uber`) implies everything and is set only in the database. Bits are
  permanent: never renumber or reuse one; bits 0-30 are usable.
- Check with `hasPermission("<name>")` or the command's `requiredPermission`.
  Permissions work only after the admin code was entered in this connection
  (`adminunlock.gsc`); a locked account is protected by what it holds but
  cannot use it. Development may explicitly opt into `opencj_environment development`
  plus private `opencj_dev_admins` account:installation pairs. This only unlocks
  held permissions at login/map load and never becomes a remembered code unlock.
  Public servers still require the normal code. See the permissions reference
  for revocation of this independent development access list.
- Adding or changing a permission or group updates, in one change: the table
  in `docs/reference/permissions.md`, `loadCatalogue` in `permissions.gsc`
  (groups too), the commands and checks, SQL bit checks through a new
  migration with `_<name>Bit` variables, and tests and docs. Then run
  `python3 -B dev-tools/scripts/test.py portable permissions-unit`.
- On `mp_ocj_builder`, `!builder status` is read-only for any ready player. Actual
  edits require a playing, authenticated account with unlocked `cpedit`
  or `uber`; recheck delayed edits at the map callback. CPC is disabled for every
  account on this map, with or without a jump editor. The workshop never ranks.
- Uber-only abilities are listed in the permissions reference; keep that list
  current when a command gains one.

## Chat rules to keep

- All chat goes through the mod (`chat.gsc`, `events/playercommand.gsc`), never
  the engine's own chat or its `$` and `/` admin commands, whatever the case
  of `say`/`say_team`.
- A first word of `!`, `.`, `/` or `$` plus a letter is a command
  (`commandNameFromChat`). In `say` and `say_team` alike it never reaches other
  players, the relay or Discord: an unknown one gets "Command not found"
  privately. Test chat changes with `run-chat-commands.py`, which types lines
  through the engine's client command handler.
- Limits: 4 chat lines at once then 1 per 2 seconds; 30 commands per second
  per player; relayed lines 8 per poll. Do not add paths that bypass them.
- Muted players and ignore lists apply to local, relayed and Discord chat.
- A chat line or `!pm` that contains a code-shaped word from an account with
  permissions is not sent (admin code protection).
- A hidden (password) server keeps its chat local and off Discord.

## Tests

- `permissions-unit` (portable): table, catalogue, registrations and SQL bits
  agree.
- `focused-gsc`: chat allowance, command budget, commands from players who
  are not ready, admin unlock and code handling, command browser.
- `permissions-sql`, `admin-codes-sql`, `chat-retention-sql` for database
  rules. Add a scenario for the abuse case the command must refuse (wrong
  permission, locked admin, uber target, repeated or overlapping use).
