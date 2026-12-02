# OpenCJ menu style

This file defines what "looks like the other OpenCJ menus" means, measured
from the shipped menus and their compiled dumps. When a rule and a sibling
menu disagree, match the sibling that the new menu sits next to and mention
the deviation in review.

## Families

| Family | Menus | Use for |
| --- | --- | --- |
| Teal panel (default) | `opencj_ingame`, `hudsettings`, `graphics`, `commands`, `shop`, `shop_confirm`, `clips`, `challenges`, `admin`, `exitconfirm`, `tutorial_*` | New pages, settings, dialogs and tools |
| Board | `leaderboard`, `runsboard`, `lb_fps` (`opencj_board_filters.inc`) | Record tables and their filters |
| Legacy frame | `servers`, `maplist`, `endmapvote` (`BG_COLOR`, 5-unit header bar) | Existing pages only; do not start new ones |
| Overlay/HUD | `demo`, `clipedit`, `hud.menu`, scoreboard | Bottom toolbars and HUD; follow the local file |

All families share the red X close control, cyan accent, `UI_FONT_NORMAL`,
middle-aligned labels and the hover teal.

## Palette (teal family)

Use these exact values. Shared macros already exist in `opencj_common.inc`
for `HIGHLIGHT_COLOR`, `WHITE_COLOR`, `LIGHTGREY_COLOR` and `NO_COLOR`;
define the rest as local macros with the menu's prefix, as
`opencj_ingame.menu` (IG_*) and `opencj_commands.menu` (CMD_*) do.

| Role | RGBA | Seen as |
| --- | --- | --- |
| Page panel | `.015 .025 .03 .98` (.94 to .98) | IG_PANEL_COLOR, CMD_BG, shop panel |
| Dialog panel / side column | `.025 .045 .052 1` | IG_NAV_COLOR, exitconfirm, tutorial |
| Inset section / card | `.035 .065 .075 1`, cards `.045 .07 .08 .95` | IG_FEATURE_COLOR, shop cards |
| Content panel in tools | `.065 .09 .105 1` | CMD_PANEL |
| Accent strip, section headers, selection | `0 .8 .85 1` | HIGHLIGHT_COLOR (shop uses `0 .8 .9 1`) |
| Divider | `.10 .23 .26 .65` | IG_DIVIDER_COLOR |
| Button idle | `.10 .19 .22 .95` (tabs use alpha 1) | IG_BUTTON_COLOR |
| Button and X hover | `.08 .38 .44 1` | IG_HOVER_COLOR |
| Text | `.90 .94 .95 1` or `WHITE_COLOR` | IG_TEXT_COLOR, CMD_TEXT |
| Muted text | `.50 .59 .62 1`; hints `LIGHTGREY_COLOR` | IG_MUTED_COLOR |
| Disabled text | `.34 .39 .41 1` | IG_DISABLED_COLOR |
| Edit field | back `.17 .21 .23 .98`, border `.3 .55 .6 1` | admin code field |
| Close X | back `.5 .04 .04 .9`, text `.92 .96 .97 1` | OPENCJ_CLOSE_BUTTON |
| Danger button | back `.28 .065 .07 1`, text `1 .65 .65 1`, hover `.55 .10 .12 1` | Exit, Leave |
| Primary filled button | back `0 .8 .9 1`, text `0 0 0 1`, hover `.08 .38 .44 1` | clip editor Submit |
| Modal dimmer | `0 0 0 .55`, full-screen alignment | dialogs |

Board family values live in `opencj_board_filters.inc` (`BOARD_*`). Reuse
those macros instead of copying numbers.

## Page anatomy

```
 PANEL_X                                          PANEL_X + PANEL_W
 +====================== accent, 2 units =========================+  PANEL_Y
 |  INSET                                                   INSET  |
 |  Title (cyan .32-.36)                                   [ X ]   |  title row
 |  Subtitle or status (muted .21)                                 |
 |  ---------------------- divider, 1 unit ----------------------  |
 |  Section header (cyan .25)          Section header              |
 |  Label        [ control ]           Label        [ control ]    |  rows
 |  ...                                                            |
 |  ---------------------- divider -------------------------------  |
 |  Hint / status line (muted .20)                     [ Back ]    |  footer
 +-----------------------------------------------------------------+
```

