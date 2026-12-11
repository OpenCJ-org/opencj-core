# Raw xanim files

The Mod Tools `raw/xanim/<name>` files are the converted, binary form the linker
reads. IW's export sources for stock view model animations are not shipped, so a
change to a stock animation means editing this binary form.

## What is known

Measured on `viewmodel_rpg_reload` (11,513 bytes):

- The file starts with a small binary header (frame count, bone count, frame
  rate and flags; the exact field layout has not been decoded).
- A table of null-terminated bone names follows. Each track binds to a bone by
  **name**; a track whose name the view model or hands do not have is ignored.
  The RPG reload names the hands rig (`j_shoulder_*` ... finger joints),
  `tag_camera`, `tag_weapon`, `j_gun`, `j_front_aim_flip`, `j_rear_aim_flip`,
  `tag_clip`, `tag_flash`, `tag_knife_attach` and the `tag_gasmask*` tags.
- Notetrack names are stored as plain strings near the end; here the sound
  notetracks `weap_rpg_lift_plr`, `weap_rpg_insert_plr`, `weap_rpg_twist_plr`.
- The remaining bytes are compressed per-bone rotation and translation data.

List the names of any animation with a printable-strings scan, for example in
PowerShell:

```powershell
$text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($path))
[regex]::Matches($text, '[A-Za-z_][A-Za-z0-9_]{3,}') | ForEach-Object Value | Select-Object -Unique
```

Short random-looking matches come from the binary data, not names.

## Deriving a copy safely

- Rename, do not remove: replacing a bone name with another of the **same
  length** keeps every offset intact. Removing a track would need the header
  and data layout, which are not decoded.
- Match the whole null-terminated name and require exactly one occurrence, as
  `client-mod/source/build_rpg_reload_animation.py` does; fail if the new name
  already exists.
- Save the derived file under a new name in `client-mod/cod4/xanim/` and point
  the weapon file's animation key at it. The stock file stays untouched.
- Verify after the build: Unlinker's xanim dump of the new `mod.ff` must contain
  the new animation with the renamed bone, and the in-game motion must change
  only as intended.
