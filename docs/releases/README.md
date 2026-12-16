# Release notes

Each published OpenCJ version gets one Markdown file in this folder; agents
follow the [release notes rule](../../.github/instructions/release-notes.instructions.md). The
website shows the newest release on its homepage and all of them on its
releases page. Add the file in the same change that prepares the release.

## Format

Name the file after the version, for example `beta-0.2.0.md`, and use only letters,
digits, `.`, `-` and `_` in the version: the game refuses any other. The first
three lines are required:

```markdown
# Challenges and the Top 10
Version: beta-0.2.0
Released: 2026-11-20

One or two sentences about the release.

## Gameplay
- Challenge tiers with points
- Tutorial mode for new players
```

After the header, the site understands paragraphs, `## ` subheadings, `- `
list items and `inline code`. Other Markdown is shown as plain text. A file
with an invalid header is skipped by the tools that read these notes.

The game shows the note of its server's release once to returning players and
on `!changes`, in pages of 18 lines that never end on a heading (see the
[player guide](../reference/ui/guide.md#release-notes-in-game)). It understands
the same elements.
