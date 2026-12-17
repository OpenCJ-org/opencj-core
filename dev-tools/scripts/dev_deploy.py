#!/usr/bin/env python3
"""Deploy a development integration's scripts and engine to the development
server, or roll the last deployment back.

Every check runs before the server stops (`--dry-run` runs only them):
- the integration is a committed checkout that contains the core base branch
  (main) and whose engine checkout contains the engine base branch (opencj);
  otherwise rebase or merge them in first;
- nothing that runs on the server now is dropped: commits of the deployed core
  commit that the integration lacks are listed, and the deployment is refused
  unless --allow-drop names them as intended;
- the integration's migration tool accepts the database's recorded history;
- the integration's engine is built and newer than its last commits.

Then it copies the release (server-gsc and the engine) to
dev-tools/local/runtime/releases/<core commit>, stops the server, applies pending
migrations, installs the engine, switches the script links, starts the server
and loads the map it ran. A failure after the stop puts the previous engine and
links back and starts the server again. dev-tools/local/runtime/deployment.json
records what runs, who deployed it and why, and the deployment before it, which
--rollback restores (scripts and engine; applied migrations stay). Releases that
neither record names are removed.
"""

import argparse
from datetime import datetime, timezone
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import dev_client_assets as assets  # noqa: E402

SCRIPT_TREES = ("opencj", "ocj", "maps")
# The development stack mounts the environment's checkout here (compose.yaml).
CONTAINER_ROOT = "/workspace"
ENGINE_RELATIVE_PATH = Path("cod4x-server/bin/cod4x18_dedrun")
RUNTIME_RELATIVE_PATH = Path("dev-tools/local/runtime")
RECORD_NAME = "deployment.json"
LOCK_NAME = "deployment.lock"
RELEASES_NAME = "releases"
DEFAULT_DATABASE = "openCJ_cod4"


class DeployError(RuntimeError):
    """A refused or failed deployment; the message says what to do."""


def git(repository, *arguments):
    """Run one Git command in repository and return its trimmed output."""
    completed = subprocess.run(
        ["git", "-C", str(repository), *arguments], capture_output=True, text=True
    )
    if completed.returncode != 0:
        raise DeployError("git " + " ".join(arguments) + " failed: " + completed.stderr.strip())
    return completed.stdout.strip()


def is_ancestor(repository, ancestor, descendant):
    """Whether ancestor is contained in descendant (both resolvable in repository)."""
    completed = subprocess.run(
        ["git", "-C", str(repository), "merge-base", "--is-ancestor", ancestor, descendant],
        capture_output=True,
    )
    return completed.returncode == 0


def file_digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def container_path(environment_root, host_path):
    """The path the server container sees for a host path inside the environment."""
    relative = Path(host_path).resolve().relative_to(Path(environment_root).resolve())
    return CONTAINER_ROOT + "/" + relative.as_posix()


def host_path(environment_root, path_in_container):
    """The host path of a container path under CONTAINER_ROOT, else None."""
    if not path_in_container.startswith(CONTAINER_ROOT + "/"):
        return None
    return Path(environment_root) / path_in_container[len(CONTAINER_ROOT) + 1:]


def default_environment():
    """The repository's main checkout: the development stack mounts it."""
    common = git(Path(__file__).resolve().parent, "rev-parse", "--path-format=absolute",
                 "--git-common-dir")
    return Path(common).parent


# ---- Deployment record ----------------------------------------------------


def read_links(runtime):
    """The script links' container targets (None for a missing link)."""
    links = {}
    for tree in SCRIPT_TREES:
        link = runtime / "mods/opencj" / tree
        links[tree] = os.readlink(link) if link.is_symlink() else None
    return links


