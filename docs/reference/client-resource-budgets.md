# CoD4x client resource budgets

Scope: **CoD4x clients only**. Stock CoD4 and CoD2 are not covered.
Follow the [resource review rule](../../.github/instructions/client-resources.instructions.md)
for substantial resource-affecting work.

This page maintains reusable limits and source-derived usage. The installation's
[private current report](../../dev-tools/local/client-resource-budget/current.md)
contains its compiled/map inventory, percentages, headroom, evidence and open
measurements. That ignored file must be refreshed alongside this reference;
a fresh checkout must create its own report, not interpret its absence as spare
capacity. Do not publish raw installation inventories.

## What the figures mean

The reviewed client reference is
[CoD4x source revision 17182c7](https://github.com/callofduty4x/CoD4x_Client_pub/tree/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2).
Local server references were checked against pinned engine `ed91554`;
source usage against core `0325799` on 2026-11-27. These are baselines to
refresh, not assertions about every installed CoD4x binary.

There are different budgets for loaded assets, script precache/configstring
indices, visible HUDs, and memory. A material file is not a script shader
registration; a menu file can contain many menu definitions. A successful
server load is not a client resource test.

A count from source or an offline fastfile is an **inventory estimate**. A
runtime high-water mark is a **measurement for the exercised workload**.
Neither is a universal worst-case bound without complete coverage. Record
unknown totals explicitly. The current audit does not establish an exact
client runtime worst case for every map, setting, player count and transition.

## Resident models and visible objects

The model asset pool concerns model definitions resident at the same time.
A hundred objects using one model do not require a hundred distinct model
assets. Conversely, a model can remain loaded while it is off screen or unused.
The engine's fastfile loader registers serialized model definitions when it
loads the zone; it does not wait for each model to become visible. The inspected
loader implementation is in the pinned engine's `db_load.cpp`,
`asmsource/_db_load.asm` and `asmsource/_db_registry.asm`; the public client
source delegates the underlying loader to the original game binary.

Count base/global zones, the mod and one active map together, with their actual
lifetimes. Do not sum every installed map. The largest installed-map inventory
is a candidate to validate, not necessarily a map in the normal rotation and
not a measured client peak. Models can stay resident even when no player is
using the corresponding weapon or looking at the corresponding prop.

## Asset database pools

Counts below are nominal usable asset headers; do not subtract a sentinel.
They come from the client's
[XAssetsInitStdCount and allocation code](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/xassets.c#L240).
Base game, mod, map, retained overrides and runtime defaults share these pools.

| Asset pool | Default capacity |
| --- | ---: |
| Model pieces | 64 |
| Physics presets | 64 |
| Animation parts | 4,096 |
| Models | 1,000 |
| Materials | 2,048 |
| Technique sets | 1,024 |
| Images | 2,400 |
| Sound alias lists | 16,000 |
| Sound curves | 64 |
| Loaded sounds | 1,200 |
| Light definitions | 32 |
| Fonts | 16 |
| Menu lists | 128 |
| Menu assets | 1,280 |
| Localized entries | 6,144 |
| FX definitions | 400 |
| Impact-FX tables | 4 |
| Rawfiles | 1,024 |
| String tables | 100 |
| Clipmap, clipmap-PVS, common/game/render world, sound-driver globals | 1 each |
| Map entities asset | 2 |
| UI-map, AI-type, multiplayer-type, character, model-alias | 0 in this initialization |

Weapon memory is allocated for 168 records, but the
[client declarations](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/xzone.h)
explicitly warn that weapon-state structures need further changes. Use the
pinned server's **128-weapon compatibility budget**, not 168 usable gameplay
weapons. Asset count and weapon-index compatibility both need checking.

The shared asset-entry registry has **32,767 usable entries**, including
overrides, separate from per-type pools. See client `xassets.c` and
[server initialization](../../cod4x-server/src/db_load.cpp).

The server also loads menu assets. Its
[pool initialization](../../cod4x-server/src/db_load.cpp) allocates only **640 menu
headers**, compared with the client's 1,280. Check this lower server budget
when adding front-end menus; retained definitions with the same name still
consume headers. The 640-entry UI list is a separate client limit. Verify a
candidate fastfile in an isolated server startup before deploying it.

### Pool expansion is not automatic

Server `r_xassetnum` defaults to empty. Explicit eligible increases are sent in
configstring 2; the client attempts allocation during zone initialization.
A failed allocation retains the previous count. Verify the actual client
allocation, not just the server's requested value. The parser's 65,535 maximum
is not a guarantee that every pool supports that many entries.

Materials cannot be enlarged through this mechanism in the reviewed client.
The often-cited 4,096-material patch is
[commented out](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/r_main.c#L878);
the active sorted-material array remains 2,048. Raising the server material
pool alone does not raise the client limit.

## Script precaching and configstrings

The [pinned protocol definitions](../../cod4x-server/src/sys_cod4defs.h)
and allocator in [g_utils assembly](../../cod4x-server/src/asmsource/_g_utils_mp.asm)
define these separate tables. Ordinary indexed allocations start at 1.

| Resource | Table slots | Ordinary usable slots before other reservations |
| --- | ---: | ---: |
| Models | 512 | 511 |
| Materials/shaders | 256 | 255 |
| Sound aliases | 256 | 255 |
| Effects | 100 | 99 |
| Script-opened menus | 32 | 31 |
| Localized script strings | 512 | 511 |
| FX-on-tags | 256 | Verify this table's allocator/reservations |
| Shellshocks | 16 | Verify allocator/reservations |
| Tags | 32 | Verify allocator/reservations |
| Location selectors | 3 | Verify allocator/reservations |
| Status icons | 8 | Verify allocator/reservations |
| Head icons | 15 | Verify allocator/reservations |

Constant-configstring reservations can consume or split the remaining space.
Track nonempty count, occupied/reserved indices and allocation failures;
`capacity - nonempty count` is not always allocatable headroom.

The client [gamestate structure](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/q_shared.h#L1244)
has **2,442 configstring slots and 131,072 bytes of text storage**.
The dedicated server's 4,883-slot table is not the Windows client capacity.

Current direct first-party CoD4 startup contributions are **26 menu names,
44 shaders, 7 models (six player models and the clip hologram), 4 weapons and
11 explicitly precached localized strings**. These are not complete totals: stock scripts, map scripts, automatic
registrations and dynamic text add entries. For example, the tracked Phoenix
map adds one distinct `musicmenu`, making the known menu contribution 27/31
(87.1%, at most four slots left before other reservations). The assists menu
(`opencj_assists`, named `opencj_tutorial` from 2026-12-08 to 2026-12-17) is the
25th first-party name and the player guide (`opencj_guide`, 2026-12-15), which
holds the lessons, the overview and the release notes in one menu, the 26th.
Recounted on 2026-12-17 (branch claude/tutorial-mode) from every `precacheMenu`
call: 27 first-party names on a normal CoD4 map (the tutorial offer popup removed;
the tutorial menu `opencj_tutorialmenu` and "Your helpers" `opencj_helpers` added),
28 on `mp_phoenix` with its music menu and 28 in the jump workshop with
`ocj_builder_keys`. Of the 31 usable slots that leaves 4 on a normal map and 3 on
Phoenix or in the workshop, before any other reservation. The tutorial tasks live in
the tutorial menu and take no slot of their own.

The tutorial adds five sound aliases (`opencj_tutorial.csv`) with five 44.1 kHz
mono WAVs, 290 KB together, loaded with the mod.

Recount through [initialization](../../server-gsc/opencj/events/init.gsc),
[menus](../../server-gsc/opencj/menus.gsc),
[checkpoint pointers](../../server-gsc/opencj/checkpointpointers.gsc),
[HUDs](../../server-gsc/opencj/huds),
[notifications](../../server-gsc/opencj/notifications.gsc),
[player models](../../server-gsc/opencj/playermodels.gsc),
[weapons](../../server-gsc/opencj/weapons.gsc) and
[shop definitions](../../server-gsc/opencj/shop.gsc). Resolve variables,
loops, includes and active game branches; counting textual calls is insufficient.

## HUD, entities and user interface

| Resource | Capacity | Current source assessment |
| --- | ---: | --- |
| Per-player current HUD bucket | 31 | First-party scenario 25/31, 80.6%; 26/31 (83.9%) while an old school badge is shown |
| Per-player archival HUD bucket | 31 | Four persistent plus mode-dependent markers/text; complete peak unknown |
| Shared script HUD allocation pool | 1,024 | 23 persistent/player; optional HUDs and maps consume the same pool |
| Compass objectives per player | 16 | Checkpoint pointers can use all 16 |
| Entity identifiers | 1,024 | World=1,022 and none=1,023 reserved; live/map peak unknown |
| Client snapshot entities | 512 | Visible peak unknown; distinct from total entity identifiers |
| Loaded UI menu entries | 640 | Distinct from the 1,280 menu-asset pool; live peak unknown |
| UI open-menu stack | 16 | Peak unknown |
| UI local variables | 256 | Peak unknown |
| Reliable command ring | 128 commands | Joining real client with slow first frames: 22 in the first 0.3 s, the connection steps wait until at most 16 are unacknowledged; other peaks unknown |

Sources: [server HUD allocation/replication](../../cod4x-server/src/g_hud.c),
[entity identifiers](../../cod4x-server/src/entity.h),
[client HUD structures](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/q_shared.h#L1355),
[snapshot structure](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/cg_shared.h#L493),
[UI entry limit](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/ui_main.c#L1514),
[UI storage](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/ui_shared.h#L78),
[reliable ring](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/qcommon.h#L138).

The 23 persistent HUD allocations are 19 current and four archival.
Optional [position HUD](../../server-gsc/opencj/huds/hudposition.gsc) adds four
current elements; the notification edge pair adds two, giving 25 current.
Alpha zero does not free a HUD allocation or exclude it from the bucket.
The [old school](gameplay/old-school.md) run badge is therefore created only while
a marked run is shown and destroyed when hidden; it is not persistent.

OpenCJ servers support up to 32 players. Persistent HUDs alone request
736/1,024 (71.9%). A source-permitted normal-play scenario with 16 checkpoint
pointers and position HUD per player requests
`32 * (23 + 16 + 4) = 1,376` elements, exceeding the shared pool by 352.
Simultaneous notification edges raise this to 1,440. This is a capacity conflict
in the requested allocation scenario, **not a measured 32-player crash**;
it requires the route to expose 16 next pointers for each player. Even ten
pointers per player plus the persistent baseline requests 1,056 elements.

Do not sum mutually exclusive editor, demo and active-route modes. Map HUDs
and [grenade timers](../../server-gsc/opencj/huds/hudgrenadetimers.gsc) need
separate accounting: a timer lives 3.5 seconds and has no explicit concurrent
count cap. Baseline CoD4 weapons have no grenade, but map scripts can add one.
The exact archival/global worst case remains unverified.

### Route choices

Route choices at a split are shown in the existing statistics text, not as world
text: CoD4x `M t` world text (the checkpoint editor's labels) only renders with
developer mode, and only material HUD elements can be placed in the world
(`CG_AddDrawSurfsFor3dHudElems` in `_cg_hudelem.asm` draws waypoint materials only).
The choices add **no HUD elements, configstrings, shaders or fonts**; they reuse the
`openCJ_statistics` client cvar. At most two lines of 22 visible characters keep the
text left of the run mode icons; remaining names are counted as "+N".

### Bounce hints

`!bouncehints` (on by default) adds one material (`opencj_bounce_hint`, a renamed
copy of the checkpoint tint world-sprite material), one 512x512 RGBA image with
mips (about 1.4 MB, in the IWD) and one script shader precache (44 -> 45 of 255).
It adds **no models, menus, sounds or effects**. Each icon is a waypoint HUD
element created only while it is shown and destroyed when hidden, at most four
per player (one per bounce spot of the next checkpoints), so players with no
bounce ahead use none. With four icons the per-player current bucket peaks at
29/31 in the first-party scenario (30/31 with the old school badge); a route
rarely shows more than one.

### Clip holograms

`!showdemos` adds one resident model asset (`opencj_clip_hologram`) with one
material and one 8x32 image, and one model precache. It adds **no HUD elements,
shaders, menu names or effects**: the name line is an extra `hud.menu` menu
definition fed by one client cvar. Holograms are script-model entities, at most
24 per map, hidden from every client except opted-in players and the spectators
following them; other clients' snapshots do not carry them. The demo toolbar's
kind tabs add nine items to `opencj_demo` (no new menu, image or material).

The model pool has the least headroom: the stock `mp_citystreets` inventory was
985 U / 998 S of 1,000 before this model, so the hologram leaves one slot there
(see the private current report). The 88 new CJ maps peak at 760 S.

### Strafe trainer

The `strafetrainer` setting ([HUD module](../../server-gsc/opencj/huds/hudstrafetrainer.gsc))
draws a strip with the compass ticker tape, like the FPS wheel, in the same place;
the two settings are never on together. It adds twelve materials
(`ocj_strafetrn<l|r>0<width>`, copies of the minimap background material) and
twelve uncompressed 2048x8 RGBA images with one level (64 KB each, 768 KB in
all; the strips carry no text), loaded with `mod.ff` by every client: images
from 2,096 to 2,108 of 2,400 (87.8%) and materials from 1,626 to 1,638 of 2,048
(80.0%) on the fullest screened map. It adds one `hud.menu` menu definition with
sixteen items and shares the FPS wheel's HUD-settings row (Visual helper, one more
choice); **no HUD elements, script shaders, script-menu
names or entities**. Traffic is per player and reliable: the strip choice, the
word (at most one change per 0.3 seconds) and shown state as client dvars when
they change, and while the strip shows a
compass north yaw (configstring 822, sent to that player only) at most once per
server frame when it moved by 0.3 degrees or more, then the map's north again
when it hides. The server measures the range every 50 ms per airborne player
with the setting on, at most about 300 held angles of 48 ms each.

### FPS wheel

The `fpswheel` setting ([HUD module](../../server-gsc/opencj/huds/hudfpswheel.gsc))
draws a strip with the compass ticker tape. It adds sixteen materials
(`ocj_fpsstrip<keys><s|h><speed range>`, copies of the minimap background
material) and sixteen uncompressed 8192x32 RGBA images with one level (1 MB each,
16 MB in all; the size keeps the zone labels readable),
loaded with `mod.ff` by every client. On the fullest screened map this raises
images from 2,080 to 2,096 of 2,400 (87.3%) and materials from 1,610 to 1,626 of
2,048 (79.4%). It adds one `hud.menu` menu definition with twenty-two items and one
HUD-settings row (two items); **no script-menu names, script shaders, HUD
elements, entities or configstring changes**, and it leaves the minimap alone.
The client adds three short userinfo fields (`cg_fov`, `opencj_screen_mode`,
`opencj_screen_aspect`).
Its traffic is per player and reliable client dvars: turning it on sends three;
each jump sends one at takeoff and one at landing, plus the strip's width when the
reported view changed; in the air the strip changes when the held keys, the
`allowhax` setting or the speed range change, at most ten times per second.
That stays far below the 128-command reliable ring, which the client acknowledges
with every packet.

## Memory and other workload-dependent limits

The reviewed client's [memory initialization](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/common.c#L561)
sets `com_PMemMegs` to **230 MiB by default**, configurable **128–600 MiB**.
Hunk allocation is **32 MiB with fastfiles**, **160 MiB otherwise**, or
**512 MiB in reflection-probe mode**. Verify actual settings and high-water
marks; these are separate arenas, not interchangeable free RAM.

Texture/video memory, total 32-bit process address space, active particles,
render batches, geometry/visibility buffers, sound voices and frame time also
need workload-specific checking when affected. This audit has not verified
their build-specific capacities or peaks. Do not infer safety from an image/FX
definition count. Texture dimensions, formats, mipmaps, loaded sound bytes and
simultaneous effect instances matter independently of asset-header counts.
Extend this reference with verified values when work touches those subsystems.

The similarly named `MAX_PRECACHE_ENTRIES = 4096` is a **server script-compiler
reference-buffer limit**, formerly 1,024. It is not client asset precaching.
See [script/native memory](native/memory.md) for that limit and script-variable
pools; an earlier approximate 990-entry observation is not a current worst-case
measurement.

## Refresh procedure

1. Record client binary identity, core/engine revisions, mod/fastfile hashes,
   installed map coverage, language, max players and actual pool overrides.
   Keep exact installation paths and raw results private.
2. Inventory compiled fastfiles with a compatible Unlinker:
   `Unlinker --no-color --list --skip-obj FASTFILE`.
   Require successful completion and no warnings/errors; record missing maps
   separately. Include applicable base/global zones and the compiled mod.
3. Prefer each map's canonical usermap fastfile, otherwise its stock-zone
   fallback, plus the matching load fastfile. Do not sum the entire map library:
   maps do not all remain loaded together.
4. Separate comma-prefixed reference-only entries from definitions. Normalize
   references to their actual names. Compute unique defined names, definitions
   summed across zones, and unresolved references separately. Inspect included
   dependencies, overrides and generated/default assets.
5. Evaluate both an envelope retaining UI/load zones and a gameplay scenario
   excluding them. The reviewed client replaces UI allocation group 8 when
   loading a mod map; do not claim UI+map are necessarily simultaneous.
   Establish load-zone and transition lifetimes before claiming a bound.
6. Validate the installed client's diagnostic commands before use.
   `meminfo` is present in the reviewed client source. `XAssetUsage` is
   verified on the dedicated server, not here as a Windows client command.
   Server counters omit client-only assets and cannot certify client headroom.
7. Measure affected runtime peaks on the relevant maps and simultaneous
   features, including transitions, supported player count and long-session
   growth. Follow game-only control/capture requirements; arrange user-operated
   diagnostics if safe isolated observation is unavailable.
8. Refresh the private current report and source facts above; include dates,
   methods, coverage gaps, before/after deltas and any required user decision.
   An unknown worst case stays unknown until measured or bounded.

Review thresholds are **80% internal attention / 90% critical**, as defined by
the rule. User-facing reports and unresolved tradeoff decisions concern new or
worsened critical pressure, not routine count growth or unknown headroom alone.
These bands are not engine errors or measured runtime occupancy.

## Stock assets shared with the base zones

An asset with the same name in a later zone does not replace the earlier one in
its pool: the engine keeps both, each with its own pool entry
(`DB_LinkXAssetEntry` in [db_load.cpp](../../cod4x-server/src/db_load.cpp)
links the newer one into an override chain). Our weapon files and menus pull
stock models, materials and images into `mod.ff` that `common_mp` and
`code_post_gfx_mp` already load, so each copy cost a second slot. The
`opencj_stock_shared` ignore list leaves out 11 models, 36 materials and 43
images (compiled comparison, December 2026); `mod.ff` now refers to the stock
copies. Weapon files, menus and OpenCJ's own `default` image stay in `mod.ff`.

## Map preview sheets

Map-list and vote previews are packed into preview sheets (see the
[asset guide](../../client-mod/assets/map-previews/README.md)): 4096x2048 DXT1
images with a full mip chain (5.6 MB each, under the loader's 6 MiB buffer), 30
previews per sheet. 329 previews take 11 images and 11 materials, all loaded with
`mod.ff`, plus one technique set pair (`opencj_map_preview`). The 45 per-map
preview materials and images they replace are gone from `mod.ff`; the two game
captures stay in the IWD as those maps' own loading screens. Compiled comparison
(December 2026): mod.ff images -34, materials -34, technique sets +2; about 61.5 MB
of texture data and 38 MB of the compressed IWD. Another preview costs no asset
slot until a sheet is full. Each preview item reads one more client dvar (its
cell); the end-map vote sends nine, the map list and vote panel one each.

## Server-browser flags

The ten-row server browser reuses the scoreboard's eight flag atlas materials,
images and selector shader, plus the existing unknown-country material.
It adds no assets, script precaches or HUD elements. Each old location text
item becomes two mutually exclusive decorations (flag or unknown), adding ten
menu items and ten client dvar values across the bounded ten rows. It does not
add a menu asset, an open-menu stack entry or UI local variables. Menu refreshes
use the existing batched cvar publication. This is a source workload description;
compiled comparison and client rendering are separate checks.

## Vote panel

The [vote panel](ui/votes.md) adds four materials and images: `opencj_vote_extend`
and `opencj_vote_end` (256x256 RGBA with mips, copies of the 2D badge material),
`opencj_vote_check` (128x128) and `opencj_map_generic` (1024x512 RGBA with mips, about
2.8 MB, a copy of the 2D preview material), all loaded with `mod.ff`. On the most recent figures above
(images 2,096 of 2,400, materials 1,626 of 2,048) that is about 2,100 (87.5%) and
1,630 (79.6%); a source count, not a measured peak. The `Vote` menu in `hud.menu`
grows from five to about forty items (no new menu, script-menu name or font).
While a vote runs each player has **one current HUD element** for the countdown
strip: 26/31 becomes 27/31 (87.1%) in the fullest scenario with an old school
badge, and the shared allocation pool gains one element per player for at most
30 seconds. A second element for the strip's track would reach 28/31 (90.3%), so
the menu draws the track. Ballot changes send about eleven reliable client dvars
to each player (through `setALotOfCvars`, which waits while more than 20 are
queued); the countdown sends one per second.

## Map loading screen

The game opens the menus in `ui_mp/code.txt` itself. OpenCJ ships its own
[code.txt](../../client-mod/cod4/ui_mp/code.txt) so its
[connect.menu](../../client-mod/cod4/ui_mp/connect.menu) replaces the stock
loading screen; the stock list's `ui/error.menu` stays. The compiled list has
10 menu entries: nine stock error popups and `connect`. Before compilation
`connect` defines 73 items, against the stock 6: five backgrounds (one visible),
the header band and its accent, three totals with labels, a notice, the mapper
label and name, the route panel and its accent, 42 route-column texts and 10
separators (one layout per column count, only one visible), the overflow column
and the load bar with its background. It adds no script-menu names or fonts. The
map's own `$levelBriefing` image is no longer drawn.

The backgrounds add five materials (`opencj_loading_1` to `_5`, copies of the 2D
preview material) and five 2048x1024 DXT1 images with one level (1 MB each, 5 MB in
the IWD); each image covers only the band between the header and the route panel. They load with `mod.ff`, so all five stay resident whichever one shows.
Source count on the December 2026 development build: images 2,088 to 2,093 of 2,400
(87.2%), materials 1,618 to 1,623 of 2,048 (79.2%).

The values come from `server-gsc/opencj/loadingscreen.gsc` as 21 systeminfo
cvars: `opencj_load_map`, `_mapper`, `_notice`, `_players`, `_finishes`, `_record`,
`_name1` to `_name4`, `_time1` to `_time4`, `_holder1` to `_holder4`, `_more`,
`_columns` and `_variant` (the background number). Each is at most 255 characters
and in practice under 30, about 0.6 KB together with their names. Systeminfo is one info
string in an 8192-byte buffer that also carries the engine's own entries (about
1.1 KB on the development server in December 2026), so these values at most
double it. Clients receive them as external dvars.

## Player guide

The guide (`opencj_guide`, one script menu for the lessons, the overview and the
release notes) has about 150 items after macro expansion, within the 256-item
per-menu limit. Its pictures add seven materials (`opencj_guide_<picture>`, copies
of the 2D preview material) and seven 1024x512 uncompressed RGBA images with mips
(2.8 MB each, 19.6 MB before the IWD's compression). DXT1 at a quarter of the size
showed blocks on the thin paths and labels. They load with `mod.ff`, so all seven
stay resident whether or not the guide is open. The overview reuses the mode
badges, rank icons, checkpoint icon and logo that other menus already load.

## Disconnected main menu

The frontend [menu list](../../client-mod/cod4/ui_mp/menus.txt) registers the
OpenCJ `main` and `main_text` replacements, two client-only dialogs and stock
settings, profiles, server-browser and local-server dependencies. It reuses the
same options wrapper as `ingame.txt` so the linker sees one definition of each
stock options menu. The list contains 100 menu entries; this is a compiled
registration count, not the peak of the client's 640-entry loaded-menu table.
The ordinary main-menu stack is `main`, `main_text`, then at most one OpenCJ
dialog. Compiled item counts are `main` 0, `main_text` 77, quit dialog 7 and
community dialog 9; the 77 include 42 playback pages, six sky tiles and one paused image.
These remain within the 256-item per-menu limit after macro expansion.

This frontend adds no script-menu precache names, script shaders, GSC HUD
allocations, entities, fonts, models or animation assets. Its rendered character
frames are textures; the stock models and animation inputs used by the offline
renderer are not added to the mod. Navigation links the stock dependencies of
the frontend list into `mod.ff`, so compare the entire fastfile inventory rather
than counting only the new OpenCJ material names.

The native 2560x1440 composition uses a fixed lossless BGRA8 sky and cropped
RGBA foreground frames. Six power-of-two sky tiles use 15 MiB of payload;
42 2048-square DXT5 animation pages use 168 MiB. Total resident texture payload
is 183 MiB before driver/runtime overhead. Cropping preserves pixel density;
the sky is not duplicated into each moving frame. Every individual IWI remains
below the stock loader's 6 MiB temporary buffer. Pausing does not unload them.

The 48 image/material pairs use existing 2D techniques for sky tiles and one
custom technique family for motion (default and SM2 assets). Six sky tiles and
one animation page draw at a time. Foreground vertex RGB carries cell layout,
alpha carries the frame selector, and sampled texture alpha supplies coverage.
The full compiled front-end change adds 55 images, 56 materials, four technique
sets and one menu list relative to the clip-hologram baseline. The 48 footage
pairs account for most of these, with the rest brought in by stock navigation.
Removing six unused class/challenge registration roots drops 198 nested menus,
leaving 118 fewer menu definitions than that baseline. The silent main-menu music override adds one sound alias and one loaded sound, using the existing stock names `music_mainmenu_mp` and
`null.wav`. Its compiled volume endpoints are zero and its loop flag is clear;
the 22,050-byte mono PCM payload is embedded in the fastfile, not a new IWD member.
Other asset inventories are unchanged. These are offline candidate counts; they
do not establish deployment, artwork acceptance or real-client behavior.
All pages remain resident while `mod.ff` is loaded, including gameplay. Pausing
stops the visual motion without freeing the image assets.

Client loading assigns the mod to allocation group 16 and the stock UI to group
8; loading a mod map replaces group 8. Therefore a UI-plus-map-plus-loadscreen
inventory is a conservative envelope, not proof those zones coexist in steady
play. Keep frontend-only, gameplay and transition estimates distinct, include
retained overrides, and report actual runtime texture/memory peaks separately.
