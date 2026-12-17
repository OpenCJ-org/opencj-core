# Development setup

Use the separate development setup for Windows or Linux. It builds the Linux
engine in Docker and prepares a private local database. OpenCJ has no host
service, scheduled task or automatic restart policy; you control it with
`dev.py`.

## Client mod and existing profiles

Development advertises `mods/opencj_dev` to game clients. Install the development
`mod.ff` and IWD files in that client folder so public servers using
`mods/opencj` can retain their own release. Use
`dev-tools/scripts/dev_client_assets.py` for this (see the
[client deployment procedure](../development/client-assets.md)); the development
server advertises its OpenCJ IWD under a per-build name that the script matches. The development launcher keeps
administrative files and script release pins under `runtime/mods/opencj` and
creates `runtime/mods/opencj_dev` as a relative link to it. This preserves existing
configuration, saves, checkpoint drafts and local deployment tools.

Migrate an existing player's profile before their first development connection.
CoD4 OpenCJ's `loginhelper.gsx` stores its account token in mod-specific stats
3232–3235. An empty profile creates a different account and triggers onboarding;
it does not erase the existing database account. Server-side preferences and
permissions follow that authenticated account in the selected database.

A byte-for-byte `mpdata` copy between differently named mods is insufficient:
CoD4x validates the embedded mod directory as well as the stats checksum.
For the unencrypted `ice0` format:

1. Unload the destination mod before reading or replacing its profile, and keep
   it unloaded until the replacement is ready. A loaded client can overwrite an
   on-disk repair with its in-memory stats. The game itself can remain running.
2. Locate the active CoD4x profile and preserve the original source. Back up any
   existing destination. Do not assume the profile lives beside the game files.
3. Validate the 8,476-byte size, `ice0` magic, source directory, stats version
   and checksum before changing a copy. The little-endian checksum at byte 284
   is CRC32 of bytes 288 through the end; the stats version is byte 587.
4. Replace only the 260-byte, NUL-terminated directory field at byte 24 with the
   destination's `fs_game` value, such as `mods/opencj_dev`. Preserve the stats,
   identity and checksum byte-for-byte. Reject other formats, including
   encrypted `iwm0`, rather than treating them as this layout.
5. Verify the prepared file, replace the destination with a retained backup,
   and confirm the source remains unchanged. Reconnect and verify the original
   account, saved settings and permissions. Normal admin unlocking still
   applies after reconnecting.