def read_record(environment_root):
    """What runs now: the deployment record, or one derived from the script links
    for a deployment made before this tool (a release folder with a REVISION
    file, or the environment checkout itself). None when that cannot be told."""
    runtime = Path(environment_root) / RUNTIME_RELATIVE_PATH
    record_path = runtime / RECORD_NAME
    if record_path.is_file():
        return json.loads(record_path.read_text())
    links = read_links(runtime)
    target = host_path(environment_root, links["opencj"] or "")
    if target is None:
        return None
    release = target.parent.parent
    if (release / "REVISION").is_file():
        return {
            "coreCommit": (release / "REVISION").read_text().strip(),
            "release": str(release),
            "links": links,
            "note": "deployed before dev_deploy.py",
        }
    if target.parent == Path(environment_root) / "server-gsc":
        return {
            "coreCommit": git(environment_root, "rev-parse", "HEAD"),
            "release": None,
            "links": links,
            "note": "scripts linked to the environment checkout",
        }
    return None


def dropped_commits(repository, deployed_commit, new_commit):
    """One line per commit of the deployed core commit that the new one lacks."""
    try:
        git(repository, "cat-file", "-e", deployed_commit + "^{commit}")
    except DeployError:
        raise DeployError(
            "The deployed core commit " + deployed_commit + " is unknown here, so what a "
            "deployment would drop cannot be checked; pass --allow-drop if that is intended"
        )
    listing = git(repository, "log", "--format=%h %s", new_commit + ".." + deployed_commit)
    return [line for line in listing.splitlines() if line]


# ---- Preflight ------------------------------------------------------------


def migration_status(integration, database_container):
    """The integration's migration tool's status: pending versions, or a problem."""
    tool = Path(integration) / "server-db/tools/migrate.py"
    completed = subprocess.run(
        [sys.executable, "-B", str(tool), "status", "--container", database_container],
        cwd=Path(integration) / "server-db",
        capture_output=True,
        text=True,
    )
    if completed.returncode != 0:
        output = (completed.stdout + completed.stderr).strip().splitlines()
        return None, "migration history refused: " + (output[-1] if output else "no output")
    try:
        status = json.loads(completed.stdout)
    except json.JSONDecodeError:
        return None, "migration status was not JSON"
    return status.get("pending", []), None


def preflight(integration, environment_root, *, core_base, engine_base, allow_drop,
              database_container):
    """Every check before the server stops. Returns the plan; raises DeployError
    listing every problem found."""
    integration = Path(integration).resolve()
    engine_checkout = integration / "cod4x-server"
    problems = []
    core_commit = git(integration, "rev-parse", "HEAD")
    engine_commit = git(engine_checkout, "rev-parse", "HEAD")
    if git(integration, "status", "--porcelain", "--untracked-files=no"):
        problems.append("the integration has uncommitted changes; commit them first")
    if not is_ancestor(integration, core_base, core_commit):
        problems.append("the integration lacks " + core_base + "; rebase or merge it in first")
    if not is_ancestor(engine_checkout, engine_base, engine_commit):
        problems.append("the engine lacks " + engine_base + "; rebase or merge it in first")
    engine_file = engine_checkout / ENGINE_RELATIVE_PATH.relative_to("cod4x-server")
    if not engine_file.is_file():
        problems.append("the integration's engine is not built: " + str(engine_file))
    else:
        last_commit_time = max(
            int(git(integration, "log", "-1", "--format=%ct")),
            int(git(engine_checkout, "log", "-1", "--format=%ct")),
        )
        if engine_file.stat().st_mtime < last_commit_time:
            problems.append("the engine is older than the integration's last commit; build it")
    current = read_record(environment_root)
    dropped = []
    if current is None:
        if not allow_drop:
            problems.append("what runs now cannot be told; pass --allow-drop to replace it")
    else:
        try:
            dropped = dropped_commits(integration, current["coreCommit"], core_commit)
        except DeployError as error:
            if not allow_drop:
                problems.append(str(error))
        if dropped and not allow_drop:
            problems.append(
                "the deployed " + current["coreCommit"][:8] + " has commits the integration "
                "lacks (merge them in, or pass --allow-drop):\n    " + "\n    ".join(dropped)
            )
    pending, migration_problem = migration_status(integration, database_container)
    if migration_problem:
        problems.append(migration_problem)
    if problems:
        raise DeployError("Refused before stopping the server:\n  - " + "\n  - ".join(problems))
    return {
        "integration": str(integration),
        "branch": git(integration, "rev-parse", "--abbrev-ref", "HEAD"),
        "coreCommit": core_commit,
        "engineCommit": engine_commit,
        "engineFile": str(engine_file),
        "pendingMigrations": pending,
        "current": current,
        "dropped": dropped,
    }


