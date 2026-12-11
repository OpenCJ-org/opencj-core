# Menu runtime behaviour, limits and verification

Evidence labels follow language.md: [parser], [stock], [OpenCJ], [probe],
[engine] (read in the CoD4x server source or the CoD4x client's public
source) and [inferred] (verify in game before relying on it).

## Registration

Every menu file must be compiled into `mod.ff` through a `menufile,` line in
`client-mod/cod4/mod.csv`. Being in the fastfile is not the same as being
loaded by the client:

| How the menu is loaded | Openable by | Sends usable responses | Cost |
| --- | --- | --- | --- |
| `precacheMenu("name")` in GSC init | Server `openMenu`, other menus' `open` | Yes | One script-menu configstring slot |
| `loadMenu` in `ui_mp/ingame.txt` | Other menus' `open` | Only if also precached | Menu asset and loaded-menu entries |
| `loadMenu` in `ui_mp/hud.txt` | Drawn as HUD every frame by its `visible when` | No (HUD menus take no input) | Menu asset and loaded-menu entries |

- A precached name is loaded from `ui_mp/scriptmenus/<name>.menu` [parser:
  the client builds that path]. Keep the file name, menuDef `name` and GSC
  precache name identical and lowercase. HUD menus live elsewhere (for example
  `ui_mp/opencj_scoreboard.menu`).
- Script-menu slots: configstrings `CS_MENUS`, 32 entries [engine]; the
  resource reference treats 31 as usable. OpenCJ already precaches about 25
  names, and a map script can add its own (`musicmenu`). Adding a precached
  menu is a resource change that needs the client resource review. Combine
  related views into one menu with state dvars before adding a slot.
- `precacheMenu` must run during level initialisation, before players
  receive configstrings; OpenCJ calls it from feature `onInit` functions.
- Menu lists pull in every listed menu, including stock ones (create-a-class
  popups and others appear in the compiled dump). That counts toward the
  menu-asset pools even when OpenCJ never opens them.
  The server has 640 menu asset headers even though the reviewed CoD4x client
  has 1,280. Count retained definitions as well as distinct names, remove unused
  stock subtrees, and exercise an isolated startup with the candidate fastfile.

### Disconnected front end

OpenCJ overrides `ui_mp/menus.txt` and keeps the stock `main`/`main_text`
entry names and profile initialization in `ui_mp/main.menu`. Register new
front-end dialogs through that list: compiling a separate menu file does not
automatically add its names to the client UI context. Preserve the stock
dependencies used by settings, profiles, mods and the server browser.

Reuse the same option wrapper path as `ingame.txt`. The supported stock
`ui_mp/scriptmenus/ingame_options.menu` includes `ui_mp/options.menu` and
defines `main_controls`/`main_options`; compiling both paths separately
causes duplicate menu names. Read the actual stock inputs before extending the list.

The stock MP background is layered `animbg_*` images with scrolling fog.
The console `cinematic` command closes menus and changes input handling,
so it is not an interactive MP background. CoD4x `openurl` accepts
`cod4://` connection URLs, not HTTP browser links. Do not invent a
`uiScript openURL` action: unknown UI scripts can compile but fail in game.

Stock front-end pages can start `music_mainmenu_mp` through `soundLoop`,
including the profile and local-server pages. The OpenCJ UI sound aliases override
that one alias with silent `null.wav` at zero volume. Keep music suppression
scoped to the alias instead of changing the player's audio dvars; removing
`soundLoop` only from `main.menu` does not cover those stock pages.

The legacy linker can emit malformed tokens for a cast with a nested arithmetic
group, such as `int((milliseconds() % (N * 1000)) * FPS / 1000.0)`. Precompute
constant periods and avoid nested cast arguments. For movie playback, use
explicit millisecond page windows. Balanced tokens alone do not establish correct
integer/float semantics or playback speed. The clock is
read separately by visibility and alpha expressions, so clamp a video page's
selector in its shader to its populated cells when a boundary passes between
those reads. Nested UI `min(max(...))` can compile with shifted but balanced
parentheses; do not assume balancing alone verifies its arithmetic.
Check the actual Unlinker expressions, page windows and advancing-clock cases with
`check_main_menu_assets.py`; a clean build log alone misses this. Repeated client parenthesis errors can stall the entire menu even when
its animation is hidden, since visibility conditions still evaluate.

