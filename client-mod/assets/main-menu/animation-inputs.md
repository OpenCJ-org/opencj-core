# Stock character animation inputs

The [export adapter](../../source/export_menu_animation.cpp) calls OpenAssetTools'
compiled-XAnim decoder and writes named bone tracks as JSON for the offline scene
renderer. It contains no game animation data. Supply inputs from a licensed CoD4
Mod Tools installation (`raw/xanim/`), or export the same assets from a licensed
`common_mp.ff` with Unlinker. Keep the original binary files and decoded JSON in
private build output, outside tracked source.

## Decoder and build dependencies

The adapter was verified with
[OpenAssetTools revision 7d027e8f89118196713e955b0e11f8404149c54d](https://github.com/Laupetin/OpenAssetTools/tree/7d027e8f89118196713e955b0e11f8404149c54d),
whose `xanim::LoadCompiledXAnim` API exposes named quaternion and translation tracks.
OAT is authored by Laupetin and its contributors under
[GPL version 3](https://github.com/Laupetin/OpenAssetTools/blob/7d027e8f89118196713e955b0e11f8404149c54d/LICENSE).
The adapter uses its existing libraries; it does not vendor or alter the decoder.
OAT bundles Niels Lohmann's JSON for Modern C++ under the
[MIT license](https://github.com/Laupetin/OpenAssetTools/blob/7d027e8f89118196713e955b0e11f8404149c54d/thirdparty/json/LICENSE.MIT).
Keep these upstream notices and the corresponding source with any distributed
linked tool. The helper executable is a build tool, not a client-mod asset.
The project license does not relicense the game inputs or their derivatives;
see the [game-asset notice](../../licenses/main-menu-game-assets.txt).

Build OAT separately following its own instructions. Select its source checkout
and matching library directory explicitly; record the actual OAT revision with
the private render receipt. The verified Linux build used GCC 13, C++23, and
32-bit OAT libraries:

```sh
OAT_SOURCE=/path/to/OpenAssetTools
OAT_LIBDIR=/path/to/OpenAssetTools/build/lib/Release_x86
ANIMATION_OUTPUT=/path/to/private/animation-output
mkdir -p "$ANIMATION_OUTPUT"
git -C "$OAT_SOURCE" rev-parse HEAD
g++ -m32 -std=c++23 -O2 \
    -I"$OAT_SOURCE/src/ObjLoading" \
    -I"$OAT_SOURCE/src/ObjCommon" \
    -I"$OAT_SOURCE/thirdparty/json/single_include" \
    client-mod/source/export_menu_animation.cpp \
    -L"$OAT_LIBDIR" -lObjLoading -lObjCommon -lUtils \
    -o "$ANIMATION_OUTPUT/export-menu-animation"
```

Run from the core root. Use a compiler and architecture compatible with the
selected OAT build; `-m32` is for the shown `Release_x86` libraries, not a required
format for the resulting JSON. The helper takes two positional paths:

```sh
"$ANIMATION_OUTPUT/export-menu-animation" \
    /path/to/licensed/raw/xanim/pb_pistol_run_fast \
    "$ANIMATION_OUTPUT/pb_pistol_run_fast.json"
```

Useful genuine stock clips are `pb_pistol_run_fast`, `pb_runjump_takeoff_pistol`
and `pb_runjump_land_pistol` for a pistol, or `pb_combatrun_forward_rpg` and
`pb_sprint_rpg` for an RPG. Generic alternatives are `pb_run_fast`, `pb_sprint`,
`pb_runjump_takeoff` and `pb_runjump_land`. The scene recipe selects its clips;
exporting a clip does not add it to the game's fastfile.

## JSON contract and rig application

Each clip records `fps`, `last_frame`, `frame_count`, `looped`, the original
`asset_type`, and named `tracks`. Rotation and translation channels contain
parallel `frames` and `values` arrays. Times are frame numbers: seconds = frame /
`fps`. A single key is constant for the entire clip. `frame_count` includes the
last keyed frame; use `last_frame` when calculating loop time.

Rotations are normalized **XYZW** quaternions, stored as `[x, y, z, w]`, and
represent absolute parent-local orientation. Translation values are offsets from
the model's parent-local bind translation. A `NO_TRANS` channel (type 8) means
zero offset, not zero bone length. Bones absent from a clip retain their bind
pose. Delta/root-motion tracks are separate; the scene can place the character
along its course independently of that motion.

Use the same coordinate conversion as the model import: CoD4 uses X forward,
Y left, Z up, with translation in game inches. Compose each desired local
transform from its bind translation plus the sampled offset and its sampled
rotation, then compose it through the parent hierarchy. Quaternion interpolation
must preserve normalization. Do not assign these rotations directly to Blender
`matrix_basis` without accounting for the imported bind axes. Compute the desired
bone matrices in hierarchy order; stale parent pose matrices can distort limbs.

The transform contract is supported by the engine's
[`DObjCalcAnim`](../../../cod4x-server/src/asmsource/_xanim_calc.asm) and
[`CalcSkelNonRootBones`](../../../cod4x-server/src/asmsource/_dobj_skel.asm):
unanimated rotations use model bind quaternions, while the skeletal pass adds
model-local translations before transforming through the parent. Final Blender
poses and the rendered loop still require visual inspection; a successful JSON
export alone does not establish a correct pose or authentic gameplay timing.
