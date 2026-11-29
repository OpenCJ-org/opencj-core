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

Current direct first-party CoD4 startup contributions are **23 menu names,
43 shaders, 6 player models, 4 weapons and 11 explicitly precached localized
strings**. These are not complete totals: stock scripts, map scripts, automatic
registrations and dynamic text add entries. For example, the tracked Phoenix
map adds one distinct `musicmenu`, making the known menu contribution 24/31
(77.4%, at most seven slots left before other reservations).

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
| Per-player current HUD bucket | 31 | First-party scenario 25/31, 80.6%; six slots before map HUDs |
| Per-player archival HUD bucket | 31 | Four persistent plus mode-dependent markers/text; complete peak unknown |
| Shared script HUD allocation pool | 1,024 | 23 persistent/player; optional HUDs and maps consume the same pool |
| Compass objectives per player | 16 | Checkpoint pointers can use all 16 |
| Entity identifiers | 1,024 | World=1,022 and none=1,023 reserved; live/map peak unknown |
| Client snapshot entities | 512 | Visible peak unknown; distinct from total entity identifiers |
| Loaded UI menu entries | 640 | Distinct from the 1,280 menu-asset pool; live peak unknown |
| UI open-menu stack | 16 | Peak unknown |
| UI local variables | 256 | Peak unknown |
| Reliable command ring | 128 commands | Outstanding backlog peak unknown |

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

The installer supports up to 32 players. Persistent HUDs alone request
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

### Route-choice world text

[Checkpoint route labels](../../server-gsc/opencj/checkpointpointers.gsc) use the
CoD4x `M t` world-text command, also used by the checkpoint editor. They add
**zero HUD elements, localized configstrings, shaders or fonts**. The client
[command parser](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/cg_servercmds.c)
passes the text to the separate client debug-string list through
[CL_AddDebugString](https://github.com/callofduty4x/CoD4x_Client_pub/blob/17182c7bf04b859dea5c0db4acdb0b83c28d6dd2/src/cl_ui.c).
The underlying `CreateDebugStringsIfNeeded` disassembly in
`cod4x-server/tools/cod4_dasm/src/_cl_debugdata.asm` allocates 128 entries for
each client/server string list; this is a source reference, not a measured
Windows high-water mark or verified capacity for every client binary.

At most 16 displayed checkpoints receive labels. Updates use at most eight
disposable commands before yielding 50 ms, then wait 200 ms after each pass;
the frame-based string lifetime targets 0.3 seconds at the player's reported
FPS, bounded to 1-300 rendered frames. A steady sixteen-label scenario can overlap
two passes (32 entries, 25% of the referenced 128). Rapid checkpoint/settings
refreshes, FPS drops and delayed packet delivery can overlap more; that estimate is not a
universal peak. Names are bounded by the authored 20-character alphabet.
Editor/demo modes do not send these labels, and refresh, death, spectating and
run cleanup cancel the old sending thread. Disposable commands can be dropped
under pressure; the next pass redraws the labels instead of requiring delivery.
The client decrements lifetimes once per rendered frame, not by elapsed
milliseconds (`CL_FlushDebugClientData` in the same disassembly). Client
rendering, transition peaks and packet-loss behavior need client testing.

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

## Server-browser flags

The ten-row server browser reuses the scoreboard's eight flag atlas materials,
images and selector shader, plus the existing unknown-country material.
It adds no assets, script precaches or HUD elements. Each old location text
item becomes two mutually exclusive decorations (flag or unknown), adding ten
menu items and ten client dvar values across the bounded ten rows. It does not
add a menu asset, an open-menu stack entry or UI local variables. Menu refreshes
use the existing batched cvar publication. This is a source workload description;
compiled comparison and client rendering are separate checks.
