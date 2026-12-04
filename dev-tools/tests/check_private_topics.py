"""Keep material that belongs in the private tools repository out of opencj-core.

Core holds what builds, runs or documents OpenCJ servers, the mod, the website
and the Discord bridge. Research and tooling outside that (for example map
decompilation, bots and solvers, demo analysis and anti-cheat plans) belongs in
the private tools repository. This check refuses:

- any file under `docs/research/`, which core no longer uses;
- the path patterns and phrases listed in the untracked file at
  `git rev-parse --git-path info/private-topics`. The list stays local so the
  topics themselves are not published. Each line is `path <glob>`,
  `text <phrase>` or `allow <glob>`; `#` starts a comment. Globs use fnmatch,
  where `*` also matches `/`. Phrases match case-insensitively. An `allow` glob
  exempts matching files from the phrase rules only.

Usage:
  check_private_topics.py            every tracked file (catalogue check)
  check_private_topics.py --staged   only what the next commit adds (pre-commit)
  check_private_topics.py --push REMOTE
                                     every commit about to be pushed, read from
                                     the pre-push hook's standard input

Reports name the file, line and rule number, never the matched text.
"""

import fnmatch
import subprocess
import sys
from pathlib import Path

PUBLIC_PATH_RULES = ["docs/research/*"]
ZERO_SHA = "0" * 40
# Matches check_private_paths.py: larger files are not text sources worth scanning.
MAX_TEXT_BYTES = 4 * 1024 * 1024
BINARY_SNIFF_BYTES = 8192
MOVE_ADVICE = (
    "Move this material to its feature folder in the private tools repository "
    "(research under <folder>/docs/research/). Do not bypass the hook or edit the "
    "topic list without the maintainer's approval."
)


class TopicRules:
    """Path globs and phrases that must not enter core, plus phrase exemptions."""

    def __init__(self, path_globs, phrases, allowed_globs):
        self.path_globs = path_globs
        self.phrases = phrases
        self.allowed_globs = allowed_globs

    def path_rule_number(self, path):
        """1-based number of the first path rule matching `path`, or None."""
        for number, pattern in enumerate(self.path_globs, start=1):
            if fnmatch.fnmatchcase(path, pattern):
                return number
        return None

    def phrase_rule_number(self, path, line):
        """1-based number of the first phrase found in `line`, or None when exempt or clean."""
        if any(fnmatch.fnmatchcase(path, pattern) for pattern in self.allowed_globs):
            return None
        lowered = line.lower()
        for number, phrase in enumerate(self.phrases, start=1):
            if phrase in lowered:
                return number
        return None


def git(*arguments, input_bytes=None):
    return subprocess.run(["git", *arguments], input=input_bytes, check=True, capture_output=True).stdout


def load_rules():
    """Read the local topic list; the public `docs/research/` rule always applies."""
    path_globs = list(PUBLIC_PATH_RULES)
    phrases = []
    allowed_globs = []
    list_path = Path(git("rev-parse", "--git-path", "info/private-topics").decode().strip())
    if list_path.is_file():
        for raw_line in list_path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            kind, _, value = line.partition(" ")
            value = value.strip()
            if not value:
                raise SystemExit(f"{list_path}: rule without a value: {kind}")
            if kind == "path":
                path_globs.append(value)
            elif kind == "text":
                phrases.append(value.lower())
            elif kind == "allow":
                allowed_globs.append(value)
            else:
                raise SystemExit(f"{list_path}: unknown rule kind: {kind}")
    return TopicRules(path_globs, phrases, allowed_globs)


def added_lines(diff_text):
    """Yield (path, line_number, text) for every line a unified diff adds."""
    path = None
    line_number = 0
    for line in diff_text.splitlines():
        if line.startswith("+++ "):
            target = line[4:]
            path = target[2:] if target.startswith("b/") else None
        elif line.startswith("@@"):
            # "@@ -old +start,count @@": the next added line is number `start`.
            new_range = line.split("+", 1)[1].split(" ", 1)[0]
            line_number = int(new_range.split(",", 1)[0])
        elif line.startswith("+") and path is not None:
            yield path, line_number, line[1:]
            line_number += 1