Treat a populated-frame clamp as a bounds guard, not synchronization. It prevents
an invalid sample but does not make separate visibility and alpha evaluations
atomic. A structural design must derive page eligibility and its sample from the
same frame value. A renderer `code.gameTime` binding alone does not establish a
usable disconnected-menu clock: verify its component/units, actual advancement
while disconnected, and behavior after connecting, disconnecting and reloading.
Moving eligibility into the pixel shader can submit every atlas page rather
than only the active page; its draw cost must be measured independently of
texture memory and download size.

Use the symptom to choose the next check:

| Symptom | First check |
| --- | --- |
| Error spam, lag or missing cursor even with motion hidden | Linked expressions and native console errors; hiding an item does not necessarily skip evaluation. |
| Correct motion-off image, moving foreground flickers | Page/selector boundary and loop-wrap behavior, including different clock values within one draw. |
| Stable animation at the wrong speed | Actual wall-clock loop length and integer/float expression semantics. |
| Sharp preview, blurry game | Final pixel density, IWI flags, native rectangle mapping and packed-image decoding. |

A successful linker exit, balanced parentheses and an isolated server load prove
different things. Check the arithmetic as well as token balance; server loading
does not execute the graphical client. Record graphical-client validation separately. Preserve required native `main`/`main_text` branding and reset/input
behavior when replacing stock menu content. Verify actions against the native
client: an unknown action can compile, so compilation does not prove a clickable
website/Discord launcher works.

## Server and client data flow

Server to client:

- `self openMenu(name)` opens a precached menu with the mouse cursor;
  `openMenuNoMouse` opens without capturing the mouse; `closeMenu()` closes the
  script menu; `closeInGameMenu()` closes the in-game menus [engine].
- `self setClientCvar(dvar, value)` queues one reliable command per call.
  The reliable ring has 128 slots. Throttle large updates with
  `getQueuedReliableMessages()` (OpenCJ `setALotOfCvars` waits while more than
  20 are queued), send only changed values and avoid repeating a refresh loop.
  OpenCJ's engine also offers `setClientCvars(name, value, ...)` for a batch.
- Published text becomes menu text: strip quotes, backslashes, semicolons and
  line breaks from player- or database-supplied strings unless a line break is
  intended (the server browser does this). `^0` to `^9` colour codes render.
- A `%` sent from the server arrives as `.`: the engine's message reader
  (`MSG_ReadString` in `cod4x-server/src/msg.c`, shared with the client)
  replaces it to avoid format-string bugs. Put the sign in the menu instead,
  for example `exp text (dvarString("name") + "%")` as the scoreboard's
  progress and FPS stability columns do; menu literals do not cross the network.
- Before a client has loaded the map, reliable commands cannot reach it. The
  loading screen (`connect.menu`) therefore reads systeminfo dvars, which come
  with the game state: `openCJ\loadingScreen` publishes them through the native
  `setLoadingScreenText` (names must start `opencj_load_`). Values persist across
  map changes and on the client, so they carry their map name and the menu
  compares it with `mapname`. Personal values cannot travel this way.
  `opencj_load_variant` picks one of the five backgrounds and is not tied to a
  map; until it arrives the menu shows the first one. The route columns use one
  layout per column count (`opencj_load_columns`), because IW3 menus cannot move an
  item at run time. The game draws its own gametype, map name and mod text in the
  upper middle of this screen; keep that area plain.
- To run a client console command from GSC, use `openCJ\util::execClientCmd`:
  it stores the command in `openCJ_clientcmd`, opens the precached
  `opencj_clientcmd` menu whose `onOpen` runs `exec "vstr openCJ_clientcmd"`
  and closes itself. Never build such commands from unvalidated input.
- Opening any script menu (`openMenu`, so also `execClientCmd`) closes the
  chat line a player is typing: the stock client replaces its key input mode
  when a script menu opens. Do not send them from automatic triggers (jumps,
  landings, timers) while `self isChatOrMenuOpen()` is true; that native
  reads the movement-command bit the client sets while chat, the console or
  a menu has its keyboard. Dvars (`setClientCvar`) and HUD text do not close
  chat.