# ---- Releases -------------------------------------------------------------


def copy_release(environment_root, plan):
    """Copy the integration's scripts and engine to releases/<core commit>; an
    existing complete copy of the same commit is reused."""
    releases = Path(environment_root) / RUNTIME_RELATIVE_PATH / RELEASES_NAME
    release = releases / plan["coreCommit"]
    if (release / "REVISION").is_file():
        return release
    staging = releases / (plan["coreCommit"] + ".incoming")
    if staging.exists():
        shutil.rmtree(staging)
    staging.mkdir(parents=True)
    shutil.copytree(Path(plan["integration"]) / "server-gsc", staging / "server-gsc", symlinks=True)
    shutil.copy2(plan["engineFile"], staging / "cod4x18_dedrun")
    # REVISION last: its presence marks a complete copy.
    (staging / "REVISION").write_text(plan["coreCommit"] + "\n")
    os.replace(staging, release)
    return release


def keep_engine_copy(environment_root, record):
    """Make sure the record names a copy of the engine that runs now, so a failed
    deployment or a rollback can put it back; copies it when it has none."""
    engine = Path(environment_root) / ENGINE_RELATIVE_PATH
    existing = record.get("engineFile")
    if existing and Path(existing).is_file() and file_digest(existing) == file_digest(engine):
        return record
    releases = Path(environment_root) / RUNTIME_RELATIVE_PATH / RELEASES_NAME
    keep = releases / ("engine-" + file_digest(engine)[:16])
    keep.mkdir(parents=True, exist_ok=True)
    shutil.copy2(engine, keep / "cod4x18_dedrun")
    return dict(record, engineFile=str(keep / "cod4x18_dedrun"))


def prune_releases(environment_root, record):
    """Remove release folders that neither the record nor its previous one uses."""
    releases = Path(environment_root) / RUNTIME_RELATIVE_PATH / RELEASES_NAME
    if not releases.is_dir():
        return []
    used = set()
    for entry in (record, record.get("previous") or {}):
        for key in ("release", "engineFile"):
            if entry.get(key):
                used.add(Path(entry[key]).resolve())
    removed = []
    for folder in releases.iterdir():
        resolved = folder.resolve()
        in_use = any(resolved == path or resolved in path.parents for path in used)
        if folder.is_dir() and not in_use:
            shutil.rmtree(folder)
            removed.append(folder.name)
    return removed


# ---- Switching ------------------------------------------------------------


def install_engine(environment_root, engine_file):
    """Put engine_file in place of the server's engine; the running file is busy,
    so copy beside it and rename over it."""
    engine = Path(environment_root) / ENGINE_RELATIVE_PATH
    incoming = engine.with_name(engine.name + ".incoming")
    shutil.copy2(engine_file, incoming)
    os.replace(incoming, engine)


def set_links(environment_root, links):
    """Point the three script links at the given container paths."""
    mod = Path(environment_root) / RUNTIME_RELATIVE_PATH / "mods/opencj"
    for tree in SCRIPT_TREES:
        link = mod / tree
        if link.is_symlink():
            link.unlink()
        link.symlink_to(links[tree])


def release_links(environment_root, release):
    return {
        tree: container_path(environment_root, Path(release) / "server-gsc" / tree)
        for tree in SCRIPT_TREES
    }