The layout and validation are defined by CoD4x's
[`saveStatData_t`](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/client.h#L42),
[stats loader](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/cl_main.c#L5115)
and checksum routine in `src/common.c`. A synthetic fresh-client login does
not validate migration of an existing player's identity.


## Guided setup

From the core root, run:

```powershell
python dev-tools/scripts/setup-dev.py
```

Use `python3` on Linux. Start with an x86_64 Windows or Linux machine,
Git, Python 3.10 or later, and the complete core checkout.

The guided setup:

1. Offers to obtain CoD4 through SteamCMD, or asks for an existing game directory.
2. Finds compiled OpenCJ assets under that game's `mods/opencj`, or asks where
   the matching `mod.ff` and IWD files are stored. Building client fastfiles still
   requires Windows CoD4 Mod Tools separately. It also selects the player's
   existing `usermaps` directory (defaulting to the supplied game's folder).
3. Installs/configures Docker if needed. On Windows it installs WSL prerequisites
   and checksum-verified Docker Desktop with the WSL 2 backend, then starts it.
   Complete the installer and Docker's first-launch agreement prompts. If Windows
   requires a reboot, setup stops with instructions; it never reboots automatically.
   On Ubuntu 24.04 it installs Docker Engine/Compose from Docker's repository,
   starts Docker and configures the invoking account's Docker access.
4. Runs SteamCMD in a disposable Linux container and asks for the Steam account
   login when downloading. The account must own Call of Duty 4 (2007).
   Enter the password and Steam Guard code directly into SteamCMD.
5. Fetches the Linux CoD4x server support files automatically, builds the pinned
   engine, and prepares a separate database.

**You do not need to find or supply Linux Steam libraries.** Windows game data
can be used by the Linux container; the required Linux server libraries are
downloaded by setup.

An existing Docker installation is reused. Other Linux distributions can use
an already-installed Docker Engine with Compose 2.20 or later; automatic host
installation currently supports Ubuntu 24.04. Docker itself has a host
service/backend; OpenCJ and its database have no host service or automatic
startup policy.

The Docker Desktop installer version/checksum/source is recorded in
`dev-tools/setup/development-sources.json`. SteamCMD and CoD4x dependency sources
remain in `dev-tools/setup/steam-sources.json`. Downloads must match those
checksums; changed upstream packages require a reviewed source-record update.
See the [Docker Windows installer](https://docs.docker.com/desktop/setup/install/windows-install/)
and [Ubuntu installation](https://docs.docker.com/engine/install/ubuntu/) documentation.

## Inputs and retries

To supply paths directly:

```powershell
python dev-tools/scripts/setup-dev.py --game-dir "D:/Games/CoD4" --mod-dir "D:/Games/OpenCJ-assets"
```

To explicitly choose SteamCMD while supplying compiled mod assets:

```powershell
python dev-tools/scripts/setup-dev.py --download-game --mod-dir "D:/Games/OpenCJ-assets"
```

Setup records nonsecret choices under ignored `dev-tools/local/`, so a reboot
or interrupted download can be resumed by rerunning it. Steam passwords and
Steam Guard codes are never setup arguments or saved configuration. The download
container uses no Docker log driver and mounts only its helper files, private
staging volume, optional read-only game input and asset output. It cannot read
the checkout's credentials. Steam login state and home-directory logs are removed after success
or failure; incomplete game downloads remain in the owned staging volume for
retry. A Docker/host failure that prevents cleanup is reported.

Downloaded game files live under `dev-tools/local/assets/game`. When a supplied
Windows game directory needs server support files, setup prepares a separate
copy of its base game assets there and adds the support files. Custom maps
are mounted directly from the selected player directory; they are not copied. It does not change
the player's installation. Allow disk space for that separate server copy.
An already-complete server asset directory is reused read-only.

Use `--usermaps-dir` to select the player's existing custom map folder:

```powershell
python dev-tools/scripts/setup-dev.py --download-game --mod-dir "D:/Games/CoD4/mods/opencj" --usermaps-dir "D:/Games/CoD4/usermaps"
```

That folder is mounted **read-only** at `/game/usermaps`. New downloaded maps
become visible to the server without rerunning setup or copying them. Choose
the actual Windows VirtualStore `usermaps` directory if CoD4 stores downloads
there. A separate explicit folder can be used when game and map files are on
different drives. If no custom-map folder is selected, setup creates an empty
development map folder. The saved setting is `USERMAPS_DIR`; `USERMAPS_GID`
provides the matching read access on Linux.
Migration exports use this selected map folder too, including when obtaining
fresh base game files for the destination.

The initial map is `mp_killhouse`; select another installed map with `--map`.
Use `--port` to change 28961 and `--bind-ip` to publish on a LAN/VPN address.
Setup initializes only a missing pinned `cod4x-server` submodule. Existing
engine work is preserved; optional nested submodules are not initialized.

Setup also writes the server-browser ID and address. The ID comes from the
Compose project name. The address uses `--bind-ip` and the published `--port`;
for `0.0.0.0`, setup selects the host address used by its default IPv4 route.
Use `--server-address dev.example.org` to advertise a DNS name or a public IPv4
address behind NAT. The default local setup advertises `127.0.0.1:28961`.
An unavailable route requires an explicit address before configuration is created.
The browser only lists servers sharing a database. To label a development server,
use `--server-country NL` on first setup, or add
`set opencj_server_location "NL"` to its private configuration and restart it.
Use the two-letter code for its actual country; blank or unknown codes show a question mark.

Setup creates ignored `dev-tools/.env` and
`dev-tools/local/runtime/mods/opencj/opencj-dev.cfg`, with generated credentials.
Keep both files. It builds the images and missing engine, prepares a dedicated
database volume, and initializes an empty owned schema with every numbered
migration and the gameplay permission policy. It creates no player data.

When setup finishes, a database that was stopped is stopped again. A running
database stays running; the game server is not started or restarted by setup.
Rerunning without arguments preserves configuration, credentials and data,
checks the migration ledger and builds a missing engine. Existing engine output
is kept; use `dev.py build` after source changes. Setup arguments apply only to
a fresh installation; edit the private configuration for later changes.

An existing volume without this checkout/project's ownership label is only
verified, never bootstrapped. A partial or outdated schema fails with its data
preserved: use the documented migration/recovery procedure instead of retrying
destructive initialization.

On Windows, runtime files and Linux symlinks live in a project-specific Docker
volume. The server reads the editable host configuration on each start.
Source and asset directories remain bind mounts. The development containers
use container UID 0 on Windows to write the Linux volume; no Windows
administrator account or OpenCJ service is created.

## Development admin access

The development launcher sets `opencj_environment` to `development` after loading
its config. To skip repeated code entry for a trusted development installation,
put `set opencj_dev_admins "<accountID>:<installationID>"` in the ignored
`opencj-dev.cfg` (separate additional pairs with spaces), then restart development.
Verify each pair from a successful admin-code unlock. No permissions are granted:
the account must already hold them. Other installations and public servers still
require their normal code. Keep this list private and out of shared configurations.
See [permissions](../reference/permissions.md#development-auto-unlock) for removal
and map-change behavior.

## Clients without authentication

The development server normally accepts only authenticated CoD4x clients
(a valid CD key and Steam). To let clients without either join, such as
unofficial client builds or test clients, add `SERVER_NOAUTH=1`
to the ignored `dev-tools/.env` and run `python dev.py restart`. The server then
starts with `sv_noauth 1` and `sv_authorizemode 0`: any client can join and
players have no GUID or Steam ID. OpenCJ accounts do not depend on either.
Remove the line and restart to require authentication again. Never use this on
a public gameplay server.

## Daily commands

Run from `dev-tools`, using `python3` on Linux or `python` on Windows:

| Command | Effect |
| --- | --- |
| `python dev.py up` | Starts the database, waits for health, verifies migrations, then starts the server. |
| `python dev.py down` | Stops/removes this project's containers and network, preserving volumes and data. |
| `python dev.py restart` | Starts/checks the database before recreating the game server. |
| `python dev.py build` | Stops the game server and clean-builds the native engine; run `up` afterward. |
| `python dev.py status` | Shows running and stopped containers without starting anything. |
| `python dev.py logs` | Follows the server log; Ctrl+C stops following. |
| `python dev.py check` | Checks Compose configuration and the running database's tables/routines. |
| `python dev.py db-shell` | Opens a shell using the gameplay database account. |

Connect your game client to `127.0.0.1:28961` for the defaults. For a remote
client, select a reachable bind address and handle your own firewall settings.
No automatic backups or schema upgrades are performed. Ordinary `down` retains
the database and Windows runtime volume; do not use `down --volumes` or remove
volumes to stop development. See [database safety](../development/database.md).

For an existing development checkout, run `scripts/setup-dev.py` once to build
the database-tools image before using the updated lifecycle commands.
The lower-level `dev.py init` remains available for configuration-only setup.

## Separate test installations

Use a separate source worktree, project, database volume and port. Set
`COMPOSE_PROJECT_NAME` before first setup; the generated `.env` records it and
defaults `DATABASE_VOLUME` to `PROJECT_database`.

Linux:

```sh
COMPOSE_PROJECT_NAME=opencj-test python3 dev-tools/scripts/setup-dev.py --game-dir "$GAME_DIR" --mod-dir "$MOD_DIR" --port 28962
```

Windows PowerShell:

```powershell
$env:COMPOSE_PROJECT_NAME = "opencj-test"
python dev-tools/scripts/setup-dev.py --game-dir "D:/Games/CoD4-server" --mod-dir "D:/Games/OpenCJ-assets" --port 28962
Remove-Item Env:COMPOSE_PROJECT_NAME
```

For later commands the saved settings are sufficient. Shell environment values
override `.env`; clear stale project/volume overrides before switching checkouts.
Changing only the project on an older installation does not change its
explicitly named external database volume. Never point disposable tests at
a live volume.

## Existing databases and verification

Back up first, stop writers and use `server-db/tools/migrate.py status` and the
[database upgrade procedure](../development/database.md). The supported
`adopt-020` operation recognizes only its specific historical schema.

Portable setup tests cover generated Windows settings, installer command boundaries,
Steam credential isolation, publication and failure/preservation behavior. Docker integration on Linux is separate from end-to-end Docker
Desktop validation. A successful container start is not proof of a human client
connection, map compatibility or a Windows Mod Tools build. See the
[test guide](../development/testing.md) for the checks and their limits.
