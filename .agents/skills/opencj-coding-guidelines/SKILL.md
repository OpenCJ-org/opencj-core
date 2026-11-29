---
name: opencj-coding-guidelines
description: OpenCJ coding guidelines and repository rules. Use before writing, editing or reviewing OpenCJ code in any component or engine, including GSC, C/C++, Python, SQL, tests and menus.
---

# OpenCJ coding guidelines

Read the current core `AGENTS.md`, `.github/copilot-instructions.md`, their
applicable instruction files, and `dev-tools/agent-guidelines/coding-guidelines.md`
before code work. The complete active policy includes competitive integrity
(R14). Do not maintain a summary of its rules here in place of that policy.

Follow the current workspace's source-authority instructions. When source lives
on another host, read and edit it there; a local skill is not a source mirror.
Resolve installation details from private operator notes, not this package.

Read `docs/setup/development.md` and `docs/development/testing.md` for the affected
work. Before permissions, bans, kicks or command-access changes, read
`docs/reference/permissions.md` in full and its maintenance instruction; run the
maintained `permissions-unit` portable group. Before native/GSC interface work,
read `docs/operations/native-scripts.md`. Apply the client-resource and release
rules when their conditions match the work.

Before environment, deployment or game-control work, read the private notes at
`git rev-parse --git-path info/opencj-local.md`. In an isolated worktree where
that file is absent, resolve the operator's authoritative checkout; do not
infer installation paths or permission from examples.

Use a task branch or isolated worktree and preserve existing work and stashes.
Use the invoking tool's branch convention unless the user specifies another.
Keep engine changes as separate submodule commits plus explicit core pins.
Never initialize nested engine submodules recursively or publish without the
user's authorization.
