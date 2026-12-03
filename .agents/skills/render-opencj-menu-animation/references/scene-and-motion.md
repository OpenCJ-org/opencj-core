# Scene, character and motion decisions

Use this reference for new scene construction and visual revisions. Read the
maintained input contracts linked from the skill for exact CLI arguments,
coordinate conventions and file formats.

## Genuine character animation

Import the actual body, matching head and weapon meshes with their original UVs.
A posed mannequin or image-generated soldier is not a substitute when the brief
asks for a moving CoD4 character. Keep the rendering skeleton separate from the
root trajectory so stock run/jump clips can be timed along the authored route.

CoD4 axes are X forward, Y left, Z up; translation is in game inches. Apply the
same conversion to mesh, skeleton, animation and course. Named animation tracks
use absolute parent-local XYZW quaternions and translation offsets from bind
translation. A constant channel is not absent, and NO_TRANS does not collapse a
bone to the origin. Unanimated bones retain their bind pose. Build desired bone
transforms in hierarchy order; assigning stock rotations directly to Blender
matrix_basis without correcting imported bind axes can distort the pose.

Inspect neutral, running, takeoff and landing poses before animating the course.
Check head orientation, shoulder width, elbows, hands, weapon attachment and
boots from the final camera. Stock clip root motion and an authored world path
must not move the character twice. Blend poses through contact; an arbitrary
fresh jump animation at the bounce reads as a second takeoff.

## Bounce choreography and contact

Separate world trajectory from the visual pose:

- Approach velocity and the steep face normal determine the bounce direction.
  Use the engine-backed movement skill for slope/velocity behavior, FPS effects,
  height caps and any native trajectory measurement.
- A long downward air strafe should visibly cover distance before contact.
  The bounce supplies a sharp outward/upward velocity change at the face,
  followed by another air strafe and landing. A rounded trampoline dip or
  unexplained midair acceleration communicates a different movement.
- Inspect the evaluated, deformed boot geometry against the actual face and
  platform surfaces around contact. A bounding-box or root-height check alone
  can miss penetration. Keep a consistent root-to-contact offset; per-frame
  foot-height normalization can make the character float and erase the jump.
- Do not claim a native-playable jump after arbitrary retiming, interpolation
  or added height. Preserve that distinction in the render receipt and preview.

For a looping forward route, place an identical landing platform one route
period ahead. At the seam, translate the repeating world and following camera
by that period while preserving local geometry, orientation, velocity, pose
phase and lighting. Do not include an extra duplicate endpoint frame that creates
a pause. Inspect the last few frames followed immediately by the first few.

## Materials that retain surface detail

Use the original diffuse, specular, gloss and normal maps before inventing a
replacement skin. Flat base color and excessive smoothness make a genuine mesh
look like clay. Inspect UV/material-name matching before adjusting lighting.

The material helper preserves diffuse RGBA in sRGB, splits specular RGB/gloss
alpha as Non-Color, and converts CoD4's packed slope normal to tangent RGB:

`X = A/255 * 4.08 - 2.08; Y = G/255 * 4.08 - 2.08; N = normalize(X,Y,1)`.

Do not feed the packed DDS straight to a normal-map node or flip its green
channel by habit. Respect identity-normal materials and alpha cutouts. Keep
cloth dielectric and metal highlights controlled. Blender roughness derived
from inverse gloss approximates the original shader; judge the rendered result.

Differentiate the platform and bounce with material, color and construction.
The bounce face must remain easy to identify through the final lighting and
camera angle. Extra bevels or ornament must not hide its working plane. Test
contact against the final detailed geometry, not only the earlier blockout.

## Camera without unexplained zoom

Choose the camera relationship deliberately. A fixed-lens following camera can
still appear to zoom if its distance, target height or framing blend changes.
For a steady follow, hold the player-relative offset, focal length and direction
constant and move the target with the character. Avoid automatic pullbacks,
target drift, sway or orbit unless they serve the requested shot.

Measure evaluated camera/player distance and camera orientation over the full
sequence, including interpolated frames. Review apparent character size too.
Positioning a decorative planet clear of the head in one still does not prevent
a head/ring collision later. Project their bounds through the active camera and
inspect the closest approach.

## Sky, stars and planets

A dark background is not sufficient for a visible night sky. Build a deliberate
star field and galaxy/nebula composition; inspect contrast at final resolution
behind the UI overlay. Keep it spatially coherent across the loop. Distant sky
elements can follow camera translation to avoid unwanted parallax, while their
direction and rotation remain consistent.

For detailed planets, use proper spherical UVs and a credited high-resolution
surface map, with intentional terminator, limb, atmosphere and ring treatment.
Plain colored spheres or broad procedural stripes rarely supply the requested
surface richness. Frame recognizable detail at the actual rendered size.

Control environment illumination independently from the approved course and
character lighting where needed. A brighter galaxy should not wash out the
platform or skin. Record source credits and actual reuse policies; NASA-hosted
imagery is not automatically a blanket CC0 asset. Describe artistic adaptations
as such, without implying scientific fidelity or institutional endorsement.

## Iteration evidence

For each candidate, retain the scene/source hashes, tool versions, input
manifest hashes, render settings, frame count/range and output hashes. Preserve
accepted prior candidates privately so a revision can be compared accurately.
Use separate contact, seam and composition sheets plus a full-speed two-loop
video; sheets complement motion review instead of replacing it.

Change the smallest coherent part that addresses the feedback. Check its
consequences: a camera revision changes planet tangencies and character scale;
a new bounce bevel changes clearance; stronger texture lighting can hide stars.
After the source frames pass review, check the decoded packaged frames and
actual game presentation as separate stages.