Client to server:

- `scriptMenuResponse "text"` sends `mr <serverId> <menuIndex> <text>`
  [engine `Cmd_MenuResponse_f`]. The server drops it when `serverId` is stale,
  so a click made just before a map change is lost. The menu name comes from
  the precache table (index 0 to 31). An unprecached menu arrives with its raw
  index text as the "menu" name. The command must have exactly four tokens;
  otherwise GSC receives the response `"bad"`. Keep responses to one token:
  letters, digits, `_`, `:` and `.`; no spaces or quotes.
- GSC receives `self waittill("menuresponse", menu, response)`. Compare
  `toLower(menu)`.
- Players can send any response for any precached menu from the console
  (`openscriptmenu menu response`) or by binding it. Validate in GSC: the
  menu, the exact response grammar (see `menus/hudsettings.gsc`, which rejects
  extra tokens and non-canonical numbers), the player's state and permissions,
  rate and repetition. A hidden or disabled button is not a server check
  (R14).
- Long text cannot travel in one response. The admin menu sends a marker
  response and then executes the edit-field dvar as a console command whose
  first character is a digit, so the client forwards it to the server. Copy
  that pattern only with the same server-side validation.
- `exec` commands run after the current frame; `setdvar` and
  `scriptMenuResponse` run immediately. Order actions with that in mind.
- Closing a menu should cancel server work that only served it (OpenCJ:
  `onClose` sends `sql_close`/`close`, handled by `menus/helper.gsc`, which
  cancels menu reads). Other features can close a player's menus; a menu that
  must stay up reports `onClose` and lets the server reopen it with a limit
  (`opencj_endmapvote`).

## Coordinates and widescreen

- Menus use a 640x480 virtual screen. With the default alignment
  (`SUBLEFT`/`SUBTOP`) that area is the centred 4:3 region scaled by screen
  height; on 16:9 the side bars lie outside it [stock `FULLSCREEN_WIDE`
  -107 0 854 480].
- `HORIZONTAL_ALIGN_FULLSCREEN`/`VERTICAL_ALIGN_FULLSCREEN` stretch the 640
  units across the whole screen. Use it for dimmers and full-width bars only
  (`opencj_tutorial_offer` dimmer, demo toolbar); text and icons would stretch.
- `LEFT`/`RIGHT`/`TOP`/`BOTTOM` anchor to safe-area edges, `CENTER` to the
  screen centre. HUD menus set the alignment on the menu rect and position
  items relative to it (records HUD: menu `HORIZONTAL_ALIGN_RIGHT`, item at
  x -200) [OpenCJ].
- Item position = menu rect origin + item `rect` + `origin`. The linker folds
  `origin` into `rect` and truncates it to whole units (`origin 100.5 200.75`
  with `rect 0.25 0.5 ...` compiles to `rect 100.25 200.5 ...`) [probe]. Put
  fractions in `rect`, as `opencj_board_filters.inc` and `opencj_demo.menu` do.
- One virtual unit is 1.5 real pixels at 720p, 2.25 at 1080p and 3 at 1440p.
  One-unit lines therefore render 1 to 3 pixels thick and may vary by position.
  Keep separators and accents at whole units and avoid half-unit hairlines.

## Text

Font choice (`UI_FONT_DEFAULT` and `UI_FONT_NORMAL`) [engine CoD4x client
`UI_GetFontHandle`]: real scale = (screen height / 480) x `textscale`.

| Real scale | Font asset (pixel height) |
| --- | --- |
| <= `ui_smallFont` (0.25) | `fonts/smallFont` (10) |
| < `ui_bigFont` (0.40) | `fonts/normalFont` (16) |
| < `ui_extraBigFont` (0.55) | `fonts/bigFont` (24) |
| otherwise | `fonts/extraBigFont` (48) |

The asset names behind the client's internal slots are inferred from these
thresholds and the pixel heights. The consequence matters more: the same
`textscale` selects different glyph sets at different resolutions. At 1080p a
0.20 to 0.24 label uses `bigFont` and 0.25 or more uses `extraBigFont`; at
720p the same labels use `normalFont`.

