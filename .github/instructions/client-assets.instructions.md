---
applyTo: "client-mod/**"
---

# Client asset work

Read the [asset library guide](../../client-mod/assets/README.md) and the
[client deployment procedure](../../docs/development/client-assets.md).
For substantial resource changes, also follow the
[client resource review rule](client-resources.instructions.md).
Keep editable artwork, generation inputs and required attribution together.
Preserve the existing Mod Tools installation's custom build files.

Before game-control or capture work, read the private operator instructions
identified by the root AGENTS.md. Use game-only observation, prepare file/build
work before capture, keep the control phase brief, and release immediately.
Preserve the player's session and settings; never terminate their game to
capture or deploy assets. If game-only observation cannot be established,
hand capture to the player.

Install development builds on the development server and the developer's game
only with `dev-tools/scripts/dev_client_assets.py` (`server`, then `client`), as
the deployment procedure describes. It installs `mod.ff` and the IWD together and
needs no unloading of the mod; never copy those files by hand or ask the player to
unload the mod or quit.

The shared coding guidelines are active for first-party source and tooling.
