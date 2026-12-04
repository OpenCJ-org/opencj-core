#!/usr/bin/env python3
"""Check shared skill discovery or emit metadata for private remote loaders."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
# Untracked list of private repositories whose skills are installed with the
# core's: one absolute path per line, "#" starts a comment.
SKILL_REPOSITORY_LIST = "info/opencj-skill-repositories"
GIT_TIMEOUT_SECONDS = 30


def skill_catalogue(root):
    """Read only the maintained skills; reject ambiguous names and broken aliases."""
    source_root = root / ".agents/skills"
    alias_root = root / ".claude/skills"
    sources = sorted(source_root.iterdir())
    source_names = {source.name for source in sources}
    alias_names = {alias.name for alias in alias_root.iterdir()}
    if not sources or source_names != alias_names:
        raise ValueError("Codex and Claude must discover the same nonempty skill set")

    catalogue = []
    for source in sources:
        if source.is_symlink() or not source.is_dir():
            raise ValueError(f"Canonical skill must be a directory: {source.name}")
        text = (source / "SKILL.md").read_text(encoding="utf-8")
        header = re.match(r"\A---\n(.*?)\n---\n", text, re.DOTALL)
        if header is None:
            raise ValueError(f"Missing skill metadata: {source.name}")
        metadata = {}
        for line in header.group(1).splitlines():
            key, separator, value = line.partition(": ")
            if not separator or key not in {"name", "description"} or key in metadata:
                raise ValueError(f"Use unique single-line name/description metadata: {source.name}")
            metadata[key] = value
        name = metadata.get("name", "")
        description = metadata.get("description", "")
        if name != source.name or re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", name) is None:
            raise ValueError(f"Skill name must match its directory: {source.name}")
        if not description or len(description) > 1024 or ": " in description:
            raise ValueError(f"Use a nonempty plain YAML description: {name}")
        alias = alias_root / name
        if not alias.is_symlink() or alias.resolve(strict=True) != source.resolve():
            raise ValueError(f"Claude skill must link to its canonical directory: {name}")
        agent_metadata = source / "agents/openai.yaml"
        catalogue.append({
            "name": name,
            "description": description,
            "source": str(source.relative_to(root) / "SKILL.md"),
            "openai_yaml": agent_metadata.read_text(encoding="utf-8") if agent_metadata.exists() else None,
        })
    return catalogue


def skill_repositories(root):
    """The private repositories the installation lists for their skills."""
    try:
        listing = subprocess.check_output(
            ["git", "rev-parse", "--path-format=absolute", "--git-path", SKILL_REPOSITORY_LIST],
            cwd=root,
            text=True,
            timeout=GIT_TIMEOUT_SECONDS,
            stderr=subprocess.DEVNULL,
        ).strip()
    except (OSError, subprocess.SubprocessError):
        return []
    path = Path(listing)
    if not path.is_file():
        return []
    repositories = []
    for line in path.read_text(encoding="utf-8").splitlines():
        entry = line.split("#", 1)[0].strip()
        if not entry:
            continue
        repository = Path(entry)
        if not repository.is_absolute() or ".." in repository.parts:
            raise ValueError(f"List skill repositories by absolute path: {entry}")
        repositories.append(repository)
    return repositories


def shared_catalogue(root, repositories):
    """The core's skills, then those of each listed repository with absolute sources."""
    catalogue = skill_catalogue(root)
    names = {skill["name"] for skill in catalogue}
    for repository in repositories:
        for skill in skill_catalogue(repository):
            if skill["name"] in names:
                raise ValueError(f"Skill name used by two repositories: {skill['name']}")
            names.add(skill["name"])
            skill["source"] = (repository / skill["source"]).as_posix()
            catalogue.append(skill)
    return catalogue


def check_instruction_imports(root):
    """Catch missing local Claude imports without treating Markdown links as imports."""
    for relative in ["CLAUDE.md", "client-mod/CLAUDE.md"]:
        path = root / relative
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.startswith("@"):
                target = (path.parent / line[1:]).resolve()
                if not target.is_relative_to(root.resolve()) or not target.is_file():
                    raise ValueError(f"Invalid instruction import in {relative}: {line}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalogue", action="store_true", help="Emit loader metadata as JSON")
    arguments = parser.parse_args()
    try:
        catalogue = shared_catalogue(ROOT, skill_repositories(ROOT))
        check_instruction_imports(ROOT)
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 1
    if arguments.catalogue:
        print(json.dumps(catalogue, indent=2))
    else:
        print(f"Validated {len(catalogue)} shared skills and local instruction imports")
    return 0


if __name__ == "__main__":
    sys.exit(main())