class DockerServer:
    """The development server container, controlled without Compose recreating it."""

    def __init__(self, environment_root):
        dev_path = Path(environment_root) / "dev-tools/dev.py"
        spec = importlib.util.spec_from_file_location("opencj_dev_environment", dev_path)
        self.dev = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.dev)
        configuration = self.dev.compose_configuration()
        service = configuration["services"]["server"]
        mounts = {}
        for volume in service.get("volumes", []):
            mounts[volume.get("target")] = volume.get("source")
        if Path(mounts.get(CONTAINER_ROOT, "")).resolve() != Path(environment_root).resolve():
            raise DeployError("The development server does not mount " + str(environment_root))
        port = None
        for entry in service.get("ports", []):
            if int(entry.get("target", 0)) == assets.GAME_PORT and entry.get("protocol") == "udp":
                port = int(entry["published"])
        if port is None:
            raise DeployError("The development server publishes no UDP game port")
        self.address = ("127.0.0.1", port)
        database = configuration["services"].get("db", {}).get("environment", {})
        self.database_name = database.get("MYSQL_DATABASE", DEFAULT_DATABASE)
        self.project = configuration["name"]
        self.container = self.compose_container("server")
        self.database_container = self.compose_container("db")

    def compose_container(self, service):
        """The service's own container, running or stopped. Test runners create
        one-off containers from the same service (compose run); Compose labels
        those, so they are left out."""
        output = subprocess.check_output(
            [
                "docker", "ps", "-a", "-q",
                "--filter", "label=com.docker.compose.project=" + self.project,
                "--filter", "label=com.docker.compose.service=" + service,
                "--filter", "label=com.docker.compose.oneoff=False",
            ],
            text=True,
        ).strip()
        if not output or "\n" in output:
            raise DeployError("Expected one " + service + " container, found: " + repr(output))
        return output

    def current_map(self):
        return assets.server_map(self.address)

    def stop(self):
        subprocess.run(["docker", "stop", self.container], check=True, capture_output=True)

    def start(self, map_name):
        subprocess.run(["docker", "start", self.container], check=True, capture_output=True)
        current = assets.wait_for_map(self.address, None, assets.SERVER_START_TIMEOUT_SECONDS)
        if current is None:
            raise DeployError("The development server did not start")
        if map_name and current != map_name:
            assets.send_console_command(self.container, "map " + map_name)
            current = assets.wait_for_map(self.address, map_name, assets.MAP_LOAD_TIMEOUT_SECONDS)
            if current is None:
                raise DeployError("The previous map " + map_name + " did not load")
        return current

    def apply_migrations(self, integration):
        tool = Path(integration) / "server-db/tools/migrate.py"
        subprocess.run(
            [sys.executable, "-B", str(tool), "apply", "--container", self.database_container,
             "--confirm-database", self.database_name],
            cwd=Path(integration) / "server-db",
            check=True,
        )


def switch(environment_root, server, *, engine_file, links, integration=None,
           migrate=False, previous):
    """Stop the server, migrate (when asked), install engine and links, start it on
    the map it ran. On a failure after the stop, the previous engine and links go
    back and the server starts again before the error is raised."""
    map_name = server.current_map()
    server.stop()
    try:
        if migrate:
            server.apply_migrations(integration)
        install_engine(environment_root, engine_file)
        set_links(environment_root, links)
        return server.start(map_name)
    # Any failure here leaves the server stopped, whatever its kind: put the
    # previous state back before reporting it.
    except Exception as error:
        try:
            install_engine(environment_root, previous["engineFile"])
            set_links(environment_root, previous["links"])
            server.start(map_name)
        except Exception as restore_error:
            raise DeployError(
                "Deployment failed (" + str(error) + ") and restoring the previous state "
                "also failed (" + str(restore_error) + "); the server may be down"
            ) from error
        raise DeployError(
            "Deployment failed and the previous state was restored: " + str(error)
        ) from error


def write_record(environment_root, record):
    path = Path(environment_root) / RUNTIME_RELATIVE_PATH / RECORD_NAME
    incoming = path.with_name(path.name + ".incoming")
    incoming.write_text(json.dumps(record, indent=2) + "\n")
    os.replace(incoming, path)


