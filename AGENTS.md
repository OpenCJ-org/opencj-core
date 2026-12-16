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

Before saying that a change is ready to push, run
`python3 -B dev-tools/scripts/ci_checks.py COMMIT` on the exact commit to be
pushed and report its result. It runs the GitHub checks in a clean worktree
([test guide](docs/development/testing.md#check-a-commit-before-it-is-pushed));
do not hand over a commit that fails it.

This repository holds what builds, runs or documents the OpenCJ game server,
the mod and the Discord bridge. Do not add other work here.
