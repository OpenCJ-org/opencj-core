# Shared agent instructions and skills

OpenCJ maintains one policy and one body per skill. Codex and Claude use their
native discovery entry points to reach those same files. Discovery makes a skill
available; it does not guarantee the model will select it for every relevant
request. Mandatory coding, privacy and maintenance rules belong in instructions,
not only in an optional skill.

## Instructions

| Entry point | Maintained content |
| --- | --- |
| Root `AGENTS.md` | Reading order, scope and private operator routing for Codex and other agents |
| Root `CLAUDE.md` | Imports the shared entry point and policy bodies for Claude |
| `.github/copilot-instructions.md` | Shared project navigation and task conditions |
| `.github/instructions/*.instructions.md` | Shared maintenance rules; `applyTo` metadata is for Copilot |
| `dev-tools/agent-guidelines/coding-guidelines.md` | Complete active coding policy, including R14 |
| `client-mod/AGENTS.md` and `client-mod/CLAUDE.md` | Scoped client-asset instructions and imports |
| Engine `AGENTS.md` and `CLAUDE.md` | Engine-local entry points, shared core policy routing and standalone use |

Ordinary Markdown links do not automatically import their contents. Codex must
follow the explicit reading requirements in `AGENTS.md`. Claude's `@` imports
load the shared bodies; their semantic conditions still apply. Nested Claude
entry points avoid depending on a global AGENTS fallback setting. Keep those
adapters small; change the shared rule when policy changes.

Private operator notes are resolved through `git rev-parse --git-path
info/opencj-local.md`. Linked worktrees have separate Git directories; consult
the installation's authoritative checkout if its notes are absent. Never copy
private notes into tracked instructions or skills.

## Skills

Canonical packages live in `.agents/skills/<name>/`. Each corresponding
`.claude/skills/<name>` is a relative directory symlink to that same package.
Edit only the canonical body/resources. Preserve optional `agents/openai.yaml`
metadata with the package and keep automatic invocation available.

The maintained set is:

- `opencj-coding-guidelines`: read the current policy and applicable references.
- `opencj-weapon-skins`: cosmetics, shop integration, builds and visual checks.
- `opencj-weapon-files`: every IW3 weapon file key, its type, range and effect,
  the OpenCJ Desert Eagle and RPG, and tutorial or practice variants.
- `opencj-weapon-animations`: first-person weapon animations, how timings scale
  them, camera motion inside animations, sway, and derived stock animations.
- `opencj-menus`: IW3 menu syntax, engine behaviour, OpenCJ menu style and
  verification of compiled menus.
- `render-opencj-menu-animation`: authored looping 3D menu backgrounds, genuine
  CoD4 rigs/materials, movement, camera, sky, render review and frame packaging.
- `cj-movement-mechanics`: CoD4 CJ movement from the engine code: FPS and
  rounding effects, jumps, landings, strafing, bounces, slides, elevators and
  RPG pushes, with measured values and OpenCJ detection.
- `add-opencj-map`: check, describe, clean up, install and pool a community map;
  includes the map-script cleanup rules (preserve playable content while removing
  obsolete hooks).
- `checkpoint-opencj-routes`: developing geometry/draft/route authoring workflow.
- `opencj-run-modes`: run modes and categories (FPS modes, elevators, any%,
  halfbeat, TAS, old school, tutorial) and every place a mode is wired.
- `opencj-engine`: cod4x-server, libcod and server-ext changes, natives,
  builds, test harnesses, probe plugins, engine commits and pins.
- `opencj-database`: every table and stored routine, SQL from GSC, read-only
  inspection, migrations, grants and SQL tests.
- `opencj-chat-commands`: chat commands, settings, permissions, moderation and
  chat limits.
- `opencj-discord`: the chat bridge, announcements, moderation channel, host
  alerts and the rule that hidden servers stay silent.
- `upgrade-opencj-server`: upgrade an installed server completely, including
  building and installing the matching client mod, restart, map restoration
  and checks.

