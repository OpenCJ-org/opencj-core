# Install an OpenCJ server

After installation, the [administrator guide](../operations/server-administration.md)
explains daily operation: status, alerts, changing settings, upgrades and restores.

The first release target is **beta-0.1.0**. `VERSION` identifies the source release;
each installation records its core revision, pinned engine revision, image ID and
migration state. A release name in source does not mean its Git tag or compiled
assets have already been published.

Supported hosts are **Ubuntu 24.04 LTS or Debian 13 (trixie), x86-64**, with root
access or an account that can install prerequisites and use Docker. ARM and CoD2
are not supported by this installer. The existing development helper remains available for source
work; this installer creates separate operational instances.

## Start from the provider's root login

Use Ubuntu 24.04 LTS or Debian 13 (trixie) on x86-64. The public core and engine
repositories can be cloned over HTTPS without a GitHub account, token or SSH
private key. A production server that only downloads releases does not need GitHub write access.

Create your personal administrator first (replace `operator` consistently with
your chosen name). In the provider's root session:

```sh
apt-get update
apt-get install -y sudo adduser git openssh-client ca-certificates nano
adduser operator
usermod -aG sudo operator
install -d -m 700 -o operator -g operator ~operator/.ssh
nano ~operator/.ssh/authorized_keys
chown operator:operator ~operator/.ssh/authorized_keys
chmod 600 ~operator/.ssh/authorized_keys
```

In the editor, paste your own computer's SSH **public** key, the single line from
its `.pub` file. The matching private key stays on your computer. This key allows
you to log into the server; it is unrelated to GitHub authentication. `adduser`
asks for the account's password, used for sudo; save it in your password manager.
Keep the original root session open until a separate key login and sudo both work.

From another terminal on your computer (replace the hostname and private-key path,
and add `-p PORT` if the provider uses a nondefault SSH port):

```sh
ssh -i /path/to/your/private-key operator@SERVER_IP
```

A passphrase-protected administrator key works directly with this command. OpenSSH
prompts on your computer. To reuse an unlocked key, run the following in your
**workstation terminal**, substituting the filename of that key.

On Linux or macOS:

```sh
ssh-add -l >/dev/null 2>&1
if [ "$?" -eq 2 ]; then eval "$(ssh-agent -s)"; fi
ssh-add "$HOME/.ssh/id_ed25519"
```

On Windows, if the OpenSSH agent service is stopped or disabled, run this once in
an elevated PowerShell:

```powershell
Set-Service -Name ssh-agent -StartupType Manual
Start-Service -Name ssh-agent
```

Then run `ssh-add "$HOME/.ssh/id_ed25519"` in your usual PowerShell. Enter the
passphrase only at the OpenSSH prompt. The public Git checkout uses HTTPS.

In that new administrator session:

```sh
sudo true
mkdir -p ~/opencj
cd ~/opencj
git clone https://github.com/OpenCJ-org/opencj-core.git
cd opencj-core
# Select the reviewed release revision before running setup.
sudo bash opencj.sh install
```

Keep this checkout at its permanent path: the installed command link and scheduled
jobs reference it. For a root-owned checkout, `/opt/opencj-core` is also suitable;
disabling root SSH login does not require moving it or changing its ownership.
Do not move a configured checkout without updating its managed commands and jobs.

Run Git as your normal account, and run setup directly with `sudo` (not from a
`sudo -i` root shell). Setup uses `SUDO_USER` to identify the administrator and
retains root privileges for packages, service users, firewall and SSH configuration.
It also offers to disable root SSH login while retaining this existing account,
after checking actual key-login and sudo evidence. This prompt defaults to no for
a sudo caller and yes for a direct root invocation. It does not create a duplicate
administrator. Game, database and website processes use separate service identities;
your personal account needs sudo, not membership of the Docker group.

For a private fork, configure a separate read-only GitHub deploy key under your
administrator account, with access to each private repository needed by the pinned
submodules. Do not copy your personal GitHub private key into root's home. See
[GitHub deploy keys](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys).

## One entry point

On a fresh **Ubuntu 24.04 LTS or Debian 13 (trixie), x86-64** host, configure your
administrator's SSH access as above, then clone the reviewed release and run its entry point:

```sh
git clone https://github.com/OpenCJ-org/opencj-core.git
cd opencj-core
# Select the reviewed release revision before running setup.
sudo bash opencj.sh install
```

Use your configured Git SSH URL instead when needed. Git is the only tool needed
to obtain the checkout (`sudo apt-get update && sudo apt-get install -y git` if
missing). Do not initialize submodules recursively: setup initializes the exact
engine pin it needs and builds inside Docker. It installs Python, rsync and Docker
Engine/Compose using the existing host prerequisite helper. Docker packages come
from the matching Ubuntu/noble or Debian/trixie repository. Minimal hosts also
receive administrator-account tools and timezone data; the game build/runtime remains in its Ubuntu container.
Your administrator uses sudo; runtime users never join the Docker group.

The standalone script from a **published** release clones its exact tag into
`/opt/opencj/releases/beta-0.1.0`. Until that tag exists, use a reviewed checkout.
The script never falls back to a moving branch. Do not pipe an unreviewed network
response into a root shell.

Each game server has six sections. For example, `SERVER 1/3  /  main-eu  /  Section 5/6  /  Discord integration`
means you are configuring Discord for the first of three servers. The section count starts
over for each server. Optional follow-up questions stay within their section. Website and
machine-wide settings appear afterward under `HOST`.

In an SSH terminal, a `?` marks the current question, brackets show its Enter default,
and `!` marks a warning or an answer to correct. Set `NO_COLOR=1` in the installer
environment for a monochrome session. Redirected output uses plain text.

The default host wizard asks which servers to create, initially suggesting
`main-eu,acceptance,map-test`. It collects each instance's display name, distinct
ports, 32-player limit, private/public access, whether it runs only on demand and
database choice before creating services. Private is the default: unlisted/LAN mode plus a generated join password.
Fast downloads are configured automatically for every server. Per server it asks
about the Discord bridge and, for each owned
database, backups (with an off-site copy), pruning of abandoned runs and IP-country
updates; production-like defaults apply to `main-*` servers. For the machine it asks
about the website (default no), security updates, the firewall, SSH hardening and an
alert channel. Invalid answers are asked again, and a summary must be confirmed
before game services are created. Host prerequisites may already be installed, and
SSH hardening can create and verify your administrator account during the questions.

The `migrate` database choice covers the server's **database, usermaps, compiled OpenCJ
assets and persistent files, including checkpoint drafts**. Choose `migrate` to
transfer these from an existing installation. The later `copy / steamcmd` choice
controls only the base CoD4 files, so a fresh SteamCMD download still keeps the
imported database, maps, mod and drafts. Reusing installed assets for other local
servers is separate from choosing whether their databases are independent or shared.

Migration source paths belong to the **existing server being copied from**. The
source checkout contains `opencj.sh` and the export tools. The source instance
identifies the existing server to copy: an installed instance directory, or the
source checkout's `dev-tools` directory for a development server. Enter the
source checkout explicitly; the destination checkout's location does not identify a remote
source. For a development source, setup derives `dev-tools` from that checkout and
does not ask for it separately.

The suggested topology is:

| Instance | Database choice | Result |
| --- | --- | --- |
| main-eu | migrate | Database, usermaps, compiled mod and runtime drafts transferred; base game copied or downloaded fresh with SteamCMD |
| acceptance | copy from main-eu | Independent database initialized from a consistent main snapshot |
| map-test | new; assets from main-eu | Empty player database with its own runtime, sharing only read-only asset files |
| later main region | owner (switched off, see below) | Shared production database through a restricted SSH tunnel, with separately revocable SQL credentials |

Taking a snapshot for a copy briefly pauses the source game and restores its previous map.
If another job holds the source installation lock, the exporter waits up to two minutes.
If it stays busy, check the source with `sudo lslocks --notruncate --output PID,COMMAND,PATH`
and rerun the install command once the job finishes. Leave the lock file in place.

