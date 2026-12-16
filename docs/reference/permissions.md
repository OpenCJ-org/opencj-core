# Permissions

Each account has independent permission bits in `playerInformation.permissions`.
A player can hold any combination. There are no levels: a bit grants exactly what
its row says and nothing more.

> **Maintenance rule.** Read this page before changing anything about permissions.
> Adding, removing, renaming or changing a permission must update, in the same change:
>
> 1. this table;
> 2. the catalogue in `server-gsc/opencj/permissions.gsc` (`loadCatalogue`), including
>    any [group](#permission-groups) that should contain it;
> 3. the commands or checks that use it (`registerCommand(..., "<name>")`,
>    `hasPermission("<name>")`);
> 4. any SQL that checks the bit: add a **new migration** that redefines the function,
>    and use a `_<name>Bit` variable for the number (for example `_tempBanBit`);
> 5. the tests and any other document that mentions it.
>
> `python3 -B dev-tools/scripts/test.py portable permissions-unit` fails when this
> table, the group table, the catalogue, the command registrations and the SQL bit
> numbers disagree.
> Bit numbers are permanent: stored accounts keep them, so never renumber or reuse
> a bit. Retire a permission by marking its row unused. Bits 0-30 are usable.

## Permission table

| Bit | Name | Allows |
| --- | --- | --- |
| 0 | `uber` | Everything below, plus the uber-only abilities. Set in the database only. |
| 1 | `perms` | See other players' permissions; grant and revoke permissions you hold yourself. |
| 2 | `cpedit` | Create and edit checkpoint routes (`!cpc`, `!cp`, `!checkpoint`), and edit the practice jump on `mp_ocj_builder` (`!builder`). |
| 3 | `mute` | `!mute <player> [30m\|12h\|7d]`, `!unmute <player>`. |
| 4 | `names` | `!frename`, `!resetprefname`. |
| 5 | `maprestart` | `!maprestart`. |
| 6 | `mapdebug` | `!ent`, `!setorigin`, `!detectplat`. |
| 7 | `kick` | `!kick <player> <reason>`. |
| 8 | `tempban` | `!tempban <player> <30m\|12h\|7d> <reason>` (at most 7 days), `!untempban <player>`, `!bans`. |

### Uber-only abilities

Only `uber` (bit 0) can:

- `!permban <player> <reason>` and `!unpermban <player>`;
- `!reloadnamerules` and `!sqlstats`;
- `!map add <map>` and `!map remove <map>`: change the vote pool (`mapids.inRotation`). An
  added map must be installed on the server. Servers sharing the database use the new
  pool from their next map;
- vote for any installed map, not only the map pool;
- vote without a cooldown. This one also works before the admin code is entered;
- grant or revoke `perms`;
- act on another uber-admin. Nobody else can mute, rename, reset the name of, kick,
  ban or change the permissions of an uber-admin.

The uber bit itself can never be granted or revoked in the game. Set it with the
database owner's console:

```sql
UPDATE playerInformation SET permissions = permissions | 1 WHERE playerID = <id>;
```

The player must reconnect for a database change to take effect.

## Admin unlock

Permissions take effect only after the account's **admin code** was entered on
this server, in the current connection or, from the same game installation and
address, shortly before a reconnect (see below). Until then an account that holds permissions behaves like any
other account, except that others still treat it by the permissions it holds: a
locked uber-admin cannot be muted, kicked or renamed by a moderator.

Why: the login token is stored in the player's game files and is sent to every
server that runs the mod, so it can be copied. A copied token alone must not give
anyone admin powers.

- A code is eight random characters, issued by an unlocked uber-admin with
  `!admin setup <player>` (the player must be online) or by the database owner.
  The issuer sees the code once and passes it on privately. Only a salted hash
  is stored.
- A code belongs to one account **on one game installation** (CoD4x player ID).
  Another PC or a reinstalled game needs its own code; issuing one leaves codes
  for other installations valid. Issuing again for the same installation replaces
  that code.
- The player types `!admin`, which opens the code window, enters the code and
  presses Unlock. The window is the only way to enter a code, and the code is
  typed: the game's menu fields do not take pasted text. Whatever is entered
  there counts as an attempt, also text that cannot be a code; the window says
  which characters a code never contains. No chat or
  console command takes a code, and a chat line or `!pm` that contains a
  code-shaped word from an account with permissions is not sent.
- An unlock survives map changes for the same account, installation and address.
- After a code unlock, a reconnect within **12 hours** of disconnecting is unlocked
  without the code, but only for the same account from the same installation and
  address, and only while the account still has a code for that installation that
  is not locked out (the server asks the database first). A copied token alone has
  neither the installation nor the address. Each disconnect allows one such
  reconnect; one from another installation or address is locked and also ends it.
  The server keeps this in memory only: a server restart ends it, and other
  servers never see it. Development unlocks are never remembered this way.
- `!admin lock` locks the player's own permissions at once and ends the reconnect
  unlock, for example before leaving a shared computer. The code stays valid.
- Every third wrong code in a row starts a lockout: 2 minutes, then 4, 8 and so
  on, up to one day. A correct code ends the series.
- Permissions granted in game stay locked until the target has a code and enters
  it. `!permissions` marks held but locked permissions.
- `!admin revoke <player>` (uber-admins, online or offline target by playerID)
  deletes every code of that account, for example when a code leaked or an admin
  left. The stored permissions are untouched but cannot be unlocked until a new
  code is issued; an online target is locked again at once, and reconnect unlocks
  end on every server. Nobody revokes their
  own codes. Use `!permissions revoke` to take the permissions themselves away.

The first uber-admin's code comes from the database console, signed in as the
database owner (the gameplay account may not call this), after that account
logged in once from the installation it will use:

```sql
SELECT issueAdminCode(NULL, <id>);
```

Only CoD4 has the code window and the player ID a code belongs to; on CoD2
permissions take effect at login as before.

### Development auto-unlock

The development launcher explicitly sets server dvar `opencj_environment` to
`development`. It does not infer this from a hostname, password, `developer`,
mod directory or release label. Without that exact flag, the usual code rules apply.

A private server config may set `opencj_dev_admins` to space-separated
`<accountID>:<installationID>` pairs. At login or map load, an exact matching pair
unlocks only the account's stored permissions; an empty list grants nothing.
Use a verified installation from a successful code unlock. Keep real pairs in
private configuration, never committed examples, client settings or chat commands.
Development unlocks are not remembered as code unlocks across map changes.

This explicit local access list is independent of admin codes. Revoking codes
still locks an online player immediately, but the development list can unlock
them on their next login. To remove development access, remove their pair and
reconnect them, or revoke their stored permissions (effective immediately).
Production servers must leave the development flag unset and still require codes.

## Permission groups

A group is a named set of the permissions above. It is not stored: granting a group
sets all its member bits in one step, and revoking it clears them all, including
members that were also granted on their own. To grant or revoke a group without
uber, you must hold every member. A player who holds every member of a group is
shown with the group's name.

| Group | Aliases | Members |
| --- | --- | --- |
| `mod` | `moderation` | `mute`, `names`, `kick`, `tempban` |

Groups are defined in `loadCatalogue` in `server-gsc/opencj/permissions.gsc`; a group
may not contain `uber` or `perms`.

## Commands

| Command | Who | Effect |
| --- | --- | --- |
| `!permissions` (`!perms`) | everyone | Show your own permissions. |
| `!permissions help` | everyone | List every permission and group with a short description. |
| `!permissions <player>` | `perms` (or yourself) | Show a player's permissions. Offline players by playerID. |
| `!permissions grant <player> <name>` (`add`) | `perms` | Grant a permission or group you hold. |
| `!permissions revoke <player> <name>` (`remove`) | `perms` | Revoke a permission or group you hold. |
| `!playerid [player]` | everyone | Your playerID, or the IDs of matching online players. |
| `!admin` | everyone | Open the code window to unlock the permissions you hold. |
| `!admin setup <player>` | `uber` | Issue a new admin code for an online player's current game installation. |
| `!admin revoke <player>` | `uber` | Delete every admin code of an account and lock it again. |

`<player>` is a playerID or part of an online player's name. A name must match one
player exactly or be the only partial match; otherwise the reply lists the matching
players with their IDs. Use `!playerid <name>` to tell players with the same name apart.

Online targets see their change at once. Every changed bit is recorded in
`permissionChanges` (actor, target, bit, granted, time); a group change records one
row per member that actually changed.

## Jump workshop

On `mp_ocj_builder` in OpenCJ, `!builder` takes the single editing seat and
`!builder leave` releases it. Editing requires a logged-in player with unlocked
`cpedit` or `uber`. Any ready player can see who holds the seat with
`!builder status`. Other players can practise on the shared geometry.

CPC is disabled on this map for every account, even while the seat is vacant.
Existing checkpoint drafts stay available on their own maps. Respawning,
spectating, disconnecting or losing access releases the seat and cancels pending
edits.

The workshop never creates or restores persistent runs because its geometry can
move for everyone. The separate single-user workshop gametype has its own admission
rules. On a passworded OpenCJ server, editing still requires unlocked `cpedit`.

## Bans and kicks

- Every kick and ban needs a non-empty reason of at most 150 characters.
- A ban covers the account, plus the IP address and CoD4x player ID it last
  connected with (`playerInformation.lastIP` / `lastClientID`, updated at login).
- The engine refuses a banned IP address before the player's name reaches the game,
  so nothing about them is shown. A banned player ID is refused right after
  authentication, before the game state is sent. A banned account on a new address
  and player ID is refused at login, before the connect message.
- A new ban replaces the account's active bans. A temporary ban never replaces a
  permanent one. `!untempban` lifts only temporary bans; `!unpermban` only permanent ones.
- Bans are stored in `playerBans` and never deleted; lifted and expired rows stay as history.
- The engine's connection ban list holds IPv4 addresses only. Servers are started
  and published on IPv4; enabling IPv6 would need IPv6 support in
  `server-ext/opencj_bans.cpp` first, or address bans would not stop a banned
  player before login.
- The engine's ban list is reloaded at every map start and after every ban change.
  Bans made on another server that shares the database apply there at its next map start.

## Mutes

- `!mute <player>` mutes an online player until they reconnect. Nothing is stored.
- `!mute <player> <30m|12h|7d>` (1 minute to 7 days) is stored and covers the account
  plus the IP address and CoD4x player ID it last connected with. A login from any
  of the three is muted for the remaining time, so a new account does not end a
  mute. Other accounts behind the same address are muted with it.
- A new timed mute replaces the account's running ones. `!unmute <player>` lifts
  every running mute that reaches that player's account, address or player ID,
  and the mute in the current session.
- Another account from the same address that is already online is not muted until
  it logs in again.
- Mutes are stored in `playerMutes` and never deleted; lifted and expired rows stay
  as history. Mutes that were running before migration 036 keep their remaining
  time and their old scope, the account only.

## Database functions

The game asks the database to make every change; these functions repeat all the
rules above under row locks, so a stale or crafted request cannot bypass them.

| Function | Purpose |
| --- | --- |
| `playerHasPermission(player, bit)` | True for the bit or for uber. |
| `setPlayerPermissions(actor, target, mask, grant)` | Grant/revoke one or more bits and record each change; negative result codes are listed in migration 030. |
| `banPlayer(actor, target, seconds or NULL, reason)` | Create a temporary or permanent ban. |
| `liftPlayerBan(actor, target, permanent)` | Lift active temporary or permanent bans; a NULL `permanent` is refused (migration 041). |
| `mutePlayer(actor, target, seconds)` | Requires `mute`. Creates a timed mute of the account, its last address and player ID. |
| `unmutePlayer(actor, target)` | Requires `mute`. Lifts the running mutes that reach the target. |
| `activeMuteSeconds(player, address, installation)` | Seconds left of the longest mute that reaches a login, or NULL. |
| `resetPreferredNameByModerator(actor, target)` | Requires `names`; refuses uber targets for non-uber actors. |
| `issueAdminCode(actor or NULL, target)` | Database owner only (not granted to gameplay). Requires `uber` (NULL: the database owner). Returns a new code for the target's last used game installation; negative results are listed in migration 033. |
| `issueAdminCodeByAdmin(actor, target)` | What the game calls: `issueAdminCode` for an uber-admin, refusing a NULL actor with `-1` (migration 041). |
| `tryAdminUnlock(player, installation, hash)` | Compare an entered code's hash, count wrong attempts and apply lockouts. |
| `revokeAdminCodes(actor or NULL, target)` | Database owner only (not granted to gameplay). Requires `uber` (NULL: the database owner). Deletes all of the target's codes; refuses the actor's own account. |
| `revokeAdminCodesByAdmin(actor, target)` | What the game calls: `revokeAdminCodes` for an uber-admin, refusing a NULL actor with `-1` (migration 041). |

## Login tokens and installations

An account is identified by a login token: four random numbers the game stores in
the player's files. The database keeps only their SHA-256 hash (`playerLogin.tokenHash`,
migration 034), so a dump or backup contains no working logins. `getPlayerID` and
`createNewAccount` still take the four numbers and hash them.

A token is sent to every server that runs the mod and can therefore be copied; that
is why permissions need an admin code. For ordinary accounts the game records each
game installation (CoD4x player ID) an account logs in from in `playerInstallations`
(migration 035, `recordPlayerInstallation`). The first login from an additional
installation writes one line to the server log. Nothing is blocked and no player
is told.

Migration 029 converted the old levels: level 100 or higher became `uber`, and every
lower level was cleared.
