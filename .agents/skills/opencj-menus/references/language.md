# IW3 menu language reference

Evidence labels used below:

- **[parser]** present in the keyword, command or function tables of the
  CoD4 1.7 client executable and the Mod Tools `linker_pc.exe`.
- **[stock]** used by stock `raw/ui` or `raw/ui_mp` menus.
- **[OpenCJ]** used by a shipped OpenCJ menu or seen in its compiled dump.
- **[probe]** compiled by the Mod Tools linker in an isolated probe build and
  inspected with Unlinker (December 2026).
- **[inferred]** derived from the above, Quake 3 Team Arena ancestry or later
  Call of Duty games. Verify in game before relying on it.

Later games (IW4/IW5/T4) added keywords and commands that IW3 rejects or
ignores. Generic menu tutorials and the OpenAssetTools parser cover those
games too; check this file before copying their syntax.

## Files and compilation

A `.menu` file holds one or more menus inside outer braces:

```c
#include "ui/menudef.h"

{
    assetGlobalDef
    {
        fadeClamp 1.0
    }

    menuDef
    {
        name "example"
    }

    menuDef
    {
        name "example two"
    }
}
```

`assetGlobalDef` accepts only `fadeClamp`, `fadeCycle`, `fadeAmount` and
`fadeInAmount` and copies them into the following menus [parser]. A menu list
(`.txt`) holds `loadMenu { "ui_mp/path.menu" }` entries [stock].

The linker compiles menus into `mod.ff` at build time; the game does not
reparse OpenCJ source files. What the linker writes is what runs, so inspect
the Unlinker dump when behaviour and source disagree (runtime.md).

### Preprocessor

The linker uses the botlib-style precompiler [parser]:

- `#include "ui_mp/scriptmenus/file.inc"` (paths relative to the raw root),
  `#define`, `#undef`, `#ifdef`, `#ifndef`, `#if`, `#elif`, `#else`, `#endif`.
  `#line` and `#pragma` are rejected. `$evalint(...)` and `$evalfloat(...)`
  evaluate constant expressions.
- There are no zero-parameter function-like macros: `#define NAME() body`
  defines `NAME` and leaves `()` after every use, which breaks runtime
  expressions (`when((x == 1) ())`). Define such a macro without parentheses
  [OpenCJ `opencj_endmapvote.menu`, Unlinker].
- Parameterised macros, multi-line bodies with trailing backslashes, `#param`
  stringising and `##` pasting work [OpenCJ]. Macro arguments may span lines
  without backslashes [OpenCJ]. A comma ends an argument, so pass action lists
  that need commas through a separate macro.
- In a macro-expanded item, include both alignment values after the four
  `rect` dimensions (OpenCJ `DEFAULT_RECT(...)`). Expansion can place the next
  property on the same logical line, where the parser expects alignment integers.
- Adjacent string literals merge: `"click_"#_name` compiles to `click_exit`
  [OpenCJ].
- Parenthesised arithmetic in numeric properties is folded at compile time:
  `rect ((640 - W) / 2) 40 W 22` [OpenCJ]. Runtime expressions are separate;
  see "Expressions".
- `menudef.h` includes `menudefinition.h` (type, style, align and font
  constants) and defines `FULLSCREEN`, `COLOR_FOCUSED`, `COLOR_UNFOCUSED`,
  `TEXTSIZE_*` and similar shortcuts [stock].

### Tokens and strings

- Keywords are case-insensitive (`onEsc`, `onESC`) [parser].
- Strings use double quotes. A literal quote inside an action string is
  written as backslash-quote. Inside a macro body write three backslashes and a
  quote so one backslash-quote remains after expansion [OpenCJ
  `opencj_scoreboard_setup.inc`].
- In event blocks the linker re-tokenises statements and drops quotes around
  simple tokens: `play "mouse_click";` compiles to `play mouse_click;`. Quote
  console commands that contain spaces or semicolons; never rely on quotes to
  carry meaning into a command that the client parses again.
- Menu names are lowercased by the linker ("Onscreen Records" becomes
  "onscreen records") and may contain spaces. Lookups are case-insensitive.
- Item names need not be unique. Commands that take an item name act on every
  item with that name or `group` [inferred from stock and OpenCJ use].
- `//` and `/* */` comments are allowed everywhere outside strings.

## menuDef keywords

Complete IW3 table [parser]:

| Keyword | Value | Notes |
| --- | --- | --- |
| `name` | string | Required. Must match the file and precache name for script menus. |
| `rect` | x y w h [halign valign] | Menu origin and size; items are positioned relative to it. |
| `fullscreen` | 0/1 | 1 for front-end menus that replace the 3D view; in-game menus use 0. |
| `style` | WINDOW_STYLE_* | Script menus normally use `WINDOW_STYLE_EMPTY`. |
| `visible` | 1, 0 or `when ( expr )` | HUD menus use `when`; `visible ( expr )` without `when` is a parse error [probe]. |
| `onOpen`, `onClose`, `onESC` | `{ actions }` | Lifecycle handlers; see runtime.md. |
| `border`, `borderSize`, `backcolor`, `forecolor`, `bordercolor`, `outlinecolor`, `disablecolor`, `background` | | Menu window drawing; rarely useful. |
| `focuscolor` | r g b a | Text colour of the focused item. OpenCJ sets it to the menu text colour. |
| `ownerdraw`, `ownerdrawFlag` | int | Engine-drawn menu content. |
| `popup` | flag | Popup menu; OpenCJ dialogs use it with a full-screen rect. |
| `outOfBoundsClick` | flag | Lets the menu handle clicks outside its rect [inferred]. |
| `soundLoop` | alias | Looping menu music. |
| `fadeClamp`, `fadeCycle`, `fadeAmount`, `fadeInAmount` | numbers | Used by `fadein` and `fadeout`. |
| `execKey "c"` | `{ actions }` | One printable character. |
| `execKeyInt N` | `{ actions }` | Numeric key code (table below). |
| `blurWorld` | float >= 0 | Blurs the 3D view behind the menu. |
| `legacySplitScreenScale` | flag | Console split-screen only. |
| `hiddenDuringScope`, `hiddenDuringFlashbang`, `hiddenDuringUI` | flag | HUD hiding conditions. |
| `allowedBinding` | "command" | One bound command that still runs while the menu is open; a second is an error. |
| `exp rect X ( expr )`, `exp rect Y ( expr )` | | Only X and Y on menus. |
| `itemDef` | `{ ... }` | Item definition. |

Not in IW3: `onRequestClose`, menu `onFocus`, menu `exp rect W/H`,
`openSound`, `closeSound`, `textOnlyFocus`, `onFocusDueToClose`.

## itemDef keywords

Window and placement [parser]: `name`, `group`, `rect x y w h [halign valign]`,
`origin x y`, `style`, `border`, `borderSize`, `bordercolor`, `backcolor`,
`forecolor`, `outlinecolor`, `disablecolor`, `background "material"`,
`visible 1|0|when(expr)`, `decoration`, `type`, `ownerdraw`, `ownerdrawFlag`,
`align`.

Text [parser]: `text`, `textfont`, `textscale`, `textstyle`, `textalign`,
`textalignx`, `textaligny`, `autowrapped`, `textsavegame`,
`textcinematicsubtitle`, `textfile`. Leave the last three alone in MP menus.

Events [parser]: `onFocus`, `leaveFocus`, `mouseEnter`, `mouseExit`,
`mouseEnterText`, `mouseExitText`, `action`, `accept` (edit field Enter),
`doubleclick` (list boxes). `special` is in the table but its meaning is not
established; do not use it. The linker also accepts `execKey` and
`execKeyInt` inside an item [probe]; that they fire only while the item has
focus is inferred. OpenCJ uses the menu-level form.

Dvar binding [parser]: `dvar`, `dvarTest`, `enableDvar { "v1" ; "v2" }`,
`disableDvar { ... }`, `showDvar { ... }`, `hideDvar { ... }`,
`focusDvar { ... }`, `dvarFloat "name" default min max`,
`dvarStrList { "Label" "value" ... }`, `dvarFloatList { "Label" 0 ... }`,
`dvarEnumList`, `maxChars`, `maxCharsGotoNext`, `maxPaintChars`, `focusSound`.
`showDvar`/`hideDvar` compare the `dvarTest` dvar with the listed strings;
`hideDvar { "" }` hides the item while the dvar is empty [OpenCJ].

List box [parser]: `feeder`, `elementwidth`, `elementheight`, `elementtype`,
`columns N pos width maxChars align ...`, `notselectable`, `noscrollbars`,
`usepaging`, `horizontalscroll`, `selectBorder`, `selectIcon`.
Game message window: `gamemsgwindowindex`, `gamemsgwindowmode`.