**On demand.** Every server except `main-*` is off until started by default
(`"on_demand": true` in a plan). Installation checks it while running and then stops
it; `sudo opencj start NAME` and `sudo opencj stop NAME` switch it on and off. Stop
stops the whole Compose project, its own database included, and keeps all data. The
watchdog, `opencj status` and the printed outside-check targets treat an on-demand
server that is off as normal, and its backup and pruning jobs skip it. `stop` on an
always-running server stops only its game server and Discord bridge, records the
current boot ID in `stopped-by-administrator.json`, and sends no alerts; after a reboot
the watchdog starts it again and removes the record. A server cannot
be on demand when it runs the website or when another server shares or copies its
database; setup and `configure` refuse that.

Acceptance copying briefly stops its selected source game to capture a consistent
snapshot. Use the migration player guard and maintenance window. Copying is a
one-time operation, not continuous replication. Subsequent acceptance writes do
not affect main. Refreshing it later is the explicit `opencj refresh acceptance`
(see below); rerunning setup never silently refreshes it.

The saved host plan is `/srv/opencj/host-setup.json`; each instance has its own
subdirectory. On failure, rerun **the same command without new answers**:

```sh
sudo bash opencj.sh install
# Or, if a different host directory was originally selected:
sudo opencj install --host-dir /srv/opencj
```

On retry, setup prints the first unfinished server and its next phase before checking
Docker or the firewall. It rechecks host settings and earlier installations first.
Builds, file transfers, database work and service startup have short status lines.
Long, quiet operations update one elapsed-time line every second in an interactive terminal.

Completed instances are checked without restarting them. Unfinished instances
resume with their recorded credentials, Linux users and resource identities.
For unattended setup, pass `--plan /root/host-plan.json` only on the first run.
Its `instances` array contains the same per-instance settings as the single-instance
interface; dependencies use `copy_from`, `share_with` or `assets_from` naming an
earlier instance. `security_updates` holds `enabled`, `time`, `reboot` and optionally
`reboot_time`. Keep this file private.

The single-instance interface remains available:

```sh
sudo opencj install --instance-dir /srv/opencj/main-eu --config /root/main-answers.json
```

A fresh independent instance can use:

```json
{
  "name": "main-eu",
  "game_assets": "/srv/assets/cod4",
  "mod_assets": "/srv/assets/opencj-beta-0.1.0",
  "port": 28960,
  "bind_ip": "0.0.0.0",
  "public": false,
  "database": {"mode": "new", "name": "openCJ_cod4", "publish_port": 3306},
  "backups": {"enabled": true, "time": "03:30", "keep": 7, "max_gib": 2, "reserve_gib": 2}
}
```

The single-instance command configures its backup timer; host-wide update policy
is configured by the host wizard. Never supply a new plan/configuration to replace
an existing installation. Operator edits are preserved and reported for review.

## Supply game and compiled client files

For a fresh installation, the game-file question defaults to **SteamCMD**. Sign in
interactively with a Steam account owning Call of Duty 4 (2007), app 7940. SteamCMD
runs without root privileges in a disposable container, downloads the Windows game
content needed by the Linux server, and validates the download. Enter passwords and
Steam Guard codes only into SteamCMD's terminal prompts; OpenCJ does not put them in
command arguments, its JSON configuration or its logs. This option requires an
interactive SSH terminal, including when the rest of setup uses a saved JSON plan.
Set `"game_assets": "steamcmd"` in such a plan.

