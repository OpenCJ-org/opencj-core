# OpenCJ agent entry point

Before work, read the shared instructions in
[.github/copilot-instructions.md](.github/copilot-instructions.md), including
[file placement and privacy](.github/instructions/repository-content.instructions.md)
and [audit maintenance](.github/instructions/audit-maintenance.instructions.md).
Markdown links are reading requirements, not automatic imports.

Before writing, changing or reviewing first-party code, read the complete active
[coding guidelines](dev-tools/agent-guidelines/coding-guidelines.md). Apply the
shared entry point's task conditions for permissions, client resources, native
interfaces and release notes; read nested component instructions too. Copilot's
`applyTo` metadata does not provide scoping for other agents.

Before environment, deployment or game-control work, read private operator
instructions when present at `git rev-parse --git-path info/opencj-local.md`.
For an isolated worktree without those notes, use the authoritative checkout
identified by the operator. Public examples do not identify a live installation.

Before running, adding or changing tests, read the
[test guide](docs/development/testing.md). `python3 -B dev-tools/scripts/test.py list`
shows every group with its command, prerequisites and effects; the guide maps
each kind of change to its groups.

Map decompilation, recompilation and generation (recovering installed maps,
rebuilding them with the Mod Tools, compiler research, generated maps) are not
part of this repository. Do that work in the private repository the operator
notes name, not here.

Reusable skills have one maintained body in [.agents/skills](.agents/skills).
Use relevant skills and read their current bodies before applying them; mandatory
repository rules apply even when no skill is selected. See
[agent configuration](docs/development/agents.md) for discovery and remote loaders.

Keep skills current. When work turns up something a skill should know (an
engine or tool behaviour, a pitfall, a measured number), ask the user whether to
add it to that skill. When a task has to be repeated, or can only be done in a
roundabout way, and a skill of its own would make it repeatable, propose that
skill. Ask first; do not change or create skills unasked.