Rules:

1. **Menu frame.** `rect 0 0 640 480` (via `DEFAULT_RECT` or `FULLSCREEN_X/Y`),
   `style WINDOW_STYLE_EMPTY`, `focuscolor` equal to the text colour,
   `blurWorld` 2 to 5, explicit `onEsc`. Centre the panel in the 640x480 area
   unless a sibling places it differently: `PANEL_X = (640 - PANEL_W) / 2`.
2. **Panel and accent.** A filled panel, then a full-width accent strip of
   2 units at the panel's top edge, inside the panel, in `HIGHLIGHT_COLOR`.
   Boards draw the 2-unit accent directly above their panel instead.
3. **One inset per page.** Choose `INSET` (OpenCJ pages use 12 to 18; use 14
   unless matching a sibling). The title text, section headers, labels and
   dividers start at `PANEL_X + INSET`. The X, right-aligned buttons and text
   that ends at the right all end at `PANEL_X + PANEL_W - INSET`. The visible
   text start is rect x + `textalignx`, so give text rects at the content edge
   `textalignx 0`, or one named inset shared by the whole column.
4. **Title row.** Title rect at `PANEL_Y + 9` to `+14`, height 22 to 26,
   `ITEM_ALIGN_MIDDLE_LEFT`. Short single-word page titles are uppercase cyan
   at .30 to .32 (SHOP, CLIPS, CHALLENGES); longer titles are sentence case at
   .32 to .36 (HUD & notifications). Dialog titles are white at .32.
5. **Close X.** Always `OPENCJ_CLOSE_BUTTON(name, actions, x, y)` from
   `opencj_common.inc`: 26 x 22, red back, "X" at .21, teal hover, click sound.
   - `x = PANEL_X + PANEL_W - INSET - 26`: the X's right edge is the content
     right edge, mirroring the title's left inset. Boards align it with the
     right edge of their content box.
   - `y = TITLE_Y + (TITLE_H - 22) / 2`: centred on the title row.
   - Action: `close self` plus whatever the page's Escape does (send
     `"close"`, close a parent such as `opencj_ingame`). The X and `onEsc`
     must leave the same state.
   - Small popovers may use a compact X (lb_fps: 14 x 14, grey); dialogs with
     explicit Cancel/Exit buttons have no X.
6. **Dividers.** 1 unit, `IG_DIVIDER_COLOR` (teal) or `BG_NAVSEP_COLOR`
   (legacy), spanning the content width, 4 to 8 units below the block above.
7. **Footer.** Status or hint text left (muted, .20 to .21); actions right,
   `Back` last at the bottom-right corner (100 x 22) for pages opened from the
   Escape menu. Back runs `close self; open opencj_ingame;` like their Escape.

## Buttons and controls

| Kind | Size | Text | Colours |
| --- | --- | --- | --- |
| Navigation (Escape menu columns) | 80 x 20, gap 2, group gap 8 | .24 centred | idle/hover teal |
| Footer action | 90 to 100 x 22 to 24 | .24 centred | idle/hover teal |
| Dialog choice | 90 x 24, gap 12 | .24 centred | Cancel teal, destructive red |
| Tab | equal widths across the content, height 25, gap 4 | .21 centred | idle `.10 .19 .22 1`; selected: 2-unit cyan underline below |
| List row | content width x 18 to 20, pitch row + 1 to 2 | .23 to .24 middle-left, inset 5 | panel colour; hover teal; selected: 2-unit cyan bar on the left or a `.1`-alpha cyan fill |
| Settings row | label 126 + gap 4 + control 120, height 22, pitch 25 | label .23 middle-left; value .23 centred | control idle/hover teal |
| Paging | 24 x 20 `<` / `>` buttons with page text between | .21 to .24 | shown only when that page exists |
| Edit field | height 22 | .24, `textalignx 4` | field colours above |

Every button: `mouseEnter` sets hover colour and may `play "mouse_over"`;
`mouseExit` restores the idle colour; `action` starts with
`play "mouse_click";`. Disabled states are separate decoration items in the
disabled colours, not a recoloured live button.

