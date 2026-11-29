# Server browser

The Escape menu's **Servers** button opens a list of OpenCJ servers that share
this server's database: up to ten rows with name, country flag, map and players.
Select a row and press **Join**; **Refresh** reads the list again.

## How servers appear

Each server keeps one row in `gameServers` (migration 031) up to date:

- It writes the row at map start, then every 60 seconds, and at most every
  10 seconds after players join or leave. The write is the same each time, so a
  lost reply needs no recovery.
- The browser lists rows refreshed in the last 180 seconds. A stopped or crashed
  server therefore drops out within three minutes without any cleanup.
- A server with a join password (`g_password`) keeps its row but marks it
  unlisted; it never appears in any browser.
- Setup fills `opencj_server_id` and `opencj_server_address` automatically.
  Installed servers use their instance name as the ID; development servers use
  their Compose project name (long names get a bounded, distinct suffix).
- The address uses the chosen DNS name or IPv4 address and published game port.
  Without an explicit host, setup uses the concrete bind IP or the host's default
  IPv4 route for `0.0.0.0`. A host plan's supplied `public_ipv4` takes precedence
  over route detection for wildcard binds. Automatic selection is saved for retries.
  Behind NAT, supply the public hostname/IP if players connect from outside the LAN.
- `opencj_server_location` is an optional two-letter country code, such as `NL`,
  collected by the production setup wizard. The browser uses the scoreboard flag
  atlas; blank or unknown codes show a question mark. It is not inferred from IP
  addresses. Development setup accepts `--server-country NL`; an existing server
  can set the cvar in its private configuration for the next map start. Old free-text
  locations must be changed to country codes to display their flags.

Servers with their own database do not see each other.

## Safety

Rows come from other servers, so the browsing server checks them before use:
addresses may only contain letters, digits, `.`, `-` and `:` (rows with anything
else are not offered), and quotes, backslashes, semicolons and line breaks are
removed from shown text. Pressing Join sends the client a `connect` command only
for the selected, already validated row; the client never builds a command itself.
The current server is marked "(this server)" and is not joined again.

## Load

One small row write per server per minute, plus at most one per 10 seconds while
players join or leave, and one bounded read (ten rows) when someone opens or
refreshes the browser.

## Implementation

- `server-gsc/opencj/serverlist.gsc`: publishing, reading, validation and join.
- `client-mod/cod4/ui_mp/scriptmenus/opencj_servers.menu`: the popup; it needs a
  matching compiled `mod.ff`.
- `server-db/migrations/031-game-servers.sql` and the gameplay grant in
  `server-db/tools/runtime_access.py`.
- Test: `dev-tools/tests/server-list.gsc` (focused GSC fixtures).

