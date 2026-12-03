---
name: render-opencj-menu-animation
description: Design, render, revise and package looping 3D backgrounds for OpenCJ menus, from a new scene or movement brief through genuine CoD4 models and animation, materials, sky and planets, camera, contact and seam review, and bounded in-game playback. Use for moving offline renders, not playable maps, static artwork or menu-only layout. Also use opencj-coding-guidelines and opencj-menus for integration.
---

# Render an OpenCJ menu animation

Build a moving scene that communicates the requested movement and works behind
the actual menu. A convincing still does not establish a convincing jump,
camera or loop.

Read the current core instructions and `opencj-coding-guidelines` before editing
source. Use `cj-movement-mechanics` for movement/contact decisions and
`opencj-menus` for menu integration. Use `opencj-weapon-skins` when extracting
or changing game models/materials. Route a playable course to
`create-codjumper-map`; this workflow authors offline footage.

## Start with the movement and shot

1. Recover the accepted brief and latest candidate before rendering. Identify
   the movement beats, silhouette/character requirement, camera, setting, loop
   seam and the space occupied by menu controls. Keep accepted choices through
   subsequent revisions; do not silently redesign the whole shot for one change.
2. Study an actual moving reference for unfamiliar movement. For CoDJumper,
   inspect the approach, slope contact, outgoing velocity and landing; a still
   image or generic parkour reference cannot establish a bounce. Record the
   reference and its relevant timestamps in private evidence.
3. Choose the evidence required. An authored/retimed physics-derived trajectory
   can illustrate a move without proving a playable route. If playability is
   required, validate the route with native physics or an actual run before
   presenting it as achievable. Keep those claims separate.
4. Block the scene cheaply, then review a short moving preview. For a forward
   loop, repeat the destination platform and translate the scene/camera together
   across the seam. Do not bend the flight back to its starting point merely to
   close the loop. Match character pose, motion phase, scenery and lighting too.

Read [scene and motion](references/scene-and-motion.md) before implementing the
rig, bounce, camera or environment.

## Build from maintained inputs

Use the existing tools as a concrete implementation to adapt, not a universal
scene generator. The in-tree scene is one implementation; other briefs can require different
choreography, geometry and timing.

| Work | Maintained source or contract |
| --- | --- |
| Scene, course, rig, camera, lighting and render | [renderer](../../../client-mod/source/render_main_menu_scene.py), [scene recipe](../../../client-mod/assets/main-menu/scene.json) |
| Decode genuine stock movement clips | [animation contract and exporter recipe](../../../client-mod/assets/main-menu/animation-inputs.md) |
| Preserve game surface detail | [material preparation and render command](../../../client-mod/assets/main-menu/video/material-inputs.md) |
| Detailed planetary maps and credits | [planet inputs](../../../client-mod/assets/main-menu/video/planet-inputs.md) |
| Pack frames and compile the playback shader | [frame pipeline](../../../client-mod/assets/main-menu/video/README.md) |
| Integrate the front end | [main-menu reference](../../../docs/reference/ui/main-menu.md) |
| Review resident resources | [client and server budgets](../../../docs/reference/client-resource-budgets.md) |

Keep licensed originals, decoded animation/model data, input manifests with
absolute paths, render caches and iteration evidence in private build output.
Keep reusable source, scene parameters and required distribution notices in the
repository. Record tool versions, source hashes and asset provenance. A rendered
derivative does not erase the source asset's terms.

## Review motion before packaging

- Render sparse frames for composition, rig and material checks, including the
  approach, contact, rebound, landing and seam. Then render the complete range
  into a **new empty output directory**. Never package mixed old/new frames.
- Watch at normal speed and over at least two loops, both without the UI and
  beneath the actual menu layout. Inspect contact and seam frame by frame.
  Check camera-relative scale and screen-space collisions across every frame.
- Inspect at the final playback resolution. Tiny stars, texture detail, boot
  clearance and thin platform accents can disappear after downsampling/DXT1.
  Decode the packed atlas and compare its frames with the source render.