Metrics [engine `R_NormalizedTextScale`, `R_TextWidth`]:

- Width in virtual units = sum of glyph advances (`dx`) x 48 x `textscale` /
  font pixel height, truncated to an integer by `UI_TextWidth`.
- Line height = 48 x `textscale` units. Capital height in `normalFont` is about
  30 x `textscale` (10 of 16 pixels).
- `^` followed by `0` to `@` is a colour code and has no width. A newline in
  the text or dvar starts a new line.
- Widths differ by up to about 7% between font assets for the same string:
  "Leave this server?" at 0.32 measures 89 to 92 units. Digits share one advance
  within each font, so numbers in columns line up when right-aligned.
- Use `scripts/text_metrics.py` with an Unlinker font dump to measure strings
  for each target resolution. Fonts are Activision assets: keep dumps private
  (for example under ignored `dev-tools/local/`).

Placement:

- Horizontal: `LEFT` starts at rect x + `textalignx`; `CENTER` centres the
  measured width in the rect; `RIGHT` ends at the rect's right edge plus
  `textalignx` (OpenCJ right-aligned macros use -5).
- Vertical `MIDDLE` centres the line box in the rect. Capitals then sit very
  slightly low; compensate with `textaligny` only after a capture shows it
  (`opencj_demo.menu`: "offsets align the visible glyphs, not font boxes").
- Legacy alignment (plain `ITEM_ALIGN_LEFT/CENTER/RIGHT`) puts the baseline at
  rect y + `textaligny`; OpenCJ uses `textaligny` of about 0.8 x rect height
  (for example 10 in a 12-unit rect at scale 0.20) [OpenCJ].
- Text is not clipped to its rect. Overlong text runs past the panel;
  `autowrapped` wraps at the rect width and grows downward. Edit fields
  scroll after `maxPaintChars` characters.
- For text items, `text` wins over `dvar`; with no `text`, the dvar value is
  drawn. On edit fields `text` is a label drawn before the value, which is
  why the admin field uses `text " "` as a one-space inset [OpenCJ].
- Text beginning with `@` is a localisation reference that must exist in the
  loaded localised strings; otherwise the reference itself is shown.
- `textstyle ITEM_TEXTSTYLE_SHADOWED` adds a drop shadow; HUD text uses it
  for readability over the world.

## Drawing, focus and input

- Items draw in definition order: later items are on top [stock, OpenCJ].
- Input goes to the first focusable, visible item under the cursor in
  definition order; `mouseEnter`/`mouseExit` fire as the cursor crosses
  items [inferred from Quake 3 TA `Menu_HandleMouseMove` and OpenCJ layouts].
  Hence the OpenCJ pattern: one button defines the click area and is drawn
  first; labels, icons, borders and highlights drawn over it are
  `decoration` ("Decorations let clicks reach the row button").
- `decoration` items never take focus or mouse events. Mark every purely
  visual item as `decoration`, including text items.
- Items hidden by `visible 0` or a false `visible when` neither draw nor take
  input. Implement state variants as mutually exclusive items with the same
  rect (`route1` normal/selected in the boards, the shop `selected` bars).
- `visible when` is re-evaluated every frame, so state changes need no
  refresh action once the dvar changes.
- Hover feedback uses `setitemcolor <name> backcolor ...` in `mouseEnter` and
  the idle colour in `mouseExit`. The change is runtime state: if the menu
  closes while hovered, `mouseExit` may not run and the next open shows the
  hover colour [inferred]. Reset in `onOpen` where that would show.
- `focuscolor` on the menu colours the focused item's text. Set it to the
  menu's normal text colour so hover does not recolour labels; `COLOR_UNFOCUSED`
  in older OpenCJ menus is legacy.
- `setfocus item` in `onOpen` gives keyboard focus to a field or the safe
  default button of a dialog. Arrow keys move focus between focusable items;
  Enter runs `action` (edit fields run `accept`).
  A matching menu-level `execKeyInt` runs and returns before default arrow
  navigation [client disassembly, `Menu_HandleKey` in
  `cod4x-server/tools/cod4_dasm/src/_ui_shared.asm`]. Focused item handlers run
  first: use plain buttons for geometry-editing arrow shortcuts, not edit
  fields, sliders or lists. Check real-client input separately from native
  server tests that submit the resulting response.