## Text scale ladder

| Role | Scale | Colour |
| --- | --- | --- |
| Large page title | .36 to .40 | cyan or white |
| Page/dialog title | .32 | cyan (pages) or white (dialogs) |
| Section header | .25 to .26 | cyan |
| Body, labels, buttons | .22 to .24 | text |
| Hints, status, subtitles | .19 to .21 | muted or light grey |
| Dense table text, small notes | .14 to .17 | muted |

Prefer the established steps; do not invent .27 or .29. Text at .14 to .17
is only for dense tables and notes; keep anything a player must read at .19
or more. Use `ITEM_TEXTSTYLE_NORMAL` inside panels; shadowed styles are for
HUD text over the world.

## Alignment checklist

- Every coordinate is a named macro or a short expression of named macros,
  anchored to `PANEL_X`/`PANEL_Y`. The X, buttons and columns derive from the
  same content edges.
- Text in a row uses `ITEM_ALIGN_MIDDLE_*` with the row's rect, so labels and
  controls share a vertical centre. Do not mix legacy alignment into a row.
- Columns use one inset macro for header and values. The generic macros have
  different built-in insets (`FIXED_RECT_TXTLEFT` 3, `FIXED_RECT_TXTLEFT_SCALED`
  10, `FIXED_RECT_DVARLEFT` 3, `FIXED_RECT_DVARLEFT_SCALED` 5, right-aligned
  -5); mixing them caused the server-browser misalignment fixed in
  "Align server browser headers and rows".