Skills follow the code: the coding guidelines require updating a skill in the
same change as the behaviour it describes.

Private repositories beside the core checkout can keep their own skills, with
the same `.agents/skills` and `.claude/skills` layout, for work that does not
belong in this repository. An installation lists those repositories, one
absolute path per line (`#` starts a comment), in the untracked
`git rev-parse --git-path info/opencj-skill-repositories` file.
`agent_skills.py` validates and catalogues their skills with the core's own,
rejecting a name used twice, and the Windows loaders read them from their own
repository together with that repository's `AGENTS.md`.

Moving a developing skill into main does not promote its pilots, merge prototype
tools or establish gameplay acceptance. Resolve project-specific tools, coaching,
progress and pending decisions from the current private project record. Preserve
older worktrees as existing work, not as a second maintained skill source.

Linux checkouts retain these Git symlinks. For a Windows checkout, Git must have
real symlink support enabled; a text file containing a link target is not a
working Claude skill directory. `agent_skills.py` rejects that state. A Windows
administrative workspace that works over SSH should use the loaders below
instead of cloning or copying source to fix discovery.

## Windows agents working over SSH

Executing SSH does not automatically load the remote repository's instructions.
The local workspace `AGENTS.md` must identify the authoritative source checkout
and require reading its current instructions. Its `CLAUDE.md` should import that
local `AGENTS.md`. Keep host, account, key and installation paths private.

Install thin user-level loaders from the current canonical catalogue. The
installer writes identical loaders to `~/.agents/skills` and `~/.claude/skills`,
archives earlier same-named directories outside discovery, and retires matching
legacy `~/.codex/skills` entries. It preserves unrelated skills and backs up full
directories, including supporting resources. It rolls back moved originals if
replacement fails. It requires ordinary directories rather than junctions at
the skill roots.

From PowerShell, set private connection values, then read the reviewed installer
and catalogue without saving a source mirror. The example assumes a POSIX remote
checkout path with no spaces; quote a different path appropriately for its shell.

```powershell
$sshArgs = @('-o', 'BatchMode=yes', '-p', $port, '-i', $identity, "$user@$sourceHost")
$catalogue = (& ssh @sshArgs "cd $checkout && python3 -B dev-tools/scripts/agent_skills.py --catalogue") -join "`n"
if ($LASTEXITCODE -ne 0) {
    throw 'Cannot read canonical catalogue'
}
$installer = (& ssh @sshArgs "cat $checkout/dev-tools/scripts/install-agent-loaders.ps1") -join "`n"
if ($LASTEXITCODE -ne 0) {
    throw 'Cannot read canonical installer'
}
& ([scriptblock]::Create($installer)) -CatalogueJson $catalogue -SshHost $sourceHost -SshUser $user -SshPort $port -IdentityFile $identity -Checkout $checkout
```

Review remote script changes before executing them. The generated loader reads
the current remote skill on each use; it contains no workflow copy. Rerun this
command when skill names, descriptions or UI metadata change. Existing chats may
retain already-loaded instructions or skill lists: start a new chat after
installation to verify discovery. Personal same-named Claude skills can override
project skills, so do not retain stale private workflow copies there.

## Validation and maintenance

```sh
python3 -B dev-tools/scripts/agent_skills.py
python3 -B dev-tools/scripts/test.py portable agent-skills-unit
```

These verify matching nonempty discovery sets, canonical names/descriptions,
Claude symlink identity and local instruction imports, also for the listed
private skill repositories. They do not prove a
model obeys every rule. Review relative reference links and changed policy scope
alongside these checks. The separate Windows loader check exercises a
multi-skill catalogue, preservation, repeat installation, invalid input and
rollback in an owned temporary home:

```powershell
powershell -NoProfile -File dev-tools/tests/test_agent_loaders.ps1
```

For an SSH-only workspace, the test accepts `-InstallerScript` as a script block;
read both scripts over SSH and execute them in memory. See the
[test guide](testing.md) for registration and verification limits. Keep observed
installation inventories and backups private.