- Mouse wheel is an exception to ordinary menu shortcuts: retail IW3
  `Menu_HandleKey` rejects keys 205/206 unless a visible listbox has focus.
  Adding `execKeyInt` alone to a button-only menu does not make wheel input work.
  An off-screen empty listbox can keep wheel eligibility while its physical
  cursor-outside check declines handling; menu-level shortcuts then run.
  Visible buttons must redirect focus to that receiver and relay their hover
  action through Mouse1. Keep the background behind hit targets, consume
  Mouse1 once and test the compiled relay as well as native dispatch.
  Do not describe this as client-verified without a physical-input check.
  This preserves existing binds rather than saving and overwriting them.
- Stock map menus expose neither cursor coordinates nor mouse-release callbacks
  to GSC. Do not promise true dragging from click-to-select rectangles. Perspective
  targets can use camera-space ratios with the client's actual FOV; IW3's
  centered 640x480 scale is `320 / tan(max(cg_fovMin, cg_fov*cg_fovScale)/2)`.
  Distinguish bounding-box selection from polygon/ray picking and handle the
  eye plane and viewport clipping explicitly.
- `ITEM_TYPE_MULTI` changes its dvar before running `action`, so the action
  can respond with `scriptMenuRespondOnDvarIntValue` per value
  (`opencj_hudsettings.menu`).
- Edit fields capture keyboard input while focused. For search boxes that
  must not hold focus, OpenCJ maps keys with `execKey`/`execKeyInt` to
  `exec "inputkey <key>"`, handled in GSC (`opencj_commands.menu`).

### HUDs that turn with the view (compass ownerdraws)

Menu expressions cannot read the view angle, so anything that must move with the
mouse every frame has to be drawn by a compass ownerdraw [client disassembly,
`_cg_compass.asm` in `cod4x-server/tools/cod4_dasm/src`; used by the FPS wheel
strip, `huds/hudfpswheel.gsc`]:

- `CG_PLAYER_COMPASS_TICKERTAPE` (145) and `..._NO_OBJ` (146, without objective
  icons) draw the item's own `background` material as a horizontal strip,
  scrolled on the client by the view: the centre shows texture position
  `(north yaw - view yaw) / 360`, so one texture width is 360 degrees and screen
  right is clockwise. Client dvar `compassTickertapeStretch` (0.01-1, default
  0.5) is the fraction of 360 degrees across the item. The material must wrap
  horizontally (IWI without the clamp-U flag).
- `CG_PLAYER_COMPASS_MAP` turns its picture against the view (correct for a
  wheel around a fixed pointer) but always draws the level minimap material
  (configstring 823, set by `setMiniMap` as `"<material> <ulx> <uly> <lrx>
  <lry>"`), never the item's. A per-player picture is possible by sending that
  player `SV_GameSendServerCommand("d 823 ...", true)`; the client reloads the
  minimap at once. It replaces that player's minimap.
- `CG_PLAYER_COMPASS_PLAYER` (the arrow) rotates its picture with the view,
  like a needle, so it cannot make a wheel turn past a fixed pointer.
- Compass ownerdraws scale the item's width and height by `compassSize`
  (0.65 in OpenCJ) but not its position; divide the size by it.
- North yaw is configstring 822; `graphics.gsc` sets 90 on every map.

## Menu stack and lifecycle

