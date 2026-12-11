# Checkpoint conventions

These defaults combine the current editor's semantics with the user's existing
area checkpoints and explicit instructions. Refresh examples from the current
installation when a new case differs; keep raw rows and player details private.

## Entry and order

Choose the first route-exclusive landing when several routes share a spawn.
Do not assign a specific route merely because someone spawns on a shared
platform. An intentionally shared
opening is a separate authoring decision and should use the section network.

Place checkpoints on intended landing steps, including real intermediate
footholds needed to complete the route. Do not checkpoint every collision face,
decorative roof, floor below the route, or surface used only to trigger a bounce.
Do not omit a required landing because a fast run skips or bunnyhops it.

Use one logical checkpoint for equivalent landing areas leading to the same
next step. Use consecutive checkpoints for separate required landings. Distinct
routes that share a continuation must share sections rather than duplicate
overlapping checkpoints.

Mark the actual terminal landing as Finish before confirming it. The original
map's finish trigger/script helps identify the destination; its origin alone
does not define the checkpoint's whole usable footprint. A partial draft has
no invented finish.

## Movement requirements

| Situation | Ground contact | Saving | Other requirements |
| --- | --- | --- | --- |
| Ordinary intended landing | Required | Allowed | No elevator or double RPG by default |
| Bunnyhop explicitly required by an original map hint | Airborne allowed | Disabled | Retain only other explicitly evidenced requirements |
| Separate no-save or movement exception | Resolve from evidence/user | Resolve explicitly | Never extrapolate from one unexplained old row |

Most existing checkpoints follow the ordinary-landing default. Existing
airborne/save-enabled and grounded/no-save cases are exceptions whose intent
must be examined, not silently repaired or copied. The user's explicit rule
for a map-hinted bunnyhop is onGround = 0 and allowSave = 0.

Do not try to recognize required bunnyhops from gap size, movement simulation,
or a walkthrough. The user clarified that an explicit map hint is the trigger
for bunnyhop settings. Without such a hint, retain ordinary landing defaults.
When a hint says "next platform", identify that platform from the actual route.
If that referent is unclear, ask about the platform; do not invent a requirement.

Double RPG, elevator and old school allowances all belong to the approach to the
destination checkpoint: set them on the checkpoint the jump **lands on**, never on
the checkpoint it starts from. The editor panel says "Allow ele to here", "Allow old
school to here" and "Allow double RPG to here". An allowance on the first checkpoint
covers the way from the spawn. A use stays pending until the next checkpoint contact;
ending up anywhere but the allowing checkpoint counts it. At a route split a branch's
allowance may be used on the same terms. During a scored run the statistics HUD shows the current section's
allowances as `Allowed: ele, OS, 2x rpg`, or per branch at a split.

Do not enable double RPG merely because a reference spends two rockets at different
points or because the jump looks difficult. Elevator permission, old school and
nondefault height likewise need an actual reason. Do not infer FPS exceptions; the
editor has no FPS command.

Ground contact is not an arbitrary waiting rule: current gameplay accepts an
observed grounded contact at horizontal speed up to 350 units/second; faster
contact requires 150 ms continuously grounded. Use the maintained contact guide
and matching deployed code rather than changing these values while authoring.

## Footprints and presentation

Use the collision-supported top of the actual landing, with usable edges and
slope preserved. A rendered surface or bounding box alone is not collision
evidence. Keep the normal added height at zero unless a specific transition
requires more.

Full usable coverage is preferable. The user also accepts a deliberate
continuation strip: for a T-shaped landing, checkpoint the top crossbar and omit
the incoming stem when players must walk onto that crossbar to continue the
jump. Apply this to an analogous irregular platform only when every legitimate
continuation must pass through the selected area. An arbitrary detector
rectangle is not equivalent to this rule; verify that it covers the required
part of the landing.

When full coverage is chosen, represent a nonconvex footprint with supported
convex areas belonging to one logical checkpoint. Never bridge a void with a
convex hull or turn the pieces into consecutive steps. Test edge contacts using
the engine's normal player-footprint tolerance; do not enlarge geometry by
guessing a player radius.

Use the established lowercase route names and saved colors. For a new Hard
route the existing palette is #ff7777. Preserve explicit saved colors on edits.
Keep names, grouping, movement flags, and boundary conventions consistent with
comparable accepted checkpoints.
