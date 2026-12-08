---
name: opencj-menus
description: Create, change, review or debug CoD4 (IW3) menu files for OpenCJ, including script menus, popups, settings pages, HUD menus, menu actions, expressions, dvar data flow, GSC menu responses, layout, text alignment and the OpenCJ visual style with its red X close button. Also use opencj-coding-guidelines.
---

# OpenCJ menus

CoD4 menus are compiled data, not a scripting language. Almost every surprise
comes from the linker, the 640x480 virtual screen, the font system or the
server's menu-response path. Read the reference that matches the task before
writing; do not rediscover these rules by trial builds.

Read `opencj-coding-guidelines` and the current core instructions first. Menu
files are first-party code: R1 applies (one property per line, one action
statement per line, braces on their own lines) and R14 applies to anything a
menu sends to the server. Read `.github/instructions/client-assets.instructions.md`
and, for new menus or precached names, the client resource review rule.
Build-tool locations, deployment targets and capture rules come from the
private operator notes and runbooks, never from this skill.

For an authored moving 3D background, also use
[render-opencj-menu-animation](../render-opencj-menu-animation/SKILL.md).
It covers scene construction, character animation, motion review and packing.

## References

- [references/language.md](references/language.md): every IW3 menuDef/itemDef
  keyword, item type, expression function, action command and key code, with
  what is verified for IW3 and what belongs only to later games.
- [references/runtime.md](references/runtime.md): registration and precache,
  server/client data flow, coordinates and widescreen, text metrics, drawing
  and input order, menu stack, controls cookbook, limits, linker quirks and
  verification.
- [references/opencj-style.md](references/opencj-style.md): how OpenCJ menus
  stay consistent: families, palette, page anatomy, the shared red X, buttons,
  text scales, alignment rules, dialogs, lists and copyable templates.
- `scripts/text_metrics.py`: text width and height in virtual units from an
  Unlinker font dump, per screen height. Use it before tightening labels.
  Dump the fonts privately once, for example
  `Unlinker --no-color --include-assets font --output-folder dev-tools/local/<dir>
  <game>/zone/english/localized_code_post_gfx_mp.ff`, then pass
  `--fonts-dir <dir>/fonts --scale 0.24 --fit-width 100 "Label"`.

## Source map

- Menus: `client-mod/cod4/ui_mp/scriptmenus/opencj_*.menu`; shared macros in
  `opencj_common.inc` (OPENCJ_CLOSE_BUTTON, FIXED_RECT*, BUTTON_RECT*) and
  `opencj_board_filters.inc`. HUD menus: `client-mod/cod4/ui_mp/hud.menu`,
  `opencj_scoreboard.menu`. Menu lists: `ui_mp/ingame.txt`, `ui_mp/hud.txt`.
  Menus the game opens itself replace stock ones through their stock list
  name: the front end through `ui_mp/menus.txt`, the map loading screen
  (`connect`) through `ui_mp/code.txt`.
- Registration: `client-mod/cod4/mod.csv` (`menufile,` lines) and
  `precacheMenu` calls in `server-gsc/opencj` (count them before adding one).
- Server handlers: `server-gsc/opencj/menus/*.gsc`, `menus.gsc`, `util.gsc`
  (`execClientCmd`, `setALotOfCvars`) and feature files such as `shop.gsc`.
- Stock references: the Mod Tools `raw/ui` and `raw/ui_mp` trees, including
  `ui/menudefinition.h` and `ui/menudef.h`. They are external inputs.
- Existing checks: `dev-tools/tests/check_*menu*.py` read Unlinker output.
  UI reference pages live in `docs/reference/ui/`.

## Workflow

1. **Choose the menu kind.** Server-opened page or dialog (precached script
   menu), page opened only from another menu, HUD overlay (hud.txt, no input),
   or hidden helper (clientcmd-style onOpen that closes itself). The kind fixes
   registration, focus and input behaviour; see runtime.md "Registration".