def deploy(environment_root, server, plan, note):
    """Deploy a checked plan (see preflight) and return the new record."""
    current = plan["current"] or {"coreCommit": None, "links": read_links(
        Path(environment_root) / RUNTIME_RELATIVE_PATH)}
    previous = keep_engine_copy(environment_root, dict(current))
    previous.pop("previous", None)
    release = copy_release(environment_root, plan)
    links = release_links(environment_root, release)
    map_name = switch(
        environment_root,
        server,
        engine_file=release / "cod4x18_dedrun",
        links=links,
        integration=plan["integration"],
        migrate=bool(plan["pendingMigrations"]),
        previous=previous,
    )
    record = {
        "coreCommit": plan["coreCommit"],
        "engineCommit": plan["engineCommit"],
        "branch": plan["branch"],
        "integration": plan["integration"],
        "release": str(release),
        "engineFile": str(release / "cod4x18_dedrun"),
        "engineSha256": file_digest(release / "cod4x18_dedrun"),
        "links": links,
        "note": note,
        "deployedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "map": map_name,
        "migrationsApplied": plan["pendingMigrations"],
        "dropped": plan["dropped"],
        "previous": previous,
    }
    write_record(environment_root, record)
    record["pruned"] = prune_releases(environment_root, record)
    return record


def rollback(environment_root, server):
    """Restore the deployment before the current one (scripts and engine)."""
    current = read_record(environment_root)
    previous = (current or {}).get("previous")
    if not previous or not previous.get("engineFile") or not previous.get("links"):
        raise DeployError("The deployment record names no previous deployment to restore")
    current_state = keep_engine_copy(environment_root, dict(current))
    current_state.pop("previous", None)
    map_name = switch(
        environment_root,
        server,
        engine_file=previous["engineFile"],
        links=previous["links"],
        previous=current_state,
    )
    record = dict(previous)
    record["previous"] = None
    record["rolledBackFrom"] = current.get("coreCommit")
    record["map"] = map_name
    record["deployedAt"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
    write_record(environment_root, record)
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--integration",
                        help="the core checkout to deploy (its HEAD and engine build)")
    parser.add_argument("--note", help="who deploys it and why, kept in the deployment record")
    parser.add_argument("--allow-drop", action="store_true",
                        help="replace a deployment whose commits the integration lacks")
    parser.add_argument("--dry-run", action="store_true", help="run the checks only")
    parser.add_argument("--rollback", action="store_true", help="restore the previous deployment")
    parser.add_argument(
        "--environment",
        type=Path,
        help="the checkout the development stack runs from (default: the main checkout)",
    )
    parser.add_argument("--core-base", default="main")
    parser.add_argument("--engine-base", default="opencj")
    args = parser.parse_args()
    if not args.rollback and not args.integration:
        parser.error("--integration is required (or --rollback)")
    if not args.rollback and not args.dry_run and not args.note:
        parser.error("--note is required: say who deploys what and why")
    environment_root = (args.environment or default_environment()).resolve()
    runtime = environment_root / RUNTIME_RELATIVE_PATH
    with open(runtime / LOCK_NAME, "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit("Another deployment is running; wait for it to finish")
        try:
            server = DockerServer(environment_root)
            if args.rollback:
                print(json.dumps(rollback(environment_root, server), indent=2))
                return
            plan = preflight(
                args.integration,
                environment_root,
                core_base=args.core_base,
                engine_base=args.engine_base,
                allow_drop=args.allow_drop,
                database_container=server.database_container,
            )
            if args.dry_run:
                summary = dict(plan, current=(plan["current"] or {}).get("coreCommit"))
                print(json.dumps(summary, indent=2))
                print("Checks passed; nothing was changed.")
                return
            print(json.dumps(deploy(environment_root, server, plan, args.note), indent=2))
        except DeployError as error:
            raise SystemExit(str(error))


if __name__ == "__main__":
    main()