- Distinguish an offline menu composite from a game screenshot. Approximate
  fonts and native overlays are not proof of client placement or navigation.

## Deliver through the existing pipeline

Read the current frame manifest before choosing a delivery profile. Judge
resolution on the intended display: a small preview can hide severe upscaling.
Choose the source pixel density from the intended display before rendering.
A 960x540 image is enlarged by 2.67 times per axis on a 2560x1440 display;
a small preview therefore cannot establish sharpness at that resolution. The current composition is native 2560x1440, with
one fixed lossless sky and native-sized RGBA foreground crops. It retains 216
frames at 24 FPS for nine seconds. Crops preserve pixel density and placement;
they are not smaller full-screen videos. Read the manifest for actual page and
memory counts. Changing this profile means coordinating the renderer, packer,
shader, generated include, manifest and resource review.

Let the generated include own timing/page selection. Its foreground RGB bytes
carry cell geometry and alpha carries a frame selector; sampled texture alpha
controls coverage. Use a separate overlay to darken footage. Choose a deliberate
Motion-off pose: the loop seam can contain an awkward grounded transition.
For a jump scene, inspect a clear airborne takeoff frame at full resolution. The matching manifest
and shader must pass the Windows build helper's staging guard before linking.
Run the compiled expression/window check too. The legacy linker can silently
emit unbalanced parentheses for nested cast arguments. Balanced expressions
can still have unintended integer/float timing semantics. Prefer the
explicit millisecond page windows generated by the current packer, and measure
one complete loop in game. Client error spam can stall the entire menu even
with animation off; inspect the native error before assuming the texture
workload is too expensive. Frame selectors must account for the native alpha
byte conversion, not only floating-point shader math. Visibility and alpha
read the native clock separately: encode each page's populated count with its
layout and clamp the selector in the shader so a boundary crossed between reads
cannot sample an empty atlas cell. Avoid nested UI `min(max(...))` calls too:
the linker can move their parentheses while still producing balanced output.
Inspect the compiled shader guard as well as the linked menu.
Exercise advancing-clock cases in the compiled selector check, not only a
shared timestamp for all expressions. Tiny frame offsets may leave essentially the same pose. Compare poses at
meaningful animation phases before changing a chosen still.
Motion-off changes the displayed frame; it does not unload the texture pages.

A populated-frame clamp guarantees valid atlas sampling but does not synchronize
visibility and frame selection. Synchronized playback requires both decisions to
use the same frame value across page boundaries and loop wrap. Renderer shader
time is available through a native binding, but that binding alone does not
establish an advancing clock in a disconnected UI. Verify its component, units,
connection-state behavior and update frequency. Moving page eligibility into a
shader can submit every atlas page, increasing draw work despite unchanged image
count and resident memory. Clock behavior, frame consistency and draw cost each
need independent validation.

Separate download size from resident texture cost. Measure the final compressed
archives plus the fastfile delta against the pre-feature build; do not quote PNG
source sizes or GPU payload as the player's download. Report resident texture
bytes independently, including images retained while motion is off. Reuse an
unchanged fixed sky and crop moving layers at native pixel density; preserve
alpha-edge color/gutters and verify the decoded compressed frames. Timing-only
revisions can reuse existing rendered image pages. Matching asset hashes verify
that image content and compression are unchanged.

Use the current deployed build as the comparison baseline so concurrent features
survive. Inspect the compiled assets and all required notices, not just linker
exit status. Count retained menu definitions across base/mod/map zones: the
server has 640 menu headers even though the reviewed client has 1,280. Exercise
an isolated server load with the candidate fastfile before deployment.

Apply the private deployment/capture runbooks. Verify matching client/server
artifacts, the restarted server's advertised fastfile size and restored map.
Keep the native CoD4x `main` / `main_text` branding path. Report source/render,
compiled-asset, server-load and actual client visual checks separately. Never
claim successful in-game playback from an offline video or server startup alone.