def check_change(rules, label, added_paths, diff_text):
    """Problems in one change: new paths that match path rules and added lines with phrases."""
    problems = []
    for path in added_paths:
        number = rules.path_rule_number(path)
        if number is not None:
            problems.append(f"{label}{path}: private topic path (path rule {number})")
    for path, line_number, text in added_lines(diff_text):
        number = rules.phrase_rule_number(path, text)
        if number is not None:
            problems.append(f"{label}{path}:{line_number}: private topic phrase (text rule {number})")
    return problems


def tracked_text_lines(root, path):
    file_path = root / path
    try:
        if file_path.is_symlink() or file_path.stat().st_size > MAX_TEXT_BYTES:
            return []
        data = file_path.read_bytes()
    except OSError:
        return []
    if b"\0" in data[:BINARY_SNIFF_BYTES]:
        return []
    return data.decode("utf-8", errors="replace").splitlines()


def check_tracked_tree(rules):
    root = Path(git("rev-parse", "--show-toplevel").decode().strip())
    tracked = [path for path in git("-C", str(root), "ls-files", "-z").decode().split("\0") if path]
    problems = []
    for path in tracked:
        number = rules.path_rule_number(path)
        if number is not None:
            problems.append(f"{path}: private topic path (path rule {number})")
        for line_number, text in enumerate(tracked_text_lines(root, path), start=1):
            phrase_number = rules.phrase_rule_number(path, text)
            if phrase_number is not None:
                problems.append(f"{path}:{line_number}: private topic phrase (text rule {phrase_number})")
    return problems, f"{len(tracked)} tracked files"


def check_staged(rules):
    added_paths = git("diff", "--cached", "--name-only", "-z", "--diff-filter=ACR").decode().split("\0")
    diff_text = git("diff", "--cached", "-U0", "--no-color", "--no-ext-diff", "--diff-filter=ACMR").decode(
        "utf-8", errors="replace")
    return check_change(rules, "", [path for path in added_paths if path], diff_text), "the staged change"


def is_local_commit(sha):
    result = subprocess.run(["git", "cat-file", "-e", f"{sha}^{{commit}}"], capture_output=True)
    return result.returncode == 0


def commits_to_push(remote_name, update_lines):
    """Commits the push would send, from pre-push `local_ref local_sha remote_ref remote_sha` lines."""
    commits = []
    seen = set()
    for update_line in update_lines:
        fields = update_line.split()
        if len(fields) != 4:
            continue
        local_sha = fields[1]
        remote_sha = fields[3]
        if local_sha == ZERO_SHA:
            # Deleting a remote branch publishes nothing.
            continue
        if remote_sha != ZERO_SHA and is_local_commit(remote_sha):
            exclusions = [f"^{remote_sha}"]
        else:
            # A new remote branch, or a forced push over a tip this clone lacks:
            # check everything the remote's known branches do not already contain.
            exclusions = ["--not", f"--remotes={remote_name}"]
        for sha in git("rev-list", local_sha, *exclusions).decode().split():
            if sha not in seen:
                seen.add(sha)
                commits.append(sha)
    return commits


def check_push(rules, remote_name, update_lines):
    problems = []
    commits = commits_to_push(remote_name, update_lines)
    for commit in commits:
        parents = git("rev-list", "--parents", "-n", "1", commit).decode().split()[1:]
        if parents:
            # Compare with the first parent so a merge's own resolutions are checked too.
            diff_range = [parents[0], commit]
        else:
            diff_range = ["--root", commit]
        listed_paths = git("diff-tree", "-r", "--no-commit-id", "--name-only", "-z", "--diff-filter=ACR",
                           *diff_range).decode().split("\0")
        added_paths = [path for path in listed_paths if path]
        diff_text = git("diff-tree", "-r", "--no-commit-id", "-U0", "--no-color", "--no-ext-diff",
                        "--diff-filter=ACMR", *diff_range).decode("utf-8", errors="replace")
        problems.extend(check_change(rules, f"{commit[:12]} ", added_paths, diff_text))
    return problems, f"{len(commits)} commits to push"


def main(arguments):
    rules = load_rules()
    if arguments == ["--staged"]:
        problems, scope = check_staged(rules)
    elif len(arguments) >= 2 and arguments[0] == "--push":
        problems, scope = check_push(rules, arguments[1], sys.stdin.read().splitlines())
    elif not arguments:
        problems, scope = check_tracked_tree(rules)
    else:
        raise SystemExit(__doc__)
    if problems:
        print("Material for the private tools repository found in opencj-core:")
        print("\n".join(problems))
        print(MOVE_ADVICE)
        return 1
    print(f"No private topics in {scope}.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