2. **Check budgets.** A new precached name uses one of 31 usable script-menu
   slots, already about 80% used. Prefer extending an existing menu, or a
   client-only `open` when no server response is needed. Record the review
   required by the client resource rule.
3. **Design from the nearest sibling.** Pick the family and copy its anatomy
   from opencj-style.md: panel, 2-unit accent, title row, shared red X,
   content inset, button sizes, text scales. Derive every coordinate from named
   macros anchored to the panel origin; no unexplained literals.
4. **Define the data contract.** Name dvars with the feature prefix, list each
   response string, and decide what the server publishes on open. Treat every
   response as untrusted: validate menu name, exact response format, state and
   permission in GSC. Hidden buttons are not access control.
5. **Write the menu.** Follow R1 layout and the local macro style. Use
   `visible when` for state, `decoration` for everything that must not take
   input, separate items for state variants, and one owning button per click
   area. Keep response strings free of spaces and quotes.
6. **Write the GSC side.** Precache once in init, open with `openMenu`, handle
   `menuresponse` in a thread with `endon("disconnect")`, filter by
   `toLower(menu)`, reject anything unexpected, throttle `setClientCvar` bursts
   and cancel reads that belong to a closed menu.
7. **Build and inspect compiled output.** Stage only intended inputs in the
   existing Mod Tools installation and run its `makeMod.py`. Read the whole
   linker log: menu errors do not fail the build. Then dump with Unlinker and
   compare the compiled menu (names lowercased, quotes stripped, origin folded
   into rect, defaults filled in, item count at most 256).
   Check changed compiled expressions for balanced parentheses and evaluate
   representative inputs. A clean linker log and server button tests do not
   prove that the client's per-frame expressions are valid; see runtime.md
   "Linker quirks seen in compiled dumps" for the nested-grouping failure.
   For animation, use the timing/diagnosis guidance in runtime.md: bounds guards
   and a shared frame snapshot are different guarantees. Verify the actual
   disconnected clock and draw cost before changing the playback architecture.
8. **Verify in game.** Deploy per the private client-asset runbook, then follow
   the capture runbook (game-only, brief, release immediately). Check alignment
   at more than one resolution or report that only one was checked. Report
   source review, build, compiled inspection and in-game checks separately.

## Rules that are easy to get wrong

- The linker prints "done" and writes `mod.ff` even after `Menu load error`
  lines. A menu with a parse error is silently missing, and unknown action
  commands compile without warning. Scan the log and the dump every build.
- A menuDef holds at most 256 items after macro expansion. Item 257 overwrites
  the menu's own properties (even its name) instead of failing cleanly.

- A precached script menu loads from `ui_mp/scriptmenus/<name>.menu`; keep
  the file name, menuDef name and precache name identical and lowercase.
- `scriptMenuResponse` reaches GSC with a menu name only if that menu is
  precached; otherwise the name is the raw index text. Responses sent before a
  map change are dropped.
- IW3 has no `if`/`else` in actions and only `exp text`, `exp material`,
  `exp rect X/Y/W/H` and `exp forecolor A` on items. Use `*OnDvar*Value`
  commands, `visible when` variants or server logic instead.
- `origin` is rounded by the linker; put fractional offsets in `rect`.
- The first focusable item under the cursor takes the click; draw one button
  first and put labels and icons above it as `decoration`.
- Text width depends on which font asset the resolution selects; leave at
  least 10% horizontal slack and use `scripts/text_metrics.py`.
- `setitemcolor` changes runtime state that survives closing the menu; reset
  colours in `onOpen` where a stuck hover would be visible.
- Actions after `close self` still run. `open` does not close other menus.
- Give every interactive menu an explicit `onEsc`; an empty block blocks Esc.
- `HORIZONTAL_ALIGN_FULLSCREEN` stretches horizontally; use it only for
  dimmers and fills, never for text, icons or the close button.
