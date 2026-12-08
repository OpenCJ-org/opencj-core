# OpenCJ main menu

The OpenCJ front end replaces the multiplayer main menu while the OpenCJ mod
is loaded. It is separate from the server-opened Escape menu. Starting the base
game without the mod still shows the base game's menu.

The main action connects to `de.opencj.net:28960` (OpenCJ main-de).
Browse servers, Controls, Options, Profiles, Mods and Local server retain their
stock destinations. Create a Class, Rank & Challenges and Singleplayer are not
offered in this front end.

Quit and Escape open a confirmation dialog. Stay has initial keyboard focus;
Escape closes that dialog. Confirming Quit uses the client's normal Quit action.

Main-menu music is disabled. The stock music alias resolves to a silent sound,
so opening a profile or local-server page cannot restart it. UI clicks and
gameplay audio settings are unchanged.

The footer replaces the stock online-play notice with `opencj.net` and
`discord.opencj.net`. Both cards open the community information panel.
The supported CoD4x UI dispatcher has no HTTP browser-launch action;
`openurl` handles `cod4://` game connections only. The panel therefore gives
addresses to enter in a web browser instead of claiming to open one.

## Registration and layout

[main.menu](../../../client-mod/cod4/ui_mp/main.menu) preserves the stock
`main` and `main_text` names and profile initialization.
[menus.txt](../../../client-mod/cod4/ui_mp/menus.txt) registers the front end,
its dialogs and the stock dependencies.

CoD4x draws its build/version and attribution text through the native
`UI_DrawBuildString` path. Keep the `main` / `main_text` stack so that credit
remains visible; do not replace it with a static menu label. Offline menu-only
previews must account for this separate client overlay. A separate `menufile` entry alone
does not add a new menu name to the front-end loaded-menu list.

The front-end list reuses the same `ui_mp/scriptmenus/ingame_options.menu`
wrapper as the in-game list. In the supported Mod Tools input that wrapper
includes `ui_mp/options.menu`, defining `main_controls` and `main_options`.
Loading both paths separately duplicates those names and fails the linker.

The in-game list omits the unused stock class editor and stock challenge pages.
Their nested menus consume asset headers even when no OpenCJ action opens them.
Keep the combined base/mod/map definitions within the server menu pool as well
as the client pool; counting only unique names understates retained overrides.

Text and controls stay in the centered 640 by 480 virtual area. The full-screen
fill covers wider displays without stretching text or icons. The main action
is cyan and Quit uses the shared danger palette.

Build and inspect the compiled menu with the
[client-asset procedure](../../operations/client-assets.md). A source check or
offline render does not establish real-client appearance or navigation.

## Moving background

For a new scene or visual revision, use the
[rendering skill](../../../.agents/skills/render-opencj-menu-animation/SKILL.md).
It connects scene authoring, motion review and the existing packaging tools.

The background is an offline render of genuine CoD4 character and weapon meshes
using stock movement clips. Small matching platforms float above steep bounces
against a starry galaxy backdrop with detailed distant planets. The character air-strafes down to the face, rebounds
forward, and lands on the next platform. That landing platform becomes the
starting platform as the scene repeats at the next bunnyhop; there is no turn
back to the previous platform.
The camera follows at a fixed distance and angle, with no pullback or zoom during
the approach.

The trajectory illustrates the documented CoDJumper bounce and soft landing.
It is an authored and retimed sequence, not a captured native gameplay run. No
gameplay physics or run eligibility changes.

The nine-second loop plays at 24 FPS. Motion switches between the animation and
a chosen takeoff still without changing gameplay settings. The 216-frame
composition is authored at 2560x1440: a fixed lossless sky and cropped RGBA
foreground pages preserve the native pixels without storing a full screen for
every frame. The menu selects frames locally; it sends no server responses
and starts no cinematic or audio playback. See the
[frame pipeline](../../../client-mod/assets/main-menu/video/README.md),
[animation inputs](../../../client-mod/assets/main-menu/animation-inputs.md),
[material and render inputs](../../../client-mod/assets/main-menu/video/material-inputs.md),
[planetary sources](../../../client-mod/assets/main-menu/video/planet-inputs.md) and
[scene recipe](../../../client-mod/assets/main-menu/scene.json). Original game
models and animation binaries remain external build inputs under their own terms.