Setup also downloads checksum-pinned CoD4x support libraries and supplemental assets
from the [official server bundle](https://cod4x.ovh/t/cod4x-client-and-server-files/24).
It uses OpenCJ's compiled engine, not the engine included in that archive. Source
URLs, versions, terms and bootstrap hashes are maintained in
[steam-sources.json](../../dev-tools/setup/steam-sources.json). SteamCMD updates itself
through Valve; game content follows the account's current Steam depot manifest.
The installed `licenses/` directory retains the support readme and source receipt.

An interrupted download stays in the host's private `.steam-download/` staging
folder for retry, separate from accepted game assets. Allow room for both the full
Steam download and the selected server files during publication. Downloads are
limited to 16 GiB of game content, 2 GiB of SteamCMD state, two hours and a 2 GiB
free-space reserve. After successful publication, setup removes staging, unused
single-player files and Steam login/cache data. Existing game assets are reused
without running SteamCMD against a live asset tree.

Alternatively, for either asset set supply an existing directory, a local ZIP/tar
archive, or an HTTPS archive URL. Compiled OpenCJ client assets still use one of
these supplied inputs; Steam does not contain OpenCJ's `mod.ff` or IWD. Downloads require the SHA-256 from a trusted source, entered
separately (`game_sha256` / `mod_sha256` in JSON). Archive roots must directly
contain the expected files, without an extra enclosing folder.

The game set needs `main/`, `zone/`, `steam_api.so` and `steamclient.so`, including
licensed base-game files, matching CoD4x support IWDs and the chosen map's assets.
The mod set needs the matching compiled `mod.ff` and OpenCJ IWD files. Preserve the
IWD's `licenses/` entries. `mp_killhouse` is the default initial stock map.
Custom maps also require their installed `usermaps/<mapname>` assets.

Setup writes the in-game browser ID from the instance name and advertises the
configured DNS name or IPv4 address with the published game port. Leaving the
address blank selects the concrete bind IP or, for `0.0.0.0`, the host's default
IPv4 route. A host plan's `public_ipv4` is used when supplied for a wildcard bind.
Behind NAT, supply the public address for players outside the LAN. Setup preserves
its selection on retry. The optional location is a two-letter country flag code (for example `NL`), not an IP lookup.
Password-protected servers remain hidden; the browser lists only servers sharing
the same database. See [server browser](../reference/ui/server-browser.md).

Public access and master-list registration are distinct: the CoD4x master list needs
a per-server `sv_authtoken`. The public-server wizard and `configure` link to the
[official token instructions](https://github.com/callofduty4x/CoD4x_Server#setting-up-a-call-of-duty-4-server-with-cod4x)
and accept it through a hidden prompt. JSON plans use `auth_token`. An empty token
leaves direct connection available without master-list registration; `off` clears
an existing token. Tokens remain in private installation/runtime configuration and
are redacted from outgoing crash alerts. Steam credentials and this CoD4x token are
separate; setup never asks for a Steam password to obtain the listing token.

Directory inputs are mounted read-only and never copied over or modified. Their
contents must be readable by the runtime account. Archive inputs are extracted
into the machine's shared `/srv/opencj/assets/`, rejecting links, special files and
escaping paths. Downloads
and expanded assets are limited to 16 GiB per set, with at most 100,000 entries;
the download deadline is 30 minutes. Larger installations can use supplied
directories. Stock assets are not fetched from an invented redistribution URL.
See [licenses and asset sources](../reference/licensing.md).

The Linux installer builds the native engine from the core's exact submodule pin
inside the established Ubuntu builder. It does not initialize nested submodules,
replace local engine work or compile Windows client assets. The private runtime
mounts are separate from the source checkout; gameplay cannot write source files
or read database administration secrets.

## Fresh game files with an existing database and maps

Choose **migrate** for the database in the host wizard, identify the source
installation, and choose **steamcmd** at the migration game-file question. The
single-instance wizard offers the same choice. The default **copy** retains the
previous complete-migration behavior.

SteamCMD downloads and validates fresh base-game files and the maintained CoD4x
support libraries before source maintenance starts. Login or download failure
therefore leaves the source game running. After the download, setup transfers:

- the consistent application database snapshot;
- custom `usermaps` fastfiles and IWDs;
- the existing compiled OpenCJ mod package;
- persistent runtime files, including checkpoint-editor drafts and snapshots.

The old stock game files and Steam libraries are omitted from this transfer;
they cannot overwrite the fresh installation. Old configuration is retained as
private reference rather than applied over the new settings. Steam does not
provide compiled OpenCJ assets; choose a source mod package compatible with the
selected release. The source checkout must include this migration option too.

In a private JSON plan, set `"game_source": "steamcmd"` inside the `migration`
object. This option requires a local or SSH migration source; importing an old
complete bundle or copying between instances that share asset files retains
its existing workflow. Source maintenance, player guards, rehearsal/cutover
semantics and checksum verification remain in force. Rerun the same installation
after an interruption: completed game downloads and verified transfers are
reused, restored databases are not replaced and newer editor drafts are preserved.

A database copy alone does not include draft files. Draft filenames identify
their original player IDs; after an explicitly requested account reset, keep
those files and arrange a deliberate ownership transfer to the new account.
Before reusing player IDs, remap the intended drafts and archive other retired
owners' drafts outside the active runtime, so new accounts cannot inherit them.
Account resets are separate administration, never an implicit migration step.

## Database choices

### Independent local database

`mode: new` creates an independent MySQL 8.0 container and uniquely named external
volume. The image is pinned by digest. Main, acceptance and maptesting instances
therefore remain separate even on one machine. Names can differ, but a database
name must end in `4`: existing game scripts append the CoD version to `db_base`.

The existing bootstrap imports its baseline into the selected empty schema,
applies every checksummed migration and narrows the gameplay account's grants.
It does not create player/admin accounts or copy another installation's records.
A nonempty, untracked, incompatible or partially migrated schema is refused.
The same completed schema can be rechecked without replaying migrations.

`publish_port` exposes MySQL **only on host loopback**, for administration or SSH
forwarding from another machine. Use a distinct port for each local database;
zero disables host publication. No public MySQL port is opened automatically.
Docker publishing can bypass ordinary host firewall expectations; use the cloud
provider firewall as well. See the official
[Docker Ubuntu installation guidance](https://docs.docker.com/engine/install/ubuntu/)
or [Debian installation guidance](https://docs.docker.com/engine/install/debian/).

### Share another instance on the same machine

Choose `mode: instance` and its `instance_dir`. Setup requires that instance to
be ready on the same release and to own its local database. It provisions a distinct, restricted gameplay account and joins that database's
Docker network; it never copies the root password or creates a second database volume.

Use independent databases for acceptance and maptesting when their changes must
not affect main. Sharing means sharing player progress, records and checkpoint
layouts, not just sharing an SQL process.

### Connect from another machine

> **Switched off until tested.** The wizard does not offer `owner` or `existing`, and a
> plan that uses them (or a published database port) is refused. The code is kept;
> to test it between two machines, set `REMOTE_DATABASE_ENABLED = True` in
> `dev-tools/setup/configuration.py`. The rest of this section describes it.

For an installation managed by this setup, choose `owner`. Supply the database
owner's checkout/instance paths and its administrator SSH connection, including a
**verified known_hosts file**. Source administration uses noninteractive sudo when
needed. The owner must expose MySQL on a loopback port.

Setup provisions distinct gameplay and optional website SQL accounts. It generates
a separate tunnel key and a locked, non-login Linux account on the owner. That
account has no SSH sessions, shell, PTY, agent forwarding or remote forwarding;
its key can forward only to the owner's selected `127.0.0.1` database port.
Installation administration uses the administrator connection, while the persistent
container receives only the new restricted key. Setup validates the effective SSH
policy before reloading SSH. Existing administrator access is not changed.

For a database managed elsewhere, choose `existing` and supply pre-provisioned
restricted SQL credentials plus either SSH or private-network transport. An
external SSH identity must already be dedicated and forwarding-restricted; do not
supply your administrator/root key for a persistent tunnel. The installer pins the
supplied host key and does not blindly trust `ssh-keyscan`. The tunnel has its own
Linux identity, reconnects after failure, and publishes no host port.

Use `private` only for an already-secured private network/VPN. The current native
SQL adapter does not configure verified TLS identity through installer settings;
do not present a public, opportunistically encrypted MySQL endpoint as equivalent
to the pinned SSH path. The setup connection uses the same transport as gameplay.

Joining checks the MySQL version, complete migration ledger and the complete
reviewed runtime grant policy. Use a dedicated gameplay account; broad grants,
roles, privileges on unrelated schemas and missing required permissions are refused.
Generic `existing` connections **never bootstrap, migrate or change grants** on
the shared database. Managed `owner`/local-sharing connections provision only
their new owned client accounts; they do not migrate the shared schema.
Use the owning installation for planned schema upgrades, coordinating all writers.
The supported database version for this beta is MySQL 8.0, matching the tested
runtime; MariaDB and other major versions are not claimed compatible.

## First administrator

A fresh database deliberately gives no privileges to the first player who joins.
After joining privately and identifying your account, use the database owner's
administration console to inspect `playerInformation` / `playerDisplayNames` and
give that verified player the uber permission (bit 0):
`UPDATE playerInformation SET permissions = permissions | 1 WHERE playerID = <id>;`
Then issue that account's admin code in the same console and keep the result private:
`SELECT issueAdminCode(NULL, <id>);`
Reconnect to reload permissions, type `!admin` and enter the code; permissions stay
locked until then (see [admin unlock](../reference/permissions.md#admin-unlock)).
Do not grant the permission based merely on arrival order or an assumed player ID. Grant other permissions in game with `!permissions grant`;
see the [permission table](../reference/permissions.md).

The owner can open the SQL console without putting its password in command arguments:

```sh
sudo docker compose -f /srv/opencj/main-eu/compose.json exec db sh -c \
  'MYSQL_PWD="$(cat "$MYSQL_ROOT_PASSWORD_FILE")" exec mysql -u root "$MYSQL_DATABASE"'
```

Checkpoint editing is disabled in the generated server configuration by default.
Enable it deliberately for an editing instance and retain the existing role checks.
A separate maptesting database avoids publishing experimental layouts into main.

## Migrate the old installation

Choose `migrate` and enter the checkout directory on the **source machine** (the
old server you are copying from). Setup uses its export tools. For a `development`
source, setup derives `<source checkout>/dev-tools`. For an `installed` source,
enter the old server's installation folder containing `installation.json`, for
example `/srv/opencj/main-eu`; this is not its MySQL data folder.

Use SSH for another machine or a local path for the same host. Select:

- **rehearsal**: make a complete independent copy and resume the source afterwards.
  The destination must be private during setup; you can open it later with
  `sudo opencj configure NAME`. This is a real copy, with no ongoing synchronization.
- **cutover**: move service to the destination and leave the selected source game
  and database containers stopped. Their files, containers and volumes are preserved.

On a running source, both choices temporarily stop gameplay and freeze database writes while
capturing the snapshot. The connected-player question accepts **CSV**, such as
`Alice, Bob` (quote names containing commas: `"Alice, Jr", Bob`). Names match
exactly. A blank answer requires an empty server; any unlisted connected player
blocks shutdown. Saved plans keep the existing `allowed_player` string field,
and `export --allow-player` accepts the same CSV format. Update the source
checkout too so its export helper understands multiple names.

### Read-only source access

For an SSH migration the wizard defaults to a dedicated read-only account. Keep two
terminals open, one on the new machine and one logged into the source through your
usual administrator session. Update the OpenCJ checkout on **both machines** first.

1. On the destination, run the usual installer. Confirm the source host fingerprint against
   `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` in your trusted source terminal.
   An interactive retry of an older migration that failed its first SSH access check
   offers to switch to the reader using the saved host pin, source paths and game-file choice.
2. Let `ssh-keygen` create the dedicated identity in the destination instance directory.
   Enter a passphrase at its prompts. Save the passphrase in your password manager.
   If the key needs unlocking, `ssh-add` asks directly in your terminal. Setup uses a
   reachable agent or starts a temporary one for the installation. Automatic retries
   without a terminal require the identity already unlocked in an accessible agent.
3. When the destination asks for the snapshot, copy its complete `migration_share.py publish`
   command into your **source** administrator terminal. Copy the entire block, including
   the backslashes at the ends of its lines. It includes only the public key,
   selected source instance, migration intent, player allowlist and base-game choice.
   A rehearsal resumes the original game after the snapshot. A cutover leaves its game
   and database stopped. Wait for “Snapshot available” before pressing Enter on the destination.
   If the source game is already stopped, it stays offline. The snapshot uses its
   configured startup map. If its database is also stopped, the source helper starts only
   that database, waits for MySQL, dumps the data and stops it again. Rerun the same
   publish command after an interruption. The rented server only reads the published export.
4. For a cutover, the destination restores and verifies the database, then prints an
   `accept` command for the **source** administrator. Run it when ready to commit the move.
   It checks that the selected source containers are stopped. Once accepted, the old
   snapshot cannot automatically resume the source. Press Enter on the destination to
   start gameplay. A rehearsal needs no acceptance step.
5. After success, find **IMPORTANT / Revoke the migration reader key** above the recovery-export prompt.
   Run the printed `revoke` command on the **source**. It withdraws access
   and preserves the snapshot. Source snapshots live under `/var/lib/opencj-migration/`.

For a cutover, “Ready to receive backups” confirms that scheduled uploads can go
to the backup host. The source administrator’s `migration_share.py accept` command
prints “Cutover accepted” and creates `cutover-accepted.json`. The destination waits
for that receipt. Press Enter to check again or type `later` to leave and resume setup.

The locked reader has a forced read-only `rrsync` command for one published directory.
On custom hosts where sshd ignores the reader drop-in, the source helper validates
a copy of the SSH configuration with an Include scoped to that reader. It applies
the change only if the required restrictions take effect. Conflicting settings stop
publication before the snapshot. The reader has no sudo or Docker group membership. The export serves the database, selected assets
and persistent game files. Source administration logs and private reference configuration stay
in the private snapshot. OpenSSH checks the pinned source key on transfers and retries.

### Existing administrator connection

If you explicitly select administrator SSH access, enter the private-key **path on the
destination**. Setup uses an unlocked agent or lets `ssh-add` ask for the key passphrase
at first use. To supply an already-unlocked agent through sudo, use
`sudo --preserve-env=SSH_AUTH_SOCK bash opencj.sh install`. Earlier administrator logins
from your own computer use the private key on **that computer**. Its OpenSSH client
handles the passphrase prompt there.

The administrator mode checks passwordless sudo and then direct access before export.
It needs Docker and filesystem access to the selected source. Older saved explicit sudo
choices and verified `known_hosts` files remain supported.

Setup builds the candidate before maintenance and pre-copies game files, all
installed map binaries and compiled mod assets, and hashes that fixed asset copy
before the outage window. It then checks connected players,
stops only the selected game, refuses other database writers, freezes writes,
exports SQL plus per-table row counts and content digests, and copies persistent
runtime/editor files. The restore must reproduce every digest. FLOAT columns are
compared at the roughly six significant digits that SQL dumps (and scheduled
backups) keep; their last bits can change, which no gameplay value depends on.
Every transferred file is checked against a SHA-256 inventory. rsync resumes
interrupted transfers. Source configuration is retained privately for reference;
the new installation receives fresh credentials and generated configuration.

Rehearsals restore the source's previous read-only settings and active map. A cutover
keeps the source fenced. After restore/schema checks, the destination accepts write
ownership **before starting gameplay**. A later startup/website failure can be
resumed, but must not revive the old database alongside newer destination writes.
Before that ownership transfer, a failed cutover can be resumed or deliberately
cancelled from the source:

```sh
sudo bash opencj.sh resume-source --bundle /path/to/the/recorded/source-bundle
```

For a dedicated reader the source bundle is `/var/lib/opencj-migration/READER/private`,
where `READER` is the account in the printed publish command.

After acceptance, automatic rollback is refused because the destination may have
newer writes. Stop all writers and reconcile those writes before a planned rollback.
Once destination setup has finished successfully, the preserved old development
installation can be started as a separate development environment with its own
database. In the old checkout, run:

```sh
python3 dev-tools/scripts/setup-dev.py
python3 dev-tools/dev.py up
```

Development setup preserves its existing configuration and database; it does not
create an empty replacement. Wait until destination setup has finished before
starting it, because cutover verification requires the old source to remain
stopped. Use `dev.py up` for this separate environment, not `resume-source` after
an accepted cutover. Do not treat the two diverging copies as one production database.

The source bundle path is recorded in the private installation record. Local or
uploaded complete bundles can also be selected with `restore`. An interrupted
**unaccepted candidate import** may be discarded and re-imported only after checking
its owned volume and absence of gameplay resources. Ready databases and operator
changes are never replaced. Pending schema migrations run after an exact restore
check. Source and target must use the supported matching MySQL version.

A migration bundle includes assets and SQL, so allow temporary space on both hosts.
File/transfer preflights reserve at least 2 GiB beyond the incoming copy; source SQL
uses a conservative size estimate. Other workloads can still consume disk, so
monitor free space throughout a large move.
The target's `migration/bundle/game` and `mod` directories are active read-only asset
roots: do not delete its bundle as a generic cleanup step. After acceptance and
independent backups, the old source export can be removed deliberately.

## Linux users and service isolation

Setup creates separate system identities per instance/service: game, database,
website generator, HTTP server and SSH tunnel when present. They have locked
passwords, `/usr/sbin/nologin`, no home directory, no sudo access and no Docker-group
membership. Their UID/GID and ownership marker are recorded and rechecked on retry.
Main, acceptance and map-test therefore do not share a writable runtime identity.

Containers use those non-root identities, drop Linux capabilities, disallow privilege
gain and use read-only root filesystems with limited writable mounts. Game services
see their own runtime, read-only assets and gameplay credentials; they cannot mount
the Docker socket, read administrative database credentials or modify the checkout.
Website SQL privileges are SELECT-only on its maintained table allowlist. Gameplay
uses the reviewed runtime policy; migrations and backup orchestration are separate
administrative operations. Docker administrators remain host administrators.

Use the provider firewall to allow the game ports, the fast-download TCP ports
printed in the summary, administrator SSH and website ports 80/443 when enabled.
MySQL binds only loopback when published; the internal website port binds loopback.
Setup configures the local firewall, offers SSH hardening and obtains website HTTPS
certificates, but cannot change your provider firewall. Restricted service accounts and updates
are part of host security, not a guarantee against every application vulnerability.

## Optional website

Answer yes to use the actual [website project](../../web/README.md) shipped in
`web/`. Select its game instance (automatic when there is only one), its main domain
and any extra domains, and Discord invite. Setup selects a free local port and uses
the selected game server's connection address. Setup applies the complete migrations, including 028, then uses the
maintained website grant helper's table policy to provision a unique account.
The game runtime policy includes the `mapPlays` insert permission.

Website map publishing is independent of game downloads. Enable the website and
select the main server as its database source: only `mapids.inRotation = 1` maps
from that database are published. Maps that leave the pool are removed on the next
website build. Published files are public even if the game has a join password.
Other installed maps remain available through protected game downloads only.

Each installation has private website configuration and a password file; the source
`web/.env` remains untouched. The generator and HTTP container run in a separate
Compose project with their own Linux identities. Only the generator receives the
read-only database credential and installed maps; the HTTP container serves generated
public files. Readiness requires a freshly generated page and a successful HTTP
check. `server-web` is not used.

**HTTPS.** With a domain name, a [Caddy](https://caddyserver.com/) container serves
the site on ports 80/443 and obtains and renews a free Let's Encrypt certificate by
itself. Extra domains (for example `www.opencj.net` next to `opencj.net`) get their own
certificates and redirect permanently to the main domain, so visitors and search
engines see one address. Plain HTTP redirects to HTTPS, except `/usermaps/`: CoD4
clients download maps over plain HTTP only. Change the domains later with
`sudo opencj configure <server>`. Caddy runs unprivileged (host ports 80/443 map to
container ports 8080/8443), read-only and without Linux capabilities; certificates
are kept in the installation's `website/caddy-data/`. Without a domain the site only
listens on `127.0.0.1:8090` (for an SSH tunnel or another proxy).

## Domain names and DNS

Each game server can have an address players connect to (for example
`eu.opencj.net`; blank means the IP address), asked after its game port. Servers
with an address appear in the in-game [server browser](../reference/ui/server-browser.md)
of other servers sharing their database, with the optional location asked next. The website
has a main domain and optional extra domains. Setup reads this machine's public
addresses from its own network interfaces (behind a router it asks for the public
IPv4 address and you forward the ports), then prints the records to create at your
domain provider:

```text
  opencj.net                       A     203.0.113.10                            (website)
  www.opencj.net                   A     203.0.113.10                            (website, redirects to opencj.net)
  eu.opencj.net                    A     203.0.113.10                            (game server main-eu)
```

AAAA (IPv6) records are listed as optional when the machine has a public IPv6
address. Before the website starts, setup checks the website names and waits
(`check` / `continue`): certificates are issued only once every website name points
here, and a wrong AAAA record breaks them even when A is right. Choosing `continue`
is safe; Caddy fetches the certificate by itself once DNS is right. Game server
names are checked and reported only. Setup uses the system DNS resolver. Flushing its cache with `resolvectl` is optional. `sudo opencj dns` prints the records and their
current state at any time; `configure` prints them after a name changes.

If your domain uses a DNS proxy such as Cloudflare, set these records to **DNS only**
(grey cloud): the proxy does not carry game traffic, and the check would see the
proxy's addresses instead of this machine.

## Maps and map downloads

All servers on a machine read one shared, read-only copy of the game files, maps and
compiled mod files in `/srv/opencj/assets/`. A migration moves its verified files
there; a copy such as acceptance uses the same folder instead of a second 16 GiB copy.

```sh
sudo opencj maps add /path/to/mp_newmap      # a folder, archive or https:// URL (+ --sha256)
sudo opencj maps list
```

`maps add` accepts only `<map>.ff`, `<map>_load.ff` and `.iwd` files, stages them next
to the live folder and swaps them in at once. Servers load a new map on the next map
change; offering it on a server is done through that server's map pool in the game.

Every new server gets **automatic fast HTTP downloads while joining**, including
private acceptance and map-test servers. No download-mode question is needed and
the website is optional. Setup chooses a free TCP port starting at 8081 for each
server and prints it in the summary. Allow these ports in your provider firewall;
the local firewall is configured when enabled. The game normally listens on all
interfaces (`0.0.0.0`); advanced JSON plans can select a particular `bind_ip`.

The game issues a signed link only after connection admission and, on a private
server, actual join-password validation. Both HTTP and direct game-protocol fallback
allow only the current map directory and permitted OpenCJ mod files. Knowing a
private map's filename or another server's URL does not authorize a download.
A locked Linux user runs each HTTP service, with read-only assets and no database
credentials or database network access.

Links use HMAC-SHA256 and are bound to one file, the requesting IP and a 15-minute
expiry. They support retries and byte ranges. New requests after expiry are refused;
already-running transfers may complete. Changing the join password through
`opencj configure` rotates the signing key when applied and restarts downloads along
with the game. A map change stops new tickets for the old map; previously issued
links remain valid until expiry. Players behind the same NAT share an IP, and an
authorized player can retain or redistribute downloaded files. CoD4 compatibility
requires plain HTTP here; this is access control, not encrypted transport.

The website independently publishes only its selected database's pool. Playing a
map outside that pool does not add it to the website. A private server reports its
map as `Hidden` to unauthenticated browser/query requests.

Existing saved installations retain their old download settings. `sudo opencj
configure NAME` offers an explicit upgrade to protected fast downloads; rerunning
setup alone does not silently change an existing server's download policy. This
opt-in refuses older installed engine binaries that cannot enforce signed downloads;
those need a supporting release upgrade first.

## Discord chat bridge

A password-protected server keeps its entire game bridge silent, including chat,
presence, moderation and status announcements. You can save the bot and channel settings
before launch. Apply public access with `sudo opencj configure NAME` to activate the
configured bridge. Applying a join password again stops it before the game restarts.
The watchdog and `opencj status` check the bridge only while it is active. The host
monitoring webhook is configured separately.

Per server, the wizard offers the Discord bridge from `discord-integration/` (default
yes for `main-*` servers) and lists these steps with links:

1. Create an application and its bot in the
   [developer portal](https://discord.com/developers/applications)
   ([step by step](https://docs.discord.com/developers/quick-start/getting-started)).
2. On the Bot page, switch on *Message Content Intent*: the bridge reads chat
   messages ([Discord docs](https://docs.discord.com/developers/events/gateway#message-content-intent)).
3. Invite the bot to your Discord server with permission to view the channel and send
   messages.
4. Switch on Developer Mode in Discord and copy the server and channel IDs
   ([how](https://support.discord.com/hc/en-us/articles/206346498)).
5. Bot page > Reset Token, and copy the token (shown once).

Then enter the server (guild) ID, the channel ID and the bot token
(entered hidden, stored only in the root-only installation record and the bridge's
private configuration). Optionally enter a private channel for moderation messages
(kicks, bans, mutes, permission and name changes); several servers may share it, and
each message starts with the server's name. Without one, these are not posted.
`main` and `main-*` servers with public access also announce in their chat channel when they go offline
and come back online; other servers do not. The bridge runs as its own Linux user; it
and the game share only a private socket folder.

Bridges stay apart by construction: a bridge reads only the event socket of its own
server (each server has its own socket folder), it reads no database, and it accepts
Discord messages only from its configured Discord server and channel. Setup refuses
two bridges with the same channel on one machine, so acceptance or map-test chat can
never appear in main's channel. It also refuses a moderation channel that is any
server's chat channel. One bot token may serve several servers, each in its
own channel. A wrong token makes only the bridge restart; the game is
not affected, and the watchdog reports it.

## Scheduled backups, pruning and security updates

For each owned database the wizard asks about nightly backups: **yes for main/main-*
instances, no for others**. Shared clients use the database owner's schedule.
Defaults are 03:30 Europe/Amsterdam, up to seven encrypted, compressed SQL snapshots, a **2 GiB
combined storage limit** and **2 GiB minimum free space**. All are configurable.

**Encryption and recovery key.** SQL contains player records, addresses and the
hashes of login tokens and admin codes, even though service/configuration passwords
are excluded. Since migration 034 a snapshot no longer holds working login tokens;
snapshots made before it still do. Every
scheduled snapshot is streamed through gzip and GnuPG public-key encryption into
`automatic-backups/YYYYMMDDTHHMMSSZ.sql.gz.gpg`. No plaintext SQL copy is staged.
The same ciphertext is uploaded off-site; neither nightly jobs nor the receiver
need the private key or its password.

When enabling backups, setup asks for an existing exported GnuPG **public** key,
or generates a new key when you press Enter. For a first installation without an existing GnuPG
backup key pair, press Enter. Save a random password of
at least 20 characters in your password manager and enter it twice, hidden.
Setup verifies the protected key by a decryption round trip. This is a one-time
backup-key password, separate from each manual recovery-export password.
The generated `backup-encryption/` folder contains:

- `recipient.asc` and `key.json`: the public key and pinned fingerprint used nightly;
- `private-key.asc`: the password-protected private key; save it as a vault
  attachment or another off-machine copy, and retain its password in your vault;
- `README.txt`: decryption and restore instructions, with the fingerprint.

The private key is included in the next encrypted configuration recovery export
if still present. After verifying an off-machine key copy, you may remove
`private-key.asc` from the game host; nightly backups continue with only the public
key. Never store its password on the host. Losing the private key or password makes
its backups unrecoverable. Keep older keys while their backups still exist.
For unattended plans, set `backups.recipient_file` to an existing public-key file;
setup copies and pins it. A missing, invalid or replaced recipient fails closed
before dumping/pruning; it never falls back to plaintext or silently replaces a key.
This uses standard [GnuPG public-key encryption](https://www.gnupg.org/documentation/manuals/gnupg/Operational-GPG-Commands.html).

On upgrade, rerun setup/configure interactively to provision the key before the
next scheduled job. Existing retained local `.sql.gz` files are encrypted on the
next job, preserving originals until encrypted publication succeeds. A conversion
receipt resumes interruption safely. Conversion needs room for both copies within
the configured storage/free-space limits; if it cannot fit, increase the budget
or deliberately retire older copies first. Off-site upload refuses plaintext.
Already-uploaded plaintext history remains on the write-only receiver; convert or
retire it there separately. Removing a plaintext file is not secure disk erasure.
Update the receiver checkout before new `.gpg` uploads so retention recognizes them;
retention still recognizes old `.sql.gz` history. No decryption key belongs on the
receiver.

**Off-site copies.** The wizard can also copy each night's backups to another machine
(default yes for `main-*`). It shows that machine's SSH host-key fingerprint for you to
confirm, creates a dedicated upload key and prints one command to run on the receiver,
from its own opencj-core checkout:

```sh
sudo bash opencj.sh backup-receiver --name main-eu --key 'ssh-ed25519 AAAA... opencj-main-eu-...-offsite'
```

On hosts with a custom SSH configuration, setup validates an Include for this
upload account if SSH has not loaded its policy. If setup stopped at that check,
rerun the same command with the original name, key, directory and capacity. It
reuses the mounted backup filesystem and existing files.

The receiver gets a locked account without shell whose key may only *write* files
into `/srv/opencj-offsite/<name>/` (rsync's `rrsync -wo`). Every hour the receiver
moves finished uploads into `/srv/opencj-offsite/.kept/<name>/`, which only root can
open, so a compromised game server can neither read, change nor delete earlier copies.
Uploads dated in the future (which retention would otherwise keep as "newest") are
deleted, a second upload with an existing name is ignored, and both are reported to
the alert channel. Each night the game server sends only the backups it has not sent
before. The receiver keeps every backup for 14 days, one
per week for 8 weeks and one per month for a year, within **50 GiB for all senders
together** (`--max-gib`). Setup preallocates a dedicated ext4 backing file of that
size and mounts it with `nodev,nosuid,noexec`; filesystem metadata and reserved
blocks reduce usable backup space slightly. All incoming files, partial uploads and
kept copies share this hard capacity. The host must have that space plus a 2 GiB
reserve; choose a smaller `--max-gib` on a small disk. Repeated setup requires the
same capacity and owned mount. Cleanup refuses to run if that mount is missing.

Retention removes the oldest eligible backups first and preserves each sender's
newest seven. If those fill the filesystem, new uploads fail visibly while previous
copies remain intact. Abandoned hidden rsync partials are removed after two days.
Existing nonempty receiver directories are preserved: use a new empty directory
for bounded storage, verify a received backup there, and retain the old copies until
you deliberately retire them. The receiver needs systemd and ext4 tools, but no Docker.

**Pruning abandoned runs.** Saves accumulate quickly with many active players. Each
night (04:15) the database owner deletes **unfinished** runs nobody has played for the
chosen number of months (default 6; 0 disables), together with their saves, checkpoint
times, labels and unfinished demos. Finished runs are never touched, so leaderboards,
records, challenge completions and demos stay exactly as they are; runs with winning or
published demos are skipped too. Deletion happens in small batches, each rechecked
under a lock, so a player resuming a run at that moment keeps it. The result is in
`last-prune.json`.

The root-owned systemd backup service streams a transaction-consistent SQL dump,
including demo tables, routines, triggers and events. It has bounded time, memory
and disk use. Partial dumps never replace completed backups. Retention removes only
its own oldest backups and preserves the newest successful backup if a new one fails.
If one snapshot plus the last good snapshot cannot fit the configured budget, backup
fails visibly instead of consuming the disk; increase the budget or arrange remote
storage. Check the service journal and `last-backup.json` for successful completion.
Local copies alone do not protect against loss of the machine.

Scheduled SQL snapshots are in `automatic-backups/`. They exclude runtime files,
configuration and map assets; use the full migration export for relocation and the
manual verified backup below for SQL plus runtime/configuration recovery. Periodically
restore a backup into a disposable database. A successful dump is not a restore test.

The host wizard separately offers **host security updates** (default yes), at
**05:00 Europe/Amsterdam**, with package metadata refreshed 15 minutes earlier.
Explicit timezone scheduling follows daylight saving without changing the host's
timezone. Missed timers do not unexpectedly run maintenance immediately at boot.
Updates can restart affected services. Automatic reboot (default **yes**) happens only
when an update requires it, at a 05:30 check that skips while APT jobs are active. All
OpenCJ services start again by themselves after a reboot.

Only the selected distribution's security origins are enabled by this policy.
On Debian this selects `Debian-Security` rather than ordinary release or third-party
updates. Pinned Docker images,
OpenCJ releases and other third-party packages need their own reviewed upgrade
procedure; unattended host updates do not rebuild containers. This configuration
uses [unattended-upgrades](https://wiki.debian.org/UnattendedUpgrades)
and timezone-aware [systemd timers](https://www.freedesktop.org/software/systemd/man/latest/systemd.time.html).

Ubuntu's reboot check uses `/run/reboot-required`. Debian also checks pending kernel
upgrades with `needrestart` in batch mode because that marker is not always supplied.
The check itself never restarts services. An unknown/failed kernel probe fails the
reboot unit visibly instead of guessing; inspect `journalctl -u opencj-security-reboot`.
The scheduled reboot remains optional and runs only when required.

## Firewall and SSH

The wizard configures `ufw` (default yes): all incoming connections are refused except
SSH, the game ports, each fast-download TCP port and, with a website domain, 80/443. SSH is rate-limited: an address
opening 6 or more connections within 30 seconds waits 30 seconds (scripts that open
many SSH sessions should reuse one connection). The SSH port is
read from the running SSH server and allowed before the firewall is switched on.
Docker publishes container ports with its own rules, which `ufw` does not filter;
setup therefore publishes only the selected game/download ports and website 80/443 publicly and binds the
database and local website port to `127.0.0.1`.

**Personal administrator.** When setup runs as root, it offers (default yes) to
create a personal administrator account and switch root login off. It asks for the
name, runs `passwd` so you type the password yourself (hidden, typed twice, never seen
or stored by setup), adds the account to the `sudo` group and, if you agree, copies
root's SSH keys to it. It then waits for a key login by that account and for a
successful `sudo true` by it in the journal; only then is `PermitRootLogin no` written.
When invoked directly with `sudo` by an existing personal administrator, setup
offers to keep that account and disable root SSH login too (default no), using
the same key-login and sudo proof. Running setup again checks the same proof
before root stays locked. A plan file sets
this with `"admin_account": "NAME", "root_login": false` under `ssh_hardening`; the
account must already exist and have logged in with its key and used sudo.

**Idle shell logout.** Setup asks how long an unattended SSH Bash prompt may wait
(default **60 minutes**, enabled; enter **0** to disable). The setting is
`ssh_hardening.idle_minutes` in a host plan. It applies to new interactive SSH login
shells using Bash, through a managed `/etc/profile.d/` file. It does not impose a
maximum connection lifetime or a network inactivity timeout. Foreground commands,
including setup, editors, SteamCMD and database migration, can continue running.
The timer is not exported into child scripts. Existing sessions keep their previous
setting until they log out. This is a convenience safeguard for an unattended
prompt; it does not cover every shell, terminal multiplexer or background job.
It is not a substitute for locking your own computer.

SSH hardening always switches password logins off. When the administrator running
setup (the `sudo` user, or root) has no SSH key yet, setup prints how to create one
and copy the selected `.pub` file (`ssh-copy-id -i` on Linux/macOS or `Get-Content -LiteralPath`
on PowerShell). Test the login with the matching private key. Setup waits for the journal
to show a successful public-key login by the administrator. An unattended (`--plan`) run without such a
login stops before changing anything. It also offers fail2ban (bans addresses that
keep failing, default yes) and an optional port change. Changing the port mostly
reduces log noise from scanners. It is done in two steps: SSH first listens on both
ports. It prints a test command with the server IP when available. You can use the
same hostname you normally use for SSH. Log in on the new port from a second terminal.
Setup closes the old port only after it sees that connection. Otherwise both ports stay open. The port change is
interactive and is skipped in unattended (`--plan`) runs.

## Watchdog, crash alerts and housekeeping

Docker restarts a crashed service immediately (`unless-stopped`). Every 2 minutes a
watchdog also:

- restarts a game server that stopped answering (3 failed healthchecks in a row);
- reports a crash with its exit code and the last 40 log lines (player IP addresses
  and this server's passwords are masked);
- reports a stopped server, a Discord/GeoIP service that keeps stopping, and less than
  5 GiB free disk space (each at most every 6 hours).

A machine cannot report its own outage, so another machine (normally the external
backup server) can check it from outside: `sudo bash opencj.sh monitor --name NAME
--target game:HOST:PORT --target web:https://NAME/` installs a check every 2 minutes
(a game info query and an HTTPS request) that posts DOWN after 3 failures in a row,
repeats every 6 hours, and posts RECOVERED. `sudo opencj alerts` on the game host
prints this command with the right targets. It needs only Python, not Docker.

Any failing scheduled job (backup, off-site copy, pruning, housekeeping) is reported
too. Alerts about a server with a join password, or that is not public, stay in the
journal and never reach Discord; machine-wide alerts (disk space, failed jobs) do the same
while every server on the machine is hidden. A clean shutdown (exit code 0) that Docker
restarts is reported as such, not as a crash. too. Alerts go to a Discord webhook if you entered one (create it in a private channel
that only administrators can read:
[Discord: Intro to Webhooks](https://support.discord.com/hc/en-us/articles/228383668))
and always to the system journal
(`journalctl -u 'opencj-*'`).

Each Sunday, housekeeping removes old release images of this machine's servers once no
container uses them, Docker build cache older than a week, the APT package cache, the
migration copy 30 days after a successful migration and replaced runtime folders 30 days
after a `refresh`. It also moves the engine's game log (`games_mp.log`, with player
names, GUIDs and chat; OpenCJ never reads it) into a compressed copy in the root-only
`game-logs` folder of the installation, empties it in place, and deletes copies older
than 4 weeks.

## Change, upgrade and refresh

```sh
sudo opencj add-server         # add another server to this machine
sudo opencj configure map-test # name, public/private, slots, port, on demand, map, downloads, Discord
sudo opencj start map-test     # switch an on-demand server on; stop switches it off
sudo opencj restart main       # fully restart a running server and load the map it had
sudo bash opencj.sh upgrade            # from the new release's checkout (or a newer commit): this machine's servers
sudo bash opencj.sh upgrade acceptance # the same, but only acceptance's database group
sudo opencj refresh acceptance # replace acceptance's data with a fresh copy of main
```

`configure` refuses operator edits to generated files and shows current values as
defaults. Before applying, it displays the authoritative connected-player count and
active map, then asks whether to restart now (default no). An unreadable console
status cannot be mistaken for zero players. Declining saves private pending settings
without changing the running configuration, firewall or jobs. `sudo opencj start NAME`
applies those pending settings, asking again if the server is running; alternatively
rerun `configure`. A plain Docker restart does not apply staged choices.

An accepted change explicitly recreates the game and enabled optional services,
checks the configuration mounted in the new game container and restores the prior
active map when its assets remain available. If the previous map is gone, the
configured start map remains active. If players arrive before map restoration,
setup reports the incomplete restoration instead of switching their map. Servers
that were intentionally off return to that state. Making a server private generates
a new join password. RCON passwords are at most 28 characters, the longest the CoD4
client's `rcon login` accepts; `configure` asks again for a longer current one. Interrupted file replacement is journaled so retries can finish
while still refusing intervening operator edits.

`upgrade` also rebuilds servers whose recorded source commit differs from the checkout,
so a newer commit of the same release (for example a fix after `git pull`) reaches
the game without a version bump; servers already on that commit are left alone.
`sudo opencj status` shows each server's source commit. `upgrade` runs from the new release checkout and accepts an intact older migration
history. It coordinates each database owner with every managed local server sharing
that database. All writers stop, their active maps are recorded, and MySQL's
persistent read-only setting blocks runtime writes. A full recovery backup is taken
in `upgrade-backups/` before schema changes. The new release is built, migrations are
applied and all separate game/website grants are refreshed before services resume.
This maintenance window includes building the release. Previously stopped services
stay stopped; running servers return to their captured maps where available.

`upgrade` does not build or replace the compiled client files (`mod.ff` and the
OpenCJ IWD) in the shared asset folder. When a release changes `client-mod/`,
build them from the same commit as described in
[Deploy client assets](../operations/client-assets.md) and install them with
`sudo opencj client-mod install --mod-ff FILE --iwd FILE`; otherwise players keep
the previous menus and images. That command keeps the previous pair in a
`mod-before-<time>` folder beside the asset folder and fully restarts each running
server, because a server offers players the `mod.ff` size it read when it
started. It asks before disconnecting players; a server it could not restart is
named, and `sudo opencj status` keeps warning until it is restarted.

A failed database operation remains stopped and fenced, including across reboots;
fix the reported problem and rerun the same command. The watchdog, scheduled backup
and pruning jobs respect this state. A partially applied migration still requires
inspection or restoration; it is never silently replayed. Setup does not automatically
start an old release against uncertain database state.

`sudo opencj restore NAME /path/to/backup.sql.gz` validates and fully decompresses the
archive into a bounded private temporary file before stopping services or replacing
SQL. It stops all managed writers sharing that database, preserves one original-state
safety backup across retries, checks SQL import errors, applies current migrations and
verifies the installation before resuming. Temporary SQL needs up to 50 GiB and leaves
2 GiB free. A changed backup is refused during an unfinished restore. If only service activation
fails after verification, retrying resumes activation without re-importing the data. Keep scheduled
SQL backups separate from full migration exports: they do not contain runtime drafts
or game assets.

`refresh` works for servers created as a copy (for example acceptance from main). The
source pauses for a consistent snapshot, and the refresh is refused
while players are connected to it. The copy's database, saves and checkpoint drafts
are replaced; its previous runtime folder is kept for 30 days. All local servers
sharing the target database pause together. An interrupted refresh reuses its original
snapshot and keeps one original runtime recovery folder, so a retry cannot mix
SQL from one snapshot with drafts from another.

### Try a release on one server first

To test a new release on one server, for example `acceptance`, while `main-de` keeps
running the current release, check out the new release in a second directory the same
way as for the first installation (for example `/opt/opencj-core-acceptance`) and
upgrade only that server from there:

```sh
sudo bash /opt/opencj-core-acceptance/opencj.sh upgrade acceptance
```

`upgrade NAME` upgrades that server and every server sharing its database, also to a
newer commit of the same release. When other
servers share it, it lists them and asks first; `--yes` skips that question and the
one about connected players. It uses the same fencing, backup, resumable stages and
map restoration as a full upgrade; rerun the same command after a failure. Servers
with another database keep their release and keep running. The watchdog, weekly
housekeeping and `sudo opencj` stay on the checkout that installed or last upgraded
the whole machine. The upgraded group's backup and pruning jobs use the new checkout,
because they must match its database schema.

While releases differ, run each server's commands from the checkout of its release:

```sh
sudo bash /opt/opencj-core-acceptance/opencj.sh configure acceptance  # also start, stop, refresh, restore
sudo opencj configure main-de
```

A command from the other checkout is refused before it changes anything and names
the checkout to use. `sudo opencj status` lists every server with its release.
`refresh acceptance` from the acceptance checkout copies main-de's data and applies the
newer migrations to the copy. `install` and `add-server` run only from the checkout
that `sudo opencj` uses: they recheck that release's servers and skip the others.

When the release is accepted, update the main checkout to it and run
`sudo bash opencj.sh upgrade` there. That upgrades the remaining servers; acceptance,
already on that release, moves back to the main checkout's jobs. A plain `upgrade`
never moves a server that `upgrade NAME` put on a different release from another
checkout, because that release may be newer than its own. It names such servers
instead; move one with `upgrade NAME` from the checkout that should manage it. Remove
the second checkout once a plain `upgrade` no longer reports servers on it.

Releases before this command do not know about staged servers. On such a main
checkout, `sudo opencj install` stops at acceptance without changing it, and a plain
`upgrade` from it would try to move acceptance back to the older release: do not run
it while acceptance runs a newer one.

## Credentials and encrypted recovery

Each completed instance offers an encrypted recovery export (default **yes**).
Create a vault entry named **OpenCJ INSTANCE — recovery export**. Generate a new random
password of at least 20 characters for this export. Enter that password twice to confirm.
It opens this export’s configuration, credentials and any included database. If you
enabled nightly backups, keep their private key and its password in a separate
**OpenCJ INSTANCE — nightly backup key** entry. Keep the password and location of each
recovery export you retain. Setup never saves this
password or passes it in command arguments/environment variables. Unattended
setup prints the follow-up command without prompting. Declining records the
choice; export failures leave the ready installation running and can be retried.
An unchanged completed handoff is not repeated on every setup check.

Create or refresh an export at any time:

```sh
sudo opencj recovery main-eu
# A nondefault installation or destination:
sudo opencj recovery main-eu --instance-dir /srv/custom/main-eu --output /srv/recovery/export-001
```

The destination parent must exist; the command refuses an existing destination.
By default, a new timestamped directory is created under the instance's
`recovery-exports/`. Only a directory with `COMPLETE.json` is a finished export.
It contains:

- `configuration.tar.gz.gpg`: installation records, service credentials, website
  configuration, the protected automatic-backup key when present, and persistent runtime
  files, including checkpoint drafts;
- `database.sql.gz.gpg`: a transaction-consistent application database dump for
  a database-owning instance, including routines, triggers and events;
- `SHA256SUMS`, decryption/recovery instructions and a password-manager checklist
  containing file locations rather than secret values.

A shared-database client export identifies that SQL is omitted: export its owner
as well. For an on-demand instance, only its existing database is temporarily
started for the dump and returned to its prior stopped state; the game stays off.
Exports are serialized with that instance's other managed operations.

The command streams directly through GnuPG AES-256 encryption with salted,
iterated password derivation, then fully decrypts each stream to discard to
verify its password and integrity. No additional plaintext SQL dump or archive
is written. The password reaches GnuPG through a private pipe; its symmetric
password cache is disabled and its temporary state is removed. GnuPG is installed
by the host setup. Encryption failure, disk exhaustion or interruption
never replaces an earlier completed export; ordinary failures remove only that
attempt's output. A forcibly killed process can leave an incomplete directory;
keep prior complete exports and use a new destination on retry.

To see the vault checklist and download instructions again, run:

```sh
sudo opencj recovery main-eu --guide
```

The guide prints commands you can run in your private SSH terminal. For the **nightly
backup key**, copy the entire protected private key, including the BEGIN and END lines,
into a secure note beside its password. If you supplied your own public key, keep its
original private key. For the **recovery export**, save the password and the location of
the downloaded archive. Optionally use the printed RCON and join-password commands for
everyday access to the game. Keep your own SSH key and sudo password in their usual place.

The encrypted configuration includes the instance’s configured SQL credentials,
backup upload key, and supplied CoD4x and Discord credentials. For direct SQL
administration, the database owner’s root password is in its
`secrets/root-password` file. A shared client’s export contains its own credentials.

After a successful export, setup prints a command to paste into a second SSH terminal
signed in as your regular administrator. It packages the verified export into a new
owner-only `.tar` file in your home directory. Download the printed file using SFTP with
your usual SSH host, port, username and key. Extract the archive on your computer and
run `sha256sum -c SHA256SUMS` in the extracted directory to check the download. Keep
the separate password in your vault. The server cannot confirm the off-machine copy.
Manual exports and download copies use disk space until you remove them.

To inspect/recover on a trusted machine with GnuPG, verify `SHA256SUMS`, decrypt
with `gpg --output configuration.tar.gz --decrypt configuration.tar.gz.gpg`,
and extract into a private empty directory. Decrypt SQL separately with
`gpg --output database.sql.gz --decrypt database.sql.gz.gpg`. Wait for a successful
GnuPG result before using either output; failed decryption may leave partial data.
The included `README.txt` explains reconstruction and the existing `opencj restore`
command. Treat recovered installation/Compose identities as reference on a new
machine; let fresh setup create its own users, projects and restricted SQL grants.
Restore the original player IDs together with their draft files.

Game/mod/usermap binaries, Docker volumes/images and host OS/SSH/alert settings
are excluded. Keep map/mod assets through migration or separate backups and retain
host access in your vault. SQL and runtime files are copied separately, not as
one atomic gameplay snapshot. Exports verify decryption, not a database restore;
periodically rehearse recovery on a disposable installation. Scheduled SQL backups
remain separate: they include player login UIDs, but exclude service credentials,
configuration and checkpoint drafts. They use the automatic-backup public key
described above. Manual operational safety copies in `upgrade-backups/` retain
their existing restricted plaintext format; they are not scheduled off-site copies.

### Why running services still use secret files

The installed secret files are plaintext with owner-only permissions, mounted
read-only only into the containers that need them. Root and Docker administrators
can read them. The game has its own restricted SQL account; it cannot read the
root database password or the website's separate account. Ordinary Docker Compose
file secrets are bind mounts, not encrypted storage; see the
[Docker secret documentation](https://docs.docker.com/compose/how-tos/use-secrets/).

Encrypting these files with a key stored beside them does not protect against
root compromise. Full-disk encryption can protect an offline disk but needs an
unlock/reboot plan. An external secret manager can limit and audit retrieval,
but introduces an external identity/service dependency and cannot conceal a secret
from an already compromised process while that process uses it. This beta retains
restricted service files and protects exported copies with a password held elsewhere.


## Verify, operate and recover

The installation directory contains private `installation.json`, `compose.json`,
`server.cfg`, `runtime.json`, `secrets/`, `join-password`, `rcon-password` and
persistent `runtime/`. Secret files are owner-only. Keep the join and administration
files private; setup prints their locations, not their values. The final
[credentials and recovery step](#credentials-and-encrypted-recovery) explains
what to save and offers an encrypted export.

```sh
sudo opencj install --instance-dir /srv/opencj/main-eu --check
sudo opencj install --instance-dir /srv/opencj/main-eu --backup
```

`--check` verifies schema, grants, release image and the engine's actual UDP
`getstatus` healthcheck. A repeat setup on a ready instance performs these checks
without restarting it. Operator edits are preserved and reported instead of
being overwritten. Keep the installation record and generated Compose file
together; do not copy another instance's volume or project identifiers into them.

`--backup` reuses the existing backup tool, including an isolated restore check.
It saves the owning local database, configuration and checkpoint/runtime files
under `backups/`. Shared databases must be backed up from their owner. Runtime
files and the SQL snapshot are not one atomic transaction. External game/mod
assets and database user grants are not included. Manual verified backups under `backups/` are separate from the bounded scheduled
SQL backups and are not automatically pruned. Include an off-machine copy in your
recovery plan. Website configuration is included when enabled.

For explicit service operations, use the generated project:

```sh
sudo docker compose -f /srv/opencj/main-eu/compose.json ps
sudo docker compose -f /srv/opencj/main-eu/compose.json logs --tail 100 server
sudo docker compose -f /srv/opencj/main-eu/compose.json up -d --wait
```

Services restart after process/container exits and host reboots (`unless-stopped`);
the watchdog restarts hung game servers. Docker logs rotate at 10 MiB with three files
per service. Before deliberate restarts on rented servers, check players under
the operator's maintenance policy. Development servers have no player-check or
occupancy gate. Capture and restore the previous map in either case.

Failed setup retains its owned data and private diagnostic files. A subsequent
run without `--config` resumes unfinished stages using the original identities.
It discards temporary failed extraction files and may reset only an owned,
unaccepted restore candidate as described above. Existing schema migration
ledger conflicts still require deliberate inspection. The external database volume survives
normal Compose teardown, including `down --volumes`.

Rerunning setup never upgrades a ready installation; use `opencj.sh upgrade` (from the new release checkout). Never
attach a newer schema to an older release just by editing the recorded version.

## Verification and remaining beta work

Run the maintained installation test with explicitly supplied licensed assets:

```sh
sudo python3 -B dev-tools/tests/run-server-setup.py --game-dir GAME_DIR --mod-dir MOD_DIR
```

It creates separate installations and synthetic databases, exercises repeated
setup, database isolation/sharing, SSH forwarding and the shipped website,
and removes its owned resources. See the [test guide](../development/testing.md).
This does not provision an actual rented VM, connect a human game client or prove
24/7 performance. Apply the [beta readiness review](../operations/beta-readiness.md)
before opening a public server.