- `open` pushes onto the open-menu stack (16 entries; "Too many menus
  opened" [parser]). It does not close the current menu; OpenCJ navigation does
  `close self; open target;` or closes the parent explicitly.
- Statements after `close self` in the same block still run (Escape-menu
  buttons close the menu and then `exec` their command) [OpenCJ].
- `onOpen` runs every time the menu opens; reset transient dvars there and
  announce the open with a response if the server must publish state.
- `onClose` runs whenever the menu closes, including closes caused by the
  server, other menus or map changes. Put cleanup there, not only in buttons.
- `onEsc` handles Escape for the top menu. Define it on every interactive
  menu: `close self;` for pages, `close self; open opencj_ingame;` for
  settings pages opened from the Escape menu, `scriptMenuResponse` + close for
  pages with server state, and an empty block to forbid closing.
- `popup` menus in OpenCJ are full-screen (`rect 0 0 640 480`) dialogs that
  draw a dimmer, consume clicks outside the dialog with invisible,
  non-overlapping dismiss buttons and set focus to the safe button
  (`opencj_exitconfirm`, `opencj_lb_fps`). Overlapping dismiss areas with the
  dialog would steal its clicks.
- Script menus show the cursor and stop player input. `cl_bypassMouseInput 1`
  lets unhandled keys and mouse look through; restore the player's previous
  value in `onClose` (`opencj_scoreboard_input`).
- `allowedBinding "cmd"` keeps exactly one bound command working while the
  menu is open (`opencj_demo` keeps `openscriptmenu cj load`).
- HUD menus decide visibility with `visible when`. OpenCJ hides HUD while
  any menu is open (`!ui_active()`), except menus it explicitly allows with
  `menuIsOpen("...")`. Script HUD elements need matching `hideWhenInMenu`
  handling in GSC.
- `blurWorld` values of 2 to 5 are used by OpenCJ pages. Graphics settings may
  change `r_blur`; the graphics menu preserves the player's value.

## Controls cookbook

- **Button**: `ITEM_TYPE_BUTTON`, `WINDOW_STYLE_FILLED`, text centred,
  `mouseEnter`/`mouseExit` colour swap, `action { play "mouse_click"; ... }`.
- **Toggle or tab**: one button plus a two-unit indicator item per state with
  `visible when (dvarInt("x") == N)`; the server owns the selected value.
- **Cycling setting**: `ITEM_TYPE_MULTI` with `dvar` and `dvarFloatList`
  (value order must match the server list), action responds per value; hide
  the row until the server publishes a ready flag (`opencj_hud_ready`).
- **Text entry**: `ITEM_TYPE_EDITFIELD`, `dvar`, `maxChars`, `maxPaintChars`,
  `setfocus` in `onOpen`, `accept` and a button with the same action. Clear the
  dvar in `onOpen` and `onClose` when it can hold secrets.
- **Slider**: `ITEM_TYPE_SLIDER` with `dvarFloat "dvar" default min max`;
  sliders set client dvars directly, so the server must still validate the
  value it receives.
- **Lists**: list boxes need engine feeders, so script data uses fixed rows:
  N row buttons (`visible when` the row dvar is non-empty), decorations for the
  columns, a selected-row highlight, page buttons and a page label. Use the
  existing board, server-browser and command-menu macros as models.
- **Images**: `WINDOW_STYLE_SHADER` with `background "material"`; dynamic
  images use `WINDOW_STYLE_DVAR_SHADER` with `dvar`, or `exp material(...)`.
  The material must be in the fastfile (`material,` line in mod.csv); a
  missing name draws `default`. Square icons need square rects; mode icons use
  16:20 proportions.
- **Atlas cells**: one material holding many cells can select a cell through
  `exp forecolor A` when the material's shader reads alpha as an index
  (country flags in the server browser). This needs a matching material.
- **Progress bars**: a track item and a fill item with
  `exp rect W (track width * dvarFloat("progress"))`.
- **Animation**: `exp forecolor A (0.6 + 0.4 * sin(milliseconds() / 200))`
  for pulses; keep motion subtle and bounded.
- **Dynamic layout**: `exp rect X/Y/W/H` with published dvars (scoreboard
  rows), instead of many duplicated menus.

## Limits

| Resource | Limit | Source |
| --- | --- | --- |
| Precached script menus | 32 (31 usable), about 25 used | [engine] CS_MENUS, resource reference |
| Open-menu stack | 16 | resource reference, [parser] message |
| Loaded UI menus | 640 entries | resource reference |
| Menu asset pool | 1,280; menu lists 128 | resource reference |
| UI local variables | 256 | resource reference |
| Multi-choice entries | 32 per item | [engine] `multiDef_t` |
| List box columns | 16 | [engine] `listBoxDef_t` |
| `allowedBinding` | 1 per menu | [parser] message |
| Reliable command ring | 128 | resource reference |
| Items per menuDef | 256 | [probe] |

Item 257 is not rejected cleanly: its properties are applied to the menu
itself (the probe menu was renamed to the 257th item's name), the rest of the
file is reported as unknown tokens, and the linker still finishes. Count
compiled items after macro expansion; `opencj_challenges` already has 249.
Split large views into several menuDefs, as the scoreboard does with rows of
about 190 items. The linker also has a per-file buffer and an "action block too
long" limit; move very large action blocks into server logic.

## Linker quirks seen in compiled dumps

- **Errors do not fail the build.** After "Menu load error" or "ERROR:" lines
  the linker still prints `link...compress...save...done.` and writes the
  fastfile [probe]. A menu with a parse error is left out entirely, so
  `open` and `openMenu` fail at runtime. Always scan the full linker output.
- **Nested expression grouping can survive compilation incorrectly.** Builder
  010 used an outer-parenthesized half-FOV macro inside `cos(...)` and
  `sin(...)`. The linker completed without a menu error, but all 24 compiled
  `exp rect` expressions had an unmatched closing parenthesis. The client
  reported `Error: found ')' but couldn't find what it was closing` every
  frame while the menu was open. Removing that redundant macro grouping
  produced balanced expressions in builder 011. This is a demonstrated
  nested-function case, not a rule to remove required arithmetic grouping.
  Inspect expanded expressions from the exact fastfile; check parentheses,
  function arguments and representative numeric results (including bounds
  and dvar-dependent branches). A successful link, source-only balance check
  or native server button-dispatch fixture does not exercise client expression
  evaluation. Retain the failing compiled example as a regression case when
  fixing one, and distinguish offline checks from observation in the game.
- Event blocks are stored as text. Unknown commands such as
  `notARealCommand foo;` compile without a warning [probe]; typos surface only
  in game. Check every command against the language.md table.
- Menu names lowercased; quotes removed from simple action tokens.
- `origin` folded into `rect` (truncated).
- Unset properties written with defaults (`borderSize 1`, `textscale 0.55`).
- Adjacent strings merged, macros fully expanded, comments removed.
- Escaped quotes inside action strings survive as backslash-quote; check them
  in the dump whenever a command is nested in a dvar or bind.

## Build, inspect and verify

Follow the shared build reference, `docs/operations/client-assets.md`, for
staging, `mod.csv`, backups, the build and deployment; the steps below are the
menu-specific checks.

1. Stage only the intended inputs in the existing Mod Tools installation and
   run its `makeMod.py`. Read the whole linker output even when the build
   reports success: `Menu load error: <file>, line <n>` and `ERROR:` lines
   mean a menu was dropped or corrupted. "unknown menu item keyword" usually
   means a later-game keyword or a brace mismatch; a cascade of "Unknown token
   ... in menu file" means a menu closed early (brace mismatch or more than 256
   items).
2. Dump the result: `Unlinker --no-color --include-assets menu,menulist
   --output-folder <private dir> <mod.ff>`. Compare the compiled menu with the
   previous build. Confirm item count, coordinates after origin folding,
   expressions, action tokens and that unrelated menus did not change.
3. Run the existing compiled-menu checks that cover the changed menus
   (`dev-tools/tests/check_*menu*.py`, catalogue entries). A new reusable
   check belongs in the test catalogue.
4. Deploy with the private client-asset runbook (a `mod.ff` change needs a
   full server restart and size check) and verify in game with the capture
   runbook. Useful client dvars while checking: `ui_showlist 1` lists visible
   menus; `developer 1` prints why a menu or item is hidden by its
   `visible when`; `uiscript_debug` traces UI scripts.
5. Report source review, compiled inspection, automated checks and in-game
   observation separately, with the resolutions actually seen.

### Native CoD4x front-end credit

CoD4x draws its build/version and attribution outside the menu asset through
`UI_DrawBuildString`. With two open menus, that path requires the second entry
to be named `main_text`. Preserve the stock `main` / `main_text` stack and the
native credit; do not add a duplicate static replacement. A menu-only offline
preview omits this client overlay unless it is represented separately.