Runtime expressions on items, the complete IW3 set [parser]:

```c
exp text ( expression )
exp material ( expression )
exp rect X ( expression )
exp rect Y ( expression )
exp rect W ( expression )
exp rect H ( expression )
exp forecolor A ( expression )
```

The parser rejects anything other than `A` after `exp forecolor` [probe]. There is no
`exp backcolor`, `exp forecolor RGB`, `exp glowcolor`, `exp disabled` or
`exp textaligny` in IW3. Colour changes need separate items with
`visible when`, or `setitemcolor` from an event.

Defaults visible in compiled dumps: `borderSize 1`, `textscale 0.55`,
`forecolor 1 1 1 1`, `type ITEM_TYPE_TEXT`. Always set `textscale` and
`textfont` explicitly on text.

## Item types

| Type | Value | Purpose and requirements |
| --- | --- | --- |
| `ITEM_TYPE_TEXT` | 0 | Static or dvar text. Default type. Add `decoration` unless it must react. |
| `ITEM_TYPE_BUTTON` | 1 | Clickable; `action` runs on click or Enter. |
| `ITEM_TYPE_RADIOBUTTON` | 2 | Legacy toggle. |
| `ITEM_TYPE_CHECKBOX` | 3 | Legacy check box. |
| `ITEM_TYPE_EDITFIELD` | 4 | Text entry bound to `dvar`; `maxChars`, `maxPaintChars`, `accept`. |
| `ITEM_TYPE_COMBO` | 5 | Legacy drop-down. |
| `ITEM_TYPE_LISTBOX` | 6 | Needs an engine `feeder`; script data cannot fill it. |
| `ITEM_TYPE_MODEL` | 7 | Model view; not used in MP mods. |
| `ITEM_TYPE_OWNERDRAW` | 8 | Engine-drawn content (`ownerdraw CG_*` / `UI_*`). |
| `ITEM_TYPE_NUMERICFIELD` | 9 | Numeric entry bound to `dvar`. |
| `ITEM_TYPE_SLIDER` | 10 | `dvarFloat "dvar" default min max`. |
| `ITEM_TYPE_YESNO` | 11 | Boolean dvar toggle. |
| `ITEM_TYPE_MULTI` | 12 | Cycles `dvarStrList` / `dvarFloatList` values, at most 32. |
| `ITEM_TYPE_DVARENUM` | 13 | Cycles an enum dvar's values. |
| `ITEM_TYPE_BIND` | 14 | Key binder; `dvar` holds the bound command. |
| `ITEM_TYPE_MENUMODEL` | 15 | Front-end model. |
| `ITEM_TYPE_VALIDFILEFIELD` | 16 | Edit field limited to file-name characters. |
| `ITEM_TYPE_DECIMALFIELD` | 17 | Decimal numeric entry. |
| `ITEM_TYPE_UPREDITFIELD` | 18 | Upper-case edit field. |
| `ITEM_TYPE_GAME_MESSAGE_WINDOW` | 19 | Kill feed or chat style message window. |

`type` must come before properties that depend on it: `dvarFloatList` before
`type ITEM_TYPE_MULTI` is a parse error that drops the whole menu [probe]. Put
`type` first after `name`/`rect`, before `dvarFloatList`, `maxChars`,
`columns` and other type data.

## Constants

Window styles: `WINDOW_STYLE_EMPTY` 0, `FILLED` 1 (backcolor), `GRADIENT` 2,
`SHADER` 3 (`background` material tinted by `forecolor`), `TEAMCOLOR` 4,
`DVAR_SHADER` 5 (material name read from `dvar`, tinted by `forecolor`),
`LOADBAR` 6.

Borders: `WINDOW_BORDER_NONE` 0, `FULL` 1, `HORZ` 2, `VERT` 3, `KCGRADIENT` 4,
`RAISED` 5, `SUNKEN` 6. Width comes from `borderSize`; the board macros
compensate with one-unit "border fix" offsets, so measure borders in captures.

Text alignment (`textalign`): horizontal `LEFT` 0, `CENTER` 1, `RIGHT` 2,
combined with vertical `LEGACY` 0, `TOP` 4, `MIDDLE` 8, `BOTTOM` 12. Use the
combined names, such as `ITEM_ALIGN_MIDDLE_LEFT` (8) and
`ITEM_ALIGN_MIDDLE_CENTER` (9). Plain `ITEM_ALIGN_LEFT` is the legacy mode:
the baseline sits at `rect y + textaligny`.

