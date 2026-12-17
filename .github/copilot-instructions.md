# OpenCJ repository instructions

Core contains client-mod, server-gsc, server-ext, server-db, discord-integration
and dev-tools. cod4x-server and libcod are separate pinned engine submodules.

Before adding, moving or expanding files or entries, read the active
[file placement and privacy rule](instructions/repository-content.instructions.md).
It covers folder choice, public/private content and Git tracking.

Before changing permissions, bans, kicks or who may run a command, read the
[permissions reference](../docs/reference/permissions.md) and follow its
[maintenance rule](instructions/permissions.instructions.md).

Before substantial work affecting client assets, precaching, HUDs, menus or other
constrained client resources, follow the [client resource review rule](instructions/client-resources.instructions.md)
and maintain its linked budget reference and private current report.

When setting or bumping `VERSION`, follow the [release notes rule](instructions/release-notes.instructions.md).

Install client builds (`mod.ff` and `z_opencj.iwd`) on the development server and
the developer's game only with `dev-tools/scripts/dev_client_assets.py`; see the
[client deployment procedure](../docs/development/client-assets.md).

Also follow the active [audit maintenance rules](instructions/audit-maintenance.instructions.md)
to preserve privacy, licensing, fresh-install support, tool portability and current
documentation, test organization and discovery.
Extend the relevant maintenance rule when completing another audit step.

Read [development setup](../docs/setup/development.md) and the
[test guide](../docs/development/testing.md) for the affected work.
Keep related core changes reviewable together. Engine edits require a separate
engine commit and an explicit core gitlink update.

Do each feature or fix on its own branch, not directly on main. Ask the
maintainer before merging it. The merge adds one commit to main with a concise
message; when the branch also made separate small tweaks, list them as short
parts of that message. Squash work-in-progress commits before merging.

Preserve existing uncommitted work, untracked files and stashes. Do not apply a
stash as a side effect of setup or cleanup. Do not initialize optional nested
engine submodules recursively.

Before changing native interfaces called by GSC, read the
[native/script deployment procedure](../docs/development/native-scripts.md).
Deploy to the development server only with `dev-tools/scripts/dev_deploy.py`,
from an integration rebased on current core main and engine opencj; it refuses
to drop what another deployment runs. A migration a development database has
applied from an unmerged branch may change only in comments afterwards
([database](../docs/development/database.md#migrations-from-unmerged-branches)).
Use private local operator instructions, if present, before environment,
deployment or game-control work. Their location is returned by
`git rev-parse --git-path info/opencj-local.md`.
Do not infer installation paths or deployment permission from public examples.

Follow the active [coding guidelines](../dev-tools/agent-guidelines/coding-guidelines.md)
for first-party code in every component and both engines. They apply across
languages, including scripts, tests, SQL and hand-authored menu definitions.
Preserve published history during the approved 2026 cleanup; use focused new
commits and keep behavior fixes distinct from mechanical layout changes.

Never publish credentials, player data, local operator instructions, test
outputs, private recovery refs or stashes. Publication requires the completed
audit and the user's authorization; do not use mirror-push.
