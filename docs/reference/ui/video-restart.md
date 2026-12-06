# Client video restart

## Behavior

A player's `vid_restart` (typed in the console or run by the stock video option
menus) reloads the client game module. Afterwards the client sends the `vdr`
command. The engine's handler for it calls `CodeCallback_VidRestart` on the
player, only while the server runs a map and the player is in the game.
`server-gsc/opencj/events/vidrestart.gsc` then sends again:

- the Esc menu (`g_scriptMainMenu`): the in-game menu, or the demo menu during
  playback. `openCJ\menus::setScriptMainMenu` records each change;
- every setting marked with `openCJ\settings::restoreAfterVidRestart`: field of
  view, fullbright, view bobbing, effects, the graphics menu choices, the camera
  settings and slow reload.

Before login nothing is sent; login applies every setting anyway. Several
restarts in a row send one batch, at most once per second, so repeated `vdr`
commands cannot overflow the player's reliable command buffer.

A marked setting's update function must only send client dvars. It runs again
with an unchanged value after every restart, so it must not change server state
or print a message.

## Why the client loses this state

These findings come from reading the stock 1.7 client and from the in-game
symptom (view bobbing returned and Esc opened nothing until `reconnect`):

- the client game module keeps `g_scriptMainMenu`, `hud_drawHud` and
  `cg_objectiveText` from the server's client dvar command in its own memory,
  not as dvars;
- many dvars OpenCJ sets are registered cheat-protected, for example
  `bg_bobMax`, `r_fullbright`, `r_fog`, `r_zfar`, `fx_enable`, the shadow and
  camera dvars and `perk_weapReloadMultiplier`.

That the restart clears the module's memory and resets cheat-protected dvars is
inferred from the symptom; the reset itself was not traced in the client. Dvars
without the cheat flag are expected to keep their value, so OpenCJ's own
`opencj_*` menu dvars are not sent again.

Implementation: `cod4x-server/src/sv_client.c` (`SV_ResetPureClient_f`),
`cod4x-server/src/opencj_main.cpp` (`opencj_onVidRestart`). Test: the
`client-state-engine` group (`run-vid-restart.py`).
