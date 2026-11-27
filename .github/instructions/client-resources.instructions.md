---
applyTo: "**"
---

# Review constrained client resources

This active rule applies to Claude, Codex and other agents working on OpenCJ.
Its current client scope is CoD4x only.
Read the [client resource budgets](../../docs/reference/client-resource-budgets.md)
before substantial work that can change client resource consumption. Refresh the
affected entries and the installation's private
`dev-tools/local/client-resource-budget/current.md` report in the same change.

## When this applies

Apply this to new or expanded asset packs, skins, models, materials, images,
sounds, effects, map sets, menus, HUD features, precache registration, or changes
that multiply entities, visible objects, strings or allocations. Include server
scripts, shop/catalogue data and engine changes that cause clients to consume
these resources. The trigger is the possible resource impact, not diff size:
a short loop or registration change can be substantial.

Small fixes, wording/layout changes and refactors with no plausible budget
change need no resource report or user decision. A documentation-only budget
audit does not itself consume a new gameplay resource budget.

## Measure and keep the reference current

1. Identify the affected resource and its real scope: asset database pool,
   configstring/precache table, per-client HUD bucket, visible snapshot, memory
   arena, or server-only script limit. Do not combine unrelated limits.
2. Record the supported client build, engine/source revision, compiled asset
   hashes, map/zone coverage, maximum player count, feature/settings combination,
   and reproducible measurement method. Keep installation details and raw
   evidence private; maintain reusable caps, methods and source facts in the
   reference. The private current report is a replaceable summary, not a diary.
3. Compare before and after for the affected resources: peak usage, capacity,
   reserved slots, usable capacity, percentage, remaining headroom and delta.
   Exercise relevant simultaneous HUDs, cosmetics, editor/spectator/demo modes,
   joins, map changes and long sessions. Use the resource's actual lifetime.
4. Cover the worst supported map/profile for each affected resource; it need
   not be the same map for every pool. Count dependencies, base/UI/mod/map zones,
   overrides, and temporary allocations where applicable. Source counts and
   offline fastfile inventories must be labelled as such, not runtime peaks
   or proven worst-case bounds.
5. Recheck applicable client caps after engine/client updates. A server-side
   limit increase does not prove that an unmodified client accepts more.
   Preserve uncertainty: unmeasured, stale, missing-map and unsupported-client
   entries remain unknown, never zero or implicitly safe.

## Report only critical resource pressure

Keep routine resource checks and inventories in the private current report.
Report resource usage to the user only when the proposed change introduces or
worsens a critical limit in the affected supported configuration, or when it
exposes a concrete allocation/limit failure that remains unresolved.

The review bands are project policy, not engine limits: below 80% is ordinary
headroom, 80% to below 90% needs internal attention, and 90% or higher is critical.
Apply them to usable capacity when reservations are known. A credible estimate
in the critical band warrants investigation and a clearly qualified report;
it is not proof of runtime occupancy or an overflow. Investigate uncertain
counts where relevant, but unknown worst-case headroom alone does not require
a user report or permission request.

Do not report ordinary increases in brushes, geometry, file size or temporary
entities merely because their counts grew. Report them only when evidence ties
the change to an approaching verified compiler, collision, memory, snapshot or
other hard limit, or to an observed resource failure. Never treat an arbitrary
count as a scarce pool, or assume every resource has unlimited capacity.

Existing critical pressure in an unchanged, unaffected resource remains recorded
privately; it does not trigger repeated reports or block an unrelated change.
A new workload or supported configuration that worsens that pressure does need
review. Do not re-request a previously accepted unchanged critical budget.

When a critical issue remains after authorized preparation and validation,
present its actual limit, before/after usage, evidence quality, practical effect
and feasible reductions. Ask for the user's decision only when an unresolved
critical tradeoff requires it. Do not request routine budget approval for an
otherwise authorized deployment. A confirmed over-limit configuration must be
reduced or replaced with a validated compatible engine/client change before
deployment.

Record the assessment and any actual decision in the private current report.
When no critical issue was introduced or worsened, state that no resource
decision is required; do not invent an acceptance. Silence, elapsed time and
successful server loading do not establish client headroom.