Text styles: `ITEM_TEXTSTYLE_NORMAL` 0, `BLINK` 1, `SHADOWED` 3,
`SHADOWEDMORE` 6, `MONOSPACE` 128.

Fonts: `UI_FONT_DEFAULT` 0 and `UI_FONT_NORMAL` 1 choose an asset by real
pixel scale; `UI_FONT_BIG` 2, `UI_FONT_SMALL` 3, `UI_FONT_BOLD` 4,
`UI_FONT_CONSOLE` 5, `UI_FONT_OBJECTIVE` 6. OpenCJ uses `UI_FONT_NORMAL`.

Rect alignment: `HORIZONTAL_ALIGN_SUBLEFT` 0 (default, 4:3 area), `LEFT` 1,
`CENTER` 2, `RIGHT` 3, `FULLSCREEN` 4 (stretch), `NOSCALE` 5, `TO640` 6,
`CENTER_SAFEAREA` 7; the vertical set mirrors it (`SUBTOP` ... `TO480`).
Runtime.md explains their effect.

## Expressions

Used by `visible when ( ... )` and `exp ... ( ... )`. The linker tokenises
them and the client evaluates them every frame [parser]. A trailing `;` after
`when(...)` is optional.

Operators: `* / % + -`, `! < <= > >= == != && ||`, `& | ~ << >>`, parentheses
and commas. Strings concatenate with `+`. Comparisons work on strings and
numbers.

The client has no unary minus [client `_ui_expressions.asm`]. A minus with no
operand before it works only at the very start of an expression (stock
`(- 64)`); anywhere else it takes the operand before it, so
`dvarInt("x") == -1` prints "Error: Invalid operation - missing parameter
inside function or parenthesis" and "Error: stray operands in expression" on
every evaluation, while the menu still compiles. Write `(0 - 1)`.
`dev-tools/tests/check_menu_expressions.py` (group `compiled-menus`, run by
`client_release.py compare`) parses every linked expression of a build the way
the client does and rejects this, operators without operands and stray
operands.

Functions [parser], with their use for OpenCJ:

| Function | Use |
| --- | --- |
| `dvarInt("d")`, `dvarBool("d")`, `dvarFloat("d")`, `dvarString("d")` | Main state source; the server publishes dvars. Quote the name. |
| `localVarInt(n)`, `localVarBool(n)`, `localVarFloat(n)`, `localVarString(n)` | Client-only UI state set by `setLocalVar*`. |
| `menuIsOpen("menu")`, `ui_active()` | HUD visibility relative to open menus. |
| `milliseconds()`, `sin(x)`, `cos(x)`, `min(a, b)`, `max(a, b)` | Pulses and animation. |
| `int(x)`, `float(x)`, `string(x)` | Conversions. |
| `secondsAsTime(s)`, `secondsAsCountdown(s)`, `timeLeft()` | Time text. |
| `locString("@REF")` | Localised string reference. |
| `tableLookup("file.csv", col, value, col)` | String table loaded in the fastfile. |
| `keyBinding("command")` | Key bound to a command, for hints. |
| `inkillcam()`, `flashbanged()`, `scoped()`, `selecting_location()`, `scoreboard_visible()`, `isIntermission()`, `spectatingClient()`, `hudFade("name")`, `gameMsgWndActive(i)` | HUD conditions. |
| `team()`, `otherteam()`, `player(...)`, `marinesField(...)`, `opforField(...)`, `gametype()`, `gametypeName()`, `gametypeDescription()` | Stock team and gametype data. |
| `stat(n)`, `statRangeAnyBitsSet(...)`, `scoreAtRank(n)` | Ranked stats; meaningless for OpenCJ. |
| `adsJavelin()`, `weapLockBlink(...)`, `weapAttackTop()`, `weapAttackDirect()`, `actionSlotUsable(n)` | Weapon HUD. |
| `inLobby()`, `inPrivateParty()`, `privatePartyHost()`, `privatePartyHostInLobby()`, `aloneInParty()`, `writingData()`, `friendsOnline()`, `maxRecommendedPlayers()`, `acceptingInvite()` | Console and front-end only. |

The parser reports "MAX_TOKENS_PER_STATEMENT" and "evaluation stack overflow"
for oversized statements. Let the server reduce complicated state to one
published dvar instead of building long client conditions.

## Event actions