- Icons are square (or their artwork's ratio) and centred in their cell with
  explicit offsets; centre visible artwork, not padded texture bounds.
- Measure the longest label at the largest supported scale step with
  `scripts/text_metrics.py`; keep 10% slack inside buttons and columns.
- Check the menu at 4:3 and 16:9; dimmers cover the full screen, panels stay
  inside the 640x480 area.

## Behaviour conventions

- Opening a page from the Escape menu: the button does `close self; open
  page;` (or `exec` a server command). Pages that show server data send an
  open response in `onOpen` and a close response in `onClose`.
- Settings apply immediately and the page says so; rows stay hidden until
  the server publishes a ready flag; a hint line explains the hovered row via
  a dvar set in `mouseEnter` and cleared in `mouseExit`.
- Dialogs: `popup`, full-screen dimmer, dismiss areas that do not overlap the
  dialog, `setFocus` on the safe choice, safe choice left, destructive right.
- Response names: lower_snake or `key:value`, one token. Dvar names: feature
  prefix (`opencj_ui_<feature>_`, `opencj_<feature>_` or `ocj_<feature>_`)
  matching the existing feature.
- Comments explain non-obvious constraints (why a dismiss area exists, why
  an offset is fractional), not what each item is.

## Templates

These follow shipped menus; build and inspect them before relying on exact
pixels. Replace `EXAMPLE` and the response names.

### Page

```c
#include "ui/menudef.h"
#include "ui_mp/scriptmenus/opencj_common.inc"

#define EX_PANEL_COLOR      .015 .025 .03 .98
#define EX_DIVIDER_COLOR    .10 .23 .26 .65
#define EX_TEXT_COLOR       .90 .94 .95 1
#define EX_MUTED_COLOR      .50 .59 .62 1
#define EX_BUTTON_COLOR     .10 .19 .22 .95
#define EX_HOVER_COLOR      .08 .38 .44 1

#define EX_PANEL_W          420
#define EX_PANEL_H          260
#define EX_PANEL_X          ((FULLSCREEN_X - EX_PANEL_W) / 2)
#define EX_PANEL_Y          ((FULLSCREEN_Y - EX_PANEL_H) / 2)
#define EX_INSET            14
#define EX_CONTENT_X        (EX_PANEL_X + EX_INSET)
#define EX_CONTENT_RIGHT    (EX_PANEL_X + EX_PANEL_W - EX_INSET)
#define EX_CONTENT_W        (EX_PANEL_W - (2 * EX_INSET))
#define EX_TITLE_Y          (EX_PANEL_Y + 10)
#define EX_TITLE_H          24
// OPENCJ_CLOSE_BUTTON draws a 26 x 22 button.
#define EX_CLOSE_X          (EX_CONTENT_RIGHT - 26)
#define EX_CLOSE_Y          (EX_TITLE_Y + ((EX_TITLE_H - 22) / 2))

{
    menuDef
    {
        name opencj_example
        rect DEFAULT_RECT(0 0 FULLSCREEN_X FULLSCREEN_Y)
        style WINDOW_STYLE_EMPTY
        focuscolor EX_TEXT_COLOR
        blurWorld 3
        onOpen
        {
            scriptMenuResponse "open";
        }
        onClose
        {
            scriptMenuResponse "close";
        }
        onEsc
        {
            close self;
        }

        FIXED_RECT(EX_PANEL_COLOR, EX_PANEL_X, EX_PANEL_Y, EX_PANEL_W, EX_PANEL_H)
        FIXED_RECT(HIGHLIGHT_COLOR, EX_PANEL_X, EX_PANEL_Y, EX_PANEL_W, 2)
        FIXED_RECT_TXT(1, "Example",
            UI_FONT_NORMAL, ITEM_TEXTSTYLE_NORMAL,
            .32, ITEM_ALIGN_MIDDLE_LEFT, 0, 0, NO_COLOR, HIGHLIGHT_COLOR,
            EX_CONTENT_X, EX_TITLE_Y, 300, EX_TITLE_H)
        OPENCJ_CLOSE_BUTTON(exit, close self, EX_CLOSE_X, EX_CLOSE_Y)
        FIXED_RECT(EX_DIVIDER_COLOR, EX_CONTENT_X,
            (EX_TITLE_Y + EX_TITLE_H + 6), EX_CONTENT_W, 1)
    }
}
```

### Footer button

```c
#define EX_BUTTON(_name, _label, _response, _x, _y) \
    itemDef \
    { \
        name _name \
        rect DEFAULT_RECT(_x _y 100 22) \
        type ITEM_TYPE_BUTTON \
        style WINDOW_STYLE_FILLED \
        backcolor EX_BUTTON_COLOR \
        forecolor EX_TEXT_COLOR \
        text _label \
        textfont UI_FONT_NORMAL \
        textscale .24 \
        textalign ITEM_ALIGN_MIDDLE_CENTER \
        visible 1 \
        mouseEnter \
        { \
            setitemcolor _name backcolor EX_HOVER_COLOR; \
            play "mouse_over"; \
        } \
        mouseExit \
        { \
            setitemcolor _name backcolor EX_BUTTON_COLOR; \
        } \
        action \
        { \
            play "mouse_click"; \
            scriptMenuResponse _response; \
        } \
    }
```

### Dialog

Copy `opencj_exitconfirm.menu`: `popup`, `setFocus` on the cancel button in
`onOpen`, a dimmer with `HORIZONTAL_ALIGN_FULLSCREEN VERTICAL_ALIGN_FULLSCREEN`,
four dismiss buttons that surround the dialog without overlapping it, a
`.025 .045 .052 1` panel with the 2-unit accent, a white .32 title, a .22
light-grey body, Cancel (teal) left and the destructive choice (danger
colours) right, 90 x 24 with a 12-unit gap.

### Settings row

Copy `HUD_ROW` from `opencj_hudsettings.menu`: a label decoration and an
`ITEM_TYPE_MULTI` control whose `action` sends one response per value, hidden
until the server sets the ready flag, with hint text set on hover.

## Review checklist

- [ ] Family chosen; colours come from the palette or shared macros.
- [ ] Accent, title, X and content edges follow the anatomy rules.
- [ ] Insets consistent within each column; no mixed generic text macros.
- [ ] Every non-interactive item is `decoration`; one button per click area.
- [ ] Hover, click sounds and focus colour match siblings.
- [ ] Escape, X and Back leave the same state; `onClose` cleans up.
- [ ] Responses are single tokens and validated in GSC.
- [ ] Labels measured with slack; checked at 4:3 and 16:9 or reported unchecked.
- [ ] R1 layout: one property and one action statement per line.