Statements end with `;`. IW3 actions have no `if`, `else`, loops, variables
or arithmetic [parser]. The complete command table:

| Command | Effect |
| --- | --- |
| `open menu`, `close menu`, `close self` | Open or close a loaded menu. |
| `ingameopen menu`, `ingameclose menu` | Same, only while in game. |
| `showMenu menu`, `hideMenu menu` | Show or hide without opening or closing. |
| `show item`, `hide item` | Item visibility; `visible when` still applies. |
| `fadein item`, `fadeout item` | Fade using the menu fade settings. |
| `setcolor backcolor r g b a` (also `forecolor`, `bordercolor`) | Colour of the current item. |
| `setitemcolor item backcolor r g b a` (also `forecolor`, `bordercolor`) | Colour of the named items. |
| `setbackground item material` | Replace an item's material. |
| `focusfirst`, `setfocus item`, `setfocusbydvar dvar` | Keyboard focus. |
| `setdvar dvar value` | Set a client dvar immediately. |
| `exec "cmd"` | Queue a console command; it runs after the current frame. |
| `execnow "cmd"` | Run a console command immediately. |
| `execOnDvarStringValue d v "cmd"` (also `Int`, `Float` and the `execNowOnDvar*` forms) | The only conditional actions. |
| `play alias` | Play a sound alias such as `mouse_over` or `mouse_click`. |
| `scriptMenuResponse "text"` | Send a response to GSC (runtime.md). |
| `scriptMenuRespondOnDvarStringValue d v "text"` (also `Int`, `Float`) | Conditional response. |
| `setLocalVarBool name value` (also `Int`, `Float`, `String`) | Client UI variable. |
| `feederTop`, `feederBottom` | List box scrolling. |
| `openforgametype`, `closeforgametype` | Gametype-specific menus. |
| `statclearbitmask`, `statsetusingtable`, `statclearperknew` | Ranked create-a-class only. |
| `uiScript name args` | Engine UI scripts, below. |

`uiScript` names in IW3 [parser]: `openMenuOnDvar`, `openMenuOnDvarNot`,
`closeMenuOnDvar`, `closeMenuOnDvarNot` (`uiScript openMenuOnDvar dvar value
menu`), `clearError`, `update`, `StartServer`, `RefreshServers`,
`RefreshFilter`, `UpdateFilter`, `StopRefresh`, `ServerStatus`, `ServerSort`,
`JoinServer`, `closeJoin`, `addFavorite`, `deleteFavorite`, `createFavorite`,
`voteMap`, `voteTypeMap`, `voteGame`, `voteKick`, `voteTempBan`, `mutePlayer`,
`loadArenas`, `loadGameInfo`, `LoadMods`, `RunMod`, `ClearMods`, `Leave`,
`Quit`, `Controls`, `closeingame`, `getLanguage`, `verifyLanguage`,
`updateLanguage`, `startSingleplayer`, `setPbClStatus`, `getCDKey`,
`verifyCDKey`, player-profile commands and `clearLoadErrorsSummary`.

Useful console commands for `exec`: `vstr dvar`, `setfromdvar dst src`,
`set`, `seta`, `setu`, `bind`, `toggle`, `openscriptmenu menu response`,
`disconnect` and `connect`. A command the client does not know is forwarded
to the server as a client command [OpenCJ admin menu].

## Key codes for execKeyInt

Read from the CoD4 client's own key-name table:

| Key | Code | Key | Code |
| --- | ---: | --- | ---: |
| TAB | 9 | ENTER | 13 |
| ESCAPE | 27 | SPACE | 32 |
| SEMICOLON | 59 | BACKSPACE | 127 |
| COMMAND | 150 | CAPSLOCK | 151 |
| PAUSE | 153 | UPARROW | 154 |
| DOWNARROW | 155 | LEFTARROW | 156 |
| RIGHTARROW | 157 | ALT | 158 |
| CTRL | 159 | SHIFT | 160 |
| INS | 161 | DEL | 162 |
| PGDN | 163 | PGUP | 164 |
| HOME | 165 | END | 166 |
| F1 to F12 | 167 to 178 | KP_HOME to KP_EQUALS | 182 to 199 |
| MOUSE1 to MOUSE5 | 200 to 204 | MWHEELDOWN | 205 |
| MWHEELUP | 206 | AUX1 to AUX16 | 207 to 222 |

Printable keys use `execKey "a"`. Quake-derived key headers that put the
arrow keys at 132 to 135 are wrong for CoD4.
